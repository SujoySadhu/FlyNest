#!/usr/bin/env bash
# Prepare the ops VM: 2 GB swap, Docker, then Jenkins and Grafana (ADR-0005, ADR-0019, ADR-0015).
# Safe to run again: each step checks what is already there.
set -euo pipefail

log() { echo "=== $*"; }

# 1. Swap: a safety net for rare memory peaks during builds.
# The Bento box already has a swap partition; add a 2 GB swap file only if there is no swap at all.
if [ -z "$(swapon --show)" ]; then
  log "Creating 2 GB swap"
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo "/swapfile none swap sw 0 0" >> /etc/fstab
fi

# 2. Docker from the Ubuntu archive.
if ! command -v docker >/dev/null; then
  log "Installing Docker"
  apt-get update -q
  apt-get install -y -q docker.io docker-compose-v2
  usermod -aG docker vagrant
fi
if ! docker buildx version >/dev/null 2>&1; then
  log "Installing BuildKit (docker-buildx), needed by modern Dockerfiles"
  apt-get update -q
  apt-get install -y -q docker-buildx
fi

# 3. Grafana's admin password comes from the laptop's git-ignored secrets folder (Runbook 6.4).
[ -s /vagrant/secrets/grafana/admin-password ] || {
  echo "Missing secret file: /vagrant/secrets/grafana/admin-password (Runbook 2.7)" >&2
  exit 1
}

# 4. Jenkins and Grafana. "up -d --build" only changes what differs, so a second run is safe.
# Jenkins needs the number of the docker group to use the Docker socket.
export DOCKER_GID="$(stat -c %g /var/run/docker.sock)"

# Grafana's image (500 MB) is downloaded first, with a check. On 24 Dec the connection died in the
# middle, and Docker waited for ever. So the script looks at the network card every 30 seconds:
# after 5 minutes with less than 1 MB received, it stops the download and starts it again.
received_mb() { echo $(( $(cat "${RX_FILE:-/sys/class/net/eth0/statistics/rx_bytes}") / 1000000 )); }
download_grafana() {
  local pid before now quiet=0
  docker compose -f /vagrant/infra/vagrant/ops-compose.yml pull --quiet grafana &
  pid=$!
  before=$(received_mb)
  while kill -0 "$pid" 2>/dev/null; do
    sleep "${CHECK_SECONDS:-30}"
    now=$(received_mb)
    if [ "$now" -gt "$before" ]; then
      quiet=0
    else
      quiet=$((quiet + 1))
    fi
    before=$now
    if [ "$quiet" -ge 10 ]; then
      echo "Nothing received for 5 minutes. Stopping this download."
      kill "$pid" 2>/dev/null || true
      wait "$pid" || true
      return 1
    fi
  done
  wait "$pid"
}
log "Downloading Grafana (no progress is shown; usually a few minutes)"
for attempt in 1 2 3 4 5; do
  if download_grafana; then
    break
  fi
  if [ "$attempt" -eq 5 ]; then
    echo "Grafana could not be downloaded in 5 attempts. Check the network, then run this again." >&2
    exit 1
  fi
  echo "Attempt $attempt failed. Trying again."
  sleep "${CHECK_SECONDS:-30}"
done

log "Starting Jenkins and Grafana"
docker compose -f /vagrant/infra/vagrant/ops-compose.yml up -d --build
docker compose -f /vagrant/infra/vagrant/ops-compose.yml ps

# 5. Grafana's admin password. The setting in ops-compose.yml is used only when Grafana starts
#    for the very first time, so the password is also set here on every run (from the same file).
#    A new Grafana creates its database first. A password change at the same moment damages that
#    database, so the script waits (up to 5 minutes) until Grafana reports that it is ready.
log "Waiting until Grafana is ready"
for attempt in $(seq 60); do
  if curl -fs http://localhost:3000/api/health >/dev/null; then
    break
  fi
  if [ "$attempt" -eq 60 ]; then
    echo "Grafana did not become ready (Runbook 6.4)" >&2
    exit 1
  fi
  sleep 5
done
log "Setting Grafana's admin password from secrets/grafana/admin-password"
for attempt in 1 2 3 4 5 6; do
  if docker compose -f /vagrant/infra/vagrant/ops-compose.yml exec -T grafana \
       grafana cli admin reset-admin-password --password-from-stdin < /vagrant/secrets/grafana/admin-password; then
    break
  fi
  if [ "$attempt" -eq 6 ]; then
    echo "Could not set Grafana's admin password (Runbook 6.4)" >&2
    exit 1
  fi
  sleep 10
done
