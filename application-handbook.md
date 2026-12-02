# FlyNest application handbook

FlyNest is a local, multi-service flight booking platform for a Bangladeshi domestic airline. A customer searches one-way flights, holds seats for named passengers, pays through a simulated gateway, and receives a confirmation email. The same customer can retrieve or cancel a trip. Administrators maintain schedules and fares and can inspect bookings. The project also demonstrates how bookings, inventory, payments and email behave when infrastructure goes offline.

Use this handbook to start a checkout, follow a request into source code, or take over verification. The build specification (kept outside this repository) defines the contracts. The [project record](docs/application-project-record.md) dates engineering decisions, acceptance evidence and open issues. For a change, read the README beside the service, its migrations and tests, and the matching section of this handbook. Keep the record current when a decision or test outcome changes.

| Task | Start here |
| --- | --- |
| Run a fresh copy or resume a local stack | [Developer setup](#developer-setup) |
| Understand network boundaries and process ownership | [System architecture](#system-architecture) |
| Trace a sale, refund or seat release | [Booking lifecycle](#booking-lifecycle) |
| Find a route, request contract or screen | [API and browser routes](#api-and-browser-routes) |
| Understand service behavior, data and configuration | [Service internals](#service-internals) · [Data ownership](#data-ownership) · [Configuration](#configuration) |
| Test a change or investigate an outage | [Verification](#verification) · [Operations and troubleshooting](#operations-and-troubleshooting) |
| See what passed and what remains open | [Engineering handoff](#engineering-handoff) |
| Find the purpose of a particular file | [Source file index](#source-file-index) |

## Developer setup

### Choosing seats in the local app

Open a flight from search and select **View seat map** to preview both cabins where offered. During booking, select a passenger and choose an available seat in the purchased cabin. W marks a window, A an aisle and M a middle seat. Select **Hold seats** after assigning the whole group. If another customer takes a seat first, the page refreshes the map and keeps the passenger details. The payment summary and booking details show the assigned numbers. Cancellation and hold expiry release the original numbers. Older API clients receive automatic assignments.

### Start from a clean checkout

Use Docker Engine with Compose v2 or Docker Desktop in Linux-container mode. From the root, `docker info` should reach the daemon and `docker compose version` should report v2. Make sure localhost ports 8080, 8025 and 15672 are available. Compose builds the language runtimes. You need OpenSSL for the shell example or Node.js for the PowerShell example. The examples use the repository's **local demonstration** values. Each teammate generates a private signing key on their own machine. Keep it out of source control and shared archives.

**Linux, macOS or WSL** (from the project root)

```sh
mkdir -p secrets
test -f secrets/jwt-private.pem || (umask 077 && openssl genrsa -out secrets/jwt-private.pem 2048)
export JWT_PRIVATE_KEY="$(cat secrets/jwt-private.pem)"
docker compose --env-file .env.example up --build -d
docker compose --env-file .env.example ps -a
```

**Windows PowerShell** (from the project root)

```powershell
New-Item -ItemType Directory -Force secrets | Out-Null
if (!(Test-Path -LiteralPath secrets/jwt-private.pem)) {
    node -e "const {privateKey}=require('node:crypto').generateKeyPairSync('rsa',{modulusLength:2048});require('node:fs').writeFileSync('secrets/jwt-private.pem',privateKey.export({format:'pem',type:'pkcs8'}),{flag:'wx',mode:0o600})"
    if ($LASTEXITCODE) { throw 'Signing key generation failed' }
}
$env:JWT_PRIVATE_KEY = Get-Content -LiteralPath secrets/jwt-private.pem -Raw
docker compose --env-file .env.example up --build -d
docker compose --env-file .env.example ps -a
```

The five `migrate-*` containers and `flight-seed` should exit with code 0. The API services, infrastructure, web and `hold-expiry` stay running. The generator is an optional profile. Open [FlyNest](http://localhost:8080), [Mailpit](http://localhost:8025) or the [RabbitMQ management console](http://localhost:15672). Use the configured RabbitMQ credentials for the management console. A quick first check is the airport list, which should contain six items. Use `curl.exe` for these examples in Windows PowerShell.

```sh
curl -fsS http://localhost:8080/healthz
curl -fsS http://localhost:8080/api/v1/airports
```

Register a demonstration customer in the UI, choose a seeded departure at least two hours away, create a hold and use a published test card. Open Mailpit to see the confirmation. For an admin session use `ADMIN_EMAIL` and the password from the same stack. A fresh seed covers 45 Dhaka calendar days.

### Pause, resume and share

Use `docker compose --env-file .env.example stop` and `docker compose --env-file .env.example start` to pause and resume existing containers. For a source change, load the existing key in the current shell and run the build/start command again. Keep the same project name, secret values and environment file. A named PostgreSQL volume retains data across restarts. Removing volumes discards the corresponding database history. To run stacks concurrently on one host, each also needs distinct published ports.

Each developer can use a working Docker installation on their own machine. The last verification workstation used a separate WSL Docker Engine and Compose project `flynest-check`. On that machine, in the same Ubuntu shell environment, use `docker compose -p flynest-check --env-file .env.example ps -a` and `docker compose -p flynest-check --env-file .env.example start`. New checkouts can use the default Compose project. Share sources, hidden examples, migrations, templates and lockfiles. Generate dependencies, database volumes and keys locally. The [team setup guide](docs/application-team-workspace.md) gives the portable handoff procedure.

## System architecture

![FlyNest architecture. Browsers and the traffic generator reach auth, flight and booking through nginx. Booking calls payment and publishes events that the notification worker delivers to Mailpit.](docs/application-architecture.png)

Open the [editable draw.io diagram](docs/application-architecture.drawio) with **File → Open From → Device**. The **FlyNest architecture** tab follows a customer request. **Email delivery and hold expiry** shows the worker, retries and seat release. **Storage and signing keys** maps each service to its PostgreSQL database, Redis use and JWT verification keys. Dashed purple arrows carry RabbitMQ messages.

| Process | Technology | Owns or calls |
| --- | --- | --- |
| `web` | React 18, TypeScript, Vite 5, Tailwind 3, nginx on 8080 | Browser screens, session and public API routing. Only application entry point published on the host. |
| `auth-service` | Node.js 22, Express 4 on 8001 | Accounts, admin seed, bcryptjs, RS256 tokens and public signing keys. Owns `auth`, optionally uses Redis DB 0. |
| `flight-service` | Python 3.12, FastAPI on 8002 | Airport and flight search, fares, seat holds, admin edits. Owns `flights`, optionally uses Redis DB 1. |
| `booking-service` | Go 1.23 HTTP API on 8003 | Customer bookings, passenger snapshots, orchestration, refund policy and booking events. Owns `bookings`. |
| `hold-expiry` | Second executable from the booking image | Finds overdue holds and reconciles outstanding seat releases using the booking DB and flight API. |
| `payment-service` | Node.js 22, Express 4 on 8004 | Internal payment simulator and refund ledger. Owns `payments`. |
| `notification-service` | Python 3.12 worker, operations HTTP on 8005 | Consumes RabbitMQ, renders mail, sends via SMTP, records results in `notifications`. |
| `flight-seed` | One-shot Python command from the flight image | Idempotently populates the flight database. |
| `data-generator` | Optional Python 3.12 process | Creates synthetic customer traffic through the same public API used by the web app. |

The five backends use separate databases on one PostgreSQL 16 instance. Services reach one another by Compose DNS name. Only web (8080), Mailpit UI (8025) and RabbitMQ management (15672) are bound to host loopback. PostgreSQL (5432), Redis (6379), AMQP (5672), SMTP (1025) and the five backend operations ports are available inside the Compose network. The payment gateway and JWKS are called directly on that network. The frontend nginx proxies the public paths listed below.

| Local dependency | Runtime and persistence |
| --- | --- |
| PostgreSQL | `postgres:16-alpine` with named volume `pgdata`. Five one-shot jobs use `migrate/migrate:v4.17.1` with the matching owner and service migration directory. |
| Redis | `redis:7-alpine`, 64 MB cache limit with `allkeys-lru` and persistence disabled. Counters and cached search results are disposable. |
| RabbitMQ | `rabbitmq:3.13-management-alpine`. Exchanges and queues are durable, and booking messages are persistent. Compose declares no named broker-data volume. The live recovery test stops and starts the same broker container. |
| Mailpit | `axllent/mailpit:v1.22.3`. Captures local SMTP delivery. The host UI and API let a developer inspect confirmation, cancellation and expiry mail. |

**Startup order.** PostgreSQL first initializes the database owners and databases, then passes a TCP readiness check. Each migration job applies its service's numbered SQL. Auth seeds the admin, flight loads signing keys and the seed populates inventory. Booking waits for its dependencies, notification connects to the broker and mail sink, and web waits for the seed and required backends. A zero exit from a one-shot job is expected. Compose uses local test memory limits. Exact image tags, dependency conditions, health probes, volume mounts and limits are in [docker-compose.yml](docker-compose.yml).

## Booking lifecycle

```mermaid
sequenceDiagram
    actor C as Customer
    participant W as Web/API gateway
    participant A as Auth
    participant F as Flight
    participant B as Booking
    participant P as Payment
    participant Q as RabbitMQ
    participant N as Notification
    C->>W: Register and log in
    W->>A: Issue access token
    A-->>W: Bearer token and profile
    W->>F: Search route and date
    W->>B: Create booking with token and idempotency key
    B->>F: Reserve seats for booking ID
    F-->>B: Seat hold and fare snapshot
    B-->>W: HELD, PNR and expiry
    W->>B: Pay with idempotency key
    B->>P: Charge simulated card
    P-->>B: Approved payment reference
    B->>B: Confirm while hold is valid
    B->>Q: Publish booking.confirmed
    B-->>W: CONFIRMED booking
    Q->>N: Deliver event
    N->>N: Render, send email and record outcome
    N-->>Q: Acknowledge delivery
```

| Current state | Action and guard | Result and recovery |
| --- | --- | --- |
| New | Customer submits 1–9 passengers and a valid creation key. Flight locks the flight and decrements inventory only when enough seats remain. | Booking inserts the `HELD` row and all passengers in one transaction. A replay under the same user and key returns the existing booking. If booking storage fails, booking attempts to release the flight-side hold. |
| `HELD` | Payment approved while the database clock is earlier than `hold_expires_at` | Conditional update produces `CONFIRMED`, records the payment and publishes confirmation. A confirmation replay returns the stored booking. |
| `HELD` | Payment declined, upstream unavailable, or expiry wins the race | A decline returns 402. Exhausted upstream retries return 503. Neither confirms the hold. If approval arrives too late, booking requests a full `HOLD_EXPIRED` refund and reports 409. |
| `HELD` | Expiry job finds elapsed hold | Locks a batch using `FOR UPDATE SKIP LOCKED`, changes eligible rows to `EXPIRED`, emits expiry events and reconciles seat releases. |
| `CONFIRMED` | Owner or admin cancels before departure | More than 24 hours before departure, refund `max(total − 500.00 BDT, 0)` under defaults. At or within 24 hours the refund is zero. A required refund must succeed before cancellation. Transition to `CANCELLED`, release inventory, publish cancellation. |
| `CANCELLED` or `EXPIRED` | Seat release previously failed | Expiry job retries rows with `seats_released=false`. Flight increments inventory once on the conditional `ACTIVE → RELEASED` transition. Repeated cancellation of a cancelled booking returns the same booking. |

**Worked example.** A single ticket at 5,200.00 BDT is held at that price even if an administrator changes tomorrow's fare. Cancellation 25 hours before departure yields a 4,700.00 BDT refund with the default fee. Cancellation exactly 24 hours before departure yields 0.00 BDT. Once departure has passed, cancellation returns 409. Search results may briefly show cached availability. The transactional hold decides whether the seat can actually be sold.

## API and browser routes

Paths below are literal service paths. Braces denote path parameters. Public paths go through localhost:8080. Internal calls require `X-Internal-Token` on the service network, except JWKS, which returns only public key material. Protected customer routes use `Authorization: Bearer <access_token>`. Missing or invalid credentials yield 401, and an admin route with a customer token yields 403. Booking lookups return 404 for another customer's PNR. The tables highlight business responses. Shared validation, dependency and fault responses also apply as described below.

### Accounts, inventory and administration

| Method and path | Access | Success and main failure cases |
| --- | --- | --- |
| `POST /api/v1/auth/register` | Public | 201 profile. 400 invalid fields, 409 `email-taken`. Registration always creates a customer. |
| `POST /api/v1/auth/login` | Public | 200 with `access_token`, `token_type`, `expires_in` and `user`. 400 invalid input, 401 invalid credentials, 429 rate limited. |
| `GET /api/v1/auth/me` | Bearer | 200 profile including `created_at`. 401 invalid session. |
| `GET /.well-known/jwks.json` | Service network, anonymous | 200 public RSA JWK set with a 600-second cache directive. |
| `GET /api/v1/airports` | Public | 200 with `items` ordered by code. Each has `code`, `name`, `city`. |
| `GET /api/v1/flights/search` | Public | 200 paged matches with `X-Cache`. 400 invalid route, date or filters. Empty results are a successful search. |
| `GET /api/v1/flights/{flight_id}` | Public | 200 flight and fares from PostgreSQL, 404 unknown flight, 400 invalid ID. |
| `GET /api/v1/admin/flights` | Admin | 200 paged list. Filters include `date`, `origin`, `destination` and `status`. |
| `POST /api/v1/admin/flights` | Admin | 201 flight and fares. 400 invalid input, 404 unknown route, 409 duplicate flight number and departure. |
| `PATCH /api/v1/admin/flights/{flight_id}` | Admin | 200 changed flight. Validates schedule, status and fare edits. Unknown flight gives 404, illegal transitions give 409. |
| `GET /internal/v1/flights/{flight_id}` | Internal | 200 detail including `fare_class_id` and `bookable`, 404 unknown flight. |
| `POST /internal/v1/holds` | Internal | 201 new hold, 200 repeat by `booking_id`. 409 `sold-out` or `flight-not-bookable`. |
| `POST /internal/v1/holds/{booking_id}/release` | Internal | 200 `{"released":true}` on first release, 200 `{"released":false}` on repeat, 404 unknown hold. |

### Trips and payments

| Method and path | Access | Success and main failure cases |
| --- | --- | --- |
| `POST /api/v1/bookings` | Bearer, creation key | 201 new held booking, 200 existing booking for the user's key. 400 invalid key/passengers, 409 inventory unavailable, 503 flight dependency unavailable. |
| `GET /api/v1/bookings` | Bearer | 200 caller's bookings, newest first. Supports `status`, `page`, `size`. |
| `GET /api/v1/bookings/{pnr}` | Owner or admin | 200 booking snapshot and applicable refund preview, 404 unknown or inaccessible PNR. |
| `POST /api/v1/bookings/{pnr}/pay` | Owner or admin, payment key | 200 confirmed booking or replay. 400 invalid card/key, 402 declined, 404 inaccessible, 409 state/expiry, 503 payment dependency unavailable. |
| `POST /api/v1/bookings/{pnr}/cancel` | Owner or admin | 200 cancelled booking or replay, 404 inaccessible, 409 wrong state/departed, 503 required refund unavailable. Empty request body. |
| `GET /api/v1/admin/bookings` | Admin | 200 paged list across customers, including internal IDs. Filters `pnr`, `status`, `flight_no`, `date`. |
| `POST /internal/v1/payments` | Internal, payment key | 201 new approved **or declined** result. 200 replay or prior successful charge, 400 invalid input, 422 same key with different payment hash. |
| `GET /internal/v1/payments/{payment_id}` | Internal | 200 stored payment including `refunded_bdt`, 404 unknown payment. |
| `POST /internal/v1/refunds` | Internal, refund key | 201 new refund, 200 replay, 400 invalid/excess amount, 404 unknown payment, 409 payment state disallows refund. |

**Requests and representations.** Register with `email`, `password` and `full_name`. Login takes `email` and `password`. A hold request contains `flight_id`, `fare_class`, `contact_email` and a `passengers` array. Each passenger supplies `full_name` (2–80 characters), a past `date_of_birth` from 1900 onwards, and a Bangladeshi mobile matching `^\+8801[3-9][0-9]{8}$`. Create and pay use an `Idempotency-Key` header. Customer keys allow 8–64 letters, digits or hyphens. The public pay request takes `card_number`, `expiry_month`, `expiry_year`, `cvc` and `cardholder_name`. Booking translates these into the payment API's nested `card` object.

A booking representation carries `pnr`, `status`, `flight` snapshot, `fare_class`, `seats`, `unit_fare_bdt`, `total_bdt`, `currency`, `contact_email`, ordered `passengers`, `hold_expires_at`, `payment_ref`, `refund_bdt`, `refund_preview_bdt` and lifecycle timestamps. Paged lists use `items`, `page`, `size` and `total`, with default size 20 and maximum 100. The airport dictionary returns only `items`. Field-level examples, nullability, validation and exact bodies are in the specification, §§5–8.

### Browser routes

| Browser path | Screen and access |
| --- | --- |
| `/`, `/search`, `/flights/:flightId` | Search form, results with filters, flight detail and fare selection. Public. |
| `/register`, `/login` | Customer registration and sign-in. A protected route can return the user to their requested destination after login. |
| `/book/:flightId` | Passenger and contact details. Submits an authenticated hold. |
| `/bookings/:pnr/pay` | Hold countdown, card form and payment outcomes. |
| `/bookings/:pnr`, `/my-trips` | Booking detail, refund preview, cancellation and the customer's list of trips. |
| `/admin/flights`, `/admin/bookings` | Available to an admin. Flight creation/editing and cross-customer booking search. |
| `*` | Application's unknown-page view. nginx serves the SPA entry for browser deep links. |

### Shared contracts

- **Identity and authorization.** Auth signs RS256 access tokens with a `kid`. Consumers verify the signature, issuer `flynest-auth`, audience `flynest-api` and expiry against JWKS. Claims include `sub` for the account UUID and `role`. A customer sees their own bookings. An admin can view and act on bookings across owners. The API enforces the rule even if someone bypasses browser navigation. Internal HTTP authenticates with a separate configured token.
- **Time, money and IDs.** API timestamps are ISO 8601 UTC. Search and displayed local dates use `Asia/Dhaka`. Persist instants with `timestamptz` and money with `NUMERIC(12,2)`. API money uses a two-decimal string and `currency: "BDT"`. Monetary arithmetic uses integer poisha or decimal types. Primary entity IDs are UUIDs. A customer-facing PNR is `FN` plus four unambiguous characters. Payment and refund references use `PAY-` and `RFD-` plus ten characters.
- **Correlation.** Accept a valid `X-Request-ID` UUID or generate one. Propagate it in upstream HTTP and event envelopes and return it with `X-Service-Version`. The frontend creates a UUID per call. The correlation ID connects a browser error with a service log and subsequent worker activity.
- **Failures.** APIs send `application/problem+json` with `type`, `title`, `status`, `detail`, `instance` and `request_id`. Validation may add field-level `errors`. Problem names are under `https://flynest.example/problems/`. The shared vocabulary is `validation-error` (400), `unauthorized` and `invalid-credentials` (401), `payment-declined` (402), `forbidden` (403), `not-found` (404), `conflict`, `sold-out`, `flight-not-bookable`, `hold-expired` and `email-taken` (409), `idempotency-key-mismatch` (422), `rate-limited` (429), `fault-injected` and `internal-error` (500), and `upstream-unavailable` (503).
- **Privacy.** Log JSON with timestamp, level, service, version, request ID and message. For HTTP use method, route template, status and duration. Keep credentials, Authorization headers, PAN, CVC, personal names, email, phone, birth dates and request bodies out of logs. Use synthetic identities and published test cards for local checks.

## Service internals

### Accounts and tokens

At startup auth validates its environment, loads an RSA 2048-bit private key, connects to PostgreSQL, creates the configured admin if missing, then listens. Stored emails are lowercase with case-insensitive uniqueness. Passwords are 8–72 characters with at least a letter and a digit. The service uses bcryptjs, with a tagged SHA-256 prehash for valid UTF-8 passwords exceeding bcrypt's 72-byte input. For an unknown email, login still performs a dummy bcrypt comparison. Wrong email and wrong password get the same response. The admin seed is idempotent. Changing the seed password in the environment does not rotate an existing account's password.

Redis tracks failures for both client IP and SHA-256 of normalized email. Five failures in a 60-second window block further attempts until the relevant counter expires. A successful login clears the email counter. With Redis down, login continues and increments a bypass metric. Enable `TRUST_PROXY` only for the intended proxy path. The fault switch covers public `/api/v1/auth/*` routes. JWKS and all four operations routes remain available independently of fault injection. Auth takes no `INTERNAL_API_TOKEN`. Unit tests inject fake database and Redis clients.

### Schedules, search and inventory

Search accepts `origin`, `destination`, `date`, `passengers` (1–9), `class`, `time_of_day`, `sort`, `page` and `size`. Airports must exist and differ. The date is today through 60 days ahead in Dhaka. Sufficient inventory, flight status and minimum lead time determine eligibility. Morning is 05:00–11:59, afternoon 12:00–16:59, evening 17:00–20:59, and night the remaining hours. Results sort by departure or price. Redis caches the **unfiltered** route/day result under `search:v1:{origin}:{destination}:{date}` for 30 seconds by default. Filters run per request. `X-Cache` reports `HIT`, `MISS` or `BYPASS`. Detail reads and seat reservations consult PostgreSQL directly.

The seed generates 42 flights per day for 45 days (1,890 flights on the first empty run). Counts below are **per direction per day** on routes to/from Dhaka (DAC). Re-running on an existing date range skips existing departures. Rerun the seed for a new date window if an old demo has run out of future departures.

| Destination | Daily per direction | Duration | Base economy fare, BDT | Aircraft |
| --- | ---: | ---: | ---: | --- |
| CGP · Chattogram | 6 | 55 min | 3,800.00 | Boeing 737-800 |
| CXB · Cox’s Bazar | 5 | 65 min | 5,200.00 | Boeing 737-800 |
| ZYL · Sylhet | 4 | 50 min | 3,900.00 | ATR 72-600 |
| JSR · Jashore | 3 | 45 min | 3,500.00 | ATR 72-600 |
| SPD · Saidpur | 3 | 60 min | 4,200.00 | ATR 72-600 |

The jet has 152 economy and 12 business seats. Business fares use 2.2 times the base economy fare. The ATR has 72 economy seats. Admin creation derives arrival from route duration and initializes `seats_left` from capacity. Scheduled and delayed flights can move between those states or depart, and cancellation follows the service's transition rules. Fare edits affect future quotes. A hold locks the flight, conditionally decrements `seats_left` and inserts a unique record per booking in one transaction.

### Booking orchestration, payments and retries

Booking serializes creation for a user and key with a database advisory lock. It generates a UUID and PNR, reserves seats in flight, then stores the original fare, itinerary and passengers. Repeat creation uses the stored user/key association. The payment service additionally compares a SHA-256 hash of `booking_id|amount_bdt|currency|card_last4` for payment-key replays. A changed hash gives 422. A unique index caps successful charges at one per booking. Refunds lock the payment, reject amounts above the remaining balance, and reuse an existing refund for the same key. Payment signs references with HMAC-SHA256. It retains brand and last four digits. Full card numbers and CVC are transient.

Booking uses a two-second flight HTTP timeout and three seconds for payment. Eligible safe calls retry after transport errors or 502/503/504 with 200 ms, then 600 ms backoff plus jitter. Create holds use the booking UUID, payments forward a key scoped to the booking, cancellation refunds use `refund:cancel:<booking_id>` and late-payment refunds use `refund:expired:<payment_id>`. Retrying a timed-out payment with the original key can retrieve a stored result. The expiry job can retry seat release when a terminal booking row exists. If a remote hold succeeded, local booking persistence failed and compensation also failed, `flynest_orphan_holds_total` identifies the need for an operator to reconcile the hold by booking ID.

| Published simulator number | Outcome |
| --- | --- |
| `4242 4242 4242 4242` | Approved. |
| `4000 0000 0000 0002` | Declined with `card_declined`. |
| `4000 0000 0000 9995` | Declined with `insufficient_funds`. |
| `4000 0000 0000 0259` | Delayed approval for timeout/retry checks. |

A number failing Luhn validation gets 400. A different checksum-valid number produces `unsupported_test_card`. An expired card can produce `expired_card`. The public booking API translates a recorded decline to HTTP 402 and keeps the booking held until its deadline.

### Events and mail delivery

Booking and expiry publish persistent JSON messages to the durable topic exchange `flynest.events`. Routing keys `booking.confirmed`, `booking.cancelled` and `booking.expired` correspond to the three committed transitions. The envelope carries `event_id`, `event_type`, `event_version` (1), `occurred_at`, `request_id` and `data`. AMQP uses the event UUID as `message_id` and the routing key as `type`. The snapshot contains booking/user IDs, PNR, recipient, route and departure, fare class, seats, amounts and passenger names. The worker can render mail from the event without reading other services' databases. Treat payloads as personal data.

The durable `notifications.email` queue binds `booking.*`. The worker uses manual acknowledgments and prefetch 10 by default. It obtains a database lock per booking and event type, checks previous delivery and renders both plain text and HTML. A successful send records `SENT` and acknowledges the message. The default three attempts wait one and then two seconds. On exhaustion it records `FAILED` when possible and rejects without requeue. The direct exchange `flynest.dlx` routes rejects via `notifications.email` to `notifications.dlq`. Invalid messages also follow the reject path.

Publisher confirms have bounded retries. The booking transaction can succeed while its mail event is lost during a long outage. The worker retries transient DNS, socket and AMQP connection failures every two seconds, redeclares topology and reapplies prefetch after reconnect. Stored delivery records suppress duplicates on redelivery. SMTP acceptance and the PostgreSQL commit are separate operations, so a process crash between them can cause a duplicate email. See [live recovery steps](tests/smoke/README.md).

### Web and synthetic traffic

The React client keeps the bearer session in memory and `sessionStorage` for the tab. On a protected-call 401 it clears the session and redirects to login with a return path. A submission hashes the body to keep an idempotency key stable for unchanged input. The booking API version is read from response headers for display. The nginx image serves static assets, applies security headers, returns its own `/healthz` and can inject same-origin public API proxy locations. Direct Vite development serves the frontend. Use the Compose nginx entry point for the included full-stack routing.

The generator registers/reuses 50 synthetic accounts by default, logs in and calls the public API only. The configured action mix is 70% search, 18% book/pay, 4% hold/abandon, 3% cancel and 5% view trips. A cancellation action needs an eligible booking, so action totals and cancellation emails can differ. Route, date, group size, business class and card selection are weighted. The rate doubles 09:00–11:00 and 18:00–21:00 Dhaka time. A zero rate pauses new actions. Aggregate JSON minute summaries count actions and errors. The acceptance runner uses those summaries to measure a complete 30-minute window.

## Data ownership

| Database and owner | Tables | Constraints that protect a business operation |
| --- | --- | --- |
| `auth` / `auth_user` | `users` | UUID, case-insensitive unique email, permitted roles `customer/admin`, password hash and update timestamp. |
| `flights` / `flight_user` | `airports`, `routes`, `flights`, `fare_classes`, `seat_holds` | Route connects two airports. Flight number and departure identify a scheduled instance. One fare per flight/class, bounded inventory, one hold per booking. Holds move `ACTIVE → RELEASED`. |
| `bookings` / `booking_user` | `bookings`, `passengers` | Unique PNR and user/creation key, ordered passengers, immutable purchase snapshot, hold deadline, lifecycle timestamps, payment/refund references and seat-release flag. |
| `payments` / `payment_user` | `payments`, `refunds` | Unique idempotency keys and references. One successful payment per booking. Track `APPROVED`, `DECLINED`, `PARTIALLY_REFUNDED` and `REFUNDED` and cumulative refunded amount. |
| `notifications` / `notification_user` | `notifications` | Unique event ID and successful send per booking/type, stored delivery state and attempts. Types `BOOKING_CONFIRMED`, `BOOKING_CANCELLED` and `BOOKING_EXPIRED`. |

The PostgreSQL init script creates the owners and databases on a fresh volume. Service migrations create the application tables, keys, indexes, checks and triggers. Cross-service identifiers are carried as values across HTTP or events. Each service owns its schema and SQL. Make schema changes with a new numbered up/down migration, preserve applied migrations, and verify forward and reverse on a disposable database. See schema definitions §4 and the migration links in the file index.

## Configuration

The root example supplies Compose interpolation values. Compose defines the specific environment passed into each container. A service's `.env.example` lists variables consumed when running that component directly. Adding a host variable to the root file takes effect for a container only if the Compose definition forwards it. Frontend `VITE_*` settings are public build-time inputs. Keep secrets out of them.

| Scope | Variables | Behavior and defaults |
| --- | --- | --- |
| Compose infrastructure | `POSTGRES_PASSWORD`, `AUTH_DB_PASSWORD`, `FLIGHT_DB_PASSWORD`, `BOOKING_DB_PASSWORD`, `PAYMENT_DB_PASSWORD`, `NOTIFICATION_DB_PASSWORD`, `RABBITMQ_USER`, `RABBITMQ_PASSWORD` | Initialize local dependencies and construct service-specific connection URLs. Existing PostgreSQL volumes retain their previously initialized roles. |
| Common backend settings | `SERVICE_NAME`, `PORT`, `APP_VERSION`, `GIT_COMMIT`, `BUILD_TIME`, `LOG_LEVEL`, `DATABASE_URL` | Service identity, listen address port, build metadata, log verbosity and own DB. Default build metadata in Compose is `0.1.0`, `local` and `1970-01-01T00:00:00Z`. |
| Fault and drain behavior | `FAULT_ERROR_RATE`, `SHUTDOWN_DELAY_SECONDS` | Fault probability 0–1 on eligible public/admin routes, default 0. Default drain delay five seconds. Compose supplies literal defaults for these settings. Worker operations, JWKS and internal routes remain exempt. |
| Auth startup | `DATABASE_URL`, `JWT_KEY_ID`, `JWT_PRIVATE_KEY` or `JWT_PRIVATE_KEY_FILE`, `ADMIN_EMAIL`, `ADMIN_PASSWORD` | Required for standalone startup. Inline PEM has priority if set. RSA must be 2048 bits with exponent 65537. Configuration errors identify the missing or invalid setting. Compose sets its own local key ID. |
| Auth behavior | `JWT_TTL_SECONDS`, `BCRYPT_COST`, `ADMIN_FULL_NAME`, `TRUST_PROXY`, `REDIS_URL` | 3600-second access token, bcrypt cost 12, default seed name FlyNest Operations. Standalone proxy trust defaults false, Compose sets true. Redis is optional for login, though Compose waits for it at initial auth startup. |
| Flight | `INTERNAL_API_TOKEN`, `AUTH_JWKS_URL`, `JWT_ISSUER`, `JWT_AUDIENCE`, `REDIS_URL`, `SEARCH_CACHE_TTL_SECONDS`, `MIN_HOURS_BEFORE_DEPARTURE` | Validates admin and internal callers. Default cache TTL 30 seconds, booking cutoff two hours. Search bypasses unavailable Redis. |
| Booking and expiry | `INTERNAL_API_TOKEN`, `AUTH_JWKS_URL`, `JWT_ISSUER`, `JWT_AUDIENCE`, `FLIGHT_SERVICE_URL`, `PAYMENT_SERVICE_URL`, `RABBITMQ_URL` | Call internal providers, validate customer identity and publish events. Issuer/audience defaults match auth. |
| Booking policy | `HOLD_DURATION_SECONDS`, `REFUND_CUTOFF_HOURS`, `CANCELLATION_FEE_BDT`, `EXPIRY_BATCH_SIZE`, `EXPIRY_LOOP_INTERVAL_SECONDS` | Defaults 900 seconds, 24 hours, 500.00 BDT and 200 rows. Standalone expiry interval 0 runs one pass. Compose sets 60 seconds for the recurring job. |
| Payment | `INTERNAL_API_TOKEN`, `PAYMENT_GATEWAY_KEY`, `SLOW_CARD_DELAY_MS` | Internal caller authentication, HMAC signing key, default simulated delay 5000 ms. |
| Notifications | `RABBITMQ_URL`, `SMTP_HOST`, `SMTP_PORT`, `MAIL_FROM`, `SUPPORT_URL`, `PREFETCH_COUNT`, `MAX_ATTEMPTS` | Broker, mail destination and sender, email links, concurrency window and delivery retries. Compose SMTP uses `mailpit:1025`. |
| Browser build and nginx runtime | `VITE_API_BASE`, `VITE_APP_VERSION`, `VITE_GIT_COMMIT`, `API_PROXY_ENABLED` | Default public API base `/api/v1`. The Docker build embeds version and commit. nginx enables local proxy locations at container startup when configured true. |
| Traffic generator | `API_BASE_URL`, `GENERATOR_USERS`, `GENERATOR_PASSWORD`, `ACTIONS_PER_MINUTE`, `RANDOM_SEED` | Public API target, synthetic account count (50), required local password, nominal action rate (6) and optional reproducibility seed. |
| Host-side acceptance | `SMOKE_BASE_URL`, `SMOKE_MAILPIT_URL`, `ADMIN_EMAIL`, `ADMIN_PASSWORD` | Defaults point to the local web and inbox. Empty inbox URL skips inbox verification in the booking smoke test. Export admin credentials in the host test environment for the admin scenario. |

## Verification

### Component checks

Run each line of work from its service directory. Use Node.js 22/npm, Python 3.12 and Go 1.23 for parity with the project. For Python, create a virtual environment (`python3.12 -m venv .venv` on POSIX or `py -3.12 -m venv .venv` on Windows). Activate it or invoke its interpreter and tools directly. Supply the service's environment and migrate its database before running its standalone server.

| Directory | Install | Lint and test | Run |
| --- | --- | --- | --- |
| `apps/auth-service` | `npm ci` | `npm run lint`, `npm test`. Unit tests run with injected storage and zero external services. | `npm start` |
| `apps/flight-service` | `python -m pip install -r requirements.txt -r requirements-dev.txt` | `ruff check .`, `ruff format --check .`, `pytest -q` | `python -m app.seed --days 45` then `uvicorn app.main:app --port 8002 --no-access-log` |
| `apps/booking-service` | `go mod download` | `gofmt -l .` (expect empty output), `go vet ./...`, `go test ./...` | `go run ./cmd/api` and `go run ./cmd/hold-expiry` |
| `apps/payment-service` | `npm ci` | `npm run lint`, `npm test` | `npm start` |
| `apps/notification-service` | `python -m pip install -r requirements.txt -r requirements-dev.txt` | `ruff check .`, `ruff format --check .`, `pytest -q` | `python -m worker.main` |
| `apps/web` | `npm ci` | `npm run lint`, `npm test`, `npm run build` | `npm run dev` or the nginx image |
| `apps/data-generator` | `python -m pip install -r requirements.txt -r requirements-dev.txt` | `ruff check .` and the whole-stack traffic check below | `python generator.py` or Compose profile `generator` |

### Auth integration

From `apps/auth-service`, set `DATABASE_URL` and `REDIS_URL` to reachable **test** instances and install curl. The PostgreSQL user needs schema creation rights. Run `npm run test:integration`. The script creates an isolated schema, exercises migration up/down/up, starts the real service on loopback with an ephemeral signing key, calls all eight endpoints using curl, and drops the temporary schema on cleanup. The [auth README](apps/auth-service/README.md) includes manual curl examples. Stock Compose leaves PostgreSQL and Redis ports internal, so use a test environment with reachable addresses for a host-side runner.

### Whole-stack checks

Run from the project root with the stack seeded and reachable. Install the smoke dependencies into a Python environment. Each smoke run creates synthetic application data.

```sh
python -m pip install -r tests/smoke/requirements.txt
python tests/smoke/smoke_test.py
```

| Check | Command or procedure | What a pass establishes |
| --- | --- | --- |
| Booking and mail | `python tests/smoke/smoke_test.py` | Account, search, replayed hold, decline, successful payment, cancellation, refund, inventory and Mailpit delivery. Run twice to check repeatability. |
| Admin | `python tests/smoke/acceptance_test.py admin` | Role restrictions and admin edits on synthetic data. Export the configured `ADMIN_PASSWORD` in the shell running Python. |
| Expiry | Start a dedicated stack with `HOLD_DURATION_SECONDS=60`, then run `python tests/smoke/acceptance_test.py expiry`. | Unpaid hold expires, seats return, expiry email arrives. |
| Redis outage | On a dedicated stack stop `redis`, run `python tests/smoke/acceptance_test.py redis-down`, then restart it. | Flight search remains available with `X-Cache: BYPASS`. Auth Redis failure has separate isolated unit coverage. |
| RabbitMQ outage and recovery | Use the [outage procedure](tests/smoke/README.md) and the direct readiness probe below. Run `python tests/smoke/acceptance_test.py rabbit-down` during the outage and the complete smoke after reconnection. | Synchronous booking operations continue during the outage. Confirm that fresh confirmation and cancellation emails arrive after both AMQP clients reconnect. |
| Sustained traffic | `python tests/smoke/generator_test.py --env-file .env.example`. Add `--project flynest-check` only if that is the active Compose project. Begin with the generator stopped. | The runner starts the generator, waits for 30 minute summaries, stops it, then evaluates action counts, network errors and backend 5xx. Simulated HTTP 402 declines are expected. |

## Operations and troubleshooting

| Endpoint on each of the five backends | Interpretation |
| --- | --- |
| `GET /healthz` | 200 means the process is alive. nginx has its own separate web health endpoint. |
| `GET /readyz` | 200 ready, 503 when draining or a required dependency is unready. Auth/payment check PostgreSQL. Flight checks PostgreSQL and loaded JWKS. Booking checks PostgreSQL, JWKS and RabbitMQ. Notification checks PostgreSQL and RabbitMQ connectivity. Redis and SMTP are outside these readiness checks. |
| `GET /version` | 200 with service, version, commit and build time. Compare with the image you intended to deploy. |
| `GET /metrics` | Prometheus text. Scrapes are excluded from HTTP request counters. Route labels are templates so individual IDs do not multiply time series. |

Shared series are `http_requests_total` and `http_request_duration_seconds` plus runtime telemetry. The service-specific names below have the `flynest_` prefix (for example, `flynest_login_attempts_total`).

| Owner | Business metric suffixes |
| --- | --- |
| Auth | `login_attempts_total`, `registrations_total`, `rate_limit_bypassed_total`, `fault_injected_total` |
| Flight | `search_cache_total`, `holds_total`, `seats_held_total`, `seats_released_total`, `fault_injected_total` |
| Booking | `bookings_total`, `payments_attempts_total`, `refunds_total`, `refund_amount_bdt_total`, `events_published_total`, `upstream_request_duration_seconds`, `fault_injected_total`, `orphan_holds_total` |
| Payment | `payments_total`, `payment_decline_reasons_total`, `refunds_total`, `idempotent_replays_total`, `fault_injected_total` |
| Notification | `emails_total`, `email_send_duration_seconds`, `messages_consumed_total` |

**No email after a broker restart.** Check both AMQP connections inside the Compose network. Container startup can precede application reconnection. Use the same Compose project and environment options as at startup. Once the probe exits 0, create a **new** booking and cancellation using the smoke test. If mail still fails, inspect worker logs, queue depths, `notifications.dlq` and Mailpit. Match a request ID or event ID without logging message bodies. Previous outage events whose publish attempts expired may have no queue entry.

```sh
docker compose --env-file .env.example exec -T flight-service python -c "import httpx; urls=['http://booking-service:8003/readyz','http://notification-service:8005/readyz']; assert all(httpx.get(u).json()['checks']['rabbitmq']=='ok' for u in urls)"
python tests/smoke/smoke_test.py
```

**Stack stalls at startup.** Run `docker compose --env-file .env.example ps -a`. Inspect the first failed dependency, e.g. `docker compose --env-file .env.example logs --tail 80 migrate-auth auth-service`. The PostgreSQL probe uses TCP because its temporary initialization server accepts Unix sockets before the five databases exist. Auth configuration errors identify missing settings or an unreadable RSA key. A supplied file path must exist inside the auth container. Frontend health verifies nginx itself. To diagnose a failing API, inspect that backend's direct readiness and logs.

**Search is empty or seats appear stale.** Check airport pair, class, passenger count, local date and two-hour cutoff. Check `flight-seed` exit status and run `docker compose --env-file .env.example run --rm flight-seed` to populate the current window if needed. Read the flight detail endpoint for current inventory. A rejected hold can be correct even when a cached search showed seats.

**Shutdown.** SIGTERM makes the backends unready, drains work and closes resources. The worker finishes its current delivery and acknowledges a successful send before exiting. Inspect `/readyz` during shutdown when testing drain behavior. A failed liveness check on a stopped process and a 503 readiness result on a running process describe different conditions.

## Engineering handoff

**Recorded baseline, 2 December 2026 (Dhaka).** These are results of the documented verification runs. Use the checks above to establish the state of a new checkout. Detailed evidence and the sequence of fixes are in the [project record](docs/application-project-record.md).

| Verified area | Recorded outcome |
| --- | --- |
| Component suites | 50 unit tests passed. Auth 18, flight 9, booking 10, payment 4, notification 5, web 4. Component lint and web production build passed. |
| Real dependencies | All five service migrations passed up/down/up. All eight auth endpoints and twenty backend operations endpoints were checked. All 24 business metric entries specified for the services were observed. Repeated seeding skipped 1,890 existing flights. |
| Booking and recovery | Two consecutive smoke runs passed. Admin, hold expiry, seat release and Redis fallback passed. The notification worker stayed alive while RabbitMQ was down, became ready after reconnection, and sent both confirmation and cancellation for a new booking without a process restart. |
| Drain and fresh installs | Isolated flight, booking and payment replicas completed in-flight requests on SIGTERM. A worker finished and acknowledged an in-flight delivery. Auth drain had unit coverage. Two independent clean extractions and fresh database volumes built and passed the booking/refund/email smoke. |
| Generator | 30 complete minute summaries, 346 actions (231 searches, 70 payment flows, 14 abandoned holds, 11 cancellation actions, 20 trip views). Ten expected simulated 402 declines, zero network errors, zero backend 5xx. For generator accounts, 79 emails were recorded as sent (68 confirmations, 3 cancellations, 8 expiries), with zero failed rows during the run. |
| Run-end state | Ten health-checked containers were healthy at the end of that run. The expiry job was running and the generator had stopped. The browser journey was exercised before the final web rebuild. That rebuild passed lint, four UI tests, production build and live API smoke. |

**Accepted scope and open items**

- The implemented booking flow is one-way. The team explicitly deferred round trips and departure reminders. A future change needs contracts for the additional itinerary states or event types. Current email types are confirmation, cancellation and expiry.
- Dockerfiles, Compose and local test limits were approved for this project. Kubernetes, Terraform, cloud deployment, CI pipelines and a hosted monitoring stack are outside the delivered workspace.
- Publisher retries are finite and there is no transactional outbox. A successful booking or cancellation during a prolonged RabbitMQ outage may have no corresponding email. The recovery test establishes delivery for fresh events after publisher and consumer are ready.
- The last recorded web production audit had one high and one moderate finding involving React Router. Including development tooling, seven packages were affected (two critical, two high, three moderate). From `apps/web` run `npm audit --omit=dev` and `npm audit` for current results. Changes beyond the pinned React Router 6 or Vite 5 major versions require a specification decision.
- The team workspace ZIP contains the source, this handbook, the editable diagram and the [project record](docs/application-project-record.md). Extract the top-level `FlyNest` folder before running the setup commands. Generate a signing key for each checkout.

**How to continue work.** Start with the owning file(s) in the index and the specification section below. For a code change, plan files, HTTP statuses, SQL transitions, environment settings and tests before editing. Update the owning service's tests and run its lint plus the relevant live check. Add dated evidence, decisions, blockers and next actions to [the project record](docs/application-project-record.md). The human reviews and commits changes.

| Specification section | Subject |
| --- | --- |
| 0–3 | Project rules, global conventions, repository layout, JWT/access rules, internal calls and event contracts |
| 4 | Five database schemas and SQL invariants |
| 5–9 | Auth, flight, booking/expiry, payment and notification contracts, in that order |
| 10–11 | Web, seed data and traffic generator |
| 12–14 | Local infrastructure and startup, acceptance/definition of done, build order and contribution rules |

## Source file index

Each row links to a file in this source workspace. Paths in a service table are relative to the directory named above it. Generated dependency trees, caches, virtual environments, compiled binaries, local secret files, database volumes and distribution archives are machine-local artifacts. The index covers the source files from which those artifacts are built.

[Workspace and system tests](#workspace-documentation-and-system-tests) · [Auth](#auth-service) · [Flight](#flight-service) · [Booking and expiry](#booking-service-and-expiry-job) · [Payment](#payment-service) · [Notification](#notification-service) · [Web](#web-application) · [Generator](#traffic-generator)

### Workspace, documentation and system tests

19 files.

| File | Responsibility |
| --- | --- |
| [.editorconfig](.editorconfig) | Defines shared editor settings for indentation, line endings and whitespace. |
| [.env.example](.env.example) | Lists local demonstration infrastructure credentials and shared Compose inputs. |
| [.gitattributes](.gitattributes) | Defines checkout line endings, including executable shell script source. |
| [.gitignore](.gitignore) | Excludes machine-specific configuration, credentials, dependencies and generated output. |
| [application-handbook.md](application-handbook.md) | This handbook, with cross-service flows, onboarding, operational evidence and the file index. |
| [README.md](README.md) | Short project entry point linking scope, setup and verification. |
| [db/init/01-create-databases.sh](db/init/01-create-databases.sh) | First-volume initialization for the five PostgreSQL databases and their separate owner roles. |
| [docker-compose.yml](docker-compose.yml) | Defines the local networked stack, build arguments, service environments, dependency order, probes, ports, memory limits, jobs, generator profile and PostgreSQL volume. |
| [docs/application-architecture.drawio](docs/application-architecture.drawio) | Editable architecture diagram showing service ports, HTTP calls, messaging and data ownership. |
| [docs/application-architecture.png](docs/application-architecture.png) | Overview rendered from the first draw.io page for readers of this handbook. |
| [docs/application-project-record.md](docs/application-project-record.md) | Dated evidence and decisions, known issues and current handoff. |
| [docs/application-team-workspace.md](docs/application-team-workspace.md) | Portable onboarding, account-local signing keys, runtime prerequisites and team handoff procedure. |
| [tests/smoke/README.md](tests/smoke/README.md) | Prerequisites and operational commands for smoke, admin, expiry, dependency outages and sustained traffic. |
| [tests/smoke/acceptance_test.py](tests/smoke/acceptance_test.py) | Live admin, shortened hold expiry, Redis outage and RabbitMQ outage scenarios. |
| [tests/smoke/generator_test.py](tests/smoke/generator_test.py) | Starts a dedicated generator, waits for 30 complete minute summaries, stops it and aggregates errors from generator and backend logs. |
| [tests/smoke/requirements.txt](tests/smoke/requirements.txt) | Pinned host-side Python dependencies for end-to-end checks. |
| [tests/smoke/smoke_test.py](tests/smoke/smoke_test.py) | Runs the end-to-end customer journey with synthetic data and verifies API results, inventory, refund and Mailpit messages. |

### Auth service

Directory `apps/auth-service`. 37 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/auth-service/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/auth-service/.env.example) | Lists the service environment variables and local demonstration values. |
| [.gitignore](apps/auth-service/.gitignore) | Excludes service-local dependencies, local configuration and runtime artifacts. |
| [Dockerfile](apps/auth-service/Dockerfile) | Builds the Node 22 auth runtime and starts the Express service as a non-root user. |
| [README.md](apps/auth-service/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [eslint.config.js](apps/auth-service/eslint.config.js) | Configures ESLint rules and file scope for this application. |
| [integration/check.js](apps/auth-service/integration/check.js) | Runs a live migration up/down/up in an isolated schema and drives eight auth endpoints through curl. |
| [migrations/0001_create_users.down.sql](apps/auth-service/migrations/0001_create_users.down.sql) | Reverses the initial migration for the users table, case-insensitive email uniqueness and update trigger. |
| [migrations/0001_create_users.up.sql](apps/auth-service/migrations/0001_create_users.up.sql) | Creates the users table, case-insensitive email uniqueness and update trigger. |
| [package-lock.json](apps/auth-service/package-lock.json) | Locks the exact npm dependency tree and package integrity hashes used by npm ci. |
| [package.json](apps/auth-service/package.json) | Declares npm dependencies and the scripts for development, lint and tests. |
| [src/app.js](apps/auth-service/src/app.js) | Builds the Express application and wires injectable dependencies, middleware and routes. |
| [src/config.js](apps/auth-service/src/config.js) | Parses and validates required startup settings, defaults and optional Redis configuration. |
| [src/db.js](apps/auth-service/src/db.js) | Creates the PostgreSQL pool and supplies database startup/readiness probes. |
| [src/index.js](apps/auth-service/src/index.js) | Starts the HTTP process, checks dependencies, seeds the admin and coordinates graceful shutdown. |
| [src/keys.js](apps/auth-service/src/keys.js) | Loads inline/file RSA private keys, checks modulus and exponent and exports the public signing JWK. |
| [src/middleware/authenticate.js](apps/auth-service/src/middleware/authenticate.js) | Extracts and verifies the bearer token for protected auth routes. |
| [src/middleware/errors.js](apps/auth-service/src/middleware/errors.js) | Converts parser, routing and application failures to the API error format. |
| [src/middleware/fault.js](apps/auth-service/src/middleware/fault.js) | Injects configured failures on eligible public auth routes and records the counter. |
| [src/middleware/logging.js](apps/auth-service/src/middleware/logging.js) | Creates the structured logger and records safe HTTP request metadata. |
| [src/middleware/metrics.js](apps/auth-service/src/middleware/metrics.js) | Creates an isolated Prometheus registry with runtime, HTTP and auth business metrics. |
| [src/middleware/requestId.js](apps/auth-service/src/middleware/requestId.js) | Validates incoming correlation IDs and assigns response identification headers. |
| [src/problems.js](apps/auth-service/src/problems.js) | Defines auth problem types and shared Express route/error response helpers. |
| [src/redis.js](apps/auth-service/src/redis.js) | Creates the lazy Redis client with bounded connectivity behavior. |
| [src/routes/auth.js](apps/auth-service/src/routes/auth.js) | Validates account requests and implements register, login and authenticated profile. |
| [src/routes/jwks.js](apps/auth-service/src/routes/jwks.js) | Serves the public JWK set with its cache header. |
| [src/routes/ops.js](apps/auth-service/src/routes/ops.js) | Implements auth liveness, PostgreSQL readiness, build version and metrics. |
| [src/services/adminSeed.js](apps/auth-service/src/services/adminSeed.js) | Creates the configured admin on startup if the account is absent. |
| [src/services/passwords.js](apps/auth-service/src/services/passwords.js) | Hashes and verifies passwords with bcryptjs, including the multi-byte input path. |
| [src/services/rateLimit.js](apps/auth-service/src/services/rateLimit.js) | Counts failed logins by IP and hashed email and handles Redis fallback. |
| [src/services/users.js](apps/auth-service/src/services/users.js) | Parameterized user lookup, insertion and profile projection. |
| [src/tokens.js](apps/auth-service/src/tokens.js) | Issues RS256 access tokens and validates claims, signature and key ID. |
| [test/auth.test.js](apps/auth-service/test/auth.test.js) | Account validation, registration, login, profile, bearer tokens and signing-key coverage. |
| [test/fixtures.js](apps/auth-service/test/fixtures.js) | Injectable in-memory PostgreSQL/Redis substitutes and shared auth test setup. |
| [test/ops.test.js](apps/auth-service/test/ops.test.js) | Operations responses, request correlation, safe logging, metrics and fault-route exemptions. |
| [test/rateLimit.test.js](apps/auth-service/test/rateLimit.test.js) | Login counter windows, Redis failures, proxy/IP handling and bypass behavior. |
| [test/startup.test.js](apps/auth-service/test/startup.test.js) | Required config and keys, dependency startup, admin seeding and shutdown behavior. |

### Flight service

Directory `apps/flight-service`. 29 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/flight-service/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/flight-service/.env.example) | Lists the service environment variables and local demonstration values. |
| [Dockerfile](apps/flight-service/Dockerfile) | Builds the Python 3.12 inventory image and starts Uvicorn. Compose reuses it for the one-shot seed. |
| [Makefile](apps/flight-service/Makefile) | Provides shortcuts for component lint and unit-test commands. |
| [README.md](apps/flight-service/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [app/__init__.py](apps/flight-service/app/__init__.py) | Declares the app Python package. |
| [app/cache.py](apps/flight-service/app/cache.py) | Loads or stores route/day results in Redis and falls back to the supplied database reader. |
| [app/config.py](apps/flight-service/app/config.py) | Reads database, token, JWKS, cache, search and fault settings. |
| [app/db.py](apps/flight-service/app/db.py) | Builds the SQLAlchemy engine and configures database connection behavior. |
| [app/logging_setup.py](apps/flight-service/app/logging_setup.py) | Produces structured service logs and request context. |
| [app/main.py](apps/flight-service/app/main.py) | Assembles FastAPI routers, middleware, error mapping, operations endpoints and application lifespan. |
| [app/metrics.py](apps/flight-service/app/metrics.py) | Defines flight HTTP, cache, hold, seat and fault metrics. |
| [app/problems.py](apps/flight-service/app/problems.py) | Maps flight validation and domain failures to problem-details responses. |
| [app/repositories/__init__.py](apps/flight-service/app/repositories/__init__.py) | Declares the app.repositories Python package. |
| [app/repositories/flights.py](apps/flight-service/app/repositories/flights.py) | Loads flight and fare records, builds detail objects and filters, sorts and pages results. |
| [app/repositories/holds.py](apps/flight-service/app/repositories/holds.py) | Reserves and releases inventory using guarded updates and replay-safe transactions. |
| [app/routers/__init__.py](apps/flight-service/app/routers/__init__.py) | Declares the app.routers Python package. |
| [app/routers/admin.py](apps/flight-service/app/routers/admin.py) | Implements authorized schedule listing, flight creation and status/time/fare edits. |
| [app/routers/internal.py](apps/flight-service/app/routers/internal.py) | Authenticates internal callers and exposes inventory details, holds and releases. |
| [app/routers/public.py](apps/flight-service/app/routers/public.py) | Serves airports, route/date search and public flight detail. |
| [app/schemas.py](apps/flight-service/app/schemas.py) | Defines fare classes and request validation models for flight, hold and admin operations. |
| [app/security.py](apps/flight-service/app/security.py) | Refreshes cached public keys, validates admin tokens and verifies internal credentials. |
| [app/seed.py](apps/flight-service/app/seed.py) | Defines airports, routes, schedule, aircraft and fares and seeds a selectable number of days idempotently. |
| [migrations/0001_create_schema.down.sql](apps/flight-service/migrations/0001_create_schema.down.sql) | Reverses the initial migration for the airport, route, flight, fare and seat-hold tables and their constraints. |
| [migrations/0001_create_schema.up.sql](apps/flight-service/migrations/0001_create_schema.up.sql) | Creates the airport, route, flight, fare and seat-hold tables and their constraints. |
| [pyproject.toml](apps/flight-service/pyproject.toml) | Configures Python tooling, including Ruff, for the service. |
| [requirements-dev.txt](apps/flight-service/requirements-dev.txt) | Pins Python developer tools for the component. |
| [requirements.txt](apps/flight-service/requirements.txt) | Pins Python runtime dependencies installed by the service image. |
| [tests/test_flights.py](apps/flight-service/tests/test_flights.py) | Exercises flight filtering, search/cache behavior, auth, inventory and flight operations. |

### Booking service and expiry job

Directory `apps/booking-service`. 25 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/booking-service/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/booking-service/.env.example) | Lists the service environment variables and local demonstration values. |
| [Dockerfile](apps/booking-service/Dockerfile) | Compiles both Go executables and packages the API and expiry binaries into the runtime image. |
| [Makefile](apps/booking-service/Makefile) | Provides gofmt/go vet lint and Go unit-test targets. |
| [README.md](apps/booking-service/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [cmd/api/main.go](apps/booking-service/cmd/api/main.go) | API process entry point, wires dependencies, handles healthcheck mode, signals and HTTP shutdown. |
| [cmd/hold-expiry/main.go](apps/booking-service/cmd/hold-expiry/main.go) | Entry point for one-shot or recurring expiry and seat-release reconciliation. |
| [go.mod](apps/booking-service/go.mod) | Go module identity, language version and dependency requirements. |
| [go.sum](apps/booking-service/go.sum) | Checksums for downloaded Go modules. |
| [internal/auth/jwks.go](apps/booking-service/internal/auth/jwks.go) | Loads/caches signing keys and verifies RS256 access tokens and required claims. |
| [internal/booking/model.go](apps/booking-service/internal/booking/model.go) | Booking and passenger structures, validation, PNR generation, exact money and state/refund rules. |
| [internal/booking/model_test.go](apps/booking-service/internal/booking/model_test.go) | Checks refund thresholds, permitted booking transitions and the generated PNR format. |
| [internal/booking/service.go](apps/booking-service/internal/booking/service.go) | Coordinates holds, payment, refunds, conditional state changes, event publication, expiry and seat reconciliation. |
| [internal/booking/service_test.go](apps/booking-service/internal/booking/service_test.go) | Exercises booking orchestration with test dependencies, including failure and replay paths. |
| [internal/booking/store.go](apps/booking-service/internal/booking/store.go) | Reads booking rows and passengers, formats stored snapshots, filters and pages lists. |
| [internal/clients/clients.go](apps/booking-service/internal/clients/clients.go) | Authenticated HTTP calls to inventory/payment with correlation, timeouts, retries and problem mapping. |
| [internal/clients/clients_test.go](apps/booking-service/internal/clients/clients_test.go) | Checks retry eligibility and upstream response/error handling. |
| [internal/config/config.go](apps/booking-service/internal/config/config.go) | Reads and validates service URLs, tokens, durations, fee, batch and expiry loop configuration. |
| [internal/events/publisher.go](apps/booking-service/internal/events/publisher.go) | Declares AMQP topology, tracks broker readiness and publishes persistent events with bounded confirms/retries. |
| [internal/handlers/handlers.go](apps/booking-service/internal/handlers/handlers.go) | Registers customer, admin and operations routes, validates authentication, handles request IDs, logs, metrics and faults. |
| [internal/handlers/handlers_test.go](apps/booking-service/internal/handlers/handlers_test.go) | Exercises the operations endpoints and the public-route fault boundary. |
| [internal/httpx/http.go](apps/booking-service/internal/httpx/http.go) | Shared HTTP helpers for IDs, JSON, validation and problem-details responses. |
| [internal/metrics/metrics.go](apps/booking-service/internal/metrics/metrics.go) | Registers booking, upstream latency, orphan hold, refund, event and HTTP metrics. |
| [migrations/0001_create_schema.down.sql](apps/booking-service/migrations/0001_create_schema.down.sql) | Reverses the initial migration for the booking snapshots, passenger records and their lookup and integrity constraints. |
| [migrations/0001_create_schema.up.sql](apps/booking-service/migrations/0001_create_schema.up.sql) | Creates the booking snapshots, passenger records and their lookup and integrity constraints. |

### Payment service

Directory `apps/payment-service`. 24 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/payment-service/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/payment-service/.env.example) | Lists the service environment variables and local demonstration values. |
| [.gitignore](apps/payment-service/.gitignore) | Excludes service-local dependencies, local configuration and runtime artifacts. |
| [Dockerfile](apps/payment-service/Dockerfile) | Builds the Node 22 internal payment runtime with production dependencies. |
| [README.md](apps/payment-service/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [eslint.config.js](apps/payment-service/eslint.config.js) | Configures ESLint rules and file scope for this application. |
| [migrations/0001_create_schema.down.sql](apps/payment-service/migrations/0001_create_schema.down.sql) | Reverses the initial migration for the payment and refund ledgers, replay indexes and charge constraints. |
| [migrations/0001_create_schema.up.sql](apps/payment-service/migrations/0001_create_schema.up.sql) | Creates the payment and refund ledgers, replay indexes and charge constraints. |
| [package-lock.json](apps/payment-service/package-lock.json) | Locks the exact npm dependency tree and package integrity hashes used by npm ci. |
| [package.json](apps/payment-service/package.json) | Declares npm dependencies and the scripts for development, lint and tests. |
| [src/app.js](apps/payment-service/src/app.js) | Assembles the internal Express API with injected storage, middleware and operations routes. |
| [src/cards.js](apps/payment-service/src/cards.js) | Validates simulator card input, performs Luhn checks and determines test-card outcomes. |
| [src/config.js](apps/payment-service/src/config.js) | Validates gateway environment, signing key, internal token and timing settings. |
| [src/db.js](apps/payment-service/src/db.js) | Constructs the payment PostgreSQL pool and database checks. |
| [src/index.js](apps/payment-service/src/index.js) | Starts the gateway, checks storage and handles graceful shutdown. |
| [src/middleware/errors.js](apps/payment-service/src/middleware/errors.js) | Maps payment API failures and malformed requests to problem responses. |
| [src/middleware/logging.js](apps/payment-service/src/middleware/logging.js) | Structured request logging with sensitive payment data excluded. |
| [src/middleware/metrics.js](apps/payment-service/src/middleware/metrics.js) | Registers payment/refund, idempotency, HTTP, runtime and fault counters. |
| [src/middleware/requestId.js](apps/payment-service/src/middleware/requestId.js) | Validates or creates a correlation ID and supplies response headers. |
| [src/problems.js](apps/payment-service/src/problems.js) | Defines gateway problem types and helpers for asynchronous Express handlers. |
| [src/routes/ops.js](apps/payment-service/src/routes/ops.js) | Liveness, database readiness, version and Prometheus endpoints. |
| [src/routes/payments.js](apps/payment-service/src/routes/payments.js) | Checks internal credentials and payloads, signs payment references and exposes payment, lookup and refund routes. |
| [src/store.js](apps/payment-service/src/store.js) | Runs PostgreSQL charge/replay and refund transactions and persists references, signatures and balances. |
| [test/payments.test.js](apps/payment-service/test/payments.test.js) | Exercises test cards, validation, idempotency, refund rules and safe handling of card data. |

### Notification service

Directory `apps/notification-service`. 26 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/notification-service/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/notification-service/.env.example) | Lists the service environment variables and local demonstration values. |
| [Dockerfile](apps/notification-service/Dockerfile) | Builds the Python 3.12 AMQP worker and operations server. |
| [Makefile](apps/notification-service/Makefile) | Provides shortcuts for component lint and unit-test commands. |
| [README.md](apps/notification-service/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [migrations/0001_create_schema.down.sql](apps/notification-service/migrations/0001_create_schema.down.sql) | Reverses the initial migration for the notification delivery log, uniqueness and lookup indexes. |
| [migrations/0001_create_schema.up.sql](apps/notification-service/migrations/0001_create_schema.up.sql) | Creates the notification delivery log, uniqueness and lookup indexes. |
| [pyproject.toml](apps/notification-service/pyproject.toml) | Configures Python tooling, including Ruff, for the service. |
| [requirements-dev.txt](apps/notification-service/requirements-dev.txt) | Pins Python developer tools for the component. |
| [requirements.txt](apps/notification-service/requirements.txt) | Pins Python runtime dependencies installed by the service image. |
| [tests/test_reconnect.py](apps/notification-service/tests/test_reconnect.py) | Simulates a dropped broker connection, cleanup/DNS failures, rebinding and successful delivery after reconnect. |
| [tests/test_worker.py](apps/notification-service/tests/test_worker.py) | Checks message processing, duplicate handling, rendering, retry and dead-letter behavior. |
| [worker/__init__.py](apps/notification-service/worker/__init__.py) | Declares the worker Python package. |
| [worker/config.py](apps/notification-service/worker/config.py) | Loads database, broker, SMTP, rendering, prefetch and retry settings. |
| [worker/consumer.py](apps/notification-service/worker/consumer.py) | Declares exchanges, bindings and queues, validates events, deduplicates, retries and chooses ack/reject outcomes. |
| [worker/db.py](apps/notification-service/worker/db.py) | PostgreSQL pool, duplicate lookup, and successful/failed delivery persistence. |
| [worker/logging_setup.py](apps/notification-service/worker/logging_setup.py) | Produces structured worker logs with service, version and request ID. |
| [worker/mailer.py](apps/notification-service/worker/mailer.py) | Maps event types to templates, renders multipart messages and sends them over SMTP. |
| [worker/main.py](apps/notification-service/worker/main.py) | Runs the operations server and AMQP consumer, handles disconnects, readiness, acknowledgments and graceful shutdown. |
| [worker/metrics.py](apps/notification-service/worker/metrics.py) | HTTP metrics, consumed event counts, email outcomes and send duration. |
| [worker/templates/booking_cancelled.html](apps/notification-service/worker/templates/booking_cancelled.html) | HTML part of the booking cancellation and refund email. |
| [worker/templates/booking_cancelled.txt](apps/notification-service/worker/templates/booking_cancelled.txt) | Plain-text part of the booking cancellation and refund email. |
| [worker/templates/booking_confirmed.html](apps/notification-service/worker/templates/booking_confirmed.html) | HTML part of the booking confirmation email. |
| [worker/templates/booking_confirmed.txt](apps/notification-service/worker/templates/booking_confirmed.txt) | Plain-text part of the booking confirmation email. |
| [worker/templates/booking_expired.html](apps/notification-service/worker/templates/booking_expired.html) | HTML part of the booking hold-expiry email. |
| [worker/templates/booking_expired.txt](apps/notification-service/worker/templates/booking_expired.txt) | Plain-text part of the booking hold-expiry email. |

### Web application

Directory `apps/web`. 28 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/web/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/web/.env.example) | Lists the service environment variables and local demonstration values. |
| [.prettierignore](apps/web/.prettierignore) | Excludes generated or unsuitable files from web formatting checks. |
| [Dockerfile](apps/web/Dockerfile) | Builds the static bundle with Node and copies it into the unprivileged nginx runtime. |
| [README.md](apps/web/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [eslint.config.js](apps/web/eslint.config.js) | Configures ESLint rules and file scope for this application. |
| [index.html](apps/web/index.html) | HTML entry document for the React single-page application. |
| [nginx/15-local-proxy.envsh](apps/web/nginx/15-local-proxy.envsh) | Injects the three permitted public API proxy route groups when enabled. |
| [nginx/default.conf.template](apps/web/nginx/default.conf.template) | Serves the SPA, caching and security headers, health response and runtime proxy locations. |
| [package-lock.json](apps/web/package-lock.json) | Locks the exact npm dependency tree and package integrity hashes used by npm ci. |
| [package.json](apps/web/package.json) | Declares npm dependencies and the scripts for development, lint and tests. |
| [postcss.config.js](apps/web/postcss.config.js) | Configures the CSS build pipeline with Tailwind and Autoprefixer. |
| [src/App.tsx](apps/web/src/App.tsx) | Defines routes, session-aware guards, navigation, footer version and fallback page. |
| [src/api/client.ts](apps/web/src/api/client.ts) | Wraps fetch, session storage, problem handling, request IDs, booking version and stable submission keys. |
| [src/api/types.ts](apps/web/src/api/types.ts) | Shared frontend types for API/session data and problem responses. |
| [src/components/UI.tsx](apps/web/src/components/UI.tsx) | Shared fetch/error, field feedback, spinner, countdown, flight-card and paging components. |
| [src/main.tsx](apps/web/src/main.tsx) | Mounts the React application in StrictMode and imports the global stylesheet. |
| [src/pages/Accounts.tsx](apps/web/src/pages/Accounts.tsx) | Login and registration forms and post-login navigation. |
| [src/pages/Admin.tsx](apps/web/src/pages/Admin.tsx) | Flight and booking administration screens and editing controls. |
| [src/pages/Booking.tsx](apps/web/src/pages/Booking.tsx) | Passenger collection, held-booking countdown/payment, trip list, detail and cancellation flows. |
| [src/pages/Search.tsx](apps/web/src/pages/Search.tsx) | Airport search form, filtered flight results and flight/fare details. |
| [src/styles.css](apps/web/src/styles.css) | Global styling, layout, reusable component rules and responsive behavior. |
| [src/utils/format.ts](apps/web/src/utils/format.ts) | Formats BDT using integer poisha and renders dates and times in Asia/Dhaka. |
| [src/web.test.tsx](apps/web/src/web.test.tsx) | Checks BDT and Dhaka display, hold countdown, submission-key reuse and expired-session redirects. |
| [tailwind.config.js](apps/web/tailwind.config.js) | Defines Tailwind content discovery and theme configuration. |
| [tsconfig.json](apps/web/tsconfig.json) | Strict TypeScript compiler and project options. |
| [vite.config.ts](apps/web/vite.config.ts) | Configures the Vite frontend build and React plugin. |
| [vitest.config.ts](apps/web/vitest.config.ts) | Configures the frontend test runner and simulated browser environment. |

### Traffic generator

Directory `apps/data-generator`. 9 files.

| File | Responsibility |
| --- | --- |
| [.dockerignore](apps/data-generator/.dockerignore) | Filters local dependencies, build products and private files from the service Docker build context. |
| [.env.example](apps/data-generator/.env.example) | Lists the service environment variables and local demonstration values. |
| [Dockerfile](apps/data-generator/Dockerfile) | Builds the Python traffic generator image used by the optional Compose profile. |
| [Makefile](apps/data-generator/Makefile) | Provides lint and run targets for the generator. |
| [README.md](apps/data-generator/README.md) | Service-specific setup, configuration, run and verification instructions. |
| [generator.py](apps/data-generator/generator.py) | Creates synthetic accounts, signs in, schedules weighted actions against the public API and emits per-minute traffic summaries. |
| [pyproject.toml](apps/data-generator/pyproject.toml) | Configures Python tooling, including Ruff, for the service. |
| [requirements-dev.txt](apps/data-generator/requirements-dev.txt) | Pins Python developer tools for the component. |
| [requirements.txt](apps/data-generator/requirements.txt) | Pins Python runtime dependencies installed by the service image. |
