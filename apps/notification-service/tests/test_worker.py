from contextlib import contextmanager
from uuid import uuid4
import json
import pytest
from worker.config import Config
from worker.consumer import process
from worker.mailer import render


def event(kind):
    return dict(
        event_type=kind,
        event_id=str(uuid4()),
        request_id=str(uuid4()),
        data=dict(
            booking_id=str(uuid4()),
            pnr="FNAB23",
            flight_no="FN201",
            origin="DAC",
            destination="CXB",
            contact_email="unit@example.com",
            departs_at="2026-12-10T03:30:00Z",
            arrives_at="2026-12-10T04:35:00Z",
            total_bdt="10400.00",
            refund_bdt="9900.00",
            fare_class="ECONOMY",
            passengers=[{"full_name": "Test Passenger"}],
        ),
    )


config = Config(
    "unused",
    "unused",
    "localhost",
    1025,
    "test@example.com",
    "http://localhost:8080",
    10,
    3,
)


@pytest.mark.parametrize(
    "kind,subject,fragment",
    [
        ("booking.confirmed", "e-ticket", "09:30"),
        ("booking.cancelled", "cancelled", "৳9,900.00"),
        ("booking.expired", "has ended", "No payment was taken"),
    ],
)
def test_templates(kind, subject, fragment):
    message = render(event(kind), config)
    assert subject in message["Subject"]
    for part in message.iter_parts():
        assert fragment in part.get_content()
        assert "no real tickets are issued" in part.get_content()


class Store:
    def __init__(self):
        self.pool = self
        self.recorded = []

    @contextmanager
    def connection(self):
        yield self

    def execute(self, *args):
        pass

    def duplicate(self, conn, e):
        return e["event_id"] in [r[0] for r in self.recorded]

    def record(self, conn, e, n, success):
        self.recorded.append((e["event_id"], n, success))


def test_duplicate_and_retries():
    s = Store()
    sent = []
    e = event("booking.confirmed")
    body = json.dumps(e).encode()
    for _ in range(2):
        assert process(body, s, config, lambda *_: sent.append(True), lambda _: None)
    assert len(sent) == 1

    def fail(*_):
        raise OSError()

    s = Store()
    waits = []
    assert not process(body, s, config, fail, waits.append)
    assert waits == [1, 2] and s.recorded == [(e["event_id"], 3, False)]
    assert not process(b'{"event_type":"unknown"}', s, config)
