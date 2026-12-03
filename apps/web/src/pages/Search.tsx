import { FormEvent, useState } from "react";
import { FlightSeatMap } from "../components/SeatMap";
import {
  useNavigate,
  useLocation,
  useSearchParams,
  useParams,
  Link,
} from "react-router-dom";
import {
  useGet,
  ErrorBanner,
  Spinner,
  FlightCard,
  Paging,
} from "../components/UI";
import { dhakaDate, dateTime, money } from "../utils/format";
import { session } from "../api/client";
import type { Airport, Flight, Page } from "../api/types";
import { Badge, Button, Card, Input, PageHeader } from "../components/ui/index";
export function Search() {
  const { data, error, busy } = useGet<{ items: Airport[] }>("/airports");
  const nav = useNavigate();
  function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const d = new FormData(e.currentTarget);
    if (d.get("origin") === d.get("destination")) {
      const dest = e.currentTarget.elements.namedItem(
        "destination",
      ) as HTMLSelectElement;
      dest.setCustomValidity("Choose a different destination.");
      dest.reportValidity();
      dest.setCustomValidity("");
      return;
    }
    const q = new URLSearchParams();
    d.forEach((v, k) => {
      if (v) q.set(k, String(v));
    });
    nav("/search?" + q);
  }
  return (
    <>
      <div className="hero">
        <img
          aria-hidden="true"
          alt=""
          src="/images/bengal-delta.webp"
          className="absolute inset-0 -z-20 h-full w-full object-cover object-center"
        />
        <div
          aria-hidden="true"
          className="absolute inset-0 -z-10 bg-gradient-to-r from-brand-deep via-brand-deep/75 to-transparent"
        />
        <p className="eyebrow text-surface">Bangladesh domestic flights</p>
        <h1>
          Where are you
          <br />
          flying?
        </h1>
      </div>
      <form className="search-card" onSubmit={submit}>
        <ErrorBanner error={error} />
        {busy ? (
          <Spinner />
        ) : (
          <>
            <div className="mb-5 flex items-center gap-3 border-b border-line pb-4">
              <span
                aria-hidden="true"
                className="h-1 w-6 rounded-full bg-accent"
              />
              <h2 className="text-lg">One-way flight</h2>
            </div>
            <div className="search-fields">
              {["origin", "destination"].map((name, i) => (
                <label key={name}>
                  {i ? "To" : "From"}
                  <select required name={name} defaultValue={i ? "CXB" : "DAC"}>
                    {data?.items.map((a) => (
                      <option key={a.code} value={a.code}>
                        {a.city} ({a.code})
                      </option>
                    ))}
                  </select>
                </label>
              ))}
              <label>
                Departure
                <Input
                  type="date"
                  name="date"
                  required
                  defaultValue={dhakaDate(1)}
                  min={dhakaDate()}
                  max={dhakaDate(60)}
                />
              </label>
              <label>
                Passengers
                <Input
                  type="number"
                  required
                  min="1"
                  max="9"
                  name="passengers"
                  defaultValue="1"
                />
              </label>
              <label>
                Cabin class
                <select name="class">
                  <option value="">Any class</option>
                  <option>ECONOMY</option>
                  <option>BUSINESS</option>
                </select>
              </label>
            </div>
            <div className="mt-5 flex flex-wrap items-center justify-between gap-3 border-t border-line pt-5">
              <p className="meta">Fares in BDT · Times in Dhaka</p>
              <Button
                variant="primary"
                className="w-full sm:w-auto"
                disabled={!data}
              >
                Search flights <span aria-hidden="true">→</span>
              </Button>
            </div>
          </>
        )}
      </form>
    </>
  );
}
export function Results() {
  const [q, set] = useSearchParams();
  const loc = useLocation();
  const { data, error, busy } = useGet<Page<Flight>>("/flights/search?" + q);
  function change(k: string, v: string) {
    const next = new URLSearchParams(q);
    if (v) next.set(k, v);
    else next.delete(k);
    if (k !== "page") next.delete("page");
    set(next);
  }
  return (
    <>
      <Link className="mb-4 inline-block text-sm font-semibold" to="/">
        ← Change search
      </Link>
      <PageHeader
        title={
          <>
            {q.get("origin")} → {q.get("destination")}
          </>
        }
      >
        {q.get("date")} · {q.get("passengers") || 1} passenger(s) · Dhaka time
      </PageHeader>
      <div className="filters">
        <label>
          Departure time
          <select
            value={q.get("time_of_day") || ""}
            onChange={(e) => change("time_of_day", e.target.value)}
          >
            {["", "morning", "afternoon", "evening", "night"].map((s) => (
              <option key={s} value={s}>
                {s || "Any time"}
              </option>
            ))}
          </select>
        </label>
        <label>
          Sort by
          <select
            value={q.get("sort") || "departure"}
            onChange={(e) => change("sort", e.target.value)}
          >
            <option value="departure">Departure</option>
            <option value="price">Price</option>
          </select>
        </label>
      </div>
      <ErrorBanner error={error || loc.state?.problem} />
      {busy ? (
        <Spinner />
      ) : data?.items.length ? (
        data.items.map((f) => (
          <FlightCard
            key={f.flight_id}
            flight={f}
            passengers={q.get("passengers") || "1"}
            search={loc.pathname + loc.search}
          />
        ))
      ) : (
        <p className="empty">
          No flights match this search. Try another date or departure time.
        </p>
      )}
      {data && <Paging {...data} onChange={(n) => change("page", String(n))} />}
    </>
  );
}
export function FlightPage() {
  const [showSeats, setShowSeats] = useState(false);
  const navigate = useNavigate();
  const { flightId } = useParams();
  const [q, set] = useSearchParams();
  const loc = useLocation();
  const { data: f, error, busy } = useGet<Flight>("/flights/" + flightId);
  if (busy) return <Spinner />;
  if (!f) return <ErrorBanner error={error} />;
  const n = q.get("passengers") || "1",
    cls = q.get("class") || f.fares[0]?.class;
  const next =
    "/book/" +
    flightId +
    "?" +
    new URLSearchParams({ class: cls, passengers: n });
  const bookingPath = session()
    ? next
    : "/login?next=" + encodeURIComponent(next);
  return (
    <>
      <PageHeader
        title={
          <>
            {f.origin} → {f.destination}
          </>
        }
      >
        {f.flight_no} · {f.aircraft}
      </PageHeader>
      <Card className="stack">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <h2>Flight details</h2>
          <Badge status={f.status} />
        </div>
        <p>
          {dateTime(f.departs_at)} – {dateTime(f.arrives_at)}
        </p>
        <p>{f.duration_minutes} minutes · Dhaka time</p>
        <label>
          Cabin class
          <select
            value={cls}
            onChange={(e) => set({ class: e.target.value, passengers: n })}
          >
            {f.fares.map((c) => (
              <option key={c.class} value={c.class}>
                {c.class} · {money(c.fare_bdt)} · {c.seats_left} seats
              </option>
            ))}
          </select>
        </label>
        <div className="flex flex-wrap gap-3">
          <Link
            className="btn btn-primary justify-self-start"
            state={loc.state}
            to={bookingPath}
          >
            Continue to passenger details
          </Link>
          <Button
            type="button"
            aria-expanded={showSeats}
            onClick={() => setShowSeats(!showSeats)}
          >
            {showSeats ? "Hide seat map" : "Choose a seat"}
          </Button>
        </div>
        {showSeats && (
          <FlightSeatMap
            key={f.flight_id}
            flightId={f.flight_id}
            cabin={cls}
            onBookSeat={(seatNumber) =>
              navigate(bookingPath, { state: { ...loc.state, seatNumber } })
            }
          />
        )}
      </Card>
    </>
  );
}
