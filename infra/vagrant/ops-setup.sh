#!/usr/bin/env bash
# Prepare the ops VM: 2 GB swap, Docker, the tunnel to PROD's Prometheus, then Jenkins and Grafana
# (ADR-0005, ADR-0019, ADR-0015).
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

# 3. The files Grafana and its PROD tunnel need, from the laptop's git-ignored secrets/ folder
#    (Runbook 11.6). Stop with a clear message if one is missing.
for file in /vagrant/secrets/grafana/admin-password /vagrant/secrets/grafana/aws-tunnel-key.json; do
  [ -s "$file" ] || { echo "Missing secret file: $file (Runbook 11.6)" >&2; exit 1; }
done

# 4. The tools for the tunnel to PROD (T3.2.2): the AWS CLI v2 and the Session Manager plugin.
if ! command -v aws >/dev/null; then
  log "Installing the AWS CLI"
  apt-get update -q
  apt-get install -y -q unzip
  curl -fsSL https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip -o /tmp/awscli.zip
  unzip -q /tmp/awscli.zip -d /tmp
  /tmp/aws/install
  rm -rf /tmp/aws /tmp/awscli.zip
fi
SSM_PLUGIN_VERSION="1.2.835.0"   # pinned; this release fixes port-forwarding sessions dying after a reconnect
if ! session-manager-plugin --version 2>/dev/null | grep -q "$SSM_PLUGIN_VERSION"; then
  log "Installing the Session Manager plugin $SSM_PLUGIN_VERSION"
  curl -fsSL "https://s3.amazonaws.com/session-manager-downloads/plugin/$SSM_PLUGIN_VERSION/ubuntu_64bit/session-manager-plugin.deb" \
    -o /tmp/session-manager-plugin.deb
  dpkg -i /tmp/session-manager-plugin.deb
  rm -f /tmp/session-manager-plugin.deb
fi

# 5. The tunnel itself: the key (root only), the script and its systemd service (infra/grafana).
#    "restart" picks up a new key or script on every run.
log "Starting the tunnel to PROD's Prometheus"
install -d -m 0700 /etc/flynest
install -m 0600 /vagrant/secrets/grafana/aws-tunnel-key.json /etc/flynest/grafana-tunnel-key.json
install -m 0755 /vagrant/infra/grafana/prod-tunnel.sh /usr/local/bin/flynest-prod-tunnel
install -m 0644 /vagrant/infra/grafana/flynest-prod-tunnel.service /etc/systemd/system/flynest-prod-tunnel.service
systemctl daemon-reload
systemctl enable flynest-prod-tunnel
systemctl restart flynest-prod-tunnel

# 6. Jenkins and Grafana. "up -d --build" only changes what differs, so a second run is safe.
# Jenkins needs the number of the docker group to use the Docker socket.
log "Starting Jenkins and Grafana"
export DOCKER_GID="$(stat -c %g /var/run/docker.sock)"
docker compose -f /vagrant/infra/vagrant/ops-compose.yml up -d --build
docker compose -f /vagrant/infra/vagrant/ops-compose.yml ps

# 7. Grafana's admin password. The setting in ops-compose.yml is used only when Grafana starts
#    for the very first time, so the password is also set here on every run (from the same file).
#    Grafana needs a few seconds to start, so this is tried up to 6 times, 10 seconds apart.
log "Setting Grafana's admin password from secrets/grafana/admin-password"
for attempt in 1 2 3 4 5 6; do
  if docker compose -f /vagrant/infra/vagrant/ops-compose.yml exec -T grafana \
       grafana cli admin reset-admin-password --password-from-stdin < /vagrant/secrets/grafana/admin-password; then
    break
  fi
  if [ "$attempt" -eq 6 ]; then
    echo "Could not set Grafana's admin password (Runbook 11.6)" >&2
    exit 1
  fi
  sleep 10
done
