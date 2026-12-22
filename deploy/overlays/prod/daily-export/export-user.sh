#!/bin/sh
# Create or update the daily export's database user, export_reader (T4.2.1, ADR-0016).
# Runs as the database administrator, as an Argo CD hook. Every step is safe to repeat.
set -eu

admin() {  # $1 database, then the SQL on stdin
  psql --host=postgres --username=postgres --dbname="$1" --quiet --set=ON_ERROR_STOP=1 \
    --set=password="$EXPORT_DB_PASSWORD"
}

# The user itself. CREATE USER has no "if not exists", so \gexec runs it only when it is missing.
admin postgres <<'SQL'
SELECT 'CREATE USER export_reader' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'export_reader') \gexec
ALTER USER export_reader WITH PASSWORD :'password';
ALTER USER export_reader SET default_transaction_read_only = on;
GRANT CONNECT ON DATABASE bookings, payments, flights TO export_reader;
SQL

# What it may read: exactly what export-db.sh exports. For payments only the exported columns, so
# not the gateway signature, the idempotency key or the request hash. Not the passengers table.
admin bookings <<'SQL'
GRANT SELECT ON bookings TO export_reader;
SQL
admin payments <<'SQL'
GRANT SELECT (id, payment_ref, booking_id, amount_bdt, refunded_bdt, currency, status, decline_reason,
              card_brand, card_last4, created_at, updated_at) ON payments TO export_reader;
SQL
admin flights <<'SQL'
GRANT SELECT ON flights TO export_reader;
SQL
echo "export_reader can read bookings, flights and the exported columns of payments"
