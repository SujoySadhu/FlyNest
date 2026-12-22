#!/bin/sh
# Database backup, step 1 of 2 (T4.1.1, ADR-0017): one pg_dump per database, in PostgreSQL's own
# compressed format (-Fc), so pg_restore can bring back one database or one table. Each database is
# dumped by its own user, which owns it; no admin password is needed for a backup.
set -eu

OUT=/backup

# A new pod's address needs a few seconds to be known to the network policies, and a failed run is
# not retried. So wait for the database first, up to 60 seconds.
tries=0
until pg_isready --host=postgres --quiet; do
  tries=$((tries + 1))
  [ "$tries" -lt 30 ] || { echo "PostgreSQL did not answer within 60 seconds" >&2; exit 1; }
  sleep 2
done

RUN_ID=$(date -u +%Y%m%dT%H%M%SZ)
echo "$RUN_ID" > "$OUT/run-id"

dump() {  # $1 database, $2 its user, $3 that user's password
  PGPASSWORD="$3" pg_dump --host=postgres --username="$2" --dbname="$1" --format=custom --file="$OUT/$1.dump"
  echo "$1: $(wc -c < "$OUT/$1.dump") bytes"
}

echo "Backup run $RUN_ID"
dump auth          auth_user          "$AUTH_DB_PASSWORD"
dump flights       flight_user        "$FLIGHT_DB_PASSWORD"
dump bookings      booking_user       "$BOOKING_DB_PASSWORD"
dump payments      payment_user       "$PAYMENT_DB_PASSWORD"
dump notifications notification_user  "$NOTIFICATION_DB_PASSWORD"
