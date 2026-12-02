# FlyNest auth-service

The Node.js 22 / Express 4 service on port 8001 registers customers, authenticates users, issues RS256 access tokens, and publishes their public key. PostgreSQL 16 stores accounts. Redis 7 tracks failed logins when configured.

## Configuration

Configuration comes from the environment. `.env.example` lists sample values. Keep passwords, database credentials, and private signing keys outside the checkout.

| Variable                                  | Requirement or default                   | Purpose                                                                    |
| ----------------------------------------- | ---------------------------------------- | -------------------------------------------------------------------------- |
| `DATABASE_URL`                            | Required                                 | PostgreSQL URL for the `auth` database, owned by `auth_user`               |
| `JWT_KEY_ID`                              | Required                                 | Signing key ID in JWTs and JWKS                                            |
| `JWT_PRIVATE_KEY`                         | One key source required                  | RSA 2048-bit private PEM text                                              |
| `JWT_PRIVATE_KEY_FILE`                    | Used when inline PEM is empty            | Path to a secret file containing the PEM                                   |
| `ADMIN_EMAIL`, `ADMIN_PASSWORD`           | Both required                            | Create an admin on startup if the email is available                       |
| `ADMIN_FULL_NAME`                         | `FlyNest Operations`                     | Name for the initial admin                                                 |
| `REDIS_URL`                               | Optional                                 | Redis connection for the 60-second login failure counters                  |
| `SERVICE_NAME`, `PORT`                    | `auth-service`, `8001`                   | Service identity and listen port                                           |
| `APP_VERSION`, `GIT_COMMIT`, `BUILD_TIME` | `0.1.0`, `local`, `1970-01-01T00:00:00Z` | Build metadata. Set an ISO 8601 UTC timestamp for releases.                |
| `LOG_LEVEL`                               | `info`                                   | `debug`, `info`, `warn`, or `error`                                        |
| `JWT_TTL_SECONDS`, `BCRYPT_COST`          | `3600`, `12`                             | Access-token lifetime and bcryptjs hashing cost                            |
| `TRUST_PROXY`                             | `false`                                  | Set to `true` behind a trusted proxy that sets the first forwarded IP      |
| `FAULT_ERROR_RATE`                        | `0`                                      | Fraction from 0 to 1 of public auth requests that return an injected fault |
| `SHUTDOWN_DELAY_SECONDS`                  | `5`                                      | Delay between becoming unready and closing the listener on SIGTERM         |

## Install and test

From `apps/auth-service` with Node.js 22 active, run:

```sh
npm ci
npm run lint
npm test
```

The unit suite uses Node's test runner, Supertest, in-memory database and Redis clients, and a temporary in-memory signing key. It needs loopback HTTP access and runs without environment configuration or external services. Lint checks ESLint and Prettier.

### Integration checks

Set `DATABASE_URL` and `REDIS_URL` to accessible PostgreSQL 16 and Redis 7 test instances. Install the curl command-line client. The PostgreSQL user needs permission to create a schema in the test database. Run:

```sh
npm run test:integration
```

The script creates a uniquely named empty PostgreSQL schema, applies the migration up/down/up, and verifies the table and trigger function after each step. It starts the service on a temporary loopback port with an in-memory RSA key and uses curl to check all eight endpoints, including a real Redis-backed login. On exit it closes the clients and drops its test schema. Failed-login IP counters expire within 60 seconds.

## Run locally

Supply the required variables from your shell or secret manager. To generate a development key, run `openssl genrsa -out jwt-private.pem 2048` in a private directory outside the repository and set `JWT_PRIVATE_KEY_FILE` to its absolute path.

For example, in PowerShell, with credentials already supplied in `DATABASE_URL` and `ADMIN_PASSWORD`:

```powershell
$env:JWT_PRIVATE_KEY_FILE = 'C:\private\flynest\jwt-private.pem'
$env:JWT_KEY_ID = 'local-dev'
$env:ADMIN_EMAIL = 'admin@flynest.example'
migrate -path migrations -database $env:DATABASE_URL up
npm start
```

The migration command uses the golang-migrate CLI. Startup validates configuration and the key, retries PostgreSQL for up to 30 seconds, seeds the admin if missing, and begins listening. With Redis omitted or unavailable, login proceeds and increments `flynest_rate_limit_bypassed_total`. SIGTERM changes readiness immediately, waits the configured delay, then allows up to 20 seconds for active requests to finish.

### Check all eight endpoints with curl

Run in PowerShell with the service running. A unique test email keeps the registration example repeatable.

```powershell
$base = 'http://localhost:8001'
$email = "smoke-$([guid]::NewGuid())@example.com"
$password = "Test1-$([guid]::NewGuid())"
$registration = @{ email = $email; password = $password; full_name = 'Test Passenger' } | ConvertTo-Json -Compress
$credentials = @{ email = $email; password = $password } | ConvertTo-Json -Compress

$registration | curl.exe -si -H 'Content-Type: application/json' --data-binary '@-' "$base/api/v1/auth/register"
$login = $credentials | curl.exe -sS -H 'Content-Type: application/json' --data-binary '@-' "$base/api/v1/auth/login" | ConvertFrom-Json
"Authorization: Bearer $($login.access_token)" | curl.exe -si -H '@-' "$base/api/v1/auth/me"
curl.exe -si "$base/.well-known/jwks.json"
curl.exe -si "$base/healthz"
curl.exe -si "$base/readyz"
curl.exe -si "$base/version"
curl.exe -si "$base/metrics"
```

Registration returns 201. Login and the six GET requests return 200 with healthy dependencies. The JWKS response has `Cache-Control: public, max-age=600`. The profile includes `created_at`; the nested login user has `id`, `email`, `full_name`, and `role`.

## Source guide

Passwords that fit in bcrypt's 72-byte input use bcryptjs directly. For longer UTF-8 inputs, `src/services/passwords.js` hashes the complete password with SHA-256, passes the Base64 digest to bcryptjs, and tags the stored hash to identify that format during login. This preserves the API's 72-character limit for multibyte text.

| Files                                                                        | Responsibility                                                                                                      |
| ---------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------- |
| `src/index.js`, `src/app.js`                                                 | Start and drain the server, assemble Express middleware and routes, and inject storage clients                      |
| `src/config.js`, `src/keys.js`, `src/tokens.js`                              | Validate settings, load the RSA key pair, publish the public JWK, and issue and verify tokens                       |
| `src/db.js`, `src/redis.js`                                                  | Configure the PostgreSQL pool, readiness deadline, and lazy Redis client                                            |
| `src/routes/auth.js`, `jwks.js`, `ops.js`                                    | Validate registration/login, return the profile, serve the JWKS, and expose health, readiness, version, and metrics |
| `src/services/users.js`, `adminSeed.js`, `rateLimit.js`                      | Run parameterized user queries, create the initial admin, and count failures by IP and hashed email                 |
| `src/middleware/requestId.js`, `logging.js`, `metrics.js`                    | Correlate requests, log safe fields, and track HTTP, runtime, and business metrics                                  |
| `src/middleware/authenticate.js`, `fault.js`, `errors.js`, `src/problems.js` | Verify bearer tokens, inject public-route faults, and return problem details                                        |
| `migrations/`                                                                | Create and reverse the users table, case-insensitive unique index, and update trigger                               |
| `test/`, `integration/check.js`                                              | Isolated unit checks and separate live migration and curl checks                                                    |
