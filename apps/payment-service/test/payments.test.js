import assert from "node:assert/strict";
import { randomUUID } from "node:crypto";
import { test } from "node:test";
import request from "supertest";
import { createApp } from "../src/app.js";
import { createLogger } from "../src/middleware/logging.js";
import { loadConfig } from "../src/config.js";
import { decide, amount } from "../src/cards.js";

const card = {
  number: "4242424242424242",
  holder_name: "Unit Passenger",
  expiry_month: 12,
  expiry_year: 2099,
  cvc: "123",
};
function fixture() {
  const config = loadConfig({
    DATABASE_URL: "postgres://unused/test",
    INTERNAL_API_TOKEN: "test-token",
    PAYMENT_GATEWAY_KEY: "test-key",
    SLOW_CARD_DELAY_MS: "1",
  });
  const records = [],
    refunds = [],
    logs = [];
  const logger = createLogger(config, { write: (l) => logs.push(l) });
  const store = {
    find: async (id) => records.find((p) => p.payment_id === id),
    async transaction(key, work) {
      return work({
        paymentByKey: (k) => records.find((p) => p.key === k),
        success: (id) =>
          records.find((p) => p.booking_id === id && p.status !== "DECLINED"),
        insertPayment: (p) => {
          if (
            p.status === "APPROVED" &&
            records.some(
              (v) => v.booking_id === p.booking_id && v.status === "APPROVED",
            )
          )
            return null;
          const row = {
            payment_id: randomUUID(),
            payment_ref: p.ref,
            booking_id: p.booking_id,
            amount_bdt: p.amount_bdt,
            refunded_bdt: "0.00",
            status: p.status,
            decline_reason: p.decline_reason,
            card_last4: p.card_last4,
            key,
            request_hash: p.hash,
          };
          records.push(row);
          return row;
        },
        refundByKey: (k) => refunds.find((r) => r.key === k),
        lockPayment: (id) => records.find((p) => p.payment_id === id),
        insertRefund: (r) => {
          const row = { ...r, refund_id: randomUUID(), key };
          refunds.push(row);
          return row;
        },
        addRefund: (id, value) => {
          const row = records.find((r) => r.payment_id === id);
          const cents =
            BigInt(row.refunded_bdt.replace(".", "")) + amount(value);
          row.refunded_bdt =
            String(cents / 100n) + "." + String(cents % 100n).padStart(2, "0");
          row.status =
            row.refunded_bdt === row.amount_bdt
              ? "REFUNDED"
              : "PARTIALLY_REFUNDED";
        },
      });
    },
  };
  const db = { query: async () => ({ rows: [{}] }) };
  const api = request(
    createApp({ config, db, store, logger, lifecycle: { ready: true } }),
  );
  const post = (path, body, key) =>
    api
      .post("/internal/v1/" + path)
      .set("X-Internal-Token", config.token)
      .set("Idempotency-Key", key)
      .send(body);
  const body = {
    booking_id: randomUUID(),
    amount_bdt: "100.00",
    currency: "BDT",
    card,
  };
  return { api, post, body, config, records, refunds, logs, db };
}
test("Luhn validation, published card outcomes, slow card and expiry", () => {
  for (const [number, reason] of [
    ["4242424242424242", null],
    ["4000000000000002", "card_declined"],
    ["4000000000009995", "insufficient_funds"],
    ["4000000000000259", null],
    ["5555555555554444", "unsupported_test_card"],
  ])
    assert.equal(decide({ ...card, number }).decline_reason, reason);
  assert.equal(decide({ ...card, number: "4000000000000259" }).slow, true);
  assert.equal(
    decide({ ...card, expiry_year: 2000 }).decline_reason,
    "expired_card",
  );
  assert.throws(() => decide({ ...card, number: "1234567891234" }));
  assert.throws(() => decide({ ...card, cvc: "1234" }));
});
test("payment replays, key mismatch, unique booking payment and private log fields", async () => {
  const f = fixture();
  const first = await f.post("payments", f.body, "first").expect(201);
  assert.equal(first.body.status, "APPROVED");
  assert.equal(
    (await f.post("payments", f.body, "first").expect(200)).body.payment_id,
    first.body.payment_id,
  );
  await f
    .post("payments", { ...f.body, amount_bdt: "101.00" }, "first")
    .expect(422);
  await f.post("payments", f.body, "second").expect(200);
  assert.equal(f.records.length, 1);
  for (const value of [card.number, card.holder_name, f.config.token])
    assert.ok(!f.logs.join("").includes(value));
});
test("refund ceiling, partial and full refund and idempotent replay", async () => {
  const f = fixture();
  const p = (await f.post("payments", f.body, "pay").expect(201)).body;
  const refund = {
    payment_id: p.payment_id,
    amount_bdt: "40.00",
    reason: "CUSTOMER_CANCELLATION",
  };
  await f.post("refunds", refund, "r1").expect(201);
  await f.post("refunds", refund, "r1").expect(200);
  assert.equal(f.records[0].status, "PARTIALLY_REFUNDED");
  await f.post("refunds", { ...refund, amount_bdt: "70.00" }, "r2").expect(400);
  await f.post("refunds", { ...refund, amount_bdt: "60.00" }, "r3").expect(201);
  assert.equal(f.records[0].status, "REFUNDED");
  await f.post("refunds", refund, "r4").expect(409);
});
test("internal auth and operations stay available independently", async () => {
  const f = fixture();
  await f.api.post("/internal/v1/payments").send(f.body).expect(401);
  for (const p of ["/healthz", "/readyz", "/version", "/metrics"])
    await f.api.get(p).expect(200);
  f.db.query = async () => {
    throw Error();
  };
  await f.api.get("/readyz").expect(503);
  await f.api.get("/healthz").expect(200);
});
