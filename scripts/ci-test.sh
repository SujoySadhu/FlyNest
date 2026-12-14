#!/usr/bin/env bash
# Lint and unit tests for one FlyNest service (ADR-0012, gate 2).
# Usage, from the repository root:  scripts/ci-test.sh <service>
#
# The checks run inside the same language image the service's Dockerfile builds with.
# The service folder is copied into a fresh container with "docker cp". So the tests never see
# the Jenkins secrets, and nothing they install is left in the Jenkins workspace.
# Only the JUnit report comes back, to reports/<service>-junit.xml, for Jenkins to show.
set -euo pipefail

SERVICE="${1:?usage: ci-test.sh <service>}"
DIR="apps/${SERVICE}"

if [ -f "$DIR/package.json" ]; then
  # Node.js (auth, payment, web): ESLint and Prettier, then the tests.
  IMAGE="node:22-alpine@sha256:2dcba0c1231f6aeb65339ab6c76a46f4c1e5f697de5a48243abdcbf50edbc498"
  if grep -q '"vitest"' "$DIR/package.json"; then
    TEST="npx vitest run --reporter=default --reporter=junit --outputFile.junit=reports/junit.xml"
  else
    TEST="node --test --test-reporter=spec --test-reporter-destination=stdout --test-reporter=junit --test-reporter-destination=reports/junit.xml test/*.test.js"
  fi
  CHECKS="npm ci --no-audit --no-fund && npm run lint && mkdir -p reports && $TEST"

elif [ -f "$DIR/go.mod" ]; then
  # Go (booking): unformatted files fail, then go vet, then the tests.
  # go-junit-report turns the "go test -v" output into the JUnit report. It uses only Go's
  # standard library, so it builds with any Go version. -iocopy also prints the test output;
  # -set-exit-code fails this step when a test (or the test build) fails.
  IMAGE="golang:1.27@sha256:a9a48511c94092783cd3f8021dc1588e1a8c38c7a1a1365dc14014785c9da7bc"
  # "set -e" stops at the first failing line.
  CHECKS='set -e
    test -z "$(gofmt -l .)" || { echo "Files not formatted:"; gofmt -l .; exit 1; }
    go vet ./...
    mkdir -p reports
    go test -v ./... 2>&1 | go run github.com/jstemmer/go-junit-report/v2@v2.1.0 -iocopy -set-exit-code -out reports/junit.xml'

elif [ -f "$DIR/requirements.txt" ]; then
  # Python (flight, notification, data-generator): Ruff lint and format check, then pytest.
  IMAGE="python:3.12-slim@sha256:5b5fe805d367f8f5a359ded6ab2652b7f9a206453ee6ee789c0045ba6ec15016"
  CHECKS="pip install --no-cache-dir --quiet -r requirements.txt -r requirements-dev.txt && ruff check . && ruff format --check ."
  if [ -d "$DIR/tests" ]; then
    CHECKS="$CHECKS && pytest -q -p no:cacheprovider --junitxml=reports/junit.xml"
  fi

else
  echo "=== ${SERVICE}: no known language, nothing to test" >&2
  exit 1
fi

echo "=== Lint and unit tests: ${SERVICE}"
container="$(docker create --workdir /src "$IMAGE" sh -c "$CHECKS")"
docker cp "$DIR/." "$container:/src"

# Run the checks and keep their result, so the report is copied back and the container
# removed even when a test fails.
result=0
docker start --attach "$container" || result=$?
docker cp "$container:/src/reports/junit.xml" "reports/${SERVICE}-junit.xml" 2>/dev/null \
  || echo "=== ${SERVICE}: no test report (lint failed, or the service has no unit tests)"
docker rm "$container" >/dev/null

if [ "$result" -ne 0 ]; then
  echo "=== ${SERVICE}: lint or unit tests FAILED" >&2
fi
exit "$result"
