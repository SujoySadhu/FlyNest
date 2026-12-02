import { useState } from "react";
import { fireEvent, render, screen } from "@testing-library/react";
import { expect, it } from "vitest";
import { SeatMap } from "./SeatMap";
import type { CabinSeat } from "../api/types";

it("selects a seat for each passenger and blocks occupied and other-cabin seats", () => {
  const seats: CabinSeat[] = [
    {
      seat_number: "1A",
      row: 1,
      col: 1,
      width: 4,
      class: "BUSINESS",
      position: "window",
      available: true,
    },
    {
      seat_number: "2A",
      row: 2,
      col: 1,
      width: 6,
      class: "ECONOMY",
      position: "window",
      available: true,
    },
    {
      seat_number: "2B",
      row: 2,
      col: 2,
      width: 6,
      class: "ECONOMY",
      position: "middle",
      available: false,
    },
    {
      seat_number: "2C",
      row: 2,
      col: 3,
      width: 6,
      class: "ECONOMY",
      position: "aisle",
      available: true,
    },
  ];
  function Party() {
    const [numbers, change] = useState(["", ""]);
    return (
      <SeatMap
        seats={seats}
        selection={{ cabin: "ECONOMY", numbers, change }}
      />
    );
  }
  render(<Party />);
  const seat = (name: RegExp) =>
    screen.getByRole("button", { name }) as HTMLButtonElement;
  expect(seat(/^1A/).disabled).toBe(true);
  expect(seat(/^2B, middle, unavailable/).disabled).toBe(true);
  fireEvent.click(seat(/^2A, window/));
  expect(seat(/^2A/).disabled).toBe(true);
  fireEvent.click(seat(/^2C, aisle/));
  expect(screen.getByRole("status").textContent).toContain(
    "Passenger 1 · 2A / Passenger 2 · 2C",
  );
  fireEvent.click(seat(/^2C/));
  expect(screen.getByRole("status").textContent).toContain(
    "Passenger 2 · Choose seat",
  );
});
