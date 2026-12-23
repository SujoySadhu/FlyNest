#!/usr/bin/env bash
# Restore all five databases from one backup run in S3 (T4.4.1, ADR-0017, Runbook 10.5).
# For a new or empty PROD server. It REPLACES what is in the databases now.
# Usage, on the PROD server:  sudo bash restore-all.sh <run>    for example 20261223T025800Z
#        list the runs:       aws s3 ls s3://trainee-30259-flynest-s3-backup/pg/bookings/
# All five dumps must come from the same run, so that bookings, payments and seats fit together.
set -euo pipefail

RUN="${1:?usage: restore-all.sh <run, for example 20261223T025800Z>}"
BUCKET="trainee-30259-flynest-s3-backup"
export PATH="$PATH:/snap/bin"   # the AWS CLI on PROD is a snap

# database  its own user  what to count after the restore
DATABASES="auth auth_user users
flights flight_user flights
bookings booking_user bookings
payments payment_user payments
notifications notification_user schema_migrations"

in_postgres() { kubectl -n flynest exec -i postgres-0 -- "$@"; }

# The dumps hold customer data: only root can read this folder, and it is removed at the end.
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT

echo "=== $(date +%T) Downloading the five dumps of run $RUN"
while read -r db _ _; do
  aws s3 cp "s3://$BUCKET/pg/$db/$RUN.dump" "$folder/$db.dump" --region us-east-1 --only-show-errors
done <<< "$DATABASES"
# Nothing was changed so far: a missing dump has stopped the script above.

# The dumps name this user, so it must exist first (the export-user Job creates it on every sync).
[ "$(in_postgres psql -U postgres -tAc "SELECT count(*) FROM pg_roles WHERE rolname = 'export_reader'" < /dev/null)" = 1 ] \
  || { echo "User export_reader is missing: wait until Argo CD shows flynest Synced and Healthy" >&2; exit 1; }

while read -r db owner table; do
  echo "=== $(date +%T) Restoring $db"
  in_postgres psql -U postgres -q -v ON_ERROR_STOP=1 -v db="$db" -v owner="$owner" <<'SQL'
DROP DATABASE IF EXISTS :"db" WITH (FORCE);
CREATE DATABASE :"db" OWNER :"owner";
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
SQL
  case "$db" in
    bookings | payments | flights)
      in_postgres psql -U postgres -q -c "GRANT CONNECT ON DATABASE $db TO export_reader" < /dev/null ;;
  esac
  # One transaction: the whole database comes back, or nothing does.
  in_postgres pg_restore -U postgres --dbname="$db" --single-transaction --exit-on-error < "$folder/$db.dump"
  echo "    $table: $(in_postgres psql -U postgres -d "$db" -tAc "SELECT count(*) FROM $table" < /dev/null) rows"
done <<< "$DATABASES"

echo "=== $(date +%T) Restarting the services, so they open new connections"
kubectl -n flynest delete pod \
  -l 'app in (auth-service,flight-service,booking-service,payment-service,notification-service,hold-expiry)'
kubectl -n flynest wait pod --for=condition=Ready --timeout=300s \
  -l 'app in (auth-service,flight-service,booking-service,payment-service,notification-service,hold-expiry)'
echo "=== $(date +%T) All five databases are restored from run $RUN"
