from sqlalchemy import text
from sqlalchemy.engine import Engine
from sqlalchemy.exc import DBAPIError
from ..problems import Problem, invalid
from ..schemas import Hold
from .flights import iso

HOLD = """SELECT h.id AS hold_id,h.booking_id,h.fare_class_id,c.class AS fare_class,h.seats,c.fare_bdt AS unit_fare_bdt,
f.flight_no,r.origin,r.destination,f.departs_at,f.arrives_at,h.seat_numbers FROM seat_holds h JOIN fare_classes c ON c.id=h.fare_class_id
JOIN flights f ON f.id=c.flight_id JOIN routes r ON r.id=f.route_id WHERE h.booking_id=:bid"""


def reserve(db: Engine, hold: Hold, cutoff: int) -> tuple[dict, bool]:
    params = {
        "bid": hold.booking_id,
        "fid": hold.flight_id,
        "class": hold.fare_class,
        "seats": hold.seats,
        "cutoff": cutoff,
    }
    with db.begin() as conn:
        conn.execute(
            text(
                "SELECT pg_advisory_xact_lock(hashtextextended(CAST(:bid AS text),0))"
            ),
            params,
        )
        row = conn.execute(text(HOLD), params).mappings().first()
        created = row is None
        if created:
            flight = conn.execute(
                text(
                    "SELECT status IN ('SCHEDULED','DELAYED') AND departs_at >= now() + :cutoff * interval '1 hour' FROM flights WHERE id=:fid FOR SHARE"
                ),
                params,
            ).first()
            if not flight:
                raise Problem(404, "not-found", "Flight not found.")
            if not flight[0]:
                raise Problem(
                    409, "flight-not-bookable", "This flight is closed for booking."
                )
            fare = conn.execute(
                text(
                    "UPDATE fare_classes SET seats_left=seats_left-:seats WHERE flight_id=:fid AND class=:class AND seats_left>=:seats RETURNING id,fare_bdt"
                ),
                params,
            ).first()
            if not fare:
                left = (
                    conn.execute(
                        text(
                            "SELECT seats_left FROM fare_classes WHERE flight_id=:fid AND class=:class"
                        ),
                        params,
                    ).scalar()
                    or 0
                )
                raise Problem(409, "sold-out", f"Only {left} seats are available.")
            try:
                conn.execute(
                    text(
                        "INSERT INTO seat_holds(booking_id,fare_class_id,seats,status,seat_numbers) "
                        "VALUES(:bid,:cid,:seats,'ACTIVE',:numbers)"
                    ),
                    dict(params, cid=fare.id, numbers=hold.seat_numbers),
                )
            except DBAPIError as exc:
                code = getattr(exc.orig, "sqlstate", None)
                if code == "FN001":
                    raise Problem(
                        409, "seat-unavailable", exc.orig.diag.message_primary
                    ) from exc
                if code == "FN002":
                    raise invalid(
                        "seat_numbers",
                        "Choose one distinct seat per passenger in this cabin.",
                    ) from exc
                raise
            row = conn.execute(text(HOLD), params).mappings().one()
        result = dict(row)
        for key in ("hold_id", "booking_id", "fare_class_id"):
            result[key] = str(result[key])
        for key in ("departs_at", "arrives_at"):
            result[key] = iso(result[key])
        result.update(
            unit_fare_bdt=format(result["unit_fare_bdt"], ".2f"), currency="BDT"
        )
        return result, created


def release(db: Engine, bid: object) -> tuple[str, int] | None:
    with db.begin() as conn:
        row = conn.execute(
            text(
                "UPDATE seat_holds SET status='RELEASED',released_at=now() WHERE booking_id=:bid AND status='ACTIVE' RETURNING fare_class_id,seats"
            ),
            {"bid": bid},
        ).first()
        if row:
            cls = conn.execute(
                text(
                    "UPDATE fare_classes SET seats_left=seats_left+:n WHERE id=:id AND seats_left+:n<=seats_total RETURNING class"
                ),
                {"id": row.fare_class_id, "n": row.seats},
            ).scalar_one()
            return cls, row.seats
        if not conn.execute(
            text("SELECT 1 FROM seat_holds WHERE booking_id=:bid"), {"bid": bid}
        ).first():
            raise Problem(404, "not-found", "Hold not found.")
        return None
