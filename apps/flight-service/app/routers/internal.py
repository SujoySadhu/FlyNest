from datetime import UTC, datetime
from uuid import UUID
from fastapi import APIRouter, Depends, Request, Response
from sqlalchemy import text
from .. import metrics
from ..problems import Problem
from ..repositories import flights, holds
from ..schemas import Hold
from ..security import internal

router = APIRouter(prefix="/internal/v1", dependencies=[Depends(internal)])


@router.get("/flights/{flight_id}")
def detail(flight_id: UUID, request: Request) -> dict:
    state = request.app.state
    with state.db.connect() as conn:
        flight = flights.one(conn, flight_id, True)
    return dict(
        flight,
        bookable=flights.bookable(flight, state.config.cutoff, datetime.now(UTC)),
    )


@router.post("/holds")
def hold(body: Hold, request: Request, response: Response) -> dict:
    state = request.app.state
    try:
        result, created = holds.reserve(state.db, body, state.config.cutoff)
    except Problem as e:
        if e.status == 409:
            metrics.holds.labels(
                "sold_out" if e.kind == "sold-out" else "not_bookable"
            ).inc()
        raise
    metrics.holds.labels("created" if created else "repeat").inc()
    if created:
        metrics.held.labels(body.fare_class).inc(body.seats)
        response.status_code = 201
    return result


@router.post("/holds/{booking_id}/release")
def release(booking_id: UUID, request: Request) -> dict:
    result = holds.release(request.app.state.db, booking_id)
    if result:
        metrics.released.labels(result[0]).inc(result[1])
    return {"released": bool(result)}


@router.get("/holds/{booking_id}/seats")
def assigned_seats(booking_id: UUID, request: Request) -> dict:
    with request.app.state.db.connect() as conn:
        row = conn.execute(
            text("SELECT seat_numbers FROM seat_holds WHERE booking_id=:bid"),
            {"bid": booking_id},
        ).first()
    if row is None:
        raise Problem(404, "not-found", "Hold not found.")
    return {"seat_numbers": row.seat_numbers or []}
