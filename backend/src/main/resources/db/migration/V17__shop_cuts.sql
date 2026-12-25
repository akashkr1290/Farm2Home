-- The shop's cut of its sales, set by the admin. The newest row counts, for sales from then on; without a row nothing is counted.
CREATE TABLE shop_cuts (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    retailer_id BIGINT UNSIGNED NOT NULL,
    kind        VARCHAR(10)   NOT NULL,
    rate        DECIMAL(8,2)  NOT NULL,
    created_by  BIGINT UNSIGNED NOT NULL,
    created_at  DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_sc_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_sc_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT ck_sc_kind CHECK (kind IN ('NONE','PERCENT','PIECE','TRAY')),
    CONSTRAINT ck_sc_rate CHECK (rate >= 0 AND (kind <> 'PERCENT' OR rate <= 100)),
    INDEX ix_sc_shop (retailer_id, id)
);

-- Cut that the owner has paid to a shop.
CREATE TABLE shop_cut_payments (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    retailer_id     BIGINT UNSIGNED NOT NULL,
    amount          DECIMAL(10,2) NOT NULL,
    mode            VARCHAR(10)   NOT NULL,
    reference       VARCHAR(60)   NULL,
    idempotency_key VARCHAR(64)   NOT NULL,
    created_by      BIGINT UNSIGNED NOT NULL,
    created_at      DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_scp_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_scp_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT uq_scp_idem UNIQUE (retailer_id, idempotency_key),
    CONSTRAINT ck_scp_amount CHECK (amount > 0),
    CONSTRAINT ck_scp_mode CHECK (mode IN ('CASH','UPI'))
);
