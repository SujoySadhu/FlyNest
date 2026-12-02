CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$ LANGUAGE plpgsql;

CREATE TABLE bookings (
  id               UUID PRIMARY KEY,                -- generated in Go before the hold call
  pnr              TEXT NOT NULL UNIQUE CHECK (pnr ~ '^FN[A-Z2-9]{4}$'),
  user_id          UUID NOT NULL,
  contact_email    TEXT NOT NULL,
  flight_id        UUID NOT NULL,
  flight_no        TEXT NOT NULL,                   -- snapshot for reports and emails
  origin           CHAR(3) NOT NULL,
  destination      CHAR(3) NOT NULL,
  departs_at       TIMESTAMPTZ NOT NULL,
  arrives_at       TIMESTAMPTZ NOT NULL,
  fare_class       TEXT NOT NULL CHECK (fare_class IN ('ECONOMY', 'BUSINESS')),
  seats            INT NOT NULL CHECK (seats BETWEEN 1 AND 9),
  unit_fare_bdt    NUMERIC(12,2) NOT NULL CHECK (unit_fare_bdt > 0),
  total_bdt        NUMERIC(12,2) NOT NULL CHECK (total_bdt > 0),
  currency         CHAR(3) NOT NULL DEFAULT 'BDT',
  status           TEXT NOT NULL CHECK (status IN ('HELD', 'CONFIRMED', 'CANCELLED', 'EXPIRED')),
  hold_expires_at  TIMESTAMPTZ NOT NULL,
  payment_id       UUID,
  payment_ref      TEXT,
  refund_bdt       NUMERIC(12,2) CHECK (refund_bdt >= 0),
  refund_ref       TEXT,
  seats_released   BOOLEAN NOT NULL DEFAULT false,
  confirmed_at     TIMESTAMPTZ,
  cancelled_at     TIMESTAMPTZ,
  expired_at       TIMESTAMPTZ,
  idempotency_key  TEXT NOT NULL,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT bookings_user_idempotency_uq UNIQUE (user_id, idempotency_key),
  CONSTRAINT bookings_confirmed_has_payment_ck CHECK (status <> 'CONFIRMED' OR payment_id IS NOT NULL)
);
CREATE INDEX bookings_user_created_idx   ON bookings (user_id, created_at DESC);
CREATE INDEX bookings_status_expiry_idx  ON bookings (status, hold_expires_at);
CREATE INDEX bookings_unreleased_idx     ON bookings (status) WHERE seats_released = false;
CREATE INDEX bookings_updated_at_idx     ON bookings (updated_at);
CREATE INDEX bookings_flight_idx         ON bookings (flight_id);

CREATE TABLE passengers (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id    UUID NOT NULL REFERENCES bookings(id) ON DELETE CASCADE,
  seq           SMALLINT NOT NULL CHECK (seq BETWEEN 1 AND 9),
  full_name     TEXT NOT NULL CHECK (char_length(full_name) BETWEEN 2 AND 80),
  date_of_birth DATE NOT NULL,
  phone         TEXT NOT NULL,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT passengers_booking_seq_uq UNIQUE (booking_id, seq)
);

CREATE TRIGGER bookings_set_updated_at   BEFORE UPDATE ON bookings   FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER passengers_set_updated_at BEFORE UPDATE ON passengers FOR EACH ROW EXECUTE FUNCTION set_updated_at();
