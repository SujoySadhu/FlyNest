import { FormEvent, useState, useEffect, useRef } from "react";
import {
  Link,
  useLocation,
  useNavigate,
  useParams,
  useSearchParams,
} from "react-router-dom";
import { api, session, submissionKey } from "../api/client";
import type { Booking, CabinSeat, Flight, Problem, Page } from "../api/types";
import { SeatMap } from "../components/SeatMap";
import {
  asProblem,
  ErrorBanner,
  FieldError,
  Spinner,
  useGet,
  Countdown,
  Paging,
} from "../components/UI";
import { money, dateTime, dhakaDate } from "../utils/format";
export function Passengers() {
  const { flightId = "" } = useParams();
  const [q] = useSearchParams();
  const count = Math.max(
    1,
    Math.min(9, Math.trunc(Number(q.get("passengers"))) || 1),
  );
  const cls = q.get("class") || "ECONOMY";
  return (
    <PassengerForm
      key={flightId + cls + count}
      flightId={flightId}
      count={count}
      cls={cls}
    />
  );
}
function PassengerForm({
  flightId,
  count,
  cls,
}: {
  flightId: string;
  count: number;
  cls: string;
}) {
  const nav = useNavigate();
  const {
    data: f,
    busy: loading,
    error: readError,
  } = useGet<Flight>("/flights/" + flightId);
  const [revision, refresh] = useState(0);
  const map = useGet<{ seats: CabinSeat[] }>(
    "/flights/" + flightId + "/seats",
    revision,
  );
  const [numbers, setNumbers] = useState<string[]>(() => Array(count).fill(""));
  const available = new Set(
    map.data?.seats
      .filter((s) => s.available && s.class === cls)
      .map((s) => s.seat_number),
  );
  const selected = numbers.map((n) => (available.has(n) ? n : ""));
  const complete = !map.busy && selected.every(Boolean);
  const key = useRef(submissionKey());
  const [busy, setBusy] = useState(false),
    [err, setErr] = useState<Problem | null>(null);
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!complete || busy) return;
    const d = new FormData(e.currentTarget),
      passengers = Array.from({ length: count }, (_, i) => ({
        ...Object.fromEntries(
          ["full_name", "date_of_birth", "phone"].map((k) => [k, d.get(k + i)]),
        ),
        seat_number: selected[i],
      }));
    const body = {
      flight_id: flightId,
      fare_class: cls,
      contact_email: d.get("contact_email"),
      passengers,
    };
    setBusy(true);
    try {
      const b = await api<Booking>("/bookings", {
        method: "POST",
        body,
        key: await key.current(body),
      });
      nav("/bookings/" + b.pnr + "/pay");
    } catch (e) {
      const p = asProblem(e);
      if (
        p.type.endsWith("/seat-unavailable") ||
        p.type.endsWith("/sold-out")
      ) {
        refresh((r) => r + 1);
      }
      setErr(p);
    } finally {
      setBusy(false);
    }
  }
  if (loading) return <Spinner />;
  if (!f) return <ErrorBanner error={readError} />;
  const fare = f.fares.find((c) => c.class === cls);
  return (
    <>
      <h1>Passenger details</h1>
      <p>
        {f.flight_no} · {f.origin} → {f.destination} · {cls} ·{" "}
        {fare && money(fare.fare_bdt)} per seat
      </p>
      <form className="stack" onSubmit={submit}>
        <ErrorBanner error={err} />
        <ErrorBanner error={map.error} />
        {map.busy ? (
          <Spinner />
        ) : (
          map.data && (
            <SeatMap
              seats={map.data.seats}
              selection={{ cabin: cls, numbers: selected, change: setNumbers }}
            />
          )
        )}
        {map.error && (
          <button type="button" onClick={() => refresh((r) => r + 1)}>
            Retry seat map
          </button>
        )}
        {Array.from({ length: count }, (_, i) => (
          <fieldset className="card grid" key={i}>
            <legend>Passenger {i + 1}</legend>
            <label>
              Full name
              <input
                name={"full_name" + i}
                required
                minLength={2}
                maxLength={80}
              />
              <FieldError field={`passengers[${i}].full_name`} error={err} />
            </label>
            <label>
              Date of birth
              <input
                type="date"
                required
                name={"date_of_birth" + i}
                min="1900-01-01"
                max={dhakaDate(-1)}
              />
              <FieldError
                field={`passengers[${i}].date_of_birth`}
                error={err}
              />
            </label>
            <label>
              Mobile number
              <input
                type="tel"
                required
                pattern="[+]8801[3-9][0-9]{8}"
                placeholder="+8801712345678"
                name={"phone" + i}
              />
              <FieldError field={`passengers[${i}].phone`} error={err} />
            </label>
          </fieldset>
        ))}
        <label>
          Contact email
          <input
            required
            type="email"
            name="contact_email"
            defaultValue={session()?.user.email}
          />
          <FieldError field="contact_email" error={err} />
        </label>
        {fare && (
          <p>
            Total <b>{money(fare.fare_bdt, count)}</b>
          </p>
        )}
        <button className="primary" disabled={busy || !complete}>
          {busy ? "Holding…" : "Hold seats"}
        </button>
      </form>
    </>
  );
}
function Summary({ b }: { b: Booking }) {
  return (
    <>
      <small>
        {b.pnr} · {b.status}
      </small>
      <h2>
        {b.flight.origin} → {b.flight.destination}
      </h2>
      <p>
        {b.flight.flight_no} · {dateTime(b.flight.departs_at)}
      </p>
      <p>
        {b.seats} seat(s) · {b.fare_class} · <b>{money(b.total_bdt)}</b>
      </p>
      {b.passengers?.some((p) => p.seat_number) && (
        <p>Seats · {b.passengers.map((p) => p.seat_number).join(", ")}</p>
      )}
    </>
  );
}
export function Payment() {
  const { pnr } = useParams(),
    nav = useNavigate();
  const { data: b, busy: loading, error } = useGet<Booking>("/bookings/" + pnr);
  const [busy, setBusy] = useState(false),
    [err, setErr] = useState<Problem | null>(null),
    [now, setNow] = useState(Date.now);
  const key = useRef(submissionKey());
  useEffect(() => {
    const id = setInterval(() => setNow(Date.now()), 1000);
    return () => clearInterval(id);
  }, []);
  async function submit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget,
      d = new FormData(form);
    const body = {
      card_number: String(d.get("card_number")).replaceAll(" ", ""),
      cardholder_name: d.get("cardholder_name"),
      expiry_month: Number(d.get("expiry_month")),
      expiry_year: Number(d.get("expiry_year")),
      cvc: d.get("cvc"),
    };
    (form.elements.namedItem("card_number") as HTMLInputElement).value = "";
    (form.elements.namedItem("cvc") as HTMLInputElement).value = "";
    setBusy(true);
    setErr(null);
    try {
      await api("/bookings/" + pnr + "/pay", {
        method: "POST",
        body,
        key: await key.current(body),
      });
      nav("/bookings/" + pnr);
    } catch (e) {
      setErr(asProblem(e));
    } finally {
      setBusy(false);
    }
  }
  if (loading) return <Spinner />;
  if (!b) return <ErrorBanner error={error} />;
  const expired =
    b.status === "EXPIRED" ||
    now >= Date.parse(b.hold_expires_at) ||
    err?.type.endsWith("/hold-expired");
  return (
    <>
      <h1>Payment</h1>
      <div className="card">
        <Summary b={b} />
      </div>
      <ErrorBanner error={err} />
      {b.status === "CONFIRMED" || b.status === "CANCELLED" ? (
        <Link to={"/bookings/" + pnr}>View booking</Link>
      ) : expired ? (
        <p>
          Hold ended. <Link to="/">Search again</Link>
        </p>
      ) : (
        <form className="card stack" onSubmit={submit}>
          <p>
            Time remaining <Countdown until={b.hold_expires_at} />
          </p>
          <details open>
            <summary>Test cards</summary>
            <ul>
              <li>4242 4242 4242 4242 · Approved</li>
              <li>4000 0000 0000 0002 · Declined</li>
              <li>4000 0000 0000 9995 · Insufficient funds</li>
              <li>4000 0000 0000 0259 · Slow approval</li>
            </ul>
          </details>
          <label>
            Test card number
            <input
              autoComplete="off"
              name="card_number"
              required
              inputMode="numeric"
              maxLength={23}
            />
            <FieldError error={err} field="card.number" />
          </label>
          <label>
            Cardholder name
            <input
              required
              minLength={2}
              maxLength={80}
              name="cardholder_name"
            />
            <FieldError error={err} field="card.holder_name" />
          </label>
          <div className="grid">
            <label>
              Expiry month
              <input
                type="number"
                min="1"
                max="12"
                required
                name="expiry_month"
              />
              <FieldError error={err} field="card.expiry_month" />
            </label>
            <label>
              Expiry year
              <input type="number" min="2000" required name="expiry_year" />
              <FieldError error={err} field="card.expiry_year" />
            </label>
            <label>
              CVC
              <input
                name="cvc"
                required
                type="password"
                inputMode="numeric"
                pattern="[0-9]{3}"
                autoComplete="off"
              />
              <FieldError error={err} field="card.cvc" />
            </label>
          </div>
          <button className="primary" disabled={busy}>
            {busy ? "Processing…" : "Pay " + money(b.total_bdt)}
          </button>
        </form>
      )}
    </>
  );
}
export function BookingPage() {
  const { pnr } = useParams();
  const location = useLocation();
  const { data, busy, error } = useGet<Booking>("/bookings/" + pnr);
  const [updated, set] = useState<Booking | null>(null),
    [confirm, ask] = useState(location.state?.cancelPnr === pnr),
    [pending, work] = useState(false),
    [err, fail] = useState<Problem | null>(null);
  const b = updated?.pnr === pnr ? updated : data;
  if (busy) return <Spinner />;
  if (!b) return <ErrorBanner error={error} />;
  const canCancel =
    b.status === "CONFIRMED" && Date.parse(b.flight.departs_at) > Date.now();
  async function cancel() {
    work(true);
    try {
      set(
        await api<Booking>("/bookings/" + pnr + "/cancel", { method: "POST" }),
      );
      ask(false);
    } catch (e) {
      fail(asProblem(e));
    } finally {
      work(false);
    }
  }
  return (
    <>
      <h1>Your booking</h1>
      <div className="card">
        <Summary b={b} />
      </div>
      <ErrorBanner error={err} />
      <div className="card">
        <h2>Passengers</h2>
        {b.passengers.map((p, i) => (
          <p key={i}>
            {p.full_name} · {p.date_of_birth} · {p.phone}
            {p.seat_number && " · Seat " + p.seat_number}
          </p>
        ))}
        <p>{b.contact_email}</p>
        {b.payment_ref && <p>Payment reference {b.payment_ref}</p>}
        {b.refund_bdt && <p>Refund {money(b.refund_bdt)}</p>}
      </div>
      {b.status === "HELD" && (
        <Link className="button" to={"/bookings/" + pnr + "/pay"}>
          Continue to payment
        </Link>
      )}
      {canCancel && !confirm && (
        <button onClick={() => ask(true)}>Cancel booking</button>
      )}
      {canCancel && confirm && (
        <dialog open aria-label="Confirm cancellation">
          <h2>Cancel booking {b.pnr}?</h2>
          <p>Your refund is {money(b.refund_preview_bdt || "0.00")}.</p>
          <button disabled={pending} onClick={() => ask(false)}>
            Keep booking
          </button>
          <button disabled={pending} onClick={cancel}>
            Confirm cancellation
          </button>
        </dialog>
      )}
    </>
  );
}
export function Trips() {
  const [tab, setTab] = useState("Upcoming"),
    [page, setPage] = useState(1);
  const [data, setData] = useState<Booking[] | null>(null);
  const [error, setError] = useState<Problem | null>(null);
  useEffect(() => {
    let active = true;
    setData(null);
    setError(null);
    async function list() {
      const status =
        tab === "Holds"
          ? "&status=HELD"
          : tab === "Upcoming"
            ? "&status=CONFIRMED"
            : "";
      const rows: Booking[] = [];
      for (let p = 1; active; p++) {
        const result = await api<Page<Booking>>(
          "/bookings?size=100&page=" + p + status,
        );
        rows.push(...result.items);
        if (p * 100 >= result.total) break;
      }
      if (active)
        setData(
          rows.filter((b) => {
            const upcoming =
              b.status === "CONFIRMED" &&
              Date.parse(b.flight.departs_at) > Date.now();
            return tab === "Holds"
              ? b.status === "HELD"
              : tab === "Upcoming"
                ? upcoming
                : !upcoming && b.status !== "HELD";
          }),
        );
    }
    list().catch((e) => {
      if (active) setError(asProblem(e));
    });
    return () => {
      active = false;
    };
  }, [tab]);
  const busy = !data && !error;
  const items = data?.slice((page - 1) * 20, page * 20);
  return (
    <>
      <h1>My trips</h1>
      <nav className="filters">
        {["Upcoming", "Past and cancelled", "Holds"].map((t) => (
          <button
            aria-pressed={t === tab}
            key={t}
            onClick={() => {
              setTab(t);
              setPage(1);
            }}
          >
            {t}
          </button>
        ))}
      </nav>
      <ErrorBanner error={error} />
      {busy ? (
        <Spinner />
      ) : items?.length ? (
        items.map((b) => (
          <article className="card" key={b.pnr}>
            <Link className="trip-details" to={"/bookings/" + b.pnr}>
              <Summary b={b} />
            </Link>
            {tab === "Upcoming" && (
              <Link
                to={"/bookings/" + b.pnr}
                state={{ cancelPnr: b.pnr }}
                aria-label={"Cancel booking " + b.pnr}
              >
                Cancel booking
              </Link>
            )}
          </article>
        ))
      ) : (
        <p>No bookings in this view.</p>
      )}
      {data && (
        <Paging total={data.length} page={page} size={20} onChange={setPage} />
      )}
    </>
  );
}
