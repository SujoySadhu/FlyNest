import asyncio
import json
import logging
import os
import random
import signal
import threading
import time
from contextlib import asynccontextmanager
from uuid import UUID, uuid4

from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse, Response
from prometheus_client import CONTENT_TYPE_LATEST, generate_latest
from redis import Redis
from sqlalchemy import text
from starlette.exceptions import HTTPException
from starlette.routing import Match

from . import metrics
from .config import Config
from .db import database
from .logging_setup import log
from .problems import Problem
from .routers import admin, internal, public
from .security import Keys


@asynccontextmanager
async def lifespan(app: FastAPI):
    state = app.state
    state.config = Config.load()
    state.db = database(state.config.database)
    state.keys = Keys(state.config)
    thread = threading.Thread(target=state.keys.run, daemon=True)
    thread.start()
    state.cache = (
        Redis.from_url(
            state.config.redis, socket_timeout=0.2, socket_connect_timeout=0.2
        )
        if state.config.redis
        else None
    )
    state.ready = True
    logging.getLogger("uvicorn.access").disabled = True
    previous = signal.getsignal(signal.SIGTERM)
    loop = asyncio.get_running_loop()

    def drain(number, frame) -> None:
        if state.ready:
            state.ready = False
            loop.call_later(
                float(os.getenv("SHUTDOWN_DELAY_SECONDS", "5")), previous, number, frame
            )

    handle_signal = threading.current_thread() is threading.main_thread() and callable(
        previous
    )
    if handle_signal:
        signal.signal(signal.SIGTERM, drain)
    if float(os.getenv("FAULT_ERROR_RATE", "0")) > 0:
        log("warn", "Public route fault injection is enabled")
    try:
        yield
    finally:
        if handle_signal:
            signal.signal(signal.SIGTERM, previous)
        state.ready = False
        state.keys.stop.set()
        thread.join(timeout=3)
        if state.cache:
            state.cache.close()
        state.db.dispose()


app = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
for router in (public.router, admin.router, internal.router):
    app.include_router(router)


def problem(req: Request, err: Problem) -> JSONResponse:
    data = dict(
        type="https://flynest.example/problems/" + err.kind,
        title=err.kind.replace("-", " ").capitalize(),
        status=err.status,
        detail=err.detail,
        instance=req.url.path,
        request_id=req.state.request_id,
    )
    if err.errors is not None:
        data["errors"] = err.errors
    return JSONResponse(
        data, status_code=err.status, media_type="application/problem+json"
    )


@app.exception_handler(Problem)
async def known(req: Request, err: Problem) -> JSONResponse:
    return problem(req, err)


@app.exception_handler(RequestValidationError)
async def validation(req: Request, err: RequestValidationError) -> JSONResponse:
    return problem(
        req,
        Problem(
            400,
            "validation-error",
            "Invalid request.",
            [
                {"field": ".".join(map(str, e["loc"][1:])), "message": e["msg"]}
                for e in err.errors()
            ],
        ),
    )


@app.exception_handler(HTTPException)
async def missing(req: Request, err: HTTPException) -> JSONResponse:
    return problem(req, Problem(404, "not-found", "Route not found."))


@app.middleware("http")
async def observe(req: Request, call_next):
    rid = req.headers.get("x-request-id", "")
    try:
        UUID(rid)
    except ValueError:
        rid = str(uuid4())
    req.state.request_id = rid
    route = next(
        (r.path for r in app.routes if r.matches(req.scope)[0] == Match.FULL),
        "unmatched",
    )
    start = time.monotonic()
    try:
        if route.startswith("/api/v1/") and random.random() < float(
            os.getenv("FAULT_ERROR_RATE", "0")
        ):
            metrics.fault.inc()
            response = problem(
                req, Problem(500, "fault-injected", "A configured fault was injected.")
            )
        else:
            response = await call_next(req)
    except Exception:
        response = problem(
            req, Problem(500, "internal-error", "An unexpected error occurred.")
        )
    response.headers["X-Request-ID"] = rid
    response.headers["X-Service-Version"] = os.getenv("APP_VERSION", "0.1.0")
    elapsed = time.monotonic() - start
    if route != "/metrics":
        labels = (os.getenv("SERVICE_NAME", "flight-service"), req.method, route)
        metrics.requests.labels(*labels, str(response.status_code)).inc()
        metrics.duration.labels(*labels).observe(elapsed)
    log(
        "debug" if route in ("/healthz", "/readyz", "/metrics", "/version") else "info",
        "Request completed",
        rid,
        method=req.method,
        route=route,
        status=response.status_code,
        duration_ms=elapsed * 1000,
    )
    return response


@app.get("/healthz")
def health() -> dict:
    return {"status": "ok"}


@app.get("/version")
def version() -> dict:
    return dict(
        service=os.getenv("SERVICE_NAME", "flight-service"),
        version=os.getenv("APP_VERSION", "0.1.0"),
        commit=os.getenv("GIT_COMMIT", "local"),
        build_time=os.getenv("BUILD_TIME", "1970-01-01T00:00:00Z"),
    )


@app.get("/readyz")
async def ready(req: Request) -> Response:
    state = req.app.state

    def ping() -> None:
        with state.db.connect() as conn:
            conn.execute(text("SELECT 1"))

    checks = {"jwks": "ok" if state.keys.keys else "failed", "database": "ok"}
    try:
        await asyncio.wait_for(asyncio.to_thread(ping), 1)
    except Exception:
        checks["database"] = "failed"
    if state.ready and all(v == "ok" for v in checks.values()):
        return JSONResponse({"status": "ready", "checks": checks})
    res = problem(req, Problem(503, "upstream-unavailable", "Service is not ready."))

    return JSONResponse(
        dict(json.loads(res.body), checks=checks),
        503,
        media_type="application/problem+json",
    )


@app.get("/metrics")
def scrape() -> Response:
    return Response(generate_latest(), headers={"Content-Type": CONTENT_TYPE_LATEST})
