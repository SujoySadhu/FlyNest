#!/bin/sh
# Daily export, step 1 of 2 (T3.3.1): write the rows changed on the run date as JSON lines.
# Runs in the postgres image, next to step 2 (upload.sh) in the same Job; they share /export.
# "Changed on the run date" means updated_at falls on that day in Dhaka time, so a booking that was
# confirmed and later cancelled on the same day appears once, in its latest state.
set -eu

OUT=/export
RUN_DATE="${RUN_DATE:-}"

# A new pod's address needs a few seconds to be known to the network policies, and a failed run is
# not retried. So wait for the database first, up to 60 seconds.
tries=0
until pg_isready --host=postgres --quiet; do
  tries=$((tries + 1))
  [ "$tries" -lt 30 ] || { echo "PostgreSQL did not answer within 60 seconds" >&2; exit 1; }
  sleep 2
done

# psql against one database, as the export's own read-only user (export-user.sh). The query reads
# :'day', the run date.
query() {  # $1 database, then the SQL on stdin
  PGPASSWORD="$EXPORT_DB_PASSWORD" psql --host=postgres --username=export_reader --dbname="$1" \
    --no-align --tuples-only --quiet --set=ON_ERROR_STOP=1 --set=day="$RUN_DATE"
}

# The run date: today in Dhaka, unless RUN_DATE is set (to export an earlier day again).
if [ -z "$RUN_DATE" ]; then
  RUN_DATE=$(echo "SELECT (now() AT TIME ZONE 'Asia/Dhaka')::date;" | query bookings)
fi
# One name for this run's files, in UTC, so a second run of the same day never overwrites the first.
RUN_ID=$(date -u +%Y%m%dT%H%M%SZ)
echo "$RUN_DATE" > "$OUT/run-date"
echo "$RUN_ID" > "$OUT/run-id"
echo "Exporting the rows changed on $RUN_DATE (Dhaka time); run $RUN_ID"

# The run date's start and end as exact moments, for comparing with updated_at.
DAY="updated_at >= (:'day')::date::timestamp AT TIME ZONE 'Asia/Dhaka'
     AND updated_at < ((:'day')::date + 1)::timestamp AT TIME ZONE 'Asia/Dhaka'"

query bookings > "$OUT/bookings.jsonl" <<SQL
SELECT row_to_json(b) FROM bookings b WHERE $DAY ORDER BY updated_at;
SQL

# Payments without the gateway signature, idempotency key and request hash: internal security
# values that the report does not need.
query payments > "$OUT/payments.jsonl" <<SQL
SELECT row_to_json(p) FROM (
  SELECT id, payment_ref, booking_id, amount_bdt, refunded_bdt, currency, status, decline_reason,
         card_brand, card_last4, created_at, updated_at
  FROM payments WHERE $DAY ORDER BY updated_at
) p;
SQL

query flights > "$OUT/flights.jsonl" <<SQL
SELECT row_to_json(f) FROM flights f WHERE $DAY ORDER BY updated_at;
SQL

# The manifest: rows and amount per table, so Databricks can check it received everything.
BOOKING_SUM=$(query bookings <<SQL
SELECT coalesce(sum(total_bdt), 0) FROM bookings WHERE $DAY;
SQL
)
PAYMENT_SUM=$(query payments <<SQL
SELECT coalesce(sum(amount_bdt), 0) FROM payments WHERE $DAY;
SQL
)
cat > "$OUT/manifest.json" <<JSON
{
  "run_date": "$RUN_DATE",
  "run_id": "$RUN_ID",
  "tables": {
    "bookings": {"rows": $(wc -l < "$OUT/bookings.jsonl"), "total_bdt": $BOOKING_SUM},
    "payments": {"rows": $(wc -l < "$OUT/payments.jsonl"), "amount_bdt": $PAYMENT_SUM},
    "flights": {"rows": $(wc -l < "$OUT/flights.jsonl")}
  }
}
JSON
cat "$OUT/manifest.json"
