-- Photos are files on the server disk; this table only says what each file belongs to.
CREATE TABLE photos (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id    BIGINT UNSIGNED NOT NULL,
    kind        VARCHAR(10)  NOT NULL,
    file_name   VARCHAR(60)  NOT NULL UNIQUE,
    uploaded_by BIGINT UNSIGNED NOT NULL,
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_ph_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_ph_user FOREIGN KEY (uploaded_by) REFERENCES users(id),
    CONSTRAINT uq_ph UNIQUE (order_id, kind),
    CONSTRAINT ck_ph_kind CHECK (kind IN ('DELIVERY','COMPLAINT')),
    INDEX ix_ph_created (created_at)
);

-- Wrong OTPs typed by the shop, so the 4 digits cannot be guessed.
ALTER TABLE orders ADD COLUMN otp_failures TINYINT UNSIGNED NOT NULL DEFAULT 0;
