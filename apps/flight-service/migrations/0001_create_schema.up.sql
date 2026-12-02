CREATE OR REPLACE FUNCTION set_updated_at() RETURNS trigger AS $$
BEGIN NEW.updated_at = now(); RETURN NEW; END; $$ LANGUAGE plpgsql;

CREATE TABLE airports (
  code       CHAR(3) PRIMARY KEY CHECK (code ~ '^[A-Z]{3}$'),
  name       TEXT NOT NULL,
  city       TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE routes (
  id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  origin           CHAR(3) NOT NULL REFERENCES airports(code),
  destination      CHAR(3) NOT NULL REFERENCES airports(code),
  duration_minutes INT NOT NULL CHECK (duration_minutes > 0),
  active           BOOLEAN NOT NULL DEFAULT true,
  created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT routes_origin_ne_destination CHECK (origin <> destination),
  CONSTRAINT routes_origin_destination_uq UNIQUE (origin, destination)
);

CREATE TABLE flights (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  flight_no   TEXT NOT NULL CHECK (flight_no ~ '^FN[0-9]{3}$'),
  route_id    UUID NOT NULL REFERENCES routes(id),
  departs_at  TIMESTAMPTZ NOT NULL,
  arrives_at  TIMESTAMPTZ NOT NULL,
  aircraft    TEXT NOT NULL,
  status      TEXT NOT NULL DEFAULT 'SCHEDULED'
              CHECK (status IN ('SCHEDULED', 'DELAYED', 'CANCELLED', 'DEPARTED')),
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT flights_times_ck CHECK (arrives_at > departs_at),
  CONSTRAINT flights_no_departure_uq UNIQUE (flight_no, departs_at)
);
CREATE INDEX flights_route_departs_idx ON flights (route_id, departs_at);

CREATE TABLE fare_classes (
  id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  flight_id   UUID NOT NULL REFERENCES flights(id) ON DELETE CASCADE,
  class       TEXT NOT NULL CHECK (class IN ('ECONOMY', 'BUSINESS')),
  fare_bdt    NUMERIC(12,2) NOT NULL CHECK (fare_bdt > 0),
  seats_total INT NOT NULL CHECK (seats_total > 0),
  seats_left  INT NOT NULL,
  created_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now(),
  CONSTRAINT fare_classes_seats_ck CHECK (seats_left >= 0 AND seats_left <= seats_total),
  CONSTRAINT fare_classes_flight_class_uq UNIQUE (flight_id, class)
);

CREATE TABLE seat_holds (
  id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  booking_id    UUID NOT NULL UNIQUE,      -- ID from booking-service; makes holds idempotent
  fare_class_id UUID NOT NULL REFERENCES fare_classes(id),
  seats         INT NOT NULL CHECK (seats BETWEEN 1 AND 9),
  status        TEXT NOT NULL DEFAULT 'ACTIVE' CHECK (status IN ('ACTIVE', 'RELEASED')),
  released_at   TIMESTAMPTZ,
  created_at    TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at    TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX seat_holds_fare_class_idx ON seat_holds (fare_class_id);

CREATE TRIGGER airports_set_updated_at     BEFORE UPDATE ON airports     FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER routes_set_updated_at       BEFORE UPDATE ON routes       FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER flights_set_updated_at      BEFORE UPDATE ON flights      FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER fare_classes_set_updated_at BEFORE UPDATE ON fare_classes FOR EACH ROW EXECUTE FUNCTION set_updated_at();
CREATE TRIGGER seat_holds_set_updated_at   BEFORE UPDATE ON seat_holds   FOR EACH ROW EXECUTE FUNCTION set_updated_at();
