import json
import os
from datetime import UTC, datetime
from uuid import uuid4


def log(
    level: str, message: str, request_id: str | None = None, **fields: object
) -> None:
    levels = ["debug", "info", "warn", "error"]
    if levels.index(level) < levels.index(os.getenv("LOG_LEVEL", "info")):
        return
    print(
        json.dumps(
            dict(
                timestamp=datetime.now(UTC).isoformat(),
                level=level,
                service=os.getenv("SERVICE_NAME", "notification-service"),
                version=os.getenv("APP_VERSION", "0.1.0"),
                request_id=request_id or str(uuid4()),
                message=message,
                **fields,
            )
        ),
        flush=True,
    )
