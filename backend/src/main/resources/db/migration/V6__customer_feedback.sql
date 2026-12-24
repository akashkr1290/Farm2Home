-- One rating per delivered order.
CREATE TABLE customer_feedback (
    order_id    BIGINT UNSIGNED PRIMARY KEY,
    customer_id BIGINT UNSIGNED NOT NULL,
    retailer_id BIGINT UNSIGNED NOT NULL,
    rating      TINYINT UNSIGNED NOT NULL,
    remarks     VARCHAR(300) NULL,
    created_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_cf_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_cf_customer FOREIGN KEY (customer_id) REFERENCES users(id),
    CONSTRAINT fk_cf_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT ck_cf_rating CHECK (rating BETWEEN 1 AND 5),
    INDEX ix_cf_retailer (retailer_id, created_at),
    INDEX ix_cf_created (created_at)
);
