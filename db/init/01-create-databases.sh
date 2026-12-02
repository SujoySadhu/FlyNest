#!/bin/bash
set -euo pipefail
create_db() {
  local db="$1" user="$2" pass="$3"
  psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres \
    -v db="$db" -v owner="$user" -v password="$pass" <<'SQL'
CREATE USER :"owner" WITH PASSWORD :'password';
CREATE DATABASE :"db" OWNER :"owner";
REVOKE ALL ON DATABASE :"db" FROM PUBLIC;
SQL
}
create_db auth auth_user "$AUTH_DB_PASSWORD"
create_db flights flight_user "$FLIGHT_DB_PASSWORD"
create_db bookings booking_user "$BOOKING_DB_PASSWORD"
create_db payments payment_user "$PAYMENT_DB_PASSWORD"
create_db notifications notification_user "$NOTIFICATION_DB_PASSWORD"
