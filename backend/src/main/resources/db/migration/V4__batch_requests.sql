-- A shop asks the farm for eggs. Accepted requests are sent as a normal dispatch.
CREATE TABLE batch_requests (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    request_no  VARCHAR(30)  NOT NULL UNIQUE,
    retailer_id BIGINT UNSIGNED NOT NULL,
    needed_by   DATE         NOT NULL,
    remarks     VARCHAR(300) NULL,
    status      VARCHAR(15)  NOT NULL DEFAULT 'PENDING',
    owner_note  VARCHAR(300) NULL,
    dispatch_id BIGINT UNSIGNED NULL,
    created_by  BIGINT UNSIGNED NOT NULL,
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_br_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_br_dispatch FOREIGN KEY (dispatch_id) REFERENCES stock_dispatches(id),
    CONSTRAINT fk_br_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT ck_br_status CHECK (status IN ('PENDING','ACCEPTED','REJECTED','WITHDRAWN')),
    INDEX ix_br_retailer (retailer_id, id),
    INDEX ix_br_status (status)
);

-- Quantities are in eggs; unit_size keeps the tray or pack size the shop asked in.
CREATE TABLE batch_request_items (
    id            BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    request_id    BIGINT UNSIGNED NOT NULL,
    product_id    BIGINT UNSIGNED NOT NULL,
    unit_size     SMALLINT UNSIGNED NOT NULL,
    requested_qty INT UNSIGNED NOT NULL,
    accepted_qty  INT UNSIGNED NULL,
    CONSTRAINT fk_bri_request FOREIGN KEY (request_id) REFERENCES batch_requests(id),
    CONSTRAINT fk_bri_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT uq_bri UNIQUE (request_id, product_id),
    CONSTRAINT ck_bri_qty CHECK (requested_qty > 0)
);

CREATE TABLE batch_request_history (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    request_id      BIGINT UNSIGNED NOT NULL,
    status          VARCHAR(15)  NOT NULL,
    changed_by      BIGINT UNSIGNED NOT NULL,
    changed_by_role VARCHAR(20)  NOT NULL,
    note            VARCHAR(300) NULL,
    changed_at      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_brh_request FOREIGN KEY (request_id) REFERENCES batch_requests(id),
    CONSTRAINT fk_brh_user FOREIGN KEY (changed_by) REFERENCES users(id)
);
