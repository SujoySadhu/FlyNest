# Flight service

Flight migration 0002 defines numbered cabin layouts and allocates seat numbers to active inventory. `GET /api/v1/flights/{flight_id}/seats` reads current availability directly from PostgreSQL. Explicit and automatic reservations share the same cabin lock. To exercise the legacy migration up/down/up in an empty test database, run `psql -X -d "$TEST_DATABASE_URL" -f ../tests/migrate_seats.sql` from `migrations/`.

Use Python 3.12. Install with `pip install -r requirements.txt -r requirements-dev.txt`. Supply the variables in `.env.example`. PostgreSQL stores inventory, Redis caches each route/day, and auth publishes the admin JWT keys. Apply the migrations, run `python -m app.seed --days 45`, then `uvicorn app.main:app --port 8002 --no-access-log`. Check with `ruff check .`, `ruff format --check .` and `pytest -q`.
