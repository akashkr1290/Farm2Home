-- Eggs sold at the shop's counter, also large orders for parties. The stock goes down at once.
CREATE TABLE counter_sales (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    sale_no         VARCHAR(20)   NOT NULL UNIQUE,
    retailer_id     BIGINT UNSIGNED NOT NULL,
    buyer_name      VARCHAR(100)  NULL,
    buyer_mobile    VARCHAR(15)   NULL,
    items_total     DECIMAL(10,2) NOT NULL,
    discount        DECIMAL(10,2) NOT NULL DEFAULT 0,
    grand_total     DECIMAL(10,2) NOT NULL,
    pay_mode        VARCHAR(10)   NOT NULL,
    status          VARCHAR(10)   NOT NULL DEFAULT 'DONE',
    cancel_reason   VARCHAR(200)  NULL,
    cancelled_at    DATETIME(3)   NULL,
    idempotency_key VARCHAR(64)   NOT NULL,
    sold_by         BIGINT UNSIGNED NOT NULL,
    created_at      DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_cs_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_cs_user FOREIGN KEY (sold_by) REFERENCES users(id),
    CONSTRAINT uq_cs_idem UNIQUE (retailer_id, idempotency_key),
    CONSTRAINT ck_cs_mode CHECK (pay_mode IN ('CASH','UPI')),
    CONSTRAINT ck_cs_status CHECK (status IN ('DONE','CANCELLED')),
    CONSTRAINT ck_cs_total CHECK (discount >= 0 AND discount <= items_total),
    INDEX ix_cs_created (created_at)
);

CREATE TABLE counter_sale_items (
    id           BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    sale_id      BIGINT UNSIGNED NOT NULL,
    product_id   BIGINT UNSIGNED NOT NULL,
    product_name VARCHAR(60)   NOT NULL,
    sale_unit    VARCHAR(20)   NOT NULL,
    unit_count   INT UNSIGNED  NOT NULL,
    egg_qty      INT UNSIGNED  NOT NULL,
    unit_price   DECIMAL(10,2) NOT NULL,
    line_total   DECIMAL(10,2) NOT NULL,
    CONSTRAINT fk_csi_sale FOREIGN KEY (sale_id) REFERENCES counter_sales(id),
    CONSTRAINT fk_csi_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT uq_csi UNIQUE (sale_id, product_id, sale_unit),
    CONSTRAINT ck_csi_qty CHECK (egg_qty > 0)
);

-- From which batches the eggs came, to give them back when a sale is cancelled.
CREATE TABLE counter_sale_batches (
    sale_item_id          BIGINT UNSIGNED NOT NULL,
    retailer_inventory_id BIGINT UNSIGNED NOT NULL,
    batch_id              BIGINT UNSIGNED NOT NULL,
    qty                   INT UNSIGNED NOT NULL,
    PRIMARY KEY (sale_item_id, retailer_inventory_id),
    CONSTRAINT fk_csb_item FOREIGN KEY (sale_item_id) REFERENCES counter_sale_items(id),
    CONSTRAINT fk_csb_inv FOREIGN KEY (retailer_inventory_id) REFERENCES retailer_inventory(id),
    CONSTRAINT fk_csb_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id)
);
