import assert from "node:assert/strict";
import { createPublicKey } from "node:crypto";
import { test } from "node:test";
import bcrypt from "bcryptjs";
import jwt from "jsonwebtoken";
import { customer, checkProblem, fixture } from "./fixtures.js";

test("compares the full password at the 72-character and 72-byte boundaries", async () => {
  const f = await fixture();
  const exact = "a".repeat(71) + "1";
  await f.register({ password: exact }).expect(201);
  await f.login({ password: exact }).expect(200);
  await f.login({ password: exact + "2" }).expect(401);

  const email = "unicode@example.com";
  const prefix = "é".repeat(70) + "1";
  await f.register({ email, password: prefix + "a" }).expect(201);
  await f.login({ email, password: prefix + "a" }).expect(200);
  await f.login({ email, password: prefix + "b" }).expect(401);
});

test("registration normalizes email, hashes the password, and only creates customers", async () => {
  const f = await fixture();
  const { body: user } = await f
    .register({ email: customer.email.toUpperCase(), role: "admin" })
    .expect(201);
  assert.deepEqual(Object.keys(user).sort(), [
    "created_at",
    "email",
    "full_name",
    "id",
    "role",
  ]);
  assert.deepEqual(user, {
    id: user.id,
    created_at: user.created_at,
    email: customer.email,
    full_name: customer.full_name,
    role: "customer",
  });
  assert.match(user.id, /^[\da-f-]{36}$/);
  assert.equal(new Date(user.created_at).toISOString(), user.created_at);
  assert.ok(
    await bcrypt.compare(
      customer.password,
      f.db.users.get(customer.email).password_hash,
    ),
  );
  checkProblem(await f.register(), "email-taken", 409);
  assert.match(
    (await f.api.get("/metrics")).text,
    /flynest_registrations_total 1\n/,
  );
});

test("registration validates email, password, and full name without echoing their values", async () => {
  const f = await fixture();
  for (const [field, input] of [
    ["password", "weak"],
    ["password", "abcdefgh"],
    ["password", "123456789"],
    ["password", "A1" + "a".repeat(71)],
    ["email", "invalid"],
    ["email", "a".repeat(250) + "@example.com"],
    ["full_name", "X"],
    ["full_name", "X".repeat(81)],
    ["full_name", "Person 123"],
  ]) {
    const response = await f.register({ [field]: input });
    checkProblem(response, "validation-error", 400);
    assert.deepEqual(Object.keys(response.body.errors[0]).sort(), [
      "field",
      "message",
    ]);
    assert.equal(response.body.errors[0].field, field);
  }
  checkProblem(await f.login({ password: [] }), "validation-error", 400);
});

test("JWKS verifies the login token and /me returns the registered profile", async () => {
  const f = await fixture();
  const { body: profile } = await f.register().expect(201);
  const { body } = await f
    .login({ email: customer.email.toUpperCase() })
    .expect(200);
  assert.deepEqual(Object.keys(body).sort(), [
    "access_token",
    "expires_in",
    "token_type",
    "user",
  ]);
  assert.equal(body.token_type, "Bearer");
  assert.equal(body.expires_in, 3600);
  assert.deepEqual(body.user, {
    id: profile.id,
    email: customer.email,
    full_name: customer.full_name,
    role: "customer",
  });
  const response = await f.api
    .get("/.well-known/jwks.json")
    .expect(200)
    .expect("Cache-Control", "public, max-age=600");
  const [jwk] = response.body.keys;
  assert.deepEqual(Object.keys(jwk).sort(), [
    "alg",
    "e",
    "kid",
    "kty",
    "n",
    "use",
  ]);
  assert.deepEqual(jwk, {
    kty: "RSA",
    kid: f.config.keyId,
    alg: "RS256",
    use: "sig",
    e: "AQAB",
    n: jwk.n,
  });
  const verified = jwt.verify(
    body.access_token,
    createPublicKey({ key: jwk, format: "jwk" }),
    {
      algorithms: ["RS256"],
      complete: true,
      issuer: "flynest-auth",
      audience: "flynest-api",
    },
  );
  assert.deepEqual(verified.header, {
    alg: "RS256",
    typ: "JWT",
    kid: f.config.keyId,
  });
  assert.deepEqual(verified.payload, {
    sub: profile.id,
    name: customer.full_name,
    email: customer.email,
    role: "customer",
    iss: "flynest-auth",
    aud: "flynest-api",
    iat: verified.payload.iat,
    exp: verified.payload.iat + 3600,
  });
  const me = await f.api
    .get("/api/v1/auth/me")
    .set("Authorization", "Bearer " + body.access_token)
    .expect(200);
  assert.deepEqual(me.body, profile);
});

test("unknown email and wrong password each perform one comparison and return the same problem", async (t) => {
  const f = await fixture();
  await f.register();
  const compare = t.mock.method(bcrypt, "compare");
  const wrong = await f.login({ password: "wrong" });
  const missing = await f.login({ email: "missing@example.com" });
  checkProblem(wrong, "invalid-credentials", 401);
  checkProblem(missing, "invalid-credentials", 401);
  assert.equal(wrong.body.detail, missing.body.detail);
  assert.equal(compare.mock.callCount(), 2);
  assert.equal(
    bcrypt.getRounds(compare.mock.calls[1].arguments[1]),
    f.config.bcryptCost,
  );
});

test("/me rejects invalid JWTs and accepts only the specified clock tolerance", async () => {
  const f = await fixture();
  const { body: user } = await f.register();
  const now = Math.floor(Date.now() / 1000);
  const claims = {
    sub: user.id,
    iss: "flynest-auth",
    aud: "flynest-api",
    role: "customer",
    exp: now + 300,
  };
  const sign = (overrides, options = {}) => {
    const payload = { ...claims, ...overrides };
    if (payload.exp === undefined) delete payload.exp;
    return jwt.sign(payload, f.keys.privateKey, {
      algorithm: "RS256",
      keyid: f.config.keyId,
      ...options,
    });
  };
  const tokens = [
    null,
    "invalid",
    jwt.sign(claims, null, { algorithm: "none" }),
    jwt.sign(claims, "unit-test", { algorithm: "HS256" }),
    sign({ iss: "elsewhere" }),
    sign({ aud: "elsewhere" }),
    sign({ role: "other" }),
    sign({ sub: "invalid" }),
    sign({ exp: now - 31 }),
    sign({ exp: undefined }),
    sign({}, { keyid: "unknown" }),
  ];
  for (const token of tokens) {
    const call = f.api.get("/api/v1/auth/me");
    if (token) call.set("Authorization", "Bearer " + token);
    checkProblem(await call, "unauthorized", 401);
  }
  await f.api
    .get("/api/v1/auth/me")
    .set("Authorization", "Bearer " + sign({ exp: now - 10 }))
    .expect(200);
});
