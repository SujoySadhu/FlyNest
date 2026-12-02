import json
import logging
import os
import signal
import threading
import time
from contextlib import suppress
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from uuid import UUID, uuid4
import pika
from prometheus_client import generate_latest, CONTENT_TYPE_LATEST
from .config import Config
from .consumer import process, topology
from .db import Store
from .logging_setup import log
from . import metrics


def consume(
    config: Config, store: Store, stopping: threading.Event, connected: threading.Event
) -> None:
    params = pika.URLParameters(config.rabbit)
    while not stopping.is_set():
        connection = None
        try:
            connection = pika.BlockingConnection(params)
            channel = connection.channel()
            topology(channel)
            channel.basic_qos(prefetch_count=config.prefetch)
            connected.set()
            for method, _, body in channel.consume(
                "notifications.email", inactivity_timeout=1
            ):
                if method:
                    if process(body, store, config):
                        channel.basic_ack(method.delivery_tag)
                    else:
                        channel.basic_reject(method.delivery_tag, requeue=False)
                if stopping.is_set():
                    break
        except (pika.exceptions.AMQPError, OSError):
            log("warn", "RabbitMQ connection interrupted")
        finally:
            connected.clear()
            if connection is not None and connection.is_open:
                with suppress(pika.exceptions.AMQPError, OSError):
                    connection.close()
        if not stopping.is_set():
            stopping.wait(2)


def main() -> None:
    # Log broker failures once through the worker's structured logger.
    broker_logger = logging.getLogger("pika")
    broker_logger.addHandler(logging.NullHandler())
    broker_logger.propagate = False
    config = Config.load()
    store = Store(config.database)
    stopping = threading.Event()
    connected = threading.Event()
    service = os.getenv("SERVICE_NAME", "notification-service")
    version = os.getenv("APP_VERSION", "0.1.0")

    def stop(*_) -> None:
        stopping.set()

    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)

    class Ops(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self) -> None:
            start = time.monotonic()
            try:
                rid = str(UUID(self.headers.get("X-Request-ID", "")))
            except ValueError:
                rid = str(uuid4())
            path = self.path.split("?")[0]
            code, ctype = 200, "application/json"
            body = {}
            if path == "/healthz":
                body = {"status": "ok"}
            elif path == "/version":
                body = dict(
                    service=service,
                    version=version,
                    commit=os.getenv("GIT_COMMIT", "local"),
                    build_time=os.getenv("BUILD_TIME", "1970-01-01T00:00:00Z"),
                )
            elif path == "/readyz":
                checks = {
                    "rabbitmq": "ok" if connected.is_set() else "failed",
                    "database": "ok",
                }
                try:
                    with store.pool.connection(timeout=1) as conn:
                        conn.execute("SET LOCAL statement_timeout='1s'")
                        conn.execute("SELECT 1")
                except Exception:
                    checks["database"] = "failed"
                if stopping.is_set() or "failed" in checks.values():
                    code = 503
                body = (
                    {"status": "ready", "checks": checks}
                    if code == 200
                    else {"checks": checks}
                )
            elif path == "/metrics":
                ctype = CONTENT_TYPE_LATEST
            else:
                code = 404
            if code >= 400:
                kind = "not-found" if code == 404 else "upstream-unavailable"
                body.update(
                    type="https://flynest.example/problems/" + kind,
                    title=kind.replace("-", " ").capitalize(),
                    status=code,
                    detail="Resource unavailable.",
                    instance=path,
                    request_id=rid,
                )
                ctype = "application/problem+json"
            payload = (
                generate_latest() if path == "/metrics" else json.dumps(body).encode()
            )
            self.send_response(code)
            for k, v in {
                "Content-Type": ctype,
                "Content-Length": str(len(payload)),
                "X-Request-ID": rid,
                "X-Service-Version": version,
            }.items():
                self.send_header(k, v)
            self.end_headers()
            self.wfile.write(payload)
            route = (
                path
                if path in ("/healthz", "/readyz", "/version", "/metrics")
                else "unmatched"
            )
            if route != "/metrics":
                metrics.requests.labels(service, "GET", route, str(code)).inc()
                metrics.latency.labels(service, "GET", route).observe(
                    time.monotonic() - start
                )
            log(
                "info" if route == "unmatched" else "debug",
                "Request completed",
                rid,
                method="GET",
                route=route,
                status=code,
                duration_ms=(time.monotonic() - start) * 1000,
            )

    server = ThreadingHTTPServer(("0.0.0.0", int(os.getenv("PORT", "8005"))), Ops)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    consume(config, store, stopping, connected)
    time.sleep(float(os.getenv("SHUTDOWN_DELAY_SECONDS", "5")))
    server.shutdown()
    server.server_close()
    store.pool.close()


if __name__ == "__main__":
    main()
