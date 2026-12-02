from contextlib import contextmanager
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient
from redis import RedisError
from app.main import app
from app.repositories.flights import filtered
from app.cache import cached
from app.repositories.holds import reserve, release
from app.problems import Problem
from app.schemas import Hold


class Cache(dict):
    def setex(self, key, ttl, value):
        self[key] = value


def test_cache_hit_miss_bypass():
    cache = Cache()
    assert cached(cache, "key", 30, lambda: [1]) == ([1], "MISS")
    assert cached(cache, "key", 30, lambda: []) == ([1], "HIT")

    class Broken:
        def get(self, key):
            raise RedisError()

    assert cached(Broken(), "key", 30, lambda: [1]) == ([1], "BYPASS")


@pytest.mark.parametrize(
    "period,expected",
    [("morning", ["a"]), ("evening", ["b"]), ("night", ["c"]), ("afternoon", [])],
)
def test_search_filters_dhaka_time(period, expected):
    now = datetime(2026, 1, 1, tzinfo=UTC)
    rows = [
        {
            "flight_id": fid,
            "departs_at": (now + timedelta(days=1, hours=hr)).isoformat(),
            "status": "SCHEDULED",
            "fares": [
                {"class": "ECONOMY", "fare_bdt": price, "seats_left": 2},
                {"class": "BUSINESS", "fare_bdt": "50.00", "seats_left": 1},
            ],
        }
        for fid, hr, price in [
            ("a", 1, "30.00"),
            ("b", 12, "20.00"),
            ("c", 20, "10.00"),
        ]
    ]
    assert [
        x["flight_id"]
        for x in filtered(rows, 2, "ECONOMY", period, "departure", 2, now)
    ] == expected
    assert [x["flight_id"] for x in filtered(rows, 2, None, None, "price", 2, now)] == [
        "c",
        "b",
        "a",
    ]
    assert [
        x["flight_id"] for x in filtered(rows, 2, None, None, "departure", 2, now)
    ] == ["a", "b", "c"]
    assert filtered(rows, 2, "BUSINESS", None, "price", 2, now) == []


class Result:
    def __init__(self, row=None):
        self.row = row

    def mappings(self):
        return self

    def first(self):
        return self.row

    def one(self):
        return self.row

    def scalar(self):
        return self.row

    def scalar_one(self):
        return self.row


class Inventory:
    def __init__(self):
        self.seats = 2
        self.row = None
        self.active = False

    @contextmanager
    def begin(self):
        yield self

    def execute(self, stmt, p):
        sql = str(stmt)
        if sql.startswith("SELECT pg_advisory"):
            return Result()
        if "AS hold_id" in sql:
            return Result(self.row)
        if sql.startswith("SELECT status IN"):
            return Result((True,))
        if sql.startswith("SELECT seats_left"):
            return Result(self.seats)
        if sql.startswith("UPDATE fare_classes SET seats_left=seats_left-"):
            if self.seats < p["seats"]:
                return Result()
            self.seats -= p["seats"]
            return Result(SimpleNamespace(id=uuid4()))
        if sql.startswith("INSERT INTO seat_holds"):
            from decimal import Decimal

            self.row = dict(
                hold_id=uuid4(),
                booking_id=p["bid"],
                fare_class_id=p["cid"],
                fare_class=p["class"],
                seats=p["seats"],
                unit_fare_bdt=Decimal("20"),
                flight_no="FN201",
                origin="DAC",
                destination="CXB",
                departs_at=datetime.now(UTC),
                arrives_at=datetime.now(UTC) + timedelta(hours=1),
            )
            self.active = True
            return Result()
        if sql.startswith("UPDATE seat_holds"):
            if not self.active:
                return Result()
            self.active = False
            return Result(
                SimpleNamespace(
                    fare_class_id=self.row["fare_class_id"], seats=self.row["seats"]
                )
            )
        if sql.startswith("UPDATE fare_classes SET seats_left=seats_left+"):
            self.seats += p["n"]
            return Result("ECONOMY")
        if sql.startswith("SELECT 1 FROM seat_holds"):
            return Result(self.row)
        raise AssertionError("unexpected query")


def test_hold_replay_release_and_sold_out():
    inv = Inventory()
    h = Hold(booking_id=uuid4(), flight_id=uuid4(), fare_class="ECONOMY", seats=2)
    row, new = reserve(inv, h, 2)
    assert new and inv.seats == 0
    assert reserve(inv, h, 2) == (row, False) and inv.seats == 0
    assert release(inv, h.booking_id) == ("ECONOMY", 2)
    assert release(inv, h.booking_id) is None and inv.seats == 2
    with pytest.raises(Problem) as err:
        reserve(Inventory(), h.model_copy(update={"seats": 3}), 2)
    assert err.value.kind == "sold-out"


def test_probe_headers_internal_auth_and_fault(monkeypatch):
    app.state.config = SimpleNamespace(token="example")
    app.state.keys = SimpleNamespace(keys={})
    app.state.db = SimpleNamespace()
    app.state.ready = False
    c = TestClient(app)
    assert c.get("/internal/v1/flights/" + str(uuid4())).status_code == 401
    monkeypatch.setenv("FAULT_ERROR_RATE", "1")
    res = c.get("/api/v1/airports")
    assert res.status_code == 500 and res.json()["type"].endswith("/fault-injected")
    for p, code in [
        ("/readyz", 503),
        ("/healthz", 200),
        ("/version", 200),
        ("/metrics", 200),
    ]:
        res = c.get(p)
        assert res.status_code == code and "x-request-id" in res.headers


def test_search_uses_dhaka_midnight_for_both_query_boundaries(monkeypatch):
    from unittest.mock import MagicMock
    from app.routers import public
    from app.repositories.flights import DHAKA

    db = MagicMock()
    db.connect.return_value.__enter__.return_value.execute.return_value.scalars.return_value = [
        "DAC",
        "CXB",
    ]
    app.state.config = SimpleNamespace(ttl=30, cutoff=2)
    app.state.cache = None
    app.state.db = db
    bounds = {}

    def read(conn, where, params):
        bounds.update(params)
        return []

    monkeypatch.setattr(public, "flights", read)
    day = datetime.now(DHAKA).date() + timedelta(days=2)
    res = TestClient(app).get(
        "/api/v1/flights/search",
        params={"origin": "DAC", "destination": "CXB", "date": day.isoformat()},
    )
    assert res.status_code == 200 and res.headers["X-Cache"] == "BYPASS"
    assert bounds["start"].date() == day and bounds["start"].hour == 0
    assert bounds["start"].astimezone(UTC).hour == 18
    assert bounds["end"] - bounds["start"] == timedelta(days=1)


def test_fares_require_decimal_strings():
    from app.schemas import FlightPatch
    from pydantic import ValidationError
    from decimal import Decimal

    assert FlightPatch(fare_bdt_economy="5200.50").fare_bdt_economy == Decimal(
        "5200.50"
    )
    for value in (5200.50, "5200.5", "-1.00", "0.00"):
        with pytest.raises(ValidationError):
            FlightPatch(fare_bdt_economy=value)
