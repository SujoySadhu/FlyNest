import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { generateKeyPairSync, randomUUID } from "node:crypto";
import { readFile } from "node:fs/promises";
import { loadConfig } from "../src/config.js";
import { createDatabase } from "../src/db.js";
import { startService } from "../src/index.js";
import { loadKeys } from "../src/keys.js";
import { createLogger } from "../src/middleware/logging.js";
import { createRedis } from "../src/redis.js";

function curl(url, status, { body, token, ip } = {}) {
  const args = [
    "--disable",
    "--silent",
    "--show-error",
    "--noproxy",
    "*",
    "--max-time",
    "10",
    "--write-out",
    "\n%{http_code}",
  ];
  let input = "";
  if (body) {
    args.push(
      "--header",
      "Content-Type: application/json",
      "--data-binary",
      "@-",
    );
    input = JSON.stringify(body);
  }
  if (token) {
    args.push("--header", "@-");
    input = "Authorization: Bearer " + token + "\n";
  }
  if (ip) args.push("--header", "X-Forwarded-For: " + ip);
  return new Promise((resolve, reject) => {
    const child = spawn(
      process.platform === "win32" ? "curl.exe" : "curl",
      [...args, url],
      { windowsHide: true, stdio: ["pipe", "pipe", "ignore"] },
    );
    let output = "";
    child.stdout.setEncoding("utf8").on("data", (part) => {
      output += part;
    });
    child.once("error", reject);
    child.stdin.on("error", reject);
    child.stdin.end(input);
    child.once("close", (code) => {
      const end = output.lastIndexOf("\n");
      if (code !== 0 || Number(output.slice(end + 1)) !== status) {
        return reject(
          new Error(
            "Unexpected curl exit or HTTP status for " + new URL(url).pathname,
          ),
        );
      }
      resolve(output.slice(0, end));
    });
  });
}

async function checkEndpoints(port) {
  const base = "http://127.0.0.1:" + port;
  const credentials = {
    email: randomUUID() + "@example.com",
    password: "A1" + randomUUID(),
  };
  const ip =
    "fd00:" + randomUUID().slice(0, 4) + "::" + randomUUID().slice(0, 4);
  const profile = JSON.parse(
    await curl(base + "/api/v1/auth/register", 201, {
      body: { ...credentials, full_name: "Integration Passenger" },
    }),
  );
  assert.equal(profile.role, "customer");
  await curl(base + "/api/v1/auth/login", 401, {
    body: { ...credentials, password: "wrong" },
    ip,
  });
  const login = JSON.parse(
    await curl(base + "/api/v1/auth/login", 200, { body: credentials, ip }),
  );
  const me = JSON.parse(
    await curl(base + "/api/v1/auth/me", 200, { token: login.access_token }),
  );
  assert.deepEqual(me, profile);
  const jwks = JSON.parse(await curl(base + "/.well-known/jwks.json", 200));
  assert.equal(jwks.keys[0].alg, "RS256");
  assert.equal(JSON.parse(await curl(base + "/healthz", 200)).status, "ok");
  assert.equal(
    JSON.parse(await curl(base + "/readyz", 200)).checks.database,
    "ok",
  );
  assert.equal(
    JSON.parse(await curl(base + "/version", 200)).service,
    "auth-service",
  );
  const metrics = await curl(base + "/metrics", 200);
  assert.match(metrics, /flynest_registrations_total 1\n/);
  assert.match(metrics, /flynest_rate_limit_bypassed_total 0\n/);
}

async function checkIntegration() {
  const { DATABASE_URL, REDIS_URL } = process.env;
  if (!DATABASE_URL || !REDIS_URL)
    throw new Error("test:integration requires DATABASE_URL and REDIS_URL");
  const schema = "flynest_auth_test_" + randomUUID().replaceAll("-", "");
  const target = new URL(DATABASE_URL);
  target.searchParams.set(
    "options",
    (
      (target.searchParams.get("options") ?? "") +
      " -c search_path=" +
      schema
    ).trim(),
  );
  const config = loadConfig({
    DATABASE_URL: target.href,
    REDIS_URL,
    JWT_KEY_ID: "integration",
    JWT_PRIVATE_KEY: generateKeyPairSync("rsa", {
      modulusLength: 2048,
    }).privateKey.export({ type: "pkcs8", format: "pem" }),
    ADMIN_EMAIL: "admin@example.com",
    ADMIN_PASSWORD: randomUUID(),
    BCRYPT_COST: "4",
    TRUST_PROXY: "true",
    SHUTDOWN_DELAY_SECONDS: "0",
  });
  const owner = createDatabase(DATABASE_URL);
  const db = createDatabase(config.databaseUrl);
  const redis = createRedis(config.redisUrl);
  let created = false,
    service,
    stage = "connecting to Redis";
  try {
    await redis.connect();
    assert.equal(await redis.ping(), "PONG");
    stage = "creating the isolated PostgreSQL schema";
    await owner.query("CREATE SCHEMA " + schema);
    created = true;
    const { rows } = await db.query("SELECT current_schema() AS name");
    assert.equal(rows[0].name, schema);
    stage = "checking the migrations";
    const up = await readFile(
      new URL("../migrations/0001_create_users.up.sql", import.meta.url),
      "utf8",
    );
    const down = await readFile(
      new URL("../migrations/0001_create_users.down.sql", import.meta.url),
      "utf8",
    );
    const objects =
      "SELECT to_regclass('users') IS NOT NULL AS users, to_regprocedure('set_updated_at()') IS NOT NULL AS trigger_fn";
    for (const [sql, exists] of [
      [up, true],
      [down, false],
      [up, true],
    ]) {
      await db.query(sql);
      assert.deepEqual((await db.query(objects)).rows[0], {
        users: exists,
        trigger_fn: exists,
      });
    }
    process.stdout.write("Migration up/down/up passed.\n");
    stage = "starting auth-service";
    service = await startService({
      config: { ...config, port: 0 },
      keys: await loadKeys(config),
      db,
      redis,
      logger: createLogger(config),
      host: "127.0.0.1",
    });
    stage = "checking the eight HTTP endpoints with curl";
    await checkEndpoints(service.server.address().port);
    process.stdout.write("All eight endpoint checks passed.\n");
  } catch (err) {
    // Driver errors can contain connection details. Retain only safe stage and code.
    throw new Error(
      "Integration check failed while " +
        stage +
        (err.code ? " (" + err.code + ")" : ""),
    );
  } finally {
    try {
      if (service) await service.stop();
      else {
        redis.disconnect();
        if (!db.ended) await db.end();
      }
    } finally {
      try {
        if (created) await owner.query("DROP SCHEMA " + schema + " CASCADE");
      } finally {
        await owner.end();
      }
    }
  }
}

try {
  await checkIntegration();
} catch (err) {
  // Only explicitly generated diagnostics may be printed, never an external error message.
  const message =
    /^(test:integration requires |Integration check failed while )/.test(
      err.message,
    )
      ? err.message
      : "Integration setup or cleanup failed. Check the service URLs and database permissions.";
  process.stderr.write(message + "\n");
  process.exitCode = 1;
}
