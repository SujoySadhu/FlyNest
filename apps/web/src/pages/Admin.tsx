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
import { Badge, Button, Input, PageHeader } from "../components/ui/index";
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
      <PageHeader title={bookings ? "Manage bookings" : "Manage flights"} />
      <form
        className="card mb-4 grid items-end gap-4 sm:grid-cols-2 lg:grid-cols-[repeat(4,minmax(0,1fr))_auto]"
        onSubmit={filters}
      >
        {(bookings
          ? ["pnr", "status", "flight_no", "date"]
          : ["origin", "destination", "status", "date"]
        ).map((k) => (
          <label className="capitalize" key={k}>
            {k.replace("_", " ")}
            <Input name={k} type={k === "date" ? "date" : "text"} />
          </label>
        ))}
        <Button>Filter</Button>
      </form>
      <ErrorBanner error={err || error} />
      {!bookings && (
        <Button
          className="mb-4"
          variant="primary"
          onClick={() => {
            create(true);
            setEdit(null);
          }}
        >
          Create flight
        </Button>
      )}
      {(creating || edit) && (
        <form className="card stack mb-5" onSubmit={save}>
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
                  <Input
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
                  {k.replace("_", " ")}
                  <Input name={k} required />
                </label>
              ))}
              {["ECONOMY", "BUSINESS"].map((c) => (
                <div className="grid gap-4 sm:grid-cols-2" key={c}>
                  <label>
                    {c} fare (BDT)
                    <Input
                      name={c + "_fare"}
                      required={c === "ECONOMY"}
                      pattern="[0-9]+[.][0-9]{2}"
                    />
                  </label>
                  <label>
                    {c} seats
                    <Input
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
            <Input type="datetime-local" name="departs_at" required={!edit} />
          </label>
          <Button variant="primary" disabled={pending}>
            Save flight
          </Button>
          <Button
            type="button"
            onClick={() => {
              create(false);
              setEdit(null);
            }}
          >
            Close
          </Button>
        </form>
      )}
      {busy ? (
        <Spinner />
      ) : data?.items.length ? (
        <div
          className="admin-scroll"
          role="region"
          aria-label={bookings ? "Booking records" : "Flight records"}
          tabIndex={0}
        >
          <table>
            <thead>
              <tr>
                {(bookings
                  ? ["PNR", "Flight", "Status", "Total fare"]
                  : ["Flight", "Route", "Departure (Dhaka)", "Status", "Action"]
                ).map((column) => (
                  <th key={column} scope="col">
                    {column}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody>
              {data.items.map((item) =>
                "pnr" in item ? (
                  <tr key={item.pnr}>
                    <th scope="row">
                      <Link
                        className="font-mono text-base underline underline-offset-4"
                        to={"/bookings/" + item.pnr}
                      >
                        {item.pnr}
                      </Link>
                    </th>
                    <td>{item.flight.flight_no}</td>
                    <td>
                      <Badge status={item.status} />
                    </td>
                    <td className="font-semibold tabular-nums text-accent">
                      {money(item.total_bdt)}
                    </td>
                  </tr>
                ) : (
                  <tr key={item.flight_id}>
                    <th scope="row">{item.flight_no}</th>
                    <td>
                      {item.origin} → {item.destination}
                    </td>
                    <td>{dateTime(item.departs_at)}</td>
                    <td>
                      <Badge status={item.status} />
                    </td>
                    <td>
                      <Button
                        onClick={() => {
                          setEdit(item);
                          create(false);
                        }}
                      >
                        Edit flight
                      </Button>
                    </td>
                  </tr>
                ),
              )}
            </tbody>
          </table>
        </div>
      ) : (
        <p className="empty">No matching records.</p>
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
