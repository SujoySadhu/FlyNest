#!/usr/bin/env bash
# Prepare the ops VM: 2 GB swap, Docker, then Jenkins and Grafana (ADR-0005, ADR-0019).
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

# 3. Jenkins and Grafana. "up -d --build" only changes what differs, so a second run is safe.
# Jenkins needs the number of the docker group to use the Docker socket.
log "Starting Jenkins and Grafana"
export DOCKER_GID="$(stat -c %g /var/run/docker.sock)"
docker compose -f /vagrant/infra/vagrant/ops-compose.yml up -d --build
docker compose -f /vagrant/infra/vagrant/ops-compose.yml ps
