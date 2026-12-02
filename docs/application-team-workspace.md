# Working on FlyNest

Open the repository root in your editor. Each developer can run a separate stack on their own machine. Paths, commands and configuration examples are relative to this checkout. Keep the source, lockfiles, hidden example files, migrations and templates together when sharing the workspace.

## Start a local stack

Install Docker Engine with Compose v2 or Docker Desktop in Linux-container mode. Check both with `docker info` and `docker compose version`. The web app, Mailpit and RabbitMQ management use localhost ports 8080, 8025 and 15672.

The example environment in the repository is for local development. For private configuration, supply an ignored file such as `.env.local` in the commands below. Keep your signing key on your own machine. Run all Compose commands for a checkout with the same project name and configuration.

On macOS, Linux or inside WSL, run the following from the repository root. The file check preserves your existing signing key.

```sh
mkdir -p secrets
test -f secrets/jwt-private.pem || (umask 077 && openssl genrsa -out secrets/jwt-private.pem 2048)
export JWT_PRIVATE_KEY="$(cat secrets/jwt-private.pem)"
docker compose --env-file .env.example up --build -d
docker compose --env-file .env.example ps -a
```

On Windows with PowerShell, the following uses Node 22 to generate an RSA key with your current Windows account's file permissions.

```powershell
New-Item -ItemType Directory -Force secrets | Out-Null
if (!(Test-Path -LiteralPath secrets/jwt-private.pem)) {
    node -e "const {privateKey}=require('node:crypto').generateKeyPairSync('rsa',{modulusLength:2048});require('node:fs').writeFileSync('secrets/jwt-private.pem',privateKey.export({format:'pem',type:'pkcs8'}),{flag:'wx',mode:0o600})"
    if ($LASTEXITCODE) { throw 'Signing key generation failed' }
}
$env:JWT_PRIVATE_KEY = Get-Content -LiteralPath secrets/jwt-private.pem -Raw
docker compose --env-file .env.example up --build -d
docker compose --env-file .env.example ps -a
```

Open [FlyNest](http://localhost:8080) and [the development inbox](http://localhost:8025). The five migrations and flight seed exit with code 0. The expiry job stays running. Use `docker compose --env-file .env.example stop` to pause the stack and `docker compose --env-file .env.example start` to resume existing containers. For a source change, repeat the startup instructions in a shell with your signing key loaded. Keep WSL open while using a Docker daemon installed inside the distribution.

## Verify a change

Use the component table in the [root README](../README.md) and the README beside the code you changed. JavaScript uses Node 22 and `npm ci`, Python services use Python 3.12 with pinned requirements, and booking uses Go 1.23 with its module checksums. Running the full stack with Compose builds those runtimes for you.

To test across services, make a Python 3.12 virtual environment. On Windows use `py -3.12 -m venv .venv` and `.\.venv\Scripts\python.exe` for the commands below. On macOS/Linux use `python3.12 -m venv .venv` and `.venv/bin/python`.

```sh
python -m pip install -r tests/smoke/requirements.txt
python tests/smoke/smoke_test.py
```

The smoke test creates synthetic bookings and verifies refund, inventory and mail delivery. Run outage and generator checks on a dedicated local stack. The [acceptance guide](../tests/smoke/README.md) lists the scenarios.

## Hand off work

Read the [project record](application-project-record.md) before picking up a task. Update it when you make a decision, finish a check or encounter a blocker. Include the scope, reason, evidence and next action so another teammate can reproduce the state. Share source through your team's agreed repository or a clean source archive. Keep local environments, dependencies, database volumes and signing keys on the developer's machine.
