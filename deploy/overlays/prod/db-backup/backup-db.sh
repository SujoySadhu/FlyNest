#!/bin/sh
# Database backup, step 1 of 2 (T4.1.1, ADR-0017): one pg_dump per database, in PostgreSQL's own
# compressed format (-Fc), so pg_restore can bring back one database or one table. Each database is
# dumped by its own user, which owns it; no admin password is needed for a backup.
set -eu

OUT=/backup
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
