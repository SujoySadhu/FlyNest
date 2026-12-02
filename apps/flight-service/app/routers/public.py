from datetime import UTC, date as Date, datetime, timedelta
from typing import Annotated, Literal
from uuid import UUID
from fastapi import APIRouter, Query, Request, Response
from sqlalchemy import text
from .. import metrics
from ..cache import cached
from ..problems import Problem, invalid
from ..repositories.flights import DHAKA, filtered, flights, one, page_of
from ..schemas import Fare

router = APIRouter(prefix="/api/v1")
Code = Annotated[str, Query(pattern="^[A-Z]{3}$")]


@router.get("/airports")
def airports(request: Request) -> dict:
    with request.app.state.db.connect() as conn:
        return {
            "items": [
                dict(row)
                for row in conn.execute(
                    text("SELECT code,name,city FROM airports ORDER BY code")
                ).mappings()
            ]
        }


@router.get("/flights/search")
def search(
    request: Request,
    response: Response,
    origin: Code,
    destination: Code,
    date: Date,
    passengers: Annotated[int, Query(ge=1, le=9)] = 1,
    fare: Annotated[Fare | None, Query(alias="class")] = None,
    time_of_day: Literal["morning", "afternoon", "evening", "night"] | None = None,
    sort: Literal["departure", "price"] = "departure",
    page: Annotated[int, Query(ge=1)] = 1,
    size: Annotated[int, Query(ge=1, le=100)] = 20,
) -> dict:
    today = datetime.now(DHAKA).date()
    if not today <= date <= today + timedelta(days=60):
        raise invalid("date", "must be within the next 60 days")
    if origin == destination:
        raise invalid("destination", "must differ from origin")
    state = request.app.state

    def read() -> list:
        with state.db.connect() as conn:
            codes = set(
                conn.execute(
                    text("SELECT code FROM airports WHERE code IN (:a,:b)"),
                    {"a": origin, "b": destination},
                ).scalars()
            )
            for field, code in (("origin", origin), ("destination", destination)):
                if code not in codes:
                    raise invalid(field, "unknown airport")
            start = datetime.combine(date, datetime.min.time(), DHAKA)
            return flights(
                conn,
                "r.origin=:a AND r.destination=:b AND f.departs_at>=:start AND f.departs_at<:end",
                {
                    "a": origin,
                    "b": destination,
                    "start": start,
                    "end": start + timedelta(days=1),
                },
            )

    rows, status = cached(
        state.cache, f"search:v1:{origin}:{destination}:{date}", state.config.ttl, read
    )
    response.headers["X-Cache"] = status
    metrics.cache.labels(status.lower()).inc()
    return page_of(
        filtered(
            rows,
            passengers,
            fare,
            time_of_day,
            sort,
            state.config.cutoff,
            datetime.now(UTC),
        ),
        page,
        size,
    )


@router.get("/flights/{flight_id}")
def detail(request: Request, flight_id: UUID) -> dict:
    with request.app.state.db.connect() as conn:
        return one(conn, flight_id)


@router.get("/flights/{flight_id}/seats")
def seat_map(request: Request, response: Response, flight_id: UUID) -> dict:
    response.headers["Cache-Control"] = "no-store"
    with request.app.state.db.connect() as conn:
        rows = (
            conn.execute(
                text("""
            WITH occupied AS (
              SELECT h.fare_class_id, unnest(h.seat_numbers) AS number
              FROM seat_holds h JOIN fare_classes c ON c.id=h.fare_class_id
              WHERE c.flight_id=:fid AND h.status='ACTIVE'
            )
            SELECT s.class,s.row_no AS row,s.seat_col AS col,s.width,s.seat_number,
                   s.position,o.number IS NULL AS available
            FROM cabin_seat_layout s LEFT JOIN occupied o
              ON o.fare_class_id=s.fare_class_id AND o.number=s.seat_number
            WHERE s.flight_id=:fid ORDER BY s.row_no,s.seat_col
        """),
                {"fid": flight_id},
            )
            .mappings()
            .all()
        )
    if not rows:
        raise Problem(404, "not-found", "Flight not found.")
    return {"seats": [dict(row) for row in rows]}
