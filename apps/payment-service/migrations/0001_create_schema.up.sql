CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$ LANGUAGE plpgsql;

CREATE TABLE payments (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  payment_ref      TEXT NOT NULL UNIQUE,
  booking_id       UUID NOT NULL,
  amount_bdt       NUMERIC(12,2) NOT NULL CHECK (amount_bdt > 0),
  refunded_bdt     NUMERIC(12,2) NOT NULL DEFAULT 0 CHECK (refunded_bdt >= 0),
  currency         CHAR(3) NOT NULL DEFAULT 'BDT',
  status           TEXT NOT NULL CHECK (status IN ('APPROVED', 'DECLINED', 'REFUNDED', 'PARTIALLY_REFUNDED')),
  decline_reason   TEXT CHECK (decline_reason IN ('card_declined', 'insufficient_funds', 'unsupported_test_card', 'expired_card')),
  card_brand       TEXT NOT NULL,
  card_last4       CHAR(4) NOT NULL,
  gateway_signature TEXT NOT NULL,              -- HMAC-SHA256 of payment_ref with PAYMENT_GATEWAY_KEY
  idempotency_key  TEXT NOT NULL UNIQUE,
  request_hash     TEXT NOT NULL,               -- SHA-256 of the request body (without card number)
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT payments_refund_le_amount_ck CHECK (refunded_bdt <= amount_bdt)
);
-- at most one successful payment per booking
CREATE UNIQUE INDEX payments_one_success_per_booking_uq ON payments (booking_id)
  WHERE status IN ('APPROVED', 'REFUNDED', 'PARTIALLY_REFUNDED');
CREATE INDEX payments_booking_idx    ON payments (booking_id);
CREATE INDEX payments_updated_at_idx ON payments (updated_at);

CREATE TABLE refunds (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  refund_ref      TEXT NOT NULL UNIQUE,
  payment_id      UUID NOT NULL REFERENCES payments(id),
  amount_bdt      NUMERIC(12,2) NOT NULL CHECK (amount_bdt > 0),
  reason          TEXT NOT NULL CHECK (reason IN ('CUSTOMER_CANCELLATION', 'HOLD_EXPIRED')),
  idempotency_key TEXT NOT NULL UNIQUE,
  created_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX refunds_payment_idx    ON refunds (payment_id);
CREATE INDEX refunds_updated_at_idx ON refunds (updated_at);

CREATE TRIGGER payments_set_updated_at BEFORE UPDATE ON payments FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER refunds_set_updated_at  BEFORE UPDATE ON refunds  FOR EACH ROW EXECUTE FUNCTION set_updated_at();
