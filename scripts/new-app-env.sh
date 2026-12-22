#!/usr/bin/env bash
# Print a new app.env file: the FlyNest app settings with fresh random passwords (ADR-0008).
# Usage, from the repository root:  scripts/new-app-env.sh > secrets/dev/app.env
# The output goes only into the git-ignored secrets/ folder (DEV) or Parameter Store (PROD).
set -euo pipefail

# 32 hex characters: strong, and safe inside database and RabbitMQ URLs.
password() { openssl rand -hex 16; }

cat <<EOF
POSTGRES_PASSWORD=$(password)
AUTH_DB_PASSWORD=$(password)
FLIGHT_DB_PASSWORD=$(password)
BOOKING_DB_PASSWORD=$(password)
PAYMENT_DB_PASSWORD=$(password)
NOTIFICATION_DB_PASSWORD=$(password)
EXPORT_DB_PASSWORD=$(password)
RABBITMQ_USER=flynest
RABBITMQ_PASSWORD=$(password)
INTERNAL_API_TOKEN=$(password)
ADMIN_PASSWORD=Fn1-$(password)
PAYMENT_GATEWAY_KEY=$(password)
GENERATOR_PASSWORD=Fn1-$(password)
EOF
