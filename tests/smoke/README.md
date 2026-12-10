# End-to-end booking smoke test

The booking smoke test races two requests for the same pair of numbered seats. It verifies one winner, idempotent replay, passenger order, occupied seats after payment, and the same seats becoming available after cancellation. The expiry scenario uses automatic assignment and checks the assigned number returns to the map.

Run `python tests/smoke/acceptance_test.py expiry` on a stack started with `HOLD_DURATION_SECONDS=60`. It verifies expiry, restored inventory and the expiry email. Run the `admin` scenario with the configured `ADMIN_PASSWORD` to exercise role enforcement and admin changes on a synthetic flight.

Run outage checks from the root on an isolated test stack. These scenarios use the same API and Mailpit URL variables as the smoke test. The following POSIX shell commands restore the dependencies on exit.

```sh
dc() { docker compose --env-file .env.example "$@"; }
(
  set -e
  trap 'dc start redis' EXIT
  dc stop redis
  python tests/smoke/acceptance_test.py redis-down
)
(
  set -e
  trap 'dc start rabbitmq' EXIT
  dc stop rabbitmq
  python tests/smoke/acceptance_test.py rabbit-down
  sleep 60
)
```

Before sending the recovery booking, verify that both the publisher and consumer have reconnected. Compose health status can retain its earlier value for multiple health-check intervals. Run the following from the root with the same Compose project and environment options you used at startup. Repeat until it exits successfully.

```sh
docker compose --env-file .env.example exec -T flight-service python -c "import httpx; urls=['http://booking-service:8003/readyz','http://notification-service:8005/readyz']; assert all(httpx.get(url).json()['checks']['rabbitmq']=='ok' for url in urls)"
python tests/smoke/smoke_test.py
```

Run `python tests/smoke/generator_test.py` from the root of a healthy Compose stack with its generator stopped. Pass `--project NAME` and `--env-file PATH` if you started Compose with those options. The test starts the generator, waits for 30 complete minute summaries, stops its traffic, and counts network errors and HTTP 5xx responses. Run it in the same shell environment as your Docker CLI. Simulated card declines appear as expected HTTP 402 responses.

Install `pip install -r tests/smoke/requirements.txt` and run `python tests/smoke/smoke_test.py` against a seeded stack. `SMOKE_BASE_URL` defaults to http://localhost:8080 and `SMOKE_MAILPIT_URL` defaults to http://localhost:8025. Set the latter to an empty string to skip inbox checks in clusters. `SMOKE_VERIFY_TLS=false` skips the certificate check, only for PROD's self-signed certificate. Each run creates a unique test customer.
