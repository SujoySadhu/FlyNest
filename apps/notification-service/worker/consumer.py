import json
import time
from uuid import UUID
from . import metrics
from .mailer import TYPES, send
from .logging_setup import log


def topology(ch) -> None:
    for exchange, kind in (("flynest.events", "topic"), ("flynest.dlx", "direct")):
        ch.exchange_declare(exchange=exchange, exchange_type=kind, durable=True)
    ch.queue_declare(
        "notifications.email",
        durable=True,
        arguments={
            "x-dead-letter-exchange": "flynest.dlx",
            "x-dead-letter-routing-key": "notifications.email",
        },
    )
    ch.queue_declare("notifications.dlq", durable=True)
    ch.queue_bind("notifications.email", "flynest.events", "booking.*")
    ch.queue_bind("notifications.dlq", "flynest.dlx", "notifications.email")


def process(body: bytes, store, config, deliver=send, wait=time.sleep) -> bool:
    try:
        event = json.loads(body)
        kind = event["event_type"]
        if kind not in TYPES:
            raise ValueError()
        for value in (
            event["event_id"],
            event["request_id"],
            event["data"]["booking_id"],
        ):
            UUID(value)
    except (ValueError, KeyError, TypeError, UnicodeError):
        log("error", "Invalid booking event")
        return False
    metrics.consumed.labels(kind).inc()
    delivered = False
    for attempt in range(1, config.attempts + 1):
        try:
            with store.pool.connection() as conn:
                conn.execute(
                    "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                    (event["data"]["booking_id"] + kind,),
                )
                if store.duplicate(conn, event):
                    metrics.emails.labels(kind, "duplicate").inc()
                    return True
                if not delivered:
                    with metrics.duration.time():
                        deliver(event, config)
                    delivered = True
                store.record(conn, event, attempt, True)
            metrics.emails.labels(kind, "sent").inc()
            return True
        except Exception:
            log("warn", "Notification delivery attempt failed", event["request_id"])
            if attempt < config.attempts:
                metrics.emails.labels(kind, "retried").inc()
                wait(attempt)
    try:
        with store.pool.connection() as conn:
            store.record(conn, event, config.attempts, False)
    except Exception:
        log("error", "Could not record delivery failure", event["request_id"])
    metrics.emails.labels(kind, "dead_lettered").inc()
    return False
