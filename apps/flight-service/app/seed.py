import argparse
import os
from datetime import datetime, time, timedelta
from decimal import Decimal
from sqlalchemy import text
from .db import database
from .repositories.flights import DHAKA

AIRPORTS = [
    ("DAC", "Hazrat Shahjalal International Airport", "Dhaka"),
    ("CGP", "Shah Amanat International Airport", "Chattogram"),
    ("CXB", "Cox's Bazar Airport", "Cox's Bazar"),
    ("ZYL", "Osmani International Airport", "Sylhet"),
    ("JSR", "Jashore Airport", "Jashore"),
    ("SPD", "Saidpur Airport", "Saidpur"),
]
ROUTES = [
    ("CGP", 55, 6, 100, 3800),
    ("CXB", 65, 5, 200, 5200),
    ("ZYL", 50, 4, 300, 3900),
    ("JSR", 45, 3, 400, 3500),
    ("SPD", 60, 3, 500, 4200),
]


def seed(days: int) -> None:
    db = database(os.environ["DATABASE_URL"])
    start = datetime.combine(datetime.now(DHAKA).date(), time(7), DHAKA)
    created = 0
    with db.begin() as c:
        for code, name, city in AIRPORTS:
            c.execute(
                text(
                    "INSERT INTO airports(code,name,city) VALUES(:code,:name,:city) ON CONFLICT(code) DO UPDATE SET name=excluded.name,city=excluded.city"
                ),
                locals(),
            )
        for dest, duration, n, base, price in ROUTES:
            for back in (False, True):
                origin, destination = (dest, "DAC") if back else ("DAC", dest)
                rid = c.execute(
                    text(
                        "INSERT INTO routes(origin,destination,duration_minutes) VALUES(:origin,:destination,:duration) ON CONFLICT(origin,destination) DO UPDATE SET duration_minutes=excluded.duration_minutes RETURNING id"
                    ),
                    locals(),
                ).scalar_one()
                for day in range(days):
                    for i in range(n):
                        dep = start + timedelta(
                            days=day,
                            minutes=(780 * i // (n - 1) // 5) * 5
                            + (duration + 45 if back else 0),
                        )
                        arr = dep + timedelta(minutes=duration)
                        number = f"FN{base + 2 * i + 1 + int(back)}"
                        jet = base <= 200
                        aircraft = "Boeing 737-800" if jet else "ATR 72-600"
                        fid = c.execute(
                            text(
                                "INSERT INTO flights(flight_no,route_id,departs_at,arrives_at,aircraft) VALUES(:number,:rid,:dep,:arr,:aircraft) ON CONFLICT(flight_no,departs_at) DO NOTHING RETURNING id"
                            ),
                            locals(),
                        ).scalar()
                        if fid:
                            created += 1
                            fares = [("ECONOMY", 152 if jet else 72, price)]
                            if jet:
                                fares.append(
                                    ("BUSINESS", 12, Decimal(price) * Decimal("2.2"))
                                )
                            for cls, seats, fare in fares:
                                c.execute(
                                    text(
                                        "INSERT INTO fare_classes(flight_id,class,seats_total,seats_left,fare_bdt) VALUES(:fid,:cls,:seats,:seats,:fare)"
                                    ),
                                    locals(),
                                )
    db.dispose()
    print(
        f"Airports: 6, routes: 10, flights created: {created}, flights skipped: {days * 42 - created}"
    )


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("--days", type=int, default=45)
    seed(p.parse_args().days)
