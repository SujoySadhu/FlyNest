import { createHmac, createHash, timingSafeEqual } from "node:crypto";
import { setTimeout as sleep } from "node:timers/promises";
import { isUuid } from "../middleware/requestId.js";
import {
  amount,
  cardNumber,
  decide,
  hashPayment,
  invalid,
  reference,
} from "../cards.js";
import { problem, route } from "../problems.js";

export function addPayments(app, { config, store, metrics }) {
  app.use("/internal/v1", (req, res, next) => {
    const digest = (value) => createHash("sha256").update(value).digest();
    if (
      !timingSafeEqual(
        digest(req.get("X-Internal-Token") ?? ""),
        digest(config.token),
      )
    )
      return next(problem("unauthorized"));
    if (req.method === "POST" && !req.get("Idempotency-Key")?.trim())
      return next(invalid("Idempotency-Key", "required"));
    next();
  });
  app.post(
    "/internal/v1/payments",
    route(async (req, res) => {
      const body = req.body ?? {},
        key = req.get("Idempotency-Key");
      if (!isUuid(body.booking_id))
        throw invalid("booking_id", "must be a UUID");
      amount(body.amount_bdt);
      if (body.currency !== "BDT") throw invalid("currency", "must be BDT");
      const hash = hashPayment(body, cardNumber(body.card).slice(-4));
      const [code, payment] = await store.transaction(key, async (tx) => {
        const existing = await tx.paymentByKey(key);
        if (existing) {
          const { request_hash, ...payment } = existing;
          if (hash !== request_hash) throw problem("idempotency-key-mismatch");
          return [200, payment];
        }
        const decision = decide(body.card);
        if (decision.slow) await sleep(config.delay);
        const ref = reference("PAY");
        const signature = createHmac("sha256", config.gateway)
          .update(ref)
          .digest("hex");
        const inserted = await tx.insertPayment({
          booking_id: body.booking_id,
          amount_bdt: body.amount_bdt,
          ...decision,
          ref,
          signature,
          hash,
        });
        return inserted
          ? [201, inserted]
          : [200, await tx.success(body.booking_id)];
      });
      if (code === 200) metrics.replays.inc({ endpoint: "payments" });
      else {
        metrics.payments.inc({ result: payment.status.toLowerCase() });
        if (payment.decline_reason)
          metrics.declines.inc({ reason: payment.decline_reason });
      }
      res.status(code).json(payment);
    }),
  );
  app.post(
    "/internal/v1/refunds",
    route(async (req, res) => {
      const body = req.body ?? {},
        key = req.get("Idempotency-Key");
      if (!isUuid(body.payment_id))
        throw invalid("payment_id", "must be a UUID");
      if (!["HOLD_EXPIRED", "CUSTOMER_CANCELLATION"].includes(body.reason))
        throw invalid("reason", "invalid refund reason");
      const cents = amount(body.amount_bdt);
      const [code, refund] = await store.transaction(key, async (tx) => {
        const old = await tx.refundByKey(key);
        if (old) return [200, old];
        const payment = await tx.lockPayment(body.payment_id);
        if (!payment) throw problem("not-found");
        if (!["APPROVED", "PARTIALLY_REFUNDED"].includes(payment.status))
          throw problem("conflict");
        if (
          cents >
          amount(payment.amount_bdt) -
            BigInt(payment.refunded_bdt.replace(".", ""))
        )
          throw invalid("amount_bdt", "exceeds remaining amount");
        const refund = await tx.insertRefund({
          ...body,
          ref: reference("RFD"),
        });
        await tx.addRefund(body.payment_id, body.amount_bdt, payment.status);
        return [201, refund];
      });
      if (code === 200) metrics.replays.inc({ endpoint: "refunds" });
      else metrics.refunds.inc({ reason: refund.reason });
      res.status(code).json(refund);
    }),
  );
  app.get(
    "/internal/v1/payments/:payment_id",
    route(async (req, res) => {
      if (!isUuid(req.params.payment_id))
        throw invalid("payment_id", "must be a UUID");
      const payment = await store.find(req.params.payment_id);
      if (!payment) throw problem("not-found");
      res.json(payment);
    }),
  );
}
