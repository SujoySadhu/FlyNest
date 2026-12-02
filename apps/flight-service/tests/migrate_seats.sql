-- Run in an empty test database, with psql's working directory set to migrations/.
\set ON_ERROR_STOP on
\i 0001_create_schema.up.sql
INSERT INTO airports(code,name,city) VALUES ('DAC','Airport A','City A'),('CXB','Airport B','City B');
INSERT INTO routes(origin,destination,duration_minutes) VALUES ('DAC','CXB',65) RETURNING id AS route \gset
INSERT INTO flights(flight_no,route_id,aircraft,departs_at,arrives_at)
VALUES ('FN101',:'route','Boeing 737-800',now()+interval '7 days',now()+interval '7 days 65 minutes') RETURNING id AS flight \gset
INSERT INTO fare_classes(flight_id,class,fare_bdt,seats_total,seats_left) VALUES (:'flight','BUSINESS',200,12,12);
INSERT INTO fare_classes(flight_id,class,fare_bdt,seats_total,seats_left) VALUES (:'flight','ECONOMY',100,152,149) RETURNING id AS fare \gset
INSERT INTO seat_holds(booking_id,fare_class_id,seats,status) VALUES
 ('00000000-0000-0000-0000-000000000001',:'fare',2,'ACTIVE'),
 ('00000000-0000-0000-0000-000000000002',:'fare',1,'ACTIVE'),
 ('00000000-0000-0000-0000-000000000003',:'fare',2,'RELEASED');
\i 0002_numbered_seats.up.sql
\i 0002_numbered_seats.down.sql
\i 0002_numbered_seats.up.sql
DO $$
BEGIN
  ASSERT (SELECT count(*)=164 AND count(DISTINCT seat_number)=164 FROM cabin_seat_layout);
  ASSERT (SELECT count(*)=2 FROM cabin_seat_layout WHERE row_no=29 AND position='window');
  ASSERT (SELECT count(*)=3 AND count(DISTINCT n)=3 FROM seat_holds,unnest(seat_numbers) n WHERE status='ACTIVE');
  ASSERT (SELECT bool_and(seat_numbers IS NULL) FROM seat_holds WHERE status='RELEASED');
  ASSERT (SELECT seats_left=149 FROM fare_classes WHERE class='ECONOMY');
END $$;
