from psycopg_pool import ConnectionPool
from .mailer import TYPES


class Store:
    def __init__(self, url: str):
        self.pool = ConnectionPool(
            url,
            min_size=1,
            max_size=5,
            timeout=1,
            kwargs={"connect_timeout": 1, "options": "-c statement_timeout=5000"},
        )

    def duplicate(self, c, event: dict) -> bool:
        return bool(
            c.execute(
                "SELECT 1 FROM notifications WHERE event_id=%s OR (booking_id=%s AND type=%s AND status='SENT')",
                (
                    event["event_id"],
                    event["data"]["booking_id"],
                    TYPES[event["event_type"]],
                ),
            ).fetchone()
        )

    def record(self, c, event: dict, attempt: int, success: bool) -> None:
        data = event["data"]
        c.execute(
            """INSERT INTO notifications(event_id,booking_id,pnr,type,recipient,status,attempts,sent_at,last_error)
        VALUES(%s,%s,%s,%s,%s,%s,%s,CASE WHEN %s THEN now() END,%s)
        ON CONFLICT(booking_id,type) DO UPDATE SET event_id=excluded.event_id,status=excluded.status,attempts=excluded.attempts,sent_at=excluded.sent_at,last_error=excluded.last_error
        WHERE notifications.status='FAILED'""",
            (
                event["event_id"],
                data["booking_id"],
                data["pnr"],
                TYPES[event["event_type"]],
                data["contact_email"],
                "SENT" if success else "FAILED",
                attempt,
                success,
                None if success else "Delivery failed",
            ),
        )
