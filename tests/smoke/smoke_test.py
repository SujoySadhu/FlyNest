import os
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from decimal import Decimal
from uuid import uuid4
from zoneinfo import ZoneInfo
import httpx


def run() -> None:
    base = os.getenv("SMOKE_BASE_URL", "http://localhost:8080").rstrip("/") + "/api/v1/"
    mail = os.getenv("SMOKE_MAILPIT_URL", "http://localhost:8025").rstrip("/")
    # PROD uses Traefik's built-in self-signed certificate until a real domain exists:
    # SMOKE_VERIFY_TLS=false skips the certificate check for that case only.
    verify = os.getenv("SMOKE_VERIFY_TLS", "true") != "false"
    with httpx.Client(base_url=base, timeout=25, verify=verify) as client:

        def call(method: str, path: str, status: int, **kwargs):
            res = client.request(method, path, **kwargs)
            if res.status_code != status:
                raise RuntimeError(
                    f"{method} {path.split('?')[0]} expected {status}, got {res.status_code}; request {res.headers.get('X-Request-ID', 'unknown')}"
                )
            print(f"{method} {path.split('?')[0]} {status}", flush=True)
            assert res.headers.get("X-Service-Version")
            return res.json()

        assert len(call("GET", "airports", 200)["items"]) == 6
        email = f"smoke-{uuid4()}@example.com"
        credentials = {"email": email, "password": "Test1-" + str(uuid4())}
        call(
            "POST",
            "auth/register",
            201,
            json=dict(credentials, full_name="Smoke Passenger"),
        )
        client.headers["Authorization"] = (
            "Bearer "
            + call("POST", "auth/login", 200, json=credentials)["access_token"]
        )
        date = (
            datetime.now(ZoneInfo("Asia/Dhaka")).date() + timedelta(days=7)
        ).isoformat()
        results = call(
            "GET",
            "flights/search",
            200,
            params={
                "origin": "DAC",
                "destination": "CXB",
                "date": date,
                "passengers": 2,
                "class": "ECONOMY",
            },
        )
        assert results["items"], "No seeded flights"
        flight = results["items"][0]
        fid = flight["flight_id"]

        def seats() -> int:
            row = call("GET", "flights/" + fid, 200)
            return next(
                f["seats_left"] for f in row["fares"] if f["class"] == "ECONOMY"
            )

        initial = seats()

        def available_numbers():
            layout = call("GET", "flights/" + fid + "/seats", 200)["seats"]
            assert len(layout) == len({s["seat_number"] for s in layout})
            return [
                s["seat_number"]
                for s in layout
                if s["class"] == "ECONOMY" and s["available"]
            ]

        available = available_numbers()
        assert len(available) == initial
        chosen = [available[-1], available[0]]
        body = {
            "flight_id": fid,
            "contact_email": email,
            "fare_class": "ECONOMY",
            "passengers": [
                {
                    "full_name": name,
                    "date_of_birth": "1995-04-12",
                    "phone": "+8801712345678",
                    "seat_number": number,
                }
                for name, number in zip(
                    ("Test Passenger", "Smoke Passenger"), chosen, strict=True
                )
            ],
        }
        keys = [{"Idempotency-Key": str(uuid4())} for _ in range(2)]
        with ThreadPoolExecutor(max_workers=2) as pool:
            results = list(
                pool.map(lambda k: client.post("bookings", json=body, headers=k), keys)
            )
        assert sorted(r.status_code for r in results) == [201, 409]
        winner = next(
            i for i, result in enumerate(results) if result.status_code == 201
        )
        assert results[1 - winner].json()["type"].endswith("/seat-unavailable")
        print(
            "Concurrent seat selection: one booking created, one rejected", flush=True
        )
        booking = results[winner].json()
        key = keys[winner]
        assert [p["seat_number"] for p in booking["passengers"]] == chosen
        assert not set(chosen).intersection(available_numbers())
        pnr = booking["pnr"]
        assert booking["status"] == "HELD"
        print(f"Booking {pnr} HELD, seats {' and '.join(chosen)}", flush=True)
        assert call("POST", "bookings", 200, json=body, headers=key)["pnr"] == pnr
        assert seats() == initial - 2
        path = "bookings/" + pnr
        card = {
            "card_number": "4000000000000002",
            "expiry_month": 12,
            "expiry_year": datetime.now().year + 2,
            "cvc": "123",
            "cardholder_name": "Test Passenger",
        }
        assert call(
            "POST",
            path + "/pay",
            402,
            json=card,
            headers={"Idempotency-Key": str(uuid4())},
        )["type"].endswith("/payment-declined")
        confirmed = call(
            "POST",
            path + "/pay",
            200,
            json=dict(card, card_number="4242424242424242"),
            headers={"Idempotency-Key": str(uuid4())},
        )
        assert confirmed["status"] == "CONFIRMED"
        print(f"Booking {pnr} CONFIRMED after payment", flush=True)
        assert not set(chosen).intersection(available_numbers())
        assert [
            p["seat_number"] for p in call("GET", path, 200)["passengers"]
        ] == chosen

        def inbox(subject: str) -> None:
            if not mail:
                return
            deadline = time.monotonic() + 30
            while time.monotonic() < deadline:
                r = httpx.get(mail + "/api/v1/search", params={"query": pnr}, timeout=3)
                r.raise_for_status()
                if any(subject in m["Subject"] for m in r.json()["messages"]):
                    return
                time.sleep(0.5)
            raise RuntimeError("Expected email did not reach Mailpit")

        inbox("e-ticket")
        cancelled = call("POST", path + "/cancel", 200)
        assert cancelled["status"] == "CANCELLED" and Decimal(
            cancelled["refund_bdt"]
        ) == Decimal(booking["total_bdt"]) - Decimal("500.00")
        assert seats() == initial
        assert set(chosen).issubset(available_numbers())
        inbox("cancelled")
        print("Booking journey passed", flush=True)


if __name__ == "__main__":
    try:
        run()
    except (AssertionError, RuntimeError, httpx.HTTPError) as err:
        sys.exit("Smoke test failed: " + str(err))
