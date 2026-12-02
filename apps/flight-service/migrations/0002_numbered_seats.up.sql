BEGIN;
ALTER TABLE seat_holds ADD COLUMN seat_numbers text[];

-- Each cabin starts on its own row. Short rows keep the outermost seats.
CREATE VIEW cabin_seat_layout AS
WITH cabins AS (
  SELECT c.id AS fare_class_id, c.flight_id, c.class, c.seats_total,
         CASE WHEN f.aircraft = 'Boeing 737-800' AND c.class = 'ECONOMY' THEN 'ABCDEF'
              WHEN f.aircraft = 'Boeing 737-800' THEN 'ACDF' ELSE 'ABCD' END AS letters,
         CASE WHEN c.class = 'ECONOMY' THEN (coalesce(b.seats_total,0)::bigint + 3) / 4 ELSE 0 END AS preceding_rows
  FROM fare_classes c JOIN flights f ON f.id=c.flight_id
  LEFT JOIN fare_classes b ON b.flight_id=c.flight_id AND b.class='BUSINESS'
), numbered AS (
  SELECT c.*, n AS ordinal, length(letters) AS width,
         (n-1) / length(letters) AS row_offset, (n-1) % length(letters) AS offset_in_row
  FROM cabins c CROSS JOIN LATERAL generate_series(1,c.seats_total) n
), positioned AS (
  SELECT n.*, (preceding_rows+row_offset+1) AS row_no,
         offset_in_row+1+CASE WHEN offset_in_row >= (least(width,seats_total-row_offset*width)+1)/2
           THEN greatest(0,width-(seats_total-row_offset*width)) ELSE 0 END AS seat_col
  FROM numbered n
)
SELECT fare_class_id,flight_id,class,ordinal,row_no,seat_col,width,
       row_no::text || substr(letters,seat_col,1) AS seat_number,
       CASE WHEN seat_col IN (1,width) THEN 'window'
            WHEN seat_col IN (width/2,width/2+1) THEN 'aisle' ELSE 'middle' END AS position
FROM positioned;

WITH offsets AS (
  SELECT id,fare_class_id,seats,
         sum(seats) OVER (PARTITION BY fare_class_id ORDER BY created_at,id) AS last_seat
  FROM seat_holds WHERE status='ACTIVE'
), assigned AS (
  SELECT o.id,array_agg(s.seat_number ORDER BY s.ordinal) AS seats
  FROM offsets o JOIN cabin_seat_layout s ON s.fare_class_id=o.fare_class_id
    AND s.ordinal BETWEEN o.last_seat-o.seats+1 AND o.last_seat
  GROUP BY o.id
)
UPDATE seat_holds h SET seat_numbers=a.seats FROM assigned a WHERE h.id=a.id AND h.status='ACTIVE';

ALTER TABLE seat_holds ADD CONSTRAINT seat_assignment_count
  CHECK ((status='RELEASED' OR seat_numbers IS NOT NULL) AND cardinality(seat_numbers)=seats);

CREATE FUNCTION assign_hold_seats() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE occupied text[]; blocked text;
BEGIN
  -- The inventory decrement takes the same lock. Competing holds see the winner's seats.
  PERFORM id FROM fare_classes WHERE id=NEW.fare_class_id FOR UPDATE;
  SELECT coalesce(array_agg(n),'{}'::text[]) INTO occupied
  FROM seat_holds h CROSS JOIN LATERAL unnest(h.seat_numbers) n
  WHERE h.fare_class_id=NEW.fare_class_id AND h.status='ACTIVE';
  IF NEW.seat_numbers IS NULL THEN
    SELECT array_agg(s.seat_number ORDER BY s.ordinal) INTO NEW.seat_numbers FROM (
      SELECT seat_number,ordinal FROM cabin_seat_layout WHERE fare_class_id=NEW.fare_class_id
        AND NOT (seat_number=ANY(occupied)) ORDER BY ordinal LIMIT NEW.seats
    ) s;
  ELSIF cardinality(NEW.seat_numbers)<>NEW.seats OR
    (SELECT count(*) FROM cabin_seat_layout WHERE fare_class_id=NEW.fare_class_id
      AND seat_number=ANY(NEW.seat_numbers))<>NEW.seats THEN
    RAISE EXCEPTION 'Choose distinct seats in the selected cabin.' USING ERRCODE='FN002';
  END IF;
  SELECT n INTO blocked FROM unnest(NEW.seat_numbers) n WHERE n=ANY(occupied) LIMIT 1;
  IF blocked IS NOT NULL THEN
    RAISE EXCEPTION 'Seat % is no longer available.', blocked USING ERRCODE='FN001';
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER assign_hold_seats BEFORE INSERT ON seat_holds FOR EACH ROW EXECUTE FUNCTION assign_hold_seats();
COMMIT;
