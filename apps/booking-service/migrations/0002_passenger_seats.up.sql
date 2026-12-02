ALTER TABLE passengers ADD COLUMN seat_number text CHECK (seat_number ~ '^[1-9][0-9]*[A-F]$');
