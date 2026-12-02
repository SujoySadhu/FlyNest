from decimal import Decimal
import re
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, Field, AwareDatetime, BeforeValidator, field_validator

Fare = Literal["ECONOMY", "BUSINESS"]
Status = Literal["SCHEDULED", "DELAYED", "CANCELLED", "DEPARTED"]


def money_text(value: object) -> str:
    if not isinstance(value, str) or not re.fullmatch(
        r"(?:0|[1-9][0-9]{0,9})\.[0-9]{2}", value
    ):
        raise ValueError("must be a BDT string with two decimals")
    return value


Price = Annotated[
    Decimal, Field(gt=0, max_digits=12, decimal_places=2), BeforeValidator(money_text)
]


class Hold(BaseModel):
    booking_id: UUID
    flight_id: UUID
    fare_class: Fare
    seats: int = Field(ge=1, le=9)
    seat_numbers: list[str] | None = Field(default=None, min_length=1, max_length=9)


class FareInput(BaseModel):
    fare_class: Fare = Field(alias="class")
    fare_bdt: Price
    seats_total: int = Field(gt=0)


class FlightInput(BaseModel):
    flight_no: str = Field(pattern=r"^FN[0-9]{3}$")
    origin: str = Field(pattern=r"^[A-Z]{3}$")
    destination: str = Field(pattern=r"^[A-Z]{3}$")
    departs_at: AwareDatetime
    aircraft: str = Field(min_length=1)
    fares: list[FareInput] = Field(min_length=1)

    @field_validator("fares")
    @classmethod
    def different_classes(cls, value: list[FareInput]) -> list[FareInput]:
        if len({f.fare_class for f in value}) != len(value):
            raise ValueError("fare classes must be unique")
        return value


class FlightPatch(BaseModel):
    status: Status | None = None
    departs_at: AwareDatetime | None = None
    fare_bdt_economy: Price | None = None
    fare_bdt_business: Price | None = None
