#!/usr/bin/env bash
# Wait until this machine's clock is correct, before Jenkins signs in to AWS.
# AWS refuses a sign-in when the clock is more than 15 minutes wrong ("Signature expired"). That
# happens on the ops VM after the laptop has slept: the VM's clock stands still meanwhile
# (builds of 17 and 24 Dec 2026). The VM's time service corrects the clock about every minute
# (infra/vagrant/Vagrantfile), so waiting is enough.
# Jenkins cannot set the clock itself: it only compares it with the time in an answer from AWS.
set -euo pipefail

URL="${CLOCK_URL:-https://sts.us-east-1.amazonaws.com}"
MAX_DIFFERENCE=60   # seconds

for try in $(seq 40); do
  # Every web answer carries the server's time in its "Date" header.
  aws_time="$(curl -sI --max-time 10 "$URL" | tr -d '\r' | sed -n 's/^[Dd]ate: //p' | tail -1 || true)"
  if [ -n "$aws_time" ]; then
    difference=$(( $(date -d "$aws_time" +%s) - $(date +%s) ))
    if [ "${difference#-}" -le "$MAX_DIFFERENCE" ]; then
      echo "=== The clock is correct (difference to AWS: ${difference} seconds)"
      exit 0
    fi
    echo "=== The clock is ${difference} seconds away from AWS (try ${try} of 40). Waiting 15 seconds."
  else
    echo "=== No answer from AWS (try ${try} of 40). Waiting 15 seconds."
  fi
  sleep 15
done
echo "=== The clock is still wrong after 10 minutes (Runbook 3.9)" >&2
exit 1
