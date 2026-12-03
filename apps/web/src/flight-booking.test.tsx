import { webcrypto } from "node:crypto";
import { cleanup, fireEvent, render, screen } from "@testing-library/react";
import { afterEach, expect, it, vi } from "vitest";
import App from "./App";
import { save } from "./api/client";

const flight = {
  flight_id: "flight-2",
  flight_no: "FN202",
  origin: "DAC",
  destination: "CXB",
  departs_at: "2026-12-10T07:00:00Z",
  arrives_at: "2026-12-10T08:00:00Z",
  duration_minutes: 60,
  fares: [
    { class: "ECONOMY", fare_bdt: "3000.00", seats_left: 10 },
    { class: "BUSINESS", fare_bdt: "6000.00", seats_left: 2 },
  ],
};
const seat = {
  class: "BUSINESS",
  row: 1,
  width: 4,
  position: "window",
  available: true,
};
const seats = [
  { ...seat, seat_number: "1A", col: 1 },
  { ...seat, seat_number: "1B", col: 2, position: "aisle", available: false },
  { ...seat, seat_number: "1D", col: 4 },
  { ...seat, class: "ECONOMY", seat_number: "2A", row: 2, col: 1 },
];
const customer = {
  access_token: "test",
  user: {
    id: "customer",
    email: "test@example.com",
    full_name: "Test Flyer",
    role: "customer" as const,
  },
};

function mockApi({ loseSeat = false } = {}) {
  let mapReads = 0;
  const requests = vi.fn(async (url: string, options: RequestInit) => {
    if (url.startsWith("/api/v1/flights/search?")) {
      return Response.json({
        items: [
          { ...flight, flight_id: "flight-1", flight_no: "FN101" },
          flight,
        ],
        total: 2,
        page: 1,
        size: 20,
      });
    }
    if (url === "/api/v1/flights/flight-2") return Response.json(flight);
    if (url === "/api/v1/flights/flight-2/seats") {
      mapReads++;
      return Response.json({
        seats: seats.map((s) =>
          loseSeat && mapReads > 1 && s.seat_number === "1D"
            ? { ...s, available: false }
            : s,
        ),
      });
    }
    if (url === "/api/v1/auth/login") return Response.json(customer);
    if (url === "/api/v1/bookings" && options.method === "POST")
      return Response.json({ pnr: "FN1234" }, { status: 201 });
    if (url === "/api/v1/bookings/FN1234") {
      return Response.json({
        pnr: "FN1234",
        flight,
        status: "HELD",
        seats: 2,
        fare_class: "BUSINESS",
        total_bdt: "12000.00",
        hold_expires_at: new Date(Date.now() + 600000).toISOString(),
      });
    }
    throw new Error("Unexpected request " + url);
  });
  vi.stubGlobal("fetch", requests);
  vi.stubGlobal("crypto", webcrypto);
  return requests;
}

afterEach(() => {
  cleanup();
  save(null);
  vi.unstubAllGlobals();
});

it("carries the clicked flight, fare and seat through login into the group hold", async () => {
  const requests = mockApi();
  window.history.replaceState(
    null,
    "",
    "/search?origin=DAC&destination=CXB&passengers=2",
  );
  render(<App />);
  fireEvent.click(
    await screen.findByRole("link", { name: "Select business on FN202" }),
  );
  expect(
    ((await screen.findByLabelText("Cabin class")) as HTMLSelectElement).value,
  ).toBe("BUSINESS");
  fireEvent.click(screen.getByRole("button", { name: "Choose a seat" }));
  const firstSeat = await screen.findByRole("button", { name: /^1D, window/ });
  expect(
    (screen.getByRole("button", { name: /^1B/ }) as HTMLButtonElement).disabled,
  ).toBe(true);
  expect(
    (screen.getByRole("button", { name: /^2A/ }) as HTMLButtonElement).disabled,
  ).toBe(true);
  fireEvent.click(firstSeat);
  fireEvent.change(await screen.findByLabelText("Email"), {
    target: { value: customer.user.email },
  });
  fireEvent.change(screen.getByLabelText("Password"), {
    target: { value: "test" },
  });
  fireEvent.click(screen.getByRole("button", { name: "Log in" }));
  expect(
    await screen.findByText("Passenger 1 · 1D / Passenger 2 · Choose seat"),
  ).toBeTruthy();
  fireEvent.click(screen.getByRole("button", { name: /^1A/ }));
  for (const field of screen.getAllByLabelText("Full name"))
    fireEvent.change(field, { target: { value: "Test Flyer" } });
  for (const field of screen.getAllByLabelText("Date of birth"))
    fireEvent.change(field, { target: { value: "1990-01-01" } });
  for (const field of screen.getAllByLabelText("Mobile number"))
    fireEvent.change(field, { target: { value: "+8801712345678" } });
  fireEvent.click(screen.getByRole("button", { name: "Hold seats" }));
  expect(await screen.findByRole("heading", { name: "Payment" })).toBeTruthy();
  const holds = requests.mock.calls.filter(
    ([url]) => url === "/api/v1/bookings",
  );
  expect(holds).toHaveLength(1);
  expect(JSON.parse(String(holds[0][1].body))).toMatchObject({
    flight_id: "flight-2",
    fare_class: "BUSINESS",
    passengers: [{ seat_number: "1D" }, { seat_number: "1A" }],
  });
});

it("asks for a replacement if the clicked seat becomes occupied before passenger details load", async () => {
  const requests = mockApi({ loseSeat: true });
  save(customer);
  window.history.replaceState(
    null,
    "",
    "/flights/flight-2?class=BUSINESS&passengers=1",
  );
  render(<App />);
  fireEvent.click(await screen.findByRole("button", { name: "Choose a seat" }));
  fireEvent.click(await screen.findByRole("button", { name: /^1D/ }));
  expect(
    await screen.findByText(/Seat 1D is no longer available/),
  ).toBeTruthy();
  const hold = screen.getByRole("button", {
    name: "Hold seats",
  }) as HTMLButtonElement;
  expect(hold.disabled).toBe(true);
  fireEvent.click(screen.getByRole("button", { name: /^1A/ }));
  expect(hold.disabled).toBe(false);
  expect(screen.queryByText(/Seat 1D is no longer available/)).toBeNull();
  expect(requests.mock.calls.every(([, opts]) => opts.method === "GET")).toBe(
    true,
  );
});
