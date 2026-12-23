"""Fill the email queue, to see KEDA add notification-service pods (T4.2.2). For DEV only.

It puts thousands of "your seat hold has ended" events for invented bookings into RabbitMQ. The emails
go to Mailpit, which keeps only the newest ones. It runs inside a notification-service pod, which has
the RabbitMQ address and the library (Runbook 12.9):

  sudo kubectl -n flynest exec -i deploy/notification-service -- python - < /vagrant/tests/load/fill-email-queue.py
"""

import json
import os
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pika

EVENTS = 8000


def event() -> dict:
    now = datetime.now(timezone.utc)
    departs = now + timedelta(days=7)
    return {
        "event_type": "booking.expired",
        "event_id": str(uuid4()),
        "request_id": str(uuid4()),
        "occurred_at": now.isoformat(),
        "data": {
            "booking_id": str(uuid4()),
            "pnr": "FNLOAD",
            "contact_email": "load@example.com",
            "flight_no": "FN101",
            "origin": "DAC",
            "destination": "CXB",
            "departs_at": departs.isoformat(),
            "arrives_at": (departs + timedelta(hours=1)).isoformat(),
            "fare_class": "ECONOMY",
            "passengers": [{"full_name": "Load Passenger"}],
            "total_bdt": "5200.00",
        },
    }


def main() -> None:
    connection = pika.BlockingConnection(pika.URLParameters(os.environ["RABBITMQ_URL"]))
    channel = connection.channel()
    for _ in range(EVENTS):
        channel.basic_publish("flynest.events", "booking.expired", json.dumps(event()))
    connection.close()
    print(f"{EVENTS} emails are waiting")


if __name__ == "__main__":
    main()
