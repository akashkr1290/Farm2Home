-- A counter sale for a party or function; the buyer's name and mobile number are always known.
ALTER TABLE counter_sales ADD COLUMN bulk BOOLEAN NOT NULL DEFAULT FALSE AFTER pay_mode;
