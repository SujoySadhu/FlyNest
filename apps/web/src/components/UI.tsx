import { useEffect, useState } from "react";
import { Link } from "react-router-dom";
import { Failure, api } from "../api/client";
import type { Problem, Flight } from "../api/types";
import { money, time, dateTime } from "../utils/format";
import { Button, Card, Skeleton } from "./ui/index";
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
  return <Skeleton />;
}
export function Countdown({ until }: { until: string }) {
  const [now, set] = useState(Date.now);
  useEffect(() => {
    const id = setInterval(() => set(Date.now()), 1000);
    return () => clearInterval(id);
  }, []);
  const n = Math.max(0, Math.ceil((Date.parse(until) - now) / 1000));
  let tone = "bg-brand-soft text-brand";
  if (n < 60) tone = "bg-danger-soft text-danger";
  else if (n < 300) tone = "bg-warning-soft text-warning";
  return (
    <strong
      className={
        "rounded-lg px-3 py-1.5 font-mono text-xl tabular-nums " + tone
      }
    >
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
    <article className="mb-4">
      <Card className="grid gap-5 md:grid-cols-[1fr_13rem] md:items-center lg:grid-cols-[1fr_16rem]">
        <div>
          <p className="meta mb-4">
            <strong className="text-brand">{f.flight_no}</strong> · {f.aircraft}{" "}
            · {dateTime(f.departs_at).split(", ").slice(0, 2).join(", ")}
          </p>
          <div className="flex items-center gap-4 sm:gap-6">
            <div>
              <p className="text-2xl font-semibold tabular-nums sm:text-3xl">
                {time(f.departs_at)}
              </p>
              <p className="meta">{f.origin}</p>
            </div>
            <div className="min-w-12 flex-1 text-center">
              <p className="text-xs text-secondary">{f.duration_minutes} min</p>
              <div
                aria-hidden="true"
                className="my-2 border-t border-dashed border-control"
              />
            </div>
            <div>
              <p className="text-2xl font-semibold tabular-nums sm:text-3xl">
                {time(f.arrives_at)}
              </p>
              <p className="meta">{f.destination}</p>
            </div>
          </div>
        </div>
        <div className="flex flex-wrap items-end justify-between gap-3 border-t border-line pt-4 md:flex-col md:items-stretch md:border-l md:border-t-0 md:pl-5 md:pt-0">
          <div className="space-y-2">
            {f.fares.map((c, i) => (
              <div
                key={c.class}
                className="flex flex-wrap items-center justify-between gap-3"
              >
                <div>
                  <p className={i === 0 ? "price" : "font-semibold text-ink"}>
                    {money(c.fare_bdt)}
                  </p>
                  <p className="meta capitalize">
                    {c.class.toLowerCase()} · {c.seats_left} seats
                  </p>
                </div>
                <Link
                  className="btn btn-primary capitalize"
                  state={{ search }}
                  to={
                    "/flights/" +
                    f.flight_id +
                    "?" +
                    new URLSearchParams({ passengers, class: c.class })
                  }
                  aria-label={`Select ${c.class.toLowerCase()} on ${f.flight_no}`}
                >
                  Select {c.class.toLowerCase()}
                </Link>
              </div>
            ))}
          </div>
        </div>
      </Card>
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
      <Button disabled={page <= 1} onClick={() => onChange(page - 1)}>
        Previous
      </Button>
      <span>
        Page {page} of {Math.max(1, Math.ceil(total / size))}
      </span>
      <Button
        disabled={page * size >= total}
        onClick={() => onChange(page + 1)}
      >
        Next
      </Button>
    </nav>
  );
}
