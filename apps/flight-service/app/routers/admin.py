from datetime import date as Date
from typing import Annotated
from uuid import UUID
from fastapi import APIRouter, Depends, Query, Request
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from ..problems import Problem, invalid
from ..repositories.flights import flights, one, page_of
from ..schemas import FlightInput, FlightPatch, Status
from ..security import admin

router = APIRouter(prefix="/api/v1/admin", dependencies=[Depends(admin)])


@router.get("/flights")
def listing(
    request: Request,
    date: Date | None = None,
    origin: str | None = None,
    destination: str | None = None,
    status: Status | None = None,
    page: Annotated[int, Query(ge=1)] = 1,
    size: Annotated[int, Query(ge=1, le=100)] = 20,
) -> dict:
    filters = []
    args = {}
    for field, expr, value in (
        ("date", "(f.departs_at AT TIME ZONE 'Asia/Dhaka')::date", date),
        ("origin", "r.origin", origin),
        ("destination", "r.destination", destination),
        ("status", "f.status", status),
    ):
        if value is not None:
            filters.append(expr + "=:" + field)
            args[field] = value
    with request.app.state.db.connect() as conn:
        return page_of(flights(conn, " AND ".join(filters) or "true", args), page, size)


@router.post("/flights", status_code=201)
def create(body: FlightInput, request: Request) -> dict:
    with request.app.state.db.begin() as conn:
        route = conn.execute(
            text(
                "SELECT id,duration_minutes FROM routes WHERE origin=:origin AND destination=:destination"
            ),
            body.model_dump(),
        ).first()
        if not route:
            raise Problem(404, "not-found", "Route not found.")
        row = conn.execute(
            text(
                "INSERT INTO flights(flight_no,route_id,departs_at,arrives_at,aircraft) VALUES(:flight_no,:rid,:departs_at,CAST(:departs_at AS timestamptz)+:duration*interval '1 minute',:aircraft) ON CONFLICT(flight_no,departs_at) DO NOTHING RETURNING id"
            ),
            dict(body.model_dump(), rid=route.id, duration=route.duration_minutes),
        ).first()
        if not row:
            raise Problem(409, "conflict", "This flight already departs at that time.")
        for fare in body.fares:
            conn.execute(
                text(
                    "INSERT INTO fare_classes(flight_id,class,fare_bdt,seats_total,seats_left) VALUES(:fid,:fare_class,:fare_bdt,:seats_total,:seats_total)"
                ),
                dict(fare.model_dump(), fid=row.id),
            )
        return one(conn, row.id)


@router.patch("/flights/{flight_id}")
def patch(flight_id: UUID, body: FlightPatch, request: Request) -> dict:
    if not body.model_dump(exclude_none=True):
        raise invalid("body", "provide a change")
    with request.app.state.db.begin() as conn:
        row = conn.execute(
            text(
                "SELECT status,departs_at,arrives_at FROM flights WHERE id=:id FOR UPDATE"
            ),
            {"id": flight_id},
        ).first()
        if not row:
            raise Problem(404, "not-found", "Flight not found.")
        allowed = {
            "SCHEDULED": {"DELAYED", "CANCELLED", "DEPARTED"},
            "DELAYED": {"SCHEDULED", "CANCELLED", "DEPARTED"},
            "DEPARTED": {"CANCELLED"},
            "CANCELLED": set(),
        }
        if (
            body.status
            and body.status != row.status
            and body.status not in allowed[row.status]
        ):
            raise Problem(409, "conflict", "Invalid flight status transition.")
        dep = body.departs_at or row.departs_at
        try:
            conn.execute(
                text(
                    "UPDATE flights SET status=:status,departs_at=:dep,arrives_at=:arr WHERE id=:id AND status=:old"
                ),
                {
                    "status": body.status or row.status,
                    "dep": dep,
                    "arr": dep + (row.arrives_at - row.departs_at),
                    "id": flight_id,
                    "old": row.status,
                },
            )
        except IntegrityError:
            raise Problem(
                409, "conflict", "Flight already departs at that time."
            ) from None
        for cls, price in (
            ("ECONOMY", body.fare_bdt_economy),
            ("BUSINESS", body.fare_bdt_business),
        ):
            if (
                price is not None
                and not conn.execute(
                    text(
                        "UPDATE fare_classes SET fare_bdt=:price WHERE flight_id=:id AND class=:class RETURNING id"
                    ),
                    {"price": price, "id": flight_id, "class": cls},
                ).first()
            ):
                raise invalid("fare_bdt_" + cls.lower(), "fare class is unavailable")
        return one(conn, flight_id)
