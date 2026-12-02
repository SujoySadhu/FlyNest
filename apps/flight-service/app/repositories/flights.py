from datetime import UTC, datetime, timedelta
from decimal import Decimal
from zoneinfo import ZoneInfo

from sqlalchemy import text
from sqlalchemy.engine import Connection

from ..problems import Problem

DHAKA = ZoneInfo("Asia/Dhaka")
FLIGHTS = """SELECT f.id AS flight_id, f.flight_no, r.origin,r.destination,f.departs_at,f.arrives_at,
r.duration_minutes,f.aircraft,f.status,c.id AS fare_class_id,c.class,c.fare_bdt,c.seats_left
FROM flights f JOIN routes r ON r.id=f.route_id JOIN fare_classes c ON c.flight_id=f.id"""


def iso(value: datetime) -> str:
    return value.astimezone(UTC).isoformat().replace("+00:00", "Z")


def flights(
    conn: Connection, where: str, params: dict, internal: bool = False
) -> list[dict]:
    rows = conn.execute(
        text(
            FLIGHTS + " WHERE " + where + " ORDER BY f.departs_at, f.id, c.class DESC"
        ),
        params,
    ).mappings()
    items = {}
    for row in rows:
        fid = str(row["flight_id"])
        if fid not in items:
            item = {
                k: row[k]
                for k in (
                    "flight_no",
                    "origin",
                    "destination",
                    "duration_minutes",
                    "aircraft",
                    "status",
                )
            }
            items[fid] = dict(
                item,
                flight_id=fid,
                departs_at=iso(row["departs_at"]),
                arrives_at=iso(row["arrives_at"]),
                fares=[],
            )
        fare = {
            "class": row["class"],
            "fare_bdt": format(row["fare_bdt"], ".2f"),
            "currency": "BDT",
            "seats_left": row["seats_left"],
        }
        if internal:
            fare["fare_class_id"] = str(row["fare_class_id"])
        items[fid]["fares"].append(fare)
    return list(items.values())


def one(conn: Connection, fid: object, internal: bool = False) -> dict:
    items = flights(conn, "f.id=:fid", {"fid": fid}, internal)
    if not items:
        raise Problem(404, "not-found", "Flight not found.")
    return items[0]


def bookable(item: dict, cutoff: int, now: datetime) -> bool:
    return item["status"] in ("SCHEDULED", "DELAYED") and datetime.fromisoformat(
        item["departs_at"]
    ) >= now + timedelta(hours=cutoff)


def filtered(
    items: list[dict],
    passengers: int,
    fare_class: str | None,
    period: str | None,
    sort: str,
    cutoff: int,
    now: datetime,
) -> list[dict]:
    result = []
    for item in items:
        if not bookable(item, cutoff, now):
            continue
        hour = datetime.fromisoformat(item["departs_at"]).astimezone(DHAKA).hour
        slot = (
            "morning"
            if 5 <= hour < 12
            else "afternoon"
            if 12 <= hour < 17
            else "evening"
            if 17 <= hour < 21
            else "night"
        )
        if period and period != slot:
            continue
        fares = [
            f
            for f in item["fares"]
            if f["seats_left"] >= passengers
            and (not fare_class or f["class"] == fare_class)
        ]
        if fares:
            result.append(dict(item, fares=fares))
    result.sort(
        key=lambda f: (
            min(Decimal(c["fare_bdt"]) for c in f["fares"]) if sort == "price" else 0,
            f["departs_at"],
            f["flight_id"],
        )
    )
    return result


def page_of(rows: list, page: int, size: int) -> dict:
    return {
        "items": rows[(page - 1) * size : page * size],
        "total": len(rows),
        "page": page,
        "size": size,
    }
