"""Check the explicit expiry and outage scenarios against a running FlyNest test stack."""

import argparse
import os
import time
from datetime import UTC, datetime, timedelta
from uuid import uuid4
from zoneinfo import ZoneInfo

import httpx


def request(
    client: httpx.Client, method: str, path: str, expected: int, **kwargs
) -> dict:
    response = client.request(method, path, **kwargs)
    if response.status_code != expected:
        raise RuntimeError(
            f"{method} {path} expected {expected}, got {response.status_code}, request {response.headers.get('X-Request-ID')}"
        )
    return response.json()


def check(scenario: str) -> None:
    base = os.getenv("SMOKE_BASE_URL", "http://localhost:8080").rstrip("/") + "/api/v1/"
    # Keep this inventory independent of the standard smoke test's seven-day route.
    day = datetime.now(ZoneInfo("Asia/Dhaka")).date() + timedelta(days=8)
    query = {
        "date": day.isoformat(),
        "origin": "DAC",
        "destination": "CXB",
        "class": "ECONOMY",
    }
    with httpx.Client(base_url=base, timeout=45) as client:
        if scenario == "redis-down":
            response = client.get("flights/search", params=query)
            response.raise_for_status()
            assert (
                response.headers.get("X-Cache") == "BYPASS" and response.json()["items"]
            )
            print("Search served inventory while Redis was stopped.")
            return
        email = f"acceptance-{uuid4()}@example.com"
        credentials = {"email": email, "password": "Test1-" + str(uuid4())}
        request(
            client,
            "POST",
            "auth/register",
            201,
            json=dict(credentials, full_name="Test Passenger"),
        )
        client.headers["Authorization"] = (
            "Bearer "
            + request(client, "POST", "auth/login", 200, json=credentials)[
                "access_token"
            ]
        )
        if scenario == "admin":
            request(client, "GET", "admin/flights", 403)
            request(client, "GET", "admin/bookings", 403)
            admin = {
                "email": os.getenv("ADMIN_EMAIL", "admin@flynest.example"),
                "password": os.environ["ADMIN_PASSWORD"],
            }
            client.headers["Authorization"] = (
                "Bearer "
                + request(client, "POST", "auth/login", 200, json=admin)["access_token"]
            )
            dep = (datetime.now(UTC) + timedelta(days=70)).isoformat()
            body = {
                "flight_no": "FN901",
                "origin": "DAC",
                "destination": "JSR",
                "departs_at": dep,
                "aircraft": "ATR 72-600",
                "fares": [
                    {"class": "ECONOMY", "fare_bdt": "3500.00", "seats_total": 72}
                ],
            }
            flight = request(client, "POST", "admin/flights", 201, json=body)
            request(client, "POST", "admin/flights", 409, json=body)
            path = "admin/flights/" + flight["flight_id"]
            changed = request(
                client,
                "PATCH",
                path,
                200,
                json={"status": "DELAYED", "fare_bdt_economy": "3750.00"},
            )
            assert (
                changed["status"] == "DELAYED"
                and changed["fares"][0]["fare_bdt"] == "3750.00"
            )
            request(client, "PATCH", path, 200, json={"status": "CANCELLED"})
            assert "total" in request(
                client, "GET", "admin/flights", 200, params={"status": "CANCELLED"}
            )
            assert "total" in request(client, "GET", "admin/bookings", 200)
            print(
                "Admin access, flight creation, duplicate protection, edits and listing passed."
            )
            return
        items = request(client, "GET", "flights/search", 200, params=query)["items"]
        fid = items[0]["flight_id"]

        def count() -> int:
            fares = request(client, "GET", "flights/" + fid, 200)["fares"]
            return next(f["seats_left"] for f in fares if f["class"] == "ECONOMY")

        initial = count()
        body = {
            "flight_id": fid,
            "fare_class": "ECONOMY",
            "contact_email": email,
            "passengers": [
                {
                    "full_name": "Test Passenger",
                    "date_of_birth": "1994-01-01",
                    "phone": "+8801712345678",
                }
            ],
        }
        b = request(
            client,
            "POST",
            "bookings",
            201,
            json=body,
            headers={"Idempotency-Key": str(uuid4())},
        )
        assert b["status"] == "HELD" and count() == initial - 1
        assigned = b["passengers"][0]["seat_number"]

        def allocated_seat_is_free() -> bool:
            layout = request(client, "GET", "flights/" + fid + "/seats", 200)
            return next(
                s["available"] for s in layout["seats"] if s["seat_number"] == assigned
            )

        assert not allocated_seat_is_free()
        pnr = b["pnr"]
        path = "bookings/" + pnr
        if scenario == "rabbit-down":
            card = {
                "card_number": "4242424242424242",
                "expiry_month": 12,
                "expiry_year": day.year + 2,
                "cvc": "123",
                "cardholder_name": "Test Passenger",
            }
            assert (
                request(
                    client,
                    "POST",
                    path + "/pay",
                    200,
                    json=card,
                    headers={"Idempotency-Key": str(uuid4())},
                )["status"]
                == "CONFIRMED"
            )
            assert (
                request(client, "POST", path + "/cancel", 200)["status"] == "CANCELLED"
            )
            assert count() == initial
            print(
                "Booking, payment, cancellation and release passed while RabbitMQ was stopped."
            )
            return
        deadline = datetime.fromisoformat(b["hold_expires_at"]) + timedelta(seconds=75)
        while datetime.now(UTC) < deadline:
            if (
                request(client, "GET", path, 200)["status"] == "EXPIRED"
                and count() == initial
                and allocated_seat_is_free()
            ):
                break
            time.sleep(2)
        else:
            raise RuntimeError(
                "Hold did not expire and release seats within the reconciliation window."
            )
        inbox = os.getenv("SMOKE_MAILPIT_URL", "http://localhost:8025")
        if inbox:
            end = time.monotonic() + 30
            while time.monotonic() < end:
                response = httpx.get(
                    inbox.rstrip("/") + "/api/v1/search",
                    params={"query": pnr},
                    timeout=3,
                )
                response.raise_for_status()
                if any(
                    "has ended" in m["Subject"] for m in response.json()["messages"]
                ):
                    break
                time.sleep(1)
            else:
                raise RuntimeError("Expiry notification missing.")
        print(
            "Unpaid hold expired, seats returned, and the configured inbox check passed."
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "scenario", choices=["expiry", "redis-down", "rabbit-down", "admin"]
    )
    check(parser.parse_args().scenario)
