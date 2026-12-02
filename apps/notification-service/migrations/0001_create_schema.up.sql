CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$ LANGUAGE plpgsql;

CREATE TABLE notifications (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id    UUID NOT NULL UNIQUE,
  booking_id  UUID NOT NULL,
  pnr         TEXT NOT NULL,
  type        TEXT NOT NULL CHECK (type IN ('BOOKING_CONFIRMED', 'BOOKING_CANCELLED', 'BOOKING_EXPIRED')),
  recipient   TEXT NOT NULL,
  status      TEXT NOT NULL CHECK (status IN ('SENT', 'FAILED')),
  attempts    INT NOT NULL DEFAULT 1 CHECK (attempts BETWEEN 1 AND 3),
  last_error  TEXT,
  sent_at     TIMESTAMPTZ,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT notifications_booking_type_uq UNIQUE (booking_id, type)
);
CREATE INDEX notifications_updated_at_idx ON notifications (updated_at);
CREATE TRIGGER notifications_set_updated_at BEFORE UPDATE ON notifications FOR EACH ROW EXECUTE FUNCTION set_updated_at();
