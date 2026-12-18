import { describe, it, expect, vi, afterEach } from "vitest";
import {
  render,
  screen,
  act,
  cleanup,
  fireEvent,
} from "@testing-library/react";
import App from "./App";
import { MemoryRouter, Route, Routes } from "react-router-dom";
import { BookingPage, Trips } from "./pages/Booking";
import { money, dateTime } from "./utils/format";
import { Countdown } from "./components/UI";
import { submissionKey, api, save, session } from "./api/client";
import { webcrypto } from "node:crypto";
afterEach(() => {
  cleanup();
  vi.useRealTimers();
  vi.unstubAllGlobals();
});
describe("account password visibility", () => {
  it.each(["/login", "/register"])("toggles the field on %s", (path) => {
    window.history.replaceState({}, "", path);
    const fetch = vi.fn();
    vi.stubGlobal("fetch", fetch);
    render(<App />);
    const password = screen.getByLabelText("Password") as HTMLInputElement;
    const toggle = screen.getByRole("checkbox", { name: "Show password" });
    expect(password.type).toBe("password");
    fireEvent.change(password, { target: { value: "example input" } });
    fireEvent.click(toggle);
    expect(password.type).toBe("text");
    fireEvent.click(toggle);
    expect(password.type).toBe("password");
    expect(password.value).toBe("example input");
    expect(fetch).not.toHaveBeenCalled();
  });

  it("opens the next account form with a hidden, empty password", () => {
    window.history.replaceState({}, "", "/login");
    render(<App />);
    fireEvent.change(screen.getByLabelText("Password"), {
      target: { value: "example input" },
    });
    fireEvent.click(screen.getByRole("checkbox", { name: "Show password" }));
    fireEvent.click(
      screen.getByRole("link", { name: "Create a FlyNest account" }),
    );
    const password = screen.getByLabelText("Password") as HTMLInputElement;
    expect(password.type).toBe("password");
    expect(password.value).toBe("");
  });
});
describe("booking display and session", () => {
  it("reviews the selected trip and cancels it only after confirmation", async () => {
    const trip = {
      pnr: "FN1234",
      status: "CONFIRMED",
      flight: {
        flight_no: "FN101",
        departs_at: new Date(Date.now() + 86400000).toISOString(),
      },
      passengers: [],
      total_bdt: "4000.00",
      refund_preview_bdt: "3500.00",
    };
    const fetch = vi.fn((url: string, options: RequestInit) => {
      if (url.startsWith("/api/v1/bookings?")) {
        return Promise.resolve(
          Response.json({
            items: [{ ...trip, pnr: "FN9999" }, trip],
            total: 2,
          }),
        );
      }
      if (url === "/api/v1/bookings/FN1234" && options.method === "GET")
        return Promise.resolve(Response.json(trip));
      if (url === "/api/v1/bookings/FN1234/cancel" && options.method === "POST")
        return Promise.resolve(Response.json({ ...trip, status: "CANCELLED" }));
      throw new Error("Unexpected booking request");
    });
    vi.stubGlobal("fetch", fetch);
    render(
      <MemoryRouter initialEntries={["/my-trips"]}>
        <Routes>
          <Route path="/my-trips" element={<Trips />} />
          <Route path="/bookings/:pnr" element={<BookingPage />} />
        </Routes>
      </MemoryRouter>,
    );
    fireEvent.click(
      await screen.findByRole("link", { name: "Cancel booking FN1234" }),
    );
    expect(await screen.findByText("Your refund is ৳3,500.00.")).toBeTruthy();
    fireEvent.click(screen.getByRole("button", { name: "Keep booking" }));
    expect(fetch.mock.calls.every(([, opts]) => opts.method === "GET")).toBe(
      true,
    );
    fireEvent.click(screen.getByRole("button", { name: "Cancel booking" }));
    fireEvent.click(
      screen.getByRole("button", { name: "Confirm cancellation" }),
    );
    expect(await screen.findByText("FN1234 · CANCELLED")).toBeTruthy();
    expect(
      fetch.mock.calls.filter(([, opts]) => opts.method === "POST"),
    ).toHaveLength(1);
  });
  it("formats BDT and Dhaka time", () => {
    expect(money("10400.00")).toBe("৳10,400.00");
    expect(dateTime("2026-12-10T03:30:00Z")).toContain("09:30");
  });
  it("ends the hold at zero", () => {
    vi.useFakeTimers();
    const now = Date.now();
    render(<Countdown until={new Date(now + 2000).toISOString()} />);
    act(() => vi.advanceTimersByTime(3000));
    expect(screen.getByText("Hold ended")).toBeTruthy();
  });
  it("reuses keys across retries and changes keys for a changed form", async () => {
    vi.stubGlobal("crypto", webcrypto);
    const key = submissionKey();
    const first = await key({ a: 1 });
    expect(await key({ a: 1 })).toBe(first);
    expect(await key({ a: 2 })).not.toBe(first);
  });
  it("clears an expired session and redirects to login", async () => {
    const assign = vi.fn();
    vi.stubGlobal("location", { pathname: "/my-trips", search: "", assign });
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(
        new Response(
          JSON.stringify({
            title: "Unauthorized",
            detail: "expired",
            status: 401,
          }),
          { status: 401 },
        ),
      ),
    );
    save({
      access_token: "test",
      user: {
        id: "1",
        email: "test@example.com",
        full_name: "Test Passenger",
        role: "customer",
      },
    });
    await expect(api("/bookings")).rejects.toThrow("expired");
    expect(session()).toBeNull();
    expect(assign).toHaveBeenCalledWith("/login?next=%2Fmy-trips");
  });
});
describe("plain-HTTP pages (DEV on 192.168.56.10)", () => {
  // Browsers give crypto.randomUUID() and crypto.subtle only to secure pages, so this
  // crypto has getRandomValues() alone, like a browser on http://192.168.56.10.
  const plainHttpCrypto = {
    getRandomValues: (array: Uint8Array) => webcrypto.getRandomValues(array),
  };
  // The same check the services use for request IDs (version 1-8, variant 8, 9, a or b).
  const uuid =
    /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
  it("sends a well-formed request ID", async () => {
    vi.stubGlobal("crypto", plainHttpCrypto);
    const requests = vi
      .fn()
      .mockResolvedValue(new Response(JSON.stringify([]), { status: 200 }));
    vi.stubGlobal("fetch", requests);
    await api("/airports");
    const headers = requests.mock.calls[0][1].headers;
    expect(headers["X-Request-ID"]).toMatch(uuid);
  });
  it("reuses the booking key for the same form and changes it for a changed form", async () => {
    vi.stubGlobal("crypto", plainHttpCrypto);
    const key = submissionKey();
    const first = await key({ seats: 1 });
    expect(first).toMatch(uuid);
    expect(await key({ seats: 1 })).toBe(first);
    expect(await key({ seats: 2 })).not.toBe(first);
  });
});
