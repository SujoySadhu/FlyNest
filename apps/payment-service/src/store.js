const paymentFields =
  "id AS payment_id,payment_ref,booking_id,status,decline_reason,amount_bdt,currency,card_brand,card_last4,created_at";
const refundFields =
  "id AS refund_id,refund_ref,payment_id,amount_bdt,'BDT' AS currency,reason,created_at";

export function storage(db) {
  return {
    async find(id) {
      return (
        await db.query(
          "SELECT " + paymentFields + ",refunded_bdt FROM payments WHERE id=$1",
          [id],
        )
      ).rows[0];
    },
    async transaction(key, work) {
      const client = await db.connect();
      const one = async (sql, args) => (await client.query(sql, args)).rows[0];
      try {
        await client.query("BEGIN");
        await client.query(
          "SELECT pg_advisory_xact_lock(hashtextextended($1,0))",
          [key],
        );
        const tx = {
          paymentByKey: (k) =>
            one(
              "SELECT " +
                paymentFields +
                ",request_hash FROM payments WHERE idempotency_key=$1",
              [k],
            ),
          success: (id) =>
            one(
              "SELECT " +
                paymentFields +
                " FROM payments WHERE booking_id=$1 AND status IN ('APPROVED','PARTIALLY_REFUNDED','REFUNDED')",
              [id],
            ),
          insertPayment: (p) =>
            one(
              "INSERT INTO payments(payment_ref,booking_id,amount_bdt,status,decline_reason,card_brand,card_last4,gateway_signature,idempotency_key,request_hash) VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10) ON CONFLICT (booking_id) WHERE status IN ('APPROVED','PARTIALLY_REFUNDED','REFUNDED') DO NOTHING RETURNING " +
                paymentFields,
              [
                p.ref,
                p.booking_id,
                p.amount_bdt,
                p.status,
                p.decline_reason,
                p.card_brand,
                p.card_last4,
                p.signature,
                key,
                p.hash,
              ],
            ),
          refundByKey: (k) =>
            one(
              "SELECT " +
                refundFields +
                " FROM refunds WHERE idempotency_key=$1",
              [k],
            ),
          lockPayment: (id) =>
            one(
              "SELECT id,amount_bdt,refunded_bdt,status FROM payments WHERE id=$1 FOR UPDATE",
              [id],
            ),
          insertRefund: (r) =>
            one(
              "INSERT INTO refunds(refund_ref,payment_id,amount_bdt,reason,idempotency_key) VALUES($1,$2,$3,$4,$5) RETURNING " +
                refundFields,
              [r.ref, r.payment_id, r.amount_bdt, r.reason, key],
            ),
          async addRefund(id, amount, expected) {
            const result = await client.query(
              "UPDATE payments SET refunded_bdt=refunded_bdt+$2,status=CASE WHEN refunded_bdt+$2=amount_bdt THEN 'REFUNDED' ELSE 'PARTIALLY_REFUNDED' END WHERE id=$1 AND status=$3 AND refunded_bdt+$2<=amount_bdt",
              [id, amount, expected],
            );
            if (!result.rowCount) throw new Error("Refund update failed");
          },
        };
        const result = await work(tx);
        await client.query("COMMIT");
        return result;
      } catch (err) {
        await client.query("ROLLBACK");
        throw err;
      } finally {
        client.release();
      }
    },
  };
}
