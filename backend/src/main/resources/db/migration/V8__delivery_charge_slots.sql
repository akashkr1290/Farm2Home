-- Delivery charge by time of day (Asia/Kolkata). A slot may run past midnight, e.g. 22:00 to 05:00.
-- Outside all slots the setting delivery_charge applies.
CREATE TABLE delivery_charge_slots (
    start_time TIME          NOT NULL PRIMARY KEY,
    end_time   TIME          NOT NULL,
    charge     DECIMAL(10,2) NOT NULL,
    CONSTRAINT ck_dcs_times CHECK (start_time <> end_time),
    CONSTRAINT ck_dcs_charge CHECK (charge >= 0)
);
