#!/usr/bin/env bash
# Call a URL once a second and log the time and the HTTP answer code, until you press Ctrl+C.
# Then print a summary: requests sent, answers per code, and connection failures.
# Used for the rollback rehearsal (T3.1.5): "000" means no connection at all, which is downtime;
# any other code (also 401 or 500) means the service answered.
# Usage, from the ops VM:  bash /vagrant/scripts/probe.sh https://<PROD IP>/api/v1/bookings probe.log
set -uo pipefail

URL="${1:?usage: probe.sh URL LOGFILE}"
LOG="${2:?usage: probe.sh URL LOGFILE}"

summary() {
  echo
  echo "Summary for $URL"
  echo "First request: $(head -n 1 "$LOG" | cut -d' ' -f1) UTC, last request: $(tail -n 1 "$LOG" | cut -d' ' -f1) UTC"
  echo "Requests sent: $(wc -l < "$LOG")"
  echo "Answers per code:"
  cut -d' ' -f2 "$LOG" | sort | uniq -c
  echo "Connection failures (000): $(grep -c ' 000$' "$LOG")"
  exit 0
}
trap summary INT

echo "Probing $URL once a second; press Ctrl+C to stop and see the summary."
while true; do
  # -s quiet, -k accept PROD's self-signed certificate, -o throw the page away,
  # -m 2 give up after 2 seconds, -w print only the answer code (000 when there was no connection).
  code=$(curl -sk -o /dev/null -m 2 -w "%{http_code}" "$URL")
  echo "$(date -u +%H:%M:%S) $code" | tee -a "$LOG"
  sleep 1
done
