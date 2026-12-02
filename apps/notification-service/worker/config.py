import os
from dataclasses import dataclass


@dataclass
class Config:
    database: str
    rabbit: str
    smtp: str
    port: int
    sender: str
    support: str
    prefetch: int
    attempts: int

    @classmethod
    def load(cls) -> "Config":
        return cls(
            os.environ["DATABASE_URL"],
            os.environ["RABBITMQ_URL"],
            os.getenv("SMTP_HOST", "mailpit"),
            int(os.getenv("SMTP_PORT", "1025")),
            os.getenv("MAIL_FROM", "FlyNest <no-reply@flynest.example>"),
            os.getenv("SUPPORT_URL", "http://localhost:8080").rstrip("/"),
            int(os.getenv("PREFETCH_COUNT", "10")),
            int(os.getenv("MAX_ATTEMPTS", "3")),
        )
