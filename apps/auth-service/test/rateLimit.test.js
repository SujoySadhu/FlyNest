import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { test } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { checkProblem, customer, fixture } from "./fixtures.js";

test("five failures on one email block the next attempt across IPs until expiry", async () => {
  const f = await fixture({ trustProxy: true });
  await f.register();
  for (let i = 1; i <= 5; i++)
    await f.login({ password: "wrong" }, "192.0.2." + i).expect(401);
  const emailKey =
    "rl:login:email:" +
    createHash("sha256").update(customer.email).digest("hex");
  assert.equal(f.redis.entries.get(emailKey).count, 5);
  f.redis.now += 1001;
  const blocked = await f.login({}, "192.0.2.6");
  checkProblem(blocked, "rate-limited", 429);
  assert.equal(blocked.headers["retry-after"], "59");
  f.redis.now += 59_000;
  await f.login({}, "192.0.2.6").expect(200);
  const metrics = (await f.api.get("/metrics")).text;
  for (const [result, count] of [
    ["invalid_credentials", 5],
    ["rate_limited", 1],
    ["success", 1],
  ]) {
    assert.ok(
      metrics.includes(
        'flynest_login_attempts_total{result="' + result + '"} ' + count,
      ),
    );
  }
});

test("IP limit spans emails and successful login clears only the email counter", async () => {
  const f = await fixture({ trustProxy: true });
  await f.register();
  const ip = "192.0.2.11, 192.0.2.99";
  await f.login({ password: "wrong" }, ip).expect(401);
  await f.login({}, ip).expect(200);
  assert.deepEqual([...f.redis.entries.keys()], ["rl:login:ip:192.0.2.11"]);
  for (let i = 1; i <= 4; i++)
    await f.login({ email: "unknown" + i + "@example.com" }, ip).expect(401);
  await f.login({}, ip).expect(429);
  await f.login({}, "192.0.2.99").expect(200);
});

test("an untrusted forwarded IP cannot bypass the socket IP limit", async () => {
  const f = await fixture();
  for (let i = 0; i < 5; i++)
    await f
      .login({ email: "unknown" + i + "@example.com" }, "192.0.2." + i)
      .expect(401);
  await f.login({}, "192.0.2.80").expect(429);
});

test("Redis failure and omitted Redis both permit login and record one bypass per request", async () => {
  const f = await fixture();
  await f.register();
  f.redis.available = false;
  await f.login().expect(200);
  await f.login({ password: "wrong" }).expect(401);
  const response = await f.api.get("/metrics").expect(200);
  assert.match(response.text, /flynest_rate_limit_bypassed_total 2\n/);
  assert.equal(f.logs.filter((line) => line.level === "warn").length, 2);
  const withoutRedis = request(await createApp({ ...f, redis: null }));
  await withoutRedis
    .post("/api/v1/auth/login")
    .send({ email: customer.email, password: customer.password })
    .expect(200);
  assert.match(
    (await withoutRedis.get("/metrics")).text,
    /flynest_rate_limit_bypassed_total 1\n/,
  );
});
