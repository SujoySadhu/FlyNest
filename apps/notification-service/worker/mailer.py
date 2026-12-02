from datetime import datetime
from decimal import Decimal
from email.message import EmailMessage
from pathlib import Path
import smtplib
from zoneinfo import ZoneInfo
from jinja2 import Environment, FileSystemLoader, select_autoescape, StrictUndefined
from .config import Config

TYPES = {
    "booking.confirmed": "BOOKING_CONFIRMED",
    "booking.cancelled": "BOOKING_CANCELLED",
    "booking.expired": "BOOKING_EXPIRED",
}
SUBJECTS = {
    "booking.confirmed": "Your FlyNest e-ticket — {pnr}",
    "booking.cancelled": "Booking {pnr} cancelled",
    "booking.expired": "Your seat hold for {pnr} has ended",
}
CITIES = {
    "DAC": "Dhaka",
    "CXB": "Cox's Bazar",
    "CGP": "Chattogram",
    "JSR": "Jashore",
    "SPD": "Saidpur",
    "ZYL": "Sylhet",
}
templates = Environment(
    loader=FileSystemLoader(Path(__file__).with_name("templates")),
    autoescape=select_autoescape(["html"]),
    undefined=StrictUndefined,
)
templates.filters["localtime"] = (
    lambda value: datetime.fromisoformat(value)
    .astimezone(ZoneInfo("Asia/Dhaka"))
    .strftime("%a, %d %b %Y, %H:%M")
)
templates.filters["money"] = lambda value: f"৳{Decimal(value):,.2f}"


def render(event: dict, config: Config) -> EmailMessage:
    kind, data = event["event_type"], event["data"]
    mail = EmailMessage()
    mail["Subject"] = SUBJECTS[kind].format(pnr=data["pnr"])
    mail["From"], mail["To"] = config.sender, data["contact_email"]
    context = dict(
        data,
        cities=CITIES,
        support=config.support,
        refund=Decimal(data.get("refund_bdt") or "0"),
    )
    name = kind.replace(".", "_")
    mail.set_content(templates.get_template(name + ".txt").render(context))
    mail.add_alternative(
        templates.get_template(name + ".html").render(context), subtype="html"
    )
    return mail


def send(event: dict, config: Config) -> None:
    message = render(event, config)
    with smtplib.SMTP(config.smtp, config.port, timeout=5) as client:
        client.send_message(message)
