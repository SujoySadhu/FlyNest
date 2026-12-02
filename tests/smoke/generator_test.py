"""Run the section 13.4 traffic check on a dedicated local Compose stack."""

import argparse
from collections import Counter
from datetime import UTC, datetime
import json
from pathlib import Path
import subprocess
import time


ROOT = Path(__file__).resolve().parents[2]
BACKENDS = [
    "auth-service",
    "flight-service",
    "booking-service",
    "payment-service",
    "notification-service",
]


def check(project: str | None, env_file: str) -> None:
    command = ["docker", "compose", "--env-file", env_file, "--profile", "generator"]
    if project:
        command.extend(["-p", project])

    def compose(*args: str) -> str:
        return subprocess.run(
            [*command, *args],
            cwd=ROOT,
            check=True,
            text=True,
            encoding="utf-8",
            stdout=subprocess.PIPE,
        ).stdout

    def entries(*services: str):
        output = compose(
            "logs", "--since", since, "--no-color", "--no-log-prefix", *services
        )
        for line in output.splitlines():
            if line.startswith("{"):
                yield json.loads(line)

    running = set(compose("ps", "--status", "running", "--services").splitlines())
    if "data-generator" in running or not {*BACKENDS, "web"} <= running:
        raise SystemExit(
            "Start the full local stack and stop its generator before running this check."
        )

    since = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%S.%fZ")
    compose("up", "-d", "--no-deps", "--build", "data-generator")
    try:
        deadline = time.monotonic() + 36 * 60
        last = 0
        while time.monotonic() < deadline:
            if not compose("ps", "--status", "running", "-q", "data-generator").strip():
                raise RuntimeError("The generator exited before completing the test.")
            summaries = [
                row
                for row in entries("data-generator")
                if row.get("message") == "Traffic summary"
            ]
            if len(summaries) != last:
                last = len(summaries)
                print(f"{last}/30 minute summaries received", flush=True)
            if last >= 30:
                break
            time.sleep(10)
        else:
            raise RuntimeError("Timed out waiting for 30 complete minutes of traffic.")
    finally:
        compose("stop", "data-generator")

    actions, errors, server_errors = Counter(), Counter(), Counter()
    for row in entries("data-generator"):
        if row.get("message") == "Traffic summary":
            actions.update(row["actions"])
            errors.update(row["errors"])
    for row in entries(*BACKENDS):
        status = row.get("status")
        if isinstance(status, int) and 500 <= status < 600:
            server_errors[(row.get("service"), status)] += 1

    print(f"Actions: {dict(actions)}. Generator errors: {dict(errors)}.")
    print(f"Backend HTTP 5xx: {sum(server_errors.values())}.")
    if (
        not actions.total()
        or server_errors
        or any(
            code == "network" or (code.isdigit() and 500 <= int(code) < 600)
            for code in errors
        )
    ):
        raise RuntimeError(
            f"Traffic acceptance failed. Backend counts: {dict(server_errors)}"
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--project", help="Compose project name used to start the stack"
    )
    parser.add_argument("--env-file", default=".env.example")
    args = parser.parse_args()
    check(args.project, args.env_file)
