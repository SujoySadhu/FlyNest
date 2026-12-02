import { FormEvent, useState } from "react";
import { SeatPreview } from "../components/SeatMap";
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
      <div className="mast">
        <p className="eyebrow">Bangladesh domestic flights</p>
        <h1>Where are you flying?</h1>
      </div>
      <form className="card searchform" onSubmit={submit}>
        <ErrorBanner error={error} />
        {busy ? (
          <Spinner />
        ) : (
          <>
            <div className="grid">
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
                <input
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
                <input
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
            <button className="primary" disabled={!data}>
              Search flights →
            </button>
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
      <Link to="/">← Change search</Link>
      <h1>
        {q.get("origin")} → {q.get("destination")}
      </h1>
      <p>
        {q.get("date")} · {q.get("passengers") || 1} passenger(s)
      </p>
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
        <p>No flights match this search.</p>
      )}
      {data && <Paging {...data} onChange={(n) => change("page", String(n))} />}
    </>
  );
}
export function FlightPage() {
  const [showSeats, setShowSeats] = useState(false);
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
  return (
    <>
      <h1>
        {f.origin} → {f.destination}
      </h1>
      <div className="card">
        <h2>
          {f.flight_no} · {f.aircraft}
        </h2>
        <p>
          {dateTime(f.departs_at)} – {dateTime(f.arrives_at)}
        </p>
        <p>
          {f.duration_minutes} minutes · {f.status}
        </p>
        <button
          type="button"
          aria-expanded={showSeats}
          onClick={() => setShowSeats(!showSeats)}
        >
          {showSeats ? "Hide seat map" : "View seat map"}
        </button>
        {showSeats && <SeatPreview key={f.flight_id} flightId={f.flight_id} />}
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
        <Link
          className="button"
          state={loc.state}
          to={session() ? next : "/login?next=" + encodeURIComponent(next)}
        >
          Continue
        </Link>
      </div>
    </>
  );
}
