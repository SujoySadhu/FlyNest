import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { test } from "node:test";
import { checkProblem, customer, fixture } from "./fixtures.js";

test("fault rate 1 fails public auth routes and exempts JWKS and all four operations endpoints", async () => {
  const f = await fixture({ faultRate: 1 });
  for (const res of [
    await f.register(),
    await f.login(),
    await f.api.get("/api/v1/auth/me"),
  ])
    checkProblem(res, "fault-injected", 500);
  assert.equal(f.db.users.size, 0);
  for (const path of [
    "/.well-known/jwks.json",
    "/healthz",
    "/readyz",
    "/version",
  ])
    await f.api.get(path).expect(200);
  const res = await f.api.get("/metrics").expect(200);
  assert.match(res.text, /flynest_fault_injected_total 3\n/);
  assert.doesNotMatch(res.text, /route="\/metrics"/);
  checkProblem(await f.api.get("/other"), "not-found", 404);
});

test("readiness checks only PostgreSQL and times out within one second", async () => {
  const f = await fixture();
  f.redis.available = false;
  assert.deepEqual((await f.api.get("/readyz").expect(200)).body, {
    status: "ready",
    checks: { database: "ok" },
  });
  f.db.available = false;
  assert.deepEqual((await f.api.get("/healthz").expect(200)).body, {
    status: "ok",
  });
  const failed = await f.api.get("/readyz");
  checkProblem(failed, "upstream-unavailable", 503);
  assert.deepEqual(failed.body.checks, { database: "failed" });
  f.db.query = () => new Promise(() => {});
  const start = Date.now();
  await f.api.get("/readyz").expect(503);
  assert.ok(Date.now() - start < 1700);
  f.lifecycle.ready = false;
  await f.api.get("/readyz").expect(503);
});

test("version, headers, request logs, and metric labels follow the shared contract", async () => {
  const f = await fixture();
  const id = randomUUID();
  const res = await f.api.get("/version").set("X-Request-ID", id).expect(200);
  assert.deepEqual(res.body, {
    service: f.config.service,
    version: f.config.version,
    commit: f.config.commit,
    build_time: f.config.buildTime,
  });
  assert.equal(res.headers["x-request-id"], id);
  assert.equal(res.headers["x-service-version"], f.config.version);
  assert.equal(res.headers["x-powered-by"], undefined);
  assert.equal(f.logs.length, 0);
  const registered = await f
    .register()
    .set("X-Request-ID", "invalid")
    .expect(201);
  assert.match(
    registered.headers["x-request-id"],
    /^[\da-f-]{14}4[\da-f-]{21}$/,
  );
  const { body } = await f.login().expect(200);
  const logged = await f.api
    .get("/private/" + customer.email)
    .set("Authorization", "Bearer " + body.access_token)
    .expect(404);
  const line = f.logs.find(
    (line) => line.request_id === logged.headers["x-request-id"],
  );
  for (const key of [
    "timestamp",
    "level",
    "service",
    "version",
    "request_id",
    "message",
    "method",
    "route",
    "status",
    "duration_ms",
  ])
    assert.ok(Object.hasOwn(line, key), key);
  assert.equal(line.route, "unmatched");
  const output = JSON.stringify(f.logs);
  for (const value of [
    customer.email,
    customer.password,
    customer.full_name,
    body.access_token,
  ])
    assert.ok(!output.includes(value));
  const metrics = (await f.api.get("/metrics")).text;
  for (const name of [
    "http_requests_total",
    "http_request_duration_seconds_bucket",
    "process_cpu_seconds_total",
    "nodejs_heap_size_used_bytes",
  ])
    assert.ok(metrics.includes(name));
  assert.ok(!metrics.includes(customer.email));
});

test("invalid or oversized JSON receives validation problem details and no stack", async () => {
  const f = await fixture();
  for (const payload of [
    '{"email":',
    JSON.stringify({ unused: "x".repeat(16384) }),
  ]) {
    const res = await f.api
      .post("/api/v1/auth/register")
      .type("json")
      .send(payload);
    checkProblem(res, "validation-error", 400);
    assert.equal(res.body.stack, undefined);
  }
  f.db.available = false;
  checkProblem(await f.login(), "internal-error", 500);
});
