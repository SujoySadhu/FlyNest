import json
import os
import random
import signal
import threading
import time
from collections import Counter
from datetime import UTC, datetime, timedelta
from uuid import uuid4
from zoneinfo import ZoneInfo
import httpx

DHAKA = ZoneInfo("Asia/Dhaka")


class Generator:
    def __init__(self) -> None:
        self.rng = random.Random(os.getenv("RANDOM_SEED") or None)
        self.client = httpx.Client(
            base_url=os.getenv("API_BASE_URL", "http://web:8080/api/v1").rstrip("/")
            + "/",
            timeout=20,
            follow_redirects=False,
        )
        self.password = os.environ["GENERATOR_PASSWORD"]
        self.accounts = [
            f"user{i:03}@example.com"
            for i in range(1, int(os.getenv("GENERATOR_USERS", "50")) + 1)
        ]
        self.tokens = {}
        self.errors = Counter()
        self.actions = Counter()
        self.stop = threading.Event()

    def call(
        self,
        path: str,
        body: dict | None = None,
        user: str | None = None,
        key: str | None = None,
        params: dict | None = None,
    ) -> httpx.Response:
        headers = {"X-Request-ID": str(uuid4())}
        if user:
            headers["Authorization"] = "Bearer " + self.tokens[user]
        if key:
            headers["Idempotency-Key"] = key

        def send() -> httpx.Response:
            return self.client.request(
                "POST" if body is not None else "GET",
                path,
                headers=headers,
                json=body,
                params=params,
            )

        response = send()
        if user and response.status_code == 401:
            self.login(user)
            headers.update(
                {
                    "Authorization": "Bearer " + self.tokens[user],
                    "X-Request-ID": str(uuid4()),
                }
            )
            response = send()
        if response.is_error:
            self.errors[str(response.status_code)] += 1
        return response

    def login(self, user: str) -> None:
        r = self.call("auth/login", {"email": user, "password": self.password})
        r.raise_for_status()
        self.tokens[user] = r.json()["access_token"]

    def account_setup(self) -> None:
        for user in self.accounts:
            while not self.stop.is_set():
                try:
                    response = self.call(
                        "auth/register",
                        {
                            "email": user,
                            "password": self.password,
                            "full_name": "FlyNest Passenger",
                        },
                    )
                    if response.status_code != 409:
                        response.raise_for_status()
                    self.login(user)
                    break
                except httpx.HTTPError:
                    self.stop.wait(2)

    def passenger(self) -> dict:
        name = (
            self.rng.choice(["Rahim", "Ayesha", "Nadia", "Karim", "Farhana", "Imran"])
            + " "
            + self.rng.choice(["Islam", "Rahman", "Ahmed", "Hossain", "Akter"])
        )
        return {
            "full_name": name,
            "date_of_birth": f"{self.rng.randint(1960, 2005)}-04-12",
            "phone": "+88017" + str(self.rng.randrange(100000000)).zfill(8),
        }

    def action(self) -> None:
        r = self.rng
        user = r.choice(self.accounts)
        kind = r.choices(
            ["search", "pay", "abandon", "cancel", "trips"], [70, 18, 4, 3, 5]
        )[0]
        self.actions[kind] += 1
        if kind in ("trips", "cancel"):
            rows = self.call(
                "bookings",
                user=user,
                params={"status": "CONFIRMED"} if kind == "cancel" else None,
            )
            if kind == "cancel" and rows.is_success:
                upcoming = [
                    b
                    for b in rows.json()["items"]
                    if datetime.fromisoformat(b["flight"]["departs_at"])
                    > datetime.now(UTC)
                ]
                if upcoming:
                    self.call(
                        "bookings/" + r.choice(upcoming)["pnr"] + "/cancel", {}, user
                    )
            return
        dest = r.choices(["CXB", "CGP", "ZYL", "JSR", "SPD"], [30, 30, 20, 10, 10])[0]
        n = r.choices([1, 2, r.randint(3, 4), r.randint(5, 9)], [60, 25, 12, 3])[0]
        day = datetime.now(DHAKA).date() + timedelta(
            days=r.choices(list(range(1, 31)), list(range(30, 0, -1)))[0]
        )
        source, target = ("DAC", dest) if r.randrange(2) else (dest, "DAC")
        cls = "BUSINESS" if dest in ("CXB", "CGP") and r.random() < 0.1 else "ECONOMY"
        res = self.call(
            "flights/search",
            params={
                "origin": source,
                "destination": target,
                "date": day.isoformat(),
                "passengers": n,
                "class": cls,
            },
        )
        if kind == "search" or not res.is_success or not res.json()["items"]:
            return
        f = r.choice(res.json()["items"])
        hold = self.call(
            "bookings",
            {
                "flight_id": f["flight_id"],
                "fare_class": cls,
                "contact_email": user,
                "passengers": [self.passenger() for _ in range(n)],
            },
            user,
            str(uuid4()),
        )
        if kind == "abandon" or not hold.is_success:
            return
        path = "bookings/" + hold.json()["pnr"] + "/pay"
        card = {
            "card_number": r.choices(
                ["4242424242424242", "4000000000000002", "4000000000009995"],
                [85, 10, 5],
            )[0],
            "cvc": "123",
            "expiry_month": 12,
            "expiry_year": datetime.now(UTC).year + 2,
            "cardholder_name": "Test Passenger",
        }
        if (
            self.call(path, card, user, str(uuid4())).status_code == 402
            and r.random() < 0.5
        ):
            self.call(
                path, dict(card, card_number="4242424242424242"), user, str(uuid4())
            )

    def run(self) -> None:
        self.account_setup()
        next_summary = time.monotonic() + 60
        next_action = time.monotonic()
        while not self.stop.is_set():
            now = time.monotonic()
            rate = float(os.getenv("ACTIONS_PER_MINUTE", "6"))
            if now >= next_action and rate > 0:
                try:
                    self.action()
                except httpx.HTTPError:
                    self.errors["network"] += 1
                hour = datetime.now(DHAKA).hour
                next_action = now + self.rng.expovariate(
                    rate * (2 if 9 <= hour < 11 or 18 <= hour < 21 else 1) / 60
                )
            if now >= next_summary:
                print(
                    json.dumps(
                        {
                            "timestamp": datetime.now(UTC).isoformat(),
                            "level": "info",
                            "service": "data-generator",
                            "version": os.getenv("APP_VERSION", "0.1.0"),
                            "request_id": str(uuid4()),
                            "message": "Traffic summary",
                            "actions": dict(self.actions),
                            "errors": dict(self.errors),
                        }
                    ),
                    flush=True,
                )
                self.actions.clear()
                self.errors.clear()
                next_summary = now + 60
            self.stop.wait(0.25)
        self.client.close()


if __name__ == "__main__":
    gen = Generator()
    signal.signal(signal.SIGTERM, lambda *_: gen.stop.set())
    signal.signal(signal.SIGINT, lambda *_: gen.stop.set())
    gen.run()
