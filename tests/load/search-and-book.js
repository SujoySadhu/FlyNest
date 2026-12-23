// Load test (T4.2.2): 50 customers search and book for 5 minutes. For DEV only: it makes many bookings.
// Run it from the ops VM (Runbook 12.9):
//   docker run --rm -i -e BASE_URL=http://192.168.56.10 grafana/k6:1.8.3 run - < /vagrant/tests/load/search-and-book.js
import http from "k6/http";
import { check, sleep } from "k6";
import { Counter } from "k6/metrics";

const BASE = `${__ENV.BASE_URL}/api/v1`;
const ROUTES = [["DAC", "CXB"], ["DAC", "CGP"], ["DAC", "ZYL"], ["DAC", "JSR"]];
const JSON_TYPE = { "Content-Type": "application/json" };
const booked = new Counter("bookings_paid");

export const options = {
  stages: [
    { duration: "30s", target: 50 }, // customers arrive
    { duration: "4m", target: 50 },
    { duration: "30s", target: 0 }, // and leave
  ],
  // Our service levels (docs/slo.md). k6 ends with an error when one is missed.
  thresholds: {
    "http_req_duration{name:search}": ["p(95)<250"],
    "http_req_failed{kind:booking}": ["rate<0.005"],
  },
};

// 409 is a normal answer: another customer took that seat first.
http.setResponseCallback(http.expectedStatuses(200, 201, 409));

function uuid() {
  return "xxxxxxxx-xxxx-4xxx-8xxx-xxxxxxxxxxxx".replace(/x/g, () => Math.floor(Math.random() * 16).toString(16));
}

const pick = (list) => list[Math.floor(Math.random() * list.length)];

// Runs once: one account for all customers, because login itself has a rate limit.
export function setup() {
  const login = { email: `load-${uuid()}@example.com`, password: `Test1-${uuid()}` };
  http.post(`${BASE}/auth/register`, JSON.stringify({ ...login, full_name: "Load Test" }), { headers: JSON_TYPE });
  const answer = http.post(`${BASE}/auth/login`, JSON.stringify(login), { headers: JSON_TYPE });
  if (answer.status !== 200) throw new Error(`Login failed: ${answer.status}`);
  return { email: login.email, token: answer.json("access_token") };
}

// One visit: every customer searches and opens a flight, and one in three books a seat and pays.
export default function (account) {
  const [origin, destination] = pick(ROUTES);
  const day = new Date(Date.now() + (3 + Math.floor(Math.random() * 35)) * 86400000).toISOString().slice(0, 10);
  const search = http.get(
    `${BASE}/flights/search?origin=${origin}&destination=${destination}&date=${day}&passengers=1&class=ECONOMY`,
    { tags: { name: "search" } },
  );
  check(search, { "search answered": (r) => r.status === 200 });
  sleep(1);
  const flights = search.status === 200 ? search.json("items") : [];
  if (flights.length === 0) return;

  const flight = pick(flights).flight_id;
  const layout = http.get(`${BASE}/flights/${flight}/seats`, { tags: { name: "seats" } });
  sleep(1);
  if (Math.random() > 1 / 3 || layout.status !== 200) return;

  const free = layout.json("seats").filter((s) => s.class === "ECONOMY" && s.available);
  if (free.length === 0) return;
  const send = (name) => ({
    headers: { ...JSON_TYPE, Authorization: `Bearer ${account.token}`, "Idempotency-Key": uuid() },
    tags: { name, kind: "booking" },
  });
  const booking = http.post(
    `${BASE}/bookings`,
    JSON.stringify({
      flight_id: flight,
      contact_email: account.email,
      fare_class: "ECONOMY",
      passengers: [{
        full_name: "Load Passenger", date_of_birth: "1995-04-12", phone: "+8801712345678",
        seat_number: pick(free).seat_number,
      }],
    }),
    send("book"),
  );
  if (booking.status !== 201) return;

  const payment = http.post(
    `${BASE}/bookings/${booking.json("pnr")}/pay`,
    JSON.stringify({
      card_number: "4242424242424242", expiry_month: 12, expiry_year: new Date().getFullYear() + 2,
      cvc: "123", cardholder_name: "Load Test",
    }),
    send("pay"),
  );
  if (check(payment, { "payment accepted": (r) => r.status === 200 })) booked.add(1);
  sleep(1);
}
