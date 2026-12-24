-- The delivery time is now packing time + time for the distance, instead of one fixed text for everybody.
INSERT INTO settings (setting_key, value) VALUES ('packing_minutes', '10'), ('minutes_per_km', '4');
DELETE FROM settings WHERE setting_key = 'expected_delivery_text';
