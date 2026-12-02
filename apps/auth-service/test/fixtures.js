import assert from "node:assert/strict";
import { generateKeyPairSync, randomUUID } from "node:crypto";
import request from "supertest";
import { createApp } from "../src/app.js";
import { loadConfig } from "../src/config.js";
import { loadKeys } from "../src/keys.js";
import { createLogger } from "../src/middleware/logging.js";

const pair = generateKeyPairSync("rsa", { modulusLength: 2048 });
export const env = {
  DATABASE_URL: "postgres://unused.invalid/auth",
  JWT_KEY_ID: "unit-key",
  JWT_PRIVATE_KEY: pair.privateKey.export({ type: "pkcs8", format: "pem" }),
  ADMIN_EMAIL: "admin@example.com",
  ADMIN_PASSWORD: randomUUID(),
  BCRYPT_COST: "4",
};
export const customer = {
  full_name: "Test Passenger",
  email: "passenger@example.com",
  password: "TestPass234",
};

export class MemoryDatabase {
  users = new Map();
  available = true;
  closed = false;
  async query(sql, args = []) {
    if (!this.available) throw new Error("database unavailable");
    if (sql === "SELECT 1") return { rows: [{}] };
    const [key, name, hash, role] = args;
    const row = this.users.get(key.toLowerCase());
    if (sql.includes("INSERT INTO users")) {
      if (row) return { rows: [] };
      const profile = {
        id: randomUUID(),
        email: key.toLowerCase(),
        full_name: name,
        role,
        created_at: new Date(),
      };
      this.users.set(profile.email, { ...profile, password_hash: hash });
      return { rows: [profile] };
    }
    if (sql.includes("WHERE lower(email)")) return { rows: row ? [row] : [] };
    if (sql.includes("WHERE id")) {
      const user = [...this.users.values()].find((user) => user.id === key);
      if (!user) return { rows: [] };
      const profile = { ...user };
      delete profile.password_hash;
      return { rows: [profile] };
    }
    throw new Error("Unexpected SQL operation in test");
  }
  async end() {
    this.closed = true;
  }
}

export class MemoryRedis {
  entries = new Map();
  available = true;
  closed = false;
  now = 0;
  entry(key) {
    const entry = this.entries.get(key);
    if (entry && entry.until <= this.now) this.entries.delete(key);
    return this.entries.get(key);
  }
  async eval(script, keyCount, ...keys) {
    assert.equal(keyCount, 2);
    if (!this.available) throw new Error("Redis unavailable");
    if (script.includes("'INCR'")) {
      for (const key of keys) {
        const entry = this.entry(key) ?? { count: 0, until: this.now + 60_000 };
        entry.count++;
        this.entries.set(key, entry);
      }
      return 1;
    }
    assert.ok(script.includes("'PTTL'"));
    return Math.max(
      0,
      ...keys.map((key) => {
        const entry = this.entry(key);
        return entry?.count >= 5
          ? Math.ceil((entry.until - this.now) / 1000)
          : 0;
      }),
    );
  }
  async del(key) {
    if (!this.available) throw new Error("Redis unavailable");
    return Number(this.entries.delete(key));
  }
  disconnect() {
    this.closed = true;
  }
}

export async function fixture(overrides = {}) {
  const config = { ...loadConfig(env), ...overrides };
  const keys = await loadKeys(config);
  const db = new MemoryDatabase();
  const redis = new MemoryRedis();
  const logs = [];
  const logger = createLogger(config, {
    write: (line) => logs.push(JSON.parse(line)),
  });
  const lifecycle = { ready: true };
  const deps = { config, keys, db, redis, logger, lifecycle };
  const api = request(await createApp(deps));
  const register = (fields = {}) =>
    api.post("/api/v1/auth/register").send({ ...customer, ...fields });
  const login = (fields = {}, ip) => {
    const call = api.post("/api/v1/auth/login");
    if (ip) call.set("X-Forwarded-For", ip);
    return call.send({
      email: customer.email,
      password: customer.password,
      ...fields,
    });
  };
  return { ...deps, api, logs, register, login };
}

export function checkProblem(response, type, status) {
  assert.equal(response.status, status);
  assert.match(response.type, /application\/problem\+json/);
  assert.equal(response.body.type, "https://flynest.example/problems/" + type);
  assert.equal(response.body.status, status);
  assert.ok(
    response.body.title && response.body.detail && response.body.instance,
  );
  assert.equal(response.body.request_id, response.headers["x-request-id"]);
  assert.equal("errors" in response.body, type === "validation-error");
}
