import { useState } from "react";
import { Card } from "./ui/index";
import type { CabinSeat } from "../api/types";
import { ErrorBanner, Spinner, useGet } from "./UI";

interface StartBooking {
  cabin: string;
  onBookSeat: (number: string) => void;
}

export function FlightSeatMap({
  flightId,
  cabin,
  onBookSeat,
}: StartBooking & { flightId: string }) {
  const { data, busy, error } = useGet<{ seats: CabinSeat[] }>(
    "/flights/" + flightId + "/seats",
  );
  if (busy) return <Spinner />;
  if (!data) return <ErrorBanner error={error} />;
  return <SeatMap seats={data.seats} cabin={cabin} onBookSeat={onBookSeat} />;
}

interface Selection {
  cabin: string;
  numbers: string[];
  change: (numbers: string[]) => void;
}

type SeatMapProps = { seats: CabinSeat[] } & (
  | StartBooking
  | { selection: Selection }
);

export function SeatMap(props: SeatMapProps) {
  const selection = "selection" in props ? props.selection : undefined;
  const cabinClass = "cabin" in props ? props.cabin : props.selection.cabin;
  const [passenger, setPassenger] = useState(() =>
    Math.max(0, selection?.numbers.indexOf("") ?? 0),
  );
  const rows = new Map<number, CabinSeat[]>();
  for (const seat of props.seats) {
    const row = rows.get(seat.row);
    if (row) row.push(seat);
    else rows.set(seat.row, [seat]);
  }
  function choose(number: string) {
    if ("onBookSeat" in props) {
      props.onBookSeat(number);
      return;
    }
    const next = [...props.selection.numbers];
    next[passenger] = next[passenger] === number ? "" : number;
    props.selection.change(next);
    const remaining = next.indexOf("");
    if (remaining >= 0) setPassenger(remaining);
  }
  return (
    <Card role="region" className="seat-map" aria-label="Aircraft seat map">
      <h2>
        {selection ? "Choose your seats" : "Choose a seat to start booking"}
      </h2>
      {!selection && (
        <p className="meta">
          Pick an available {cabinClass.toLowerCase()} seat for passenger 1. You
          can change it or choose seats for the rest of your group on the next
          step.
        </p>
      )}
      {selection && (
        <label>
          Choose a seat for
          <select
            value={passenger}
            onChange={(e) => setPassenger(Number(e.target.value))}
          >
            {selection.numbers.map((number, i) => (
              <option key={i} value={i}>
                Passenger {i + 1} · {number || "Choose seat"}
              </option>
            ))}
          </select>
        </label>
      )}
      <ul className="seat-legend">
        <li>
          <i className="available" />
          Available
        </li>
        {selection && (
          <li>
            <i className="selected" />
            Selected
          </li>
        )}
        <li>
          <i className="unavailable" />
          Unavailable
        </li>
      </ul>
      <p className="seat-key">W · Window &nbsp; A · Aisle &nbsp; M · Middle</p>
      <div
        className="seat-plan"
        role="region"
        aria-label="Seat rows from front to rear"
        tabIndex={0}
      >
        <div className="cabin-front">Front of aircraft</div>
        {["BUSINESS", "ECONOMY"].map((cabin) => {
          const cabinRows = [...rows.values()].filter(
            (row) => row[0].class === cabin,
          );
          if (!cabinRows.length) return null;
          const other = cabin !== cabinClass;
          return (
            <div key={cabin} className="seat-cabin">
              <h3>
                {cabin === "BUSINESS" ? "Business" : "Economy"}
                {other && " · other cabin"}
              </h3>
              {cabinRows.map((row) => {
                const { row: rowNo, width } = row[0];
                return (
                  <div
                    key={rowNo}
                    className={
                      width === 6 ? "seat-row width-6" : "seat-row width-4"
                    }
                  >
                    {Array.from({ length: width + 1 }, (_, i) => {
                      if (i === width / 2)
                        return (
                          <span className="row-number" key="aisle">
                            {rowNo}
                          </span>
                        );
                      const col = i < width / 2 ? i + 1 : i;
                      const seat = row.find((s) => s.col === col);
                      if (!seat) return <span key={col} />;
                      const owner =
                        selection?.numbers.indexOf(seat.seat_number) ?? -1;
                      const status = !seat.available
                        ? "unavailable"
                        : owner >= 0
                          ? "selected"
                          : "available";
                      const label = [
                        seat.seat_number,
                        seat.position,
                        status,
                        owner >= 0 ? "Passenger " + (owner + 1) : "",
                      ]
                        .filter(Boolean)
                        .join(", ");
                      const content = (
                        <>
                          <b>{seat.seat_number}</b>
                          <small>{seat.position[0].toUpperCase()}</small>
                        </>
                      );
                      return (
                        <button
                          key={col}
                          type="button"
                          className={"seat " + status}
                          title={label}
                          aria-label={label}
                          aria-pressed={selection ? owner >= 0 : undefined}
                          disabled={
                            other ||
                            !seat.available ||
                            (owner >= 0 && owner !== passenger)
                          }
                          onClick={() => choose(seat.seat_number)}
                        >
                          {content}
                        </button>
                      );
                    })}
                  </div>
                );
              })}
            </div>
          );
        })}
      </div>
      {selection && (
        <p
          role="status"
          className="rounded-lg bg-brand-soft p-3 text-sm font-semibold text-brand-deep"
        >
          {selection.numbers
            .map(
              (n, i) => "Passenger " + (i + 1) + " · " + (n || "Choose seat"),
            )
            .join(" / ")}
        </p>
      )}
    </Card>
  );
}
