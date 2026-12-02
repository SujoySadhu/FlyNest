import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Failure, api } from "../api/client";
import type { Problem, Flight } from "../api/types";
import { money, time, dateTime } from "../utils/format";
export function asProblem(e: unknown): Problem {
  return e instanceof Failure
    ? e.problem
    : {
        status: 0,
        type: "unknown",
        title: "Request failed",
        detail: "Please try again.",
      };
}
export function ErrorBanner({ error }: { error: Problem | null }) {
  return error ? (
    <aside role="alert" className="error">
      <strong>{error.title}</strong>
      <div>{error.detail}</div>
      {error.request_id && <small>Request ID {error.request_id}</small>}
    </aside>
  ) : null;
}
export function FieldError({
  error,
  field,
}: {
  error: Problem | null;
  field: string;
}) {
  return (
    <small className="field-error">
      {error?.errors
        ?.filter((e) => e.field === field)
        .map((e) => e.message)
        .join(", ")}
    </small>
  );
}
export function useGet<T>(url: string, revision = 0) {
  const [state, set] = useState<{
    data: T | null;
    error: Problem | null;
    busy: boolean;
  }>({ data: null, error: null, busy: true });
  useEffect(() => {
    let active = true;
    set({ data: null, error: null, busy: true });
    api<T>(url).then(
      (data) => {
        if (active) set({ data, error: null, busy: false });
      },
      (e) => {
        if (active) set({ data: null, error: asProblem(e), busy: false });
      },
    );
    return () => {
      active = false;
    };
  }, [url, revision]);
  return state;
}
export function Spinner() {
  return (
    <p role="status" className="loading">
      <span />
      Loading…
    </p>
  );
}
export function Countdown({ until }: { until: string }) {
  const [now, set] = useState(Date.now);
  useEffect(() => {
    const id = setInterval(() => set(Date.now()), 1000);
    return () => clearInterval(id);
  }, []);
  const n = Math.max(0, Math.ceil((Date.parse(until) - now) / 1000));
  return (
    <strong>
      {n
        ? Math.floor(n / 60) + ":" + String(n % 60).padStart(2, "0")
        : "Hold ended"}
    </strong>
  );
}
export function FlightCard({
  flight: f,
  passengers,
  search,
}: {
  flight: Flight;
  passengers: string;
  search: string;
}) {
  return (
    <article className="card flight">
      <div>
        <small>
          {f.flight_no} · {f.aircraft}
        </small>
        <h2>
          {f.origin} <span>→</span> {f.destination}
        </h2>
        <div>
          {time(f.departs_at)} – {time(f.arrives_at)} · {f.duration_minutes} min
        </div>
        <small>
          {dateTime(f.departs_at).split(", ").slice(0, 2).join(", ")}
        </small>
      </div>
      <div>
        {f.fares.map((c) => (
          <div key={c.class}>
            <b>{money(c.fare_bdt)}</b> · {c.class.toLowerCase()} ·{" "}
            {c.seats_left} seats
          </div>
        ))}
        <Link
          className="button"
          state={{ search }}
          to={
            "/flights/" +
            f.flight_id +
            "?" +
            new URLSearchParams({ passengers, class: f.fares[0].class })
          }
        >
          View flight
        </Link>
      </div>
    </article>
  );
}
export function Paging({
  page,
  size,
  total,
  onChange,
}: {
  page: number;
  size: number;
  total: number;
  onChange: (n: number) => void;
}) {
  return (
    <nav className="paging" aria-label="Pagination">
      <button disabled={page <= 1} onClick={() => onChange(page - 1)}>
        Previous
      </button>
      <span>
        Page {page} of {Math.max(1, Math.ceil(total / size))}
      </span>
      <button
        disabled={page * size >= total}
        onClick={() => onChange(page + 1)}
      >
        Next
      </button>
    </nav>
  );
}
