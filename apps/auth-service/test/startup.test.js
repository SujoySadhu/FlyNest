import assert from "node:assert/strict";
import { generateKeyPairSync } from "node:crypto";
import { EventEmitter } from "node:events";
import { test } from "node:test";
import request from "supertest";
import { loadConfig } from "../src/config.js";
import { startService } from "../src/index.js";
import { loadKeys } from "../src/keys.js";
import { seedAdmin } from "../src/services/adminSeed.js";
import { createUsers } from "../src/services/users.js";
import { env, fixture } from "./fixtures.js";

test("startup identifies missing required configuration without exposing values", () => {
  for (const key of [
    "DATABASE_URL",
    "JWT_KEY_ID",
    "JWT_PRIVATE_KEY",
    "ADMIN_EMAIL",
    "ADMIN_PASSWORD",
  ]) {
    const input = { ...env };
    delete input[key];
    assert.throws(() => loadConfig(input), new RegExp(key));
  }
  const config = loadConfig(env);
  assert.equal(config.redisUrl, undefined);
  for (const [name, value] of [
    ["PORT", "0"],
    ["LOG_LEVEL", "unknown"],
    ["TRUST_PROXY", "1"],
    ["FAULT_ERROR_RATE", "1.1"],
    ["BCRYPT_COST", "3"],
    ["DATABASE_URL", "https://example.com"],
  ]) {
    assert.throws(
      () => loadConfig({ ...env, [name]: value }),
      new RegExp(name),
    );
  }
});

test("startup rejects malformed, wrong-sized, and unreadable RSA keys", async () => {
  const config = loadConfig(env);
  const small = generateKeyPairSync("rsa", {
    modulusLength: 1024,
  }).privateKey.export({ type: "pkcs8", format: "pem" });
  for (const privateKeyPem of ["invalid", small])
    await assert.rejects(
      loadKeys({ ...config, privateKeyPem }),
      /JWT_PRIVATE_KEY must/,
    );
  await assert.rejects(
    loadKeys({
      ...config,
      privateKeyPem: "",
      privateKeyFile: "missing-test-key.pem",
    }),
    /JWT_PRIVATE_KEY_FILE must/,
  );
  const preferred = await loadKeys({
    ...config,
    privateKeyFile: "unused-test-path.pem",
  });
  assert.equal(preferred.jwks.keys[0].kid, config.keyId);
});

test("admin seeding creates once and preserves existing accounts, including customers", async () => {
  const f = await fixture();
  const users = createUsers(f.db);
  await seedAdmin(users, f.config);
  const admin = await users.credentials(f.config.adminEmail);
  assert.equal(admin.role, "admin");
  const original = { ...admin };
  await seedAdmin(users, {
    ...f.config,
    adminFullName: "Another Name",
    adminPassword: "Different456",
  });
  assert.deepEqual(await users.credentials(f.config.adminEmail), original);
  await f.register({ email: "other@example.com" });
  await seedAdmin(users, { ...f.config, adminEmail: "other@example.com" });
  assert.equal((await users.credentials("other@example.com")).role, "customer");
});

test("SIGTERM marks the service unready and drains an in-flight request before closing clients", async () => {
  const f = await fixture({ port: 0, shutdownDelay: 0.1, faultRate: 0 });
  const signals = new EventEmitter();
  const service = await startService({ ...f, signals, host: "127.0.0.1" });
  const api = request(service.server);
  let release, entered;
  const started = new Promise((resolve) => {
    entered = resolve;
  });
  const gate = new Promise((resolve) => {
    release = resolve;
  });
  const query = f.db.query.bind(f.db);
  f.db.query = async (sql, args) => {
    if (sql.includes("WHERE lower(email)")) {
      entered();
      await gate;
    }
    return query(sql, args);
  };
  try {
    const login = api
      .post("/api/v1/auth/login")
      .send({ email: f.config.adminEmail, password: f.config.adminPassword })
      .then((r) => r.status);
    await Promise.race([
      started,
      login.then(() => {
        throw new Error("Request ended before reaching the database");
      }),
    ]);
    signals.emit("SIGTERM");
    await api.get("/readyz").expect(503);
    assert.equal(f.db.closed, false);
    release();
    assert.equal(await login, 200);
  } finally {
    release();
    await service.stop();
  }
  assert.equal(f.db.closed, true);
  assert.equal(f.redis.closed, true);
});
