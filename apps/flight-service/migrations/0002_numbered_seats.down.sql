BEGIN;
DROP TRIGGER assign_hold_seats ON seat_holds;
DROP FUNCTION assign_hold_seats();
ALTER TABLE seat_holds DROP COLUMN seat_numbers;
DROP VIEW cabin_seat_layout;
COMMIT;
