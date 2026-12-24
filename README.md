# FlyNest

FlyNest is a flight-booking application for domestic flights in Bangladesh, with the platform that builds, releases, monitors and protects
it. Customers search flights, choose seats, pay with a simulated payment, and receive an e-ticket by email.

![FlyNest architecture](docs/architecture/architecture-v2.png)

## Platform

| Area | Implementation |
| --- | --- |
| Environments | DEV on a laptop VM, PROD on one AWS server. Both run Kubernetes (k3s) and are built from code |
| Release | Jenkins tests, scans, signs and publishes the images. Argo CD deploys them. PROD requires an approval |
| Monitoring | Prometheus, Grafana, alert emails, and CloudWatch alarms outside the server |
| Data | Backups every 4 hours while PROD runs, and a daily business report in Databricks |

## Documents

| Question | Document |
| --- | --- |
| What does the current release contain? | [Release Declaration](docs/09-release-declaration.md) |
| How is the platform operated, repaired and rebuilt? | [Operations Runbook](docs/06-runbook.md) |
| How is the platform designed? | [Technical Specification](docs/04-technical-specification.md), [decision records](docs/adr/README.md) |
| How is it recovered after a failure? | [Recovery Plan and Test Report](docs/07-recovery.md) |
| What does it cost? | [Cost Report](docs/08-cost-report.md) |
| What was required and planned? | [Business Requirements](docs/01-brd.md), [Work Breakdown Structure](docs/02-wbs.md), [Project Plan](docs/03-project-plan.md) |
| Which third-party components are used? | [Sources](docs/sources.md) |
| How does the application work? | [Application handbook](application-handbook.md) |

## Repository

| Folder | Content |
| --- | --- |
| [apps/](apps/) | Website, services and data generator |
| [infra/](infra/) | Terraform (AWS), Vagrant (laptop VMs), Jenkins and Grafana |
| [deploy/](deploy/) | Kubernetes configuration of DEV and PROD, read by Argo CD |
| [data/](data/) | Databricks pipeline and dashboard |
| [scripts/](scripts/) | Setup, rebuild, release and restore scripts |
| [tests/](tests/) | Smoke test and load tests |
| [docs/](docs/) | Documents |

## Local stack

The application can also run without Kubernetes, with Docker Compose. The [team setup guide](docs/application-team-workspace.md) describes
the setup on Windows, macOS and Linux.

Install Docker Engine with Compose, OpenSSL, and Python 3.12 for the external smoke test. Commands below run from the repository root in a POSIX shell. Supply local-only credentials through the environment or a private environment file. The checked-in example contains demonstration values. Local Compose limits range from 64 MiB for migration containers to 384 MiB for PostgreSQL and RabbitMQ.

```sh
mkdir -p secrets
test -f secrets/jwt-private.pem || (umask 077 && openssl genrsa -out secrets/jwt-private.pem 2048)
export JWT_PRIVATE_KEY="$(cat secrets/jwt-private.pem)"
docker compose --env-file .env.example up --build -d
docker compose --env-file .env.example ps -a
python -m pip install -r tests/smoke/requirements.txt
python tests/smoke/smoke_test.py
python tests/smoke/smoke_test.py
```

Open [the app](http://localhost:8080), [the Mailpit inbox](http://localhost:8025) or [RabbitMQ management](http://localhost:15672). One-off migration and seed containers exit successfully after setup. The seed creates six airports, ten routes and 42 flights per day for 45 Dhaka calendar days. Sign in with the configured admin email and password to manage flights and bookings.

```sh
curl -i http://localhost:8080/healthz
curl -i http://localhost:8080/api/v1/airports
docker compose --env-file .env.example --profile generator up -d data-generator
docker compose --env-file .env.example logs -f data-generator
docker compose --env-file .env.example down
```

The traffic generator uses the public API. Stop it before smoke testing so seat-inventory assertions are deterministic. For expiry testing, set `HOLD_DURATION_SECONDS=60` when starting the stack. Real-time email delivery needs RabbitMQ, notification-service and Mailpit. PostgreSQL data persists when the stack stops.

## Components

| Component | Directory | How to verify |
| --- | --- | --- |
| Accounts and signing keys | apps/auth-service | npm ci, npm run lint, npm test; live checks with npm run test:integration |
| Airport catalogue and inventory | apps/flight-service | pip install -r requirements.txt -r requirements-dev.txt, ruff check ., ruff format --check ., pytest -q |
| Booking API and expiry job | apps/booking-service | go mod download, gofmt -l ., go vet ./..., go test ./... |
| Test payments and refunds | apps/payment-service | npm ci, npm run lint, npm test |
| Email worker | apps/notification-service | same checks as flight-service |
| Web | apps/web | npm ci, npm run lint, npm test, npm run build |
| Generator | apps/data-generator | pip install -r requirements.txt -r requirements-dev.txt, ruff check . |

Each service directory includes its configuration example and run instructions. The API has no real payment connection and issues no real tickets.
