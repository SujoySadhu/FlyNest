import { FormEvent, useState } from "react";
import { Link } from "react-router-dom";
import { api } from "../api/client";
import type { Page, Flight, Booking, Problem } from "../api/types";
import {
  asProblem,
  ErrorBanner,
  Spinner,
  useGet,
  Paging,
} from "../components/UI";
import { dateTime, money } from "../utils/format";
function values(form: HTMLFormElement) {
  return Object.fromEntries(
    Array.from(new FormData(form), ([k, v]) => [k, String(v)]).filter(
      ([, v]) => v,
    ),
  );
}
export function Admin({ bookings = false }: { bookings?: boolean }) {
  const [q, set] = useState(new URLSearchParams()),
    [revision, refresh] = useState(0),
    [edit, setEdit] = useState<Flight | null>(null),
    [creating, create] = useState(false),
    [pending, work] = useState(false),
    [err, fail] = useState<Problem | null>(null);
  const base = "/admin/" + (bookings ? "bookings" : "flights");
  const { data, busy, error } = useGet<Page<Flight | Booking>>(
    base + "?" + q + "&size=20",
    revision,
  );
  function filters(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    set(new URLSearchParams(values(e.currentTarget)));
  }
  async function save(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const v = values(e.currentTarget);
    work(true);
    fail(null);
    try {
      if (edit) {
        const body: Record<string, string> = { ...v };
        if (v.departs_at)
          body.departs_at = new Date(v.departs_at + ":00+06:00").toISOString();
        await api(base + "/" + edit.flight_id, { method: "PATCH", body });
      } else {
        const fares = ["ECONOMY", "BUSINESS"]
          .filter((c) => v[c + "_fare"])
          .map((c) => ({
            class: c,
            fare_bdt: v[c + "_fare"],
            seats_total: Number(v[c + "_seats"]),
          }));
        await api(base, {
          method: "POST",
          body: {
            origin: v.origin,
            destination: v.destination,
            flight_no: v.flight_no,
            aircraft: v.aircraft,
            departs_at: new Date(v.departs_at + ":00+06:00").toISOString(),
            fares,
          },
        });
      }
      setEdit(null);
      create(false);
      refresh((n) => n + 1);
      set(new URLSearchParams(q));
    } catch (e) {
      fail(asProblem(e));
    } finally {
      work(false);
    }
  }
  return (
    <>
      <h1>{bookings ? "Manage bookings" : "Manage flights"}</h1>
      <form className="card grid" onSubmit={filters}>
        {(bookings
          ? ["pnr", "status", "flight_no", "date"]
          : ["origin", "destination", "status", "date"]
        ).map((k) => (
          <label key={k}>
            {k.replace("_", " ")}
            <input name={k} type={k === "date" ? "date" : "text"} />
          </label>
        ))}
        <button>Filter</button>
      </form>
      <ErrorBanner error={err || error} />
      {!bookings && (
        <button
          onClick={() => {
            create(true);
            setEdit(null);
          }}
        >
          Create flight
        </button>
      )}
      {(creating || edit) && (
        <form className="card stack" onSubmit={save}>
          <h2>{edit ? "Edit " + edit.flight_no : "Create flight"}</h2>
          {edit ? (
            <>
              <label>
                Status
                <select name="status" defaultValue={edit.status}>
                  {["SCHEDULED", "DELAYED", "CANCELLED", "DEPARTED"].map(
                    (v) => (
                      <option key={v}>{v}</option>
                    ),
                  )}
                </select>
              </label>
              {edit.fares.map((f) => (
                <label key={f.class}>
                  {f.class} fare (BDT)
                  <input
                    name={"fare_bdt_" + f.class.toLowerCase()}
                    defaultValue={f.fare_bdt}
                    pattern="[0-9]+[.][0-9]{2}"
                  />
                </label>
              ))}
            </>
          ) : (
            <>
              {["flight_no", "origin", "destination", "aircraft"].map((k) => (
                <label key={k}>
                  {k}
                  <input name={k} required />
                </label>
              ))}
              {["ECONOMY", "BUSINESS"].map((c) => (
                <div className="grid" key={c}>
                  <label>
                    {c} fare (BDT)
                    <input
                      name={c + "_fare"}
                      required={c === "ECONOMY"}
                      pattern="[0-9]+[.][0-9]{2}"
                    />
                  </label>
                  <label>
                    {c} seats
                    <input
                      type="number"
                      min="1"
                      name={c + "_seats"}
                      required={c === "ECONOMY"}
                    />
                  </label>
                </div>
              ))}
            </>
          )}
          <label>
            Departure (Dhaka time)
            <input type="datetime-local" name="departs_at" required={!edit} />
          </label>
          <button className="primary" disabled={pending}>
            Save flight
          </button>
          <button
            type="button"
            onClick={() => {
              create(false);
              setEdit(null);
            }}
          >
            Close
          </button>
        </form>
      )}
      {busy ? (
        <Spinner />
      ) : data?.items.length ? (
        data.items.map((item) =>
          "pnr" in item ? (
            <article className="card" key={item.pnr}>
              <Link to={"/bookings/" + item.pnr}>{item.pnr}</Link> ·{" "}
              {item.flight.flight_no} · {item.status} · {money(item.total_bdt)}
            </article>
          ) : (
            <article className="card" key={item.flight_id}>
              <h2>
                {item.flight_no} · {item.origin} → {item.destination}
              </h2>
              <p>
                {dateTime(item.departs_at)} · {item.status}
              </p>
              <button
                onClick={() => {
                  setEdit(item);
                  create(false);
                }}
              >
                Edit flight
              </button>
            </article>
          ),
        )
      ) : (
        <p>No matching records.</p>
      )}
      {data && (
        <Paging
          {...data}
          onChange={(n) => {
            const v = new URLSearchParams(q);
            v.set("page", String(n));
            set(v);
          }}
        />
      )}
    </>
  );
}
