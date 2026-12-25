-- Cash a shop has collected for the owner. The owner's money with the shop is the sum of the rows; rows are never changed or
-- deleted. It starts at zero: sales before this update are not counted. UPI and online payments go straight to the owner.
CREATE TABLE shop_ledger (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    account     VARCHAR(10)   NOT NULL,
    retailer_id BIGINT UNSIGNED NOT NULL,
    type        VARCHAR(20)   NOT NULL,
    amount      DECIMAL(10,2) NOT NULL,
    ref_id      BIGINT UNSIGNED NOT NULL,
    ref_no      VARCHAR(40)   NULL,
    created_at  DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_sl_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT uq_sl_ref UNIQUE (account, type, ref_id),
    INDEX ix_sl_shop (account, retailer_id, id)
);

-- Money given to the owner: SENT until the owner has counted it. received_amount can be less than amount.
CREATE TABLE cash_handovers (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    retailer_id     BIGINT UNSIGNED NOT NULL,
    dispatch_id     BIGINT UNSIGNED NULL,
    amount          DECIMAL(10,2) NOT NULL,
    received_amount DECIMAL(10,2) NULL,
    mode            VARCHAR(10)   NOT NULL,
    reference       VARCHAR(60)   NULL,
    photo_file      VARCHAR(60)   NULL,
    status          VARCHAR(15)   NOT NULL DEFAULT 'SENT',
    owner_note      VARCHAR(200)  NULL,
    by_owner        BOOLEAN       NOT NULL DEFAULT FALSE,
    idempotency_key VARCHAR(64)   NOT NULL,
    created_by      BIGINT UNSIGNED NOT NULL,
    created_at      DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    decided_by      BIGINT UNSIGNED NULL,
    decided_at      DATETIME(3)   NULL,
    CONSTRAINT fk_ch_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_ch_dispatch FOREIGN KEY (dispatch_id) REFERENCES stock_dispatches(id),
    CONSTRAINT fk_ch_created FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT fk_ch_decided FOREIGN KEY (decided_by) REFERENCES users(id),
    CONSTRAINT uq_ch_idem UNIQUE (retailer_id, idempotency_key),
    CONSTRAINT ck_ch_amount CHECK (amount > 0 AND (received_amount IS NULL OR received_amount BETWEEN 0.01 AND amount)),
    CONSTRAINT ck_ch_mode CHECK (mode IN ('CASH','UPI')),
    CONSTRAINT ck_ch_status CHECK (status IN ('SENT','RECEIVED','NOT_RECEIVED')),
    INDEX ix_ch_status (status, retailer_id)
);
