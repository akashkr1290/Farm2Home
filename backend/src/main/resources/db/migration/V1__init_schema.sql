-- EDIDS initial schema (SRS v1.1, Section 11). All quantities are in eggs (pieces).

CREATE TABLE retailers (
    id                BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    code              VARCHAR(30)  NOT NULL UNIQUE,
    shop_name         VARCHAR(120) NOT NULL,
    contact_person    VARCHAR(100) NOT NULL,
    contact_mobile    VARCHAR(15)  NOT NULL UNIQUE,
    address           VARCHAR(300) NOT NULL,
    pincode           CHAR(6)      NOT NULL,
    latitude          DECIMAL(9,6) NOT NULL,
    longitude         DECIMAL(9,6) NOT NULL,
    service_radius_km DECIMAL(5,2) NOT NULL DEFAULT 3.00,
    opening_time      TIME         NOT NULL DEFAULT '07:00:00',
    closing_time      TIME         NOT NULL DEFAULT '21:00:00',
    auto_accept       BOOLEAN      NOT NULL DEFAULT FALSE,
    status            VARCHAR(20)  NOT NULL DEFAULT 'ACTIVE',
    created_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at        DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT ck_retailer_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE users (
    id                 BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    role               VARCHAR(20)  NOT NULL,
    full_name          VARCHAR(100) NOT NULL,
    mobile             VARCHAR(15)  NOT NULL,
    email              VARCHAR(120) NULL,
    password_hash      VARCHAR(100) NULL,
    retailer_id        BIGINT UNSIGNED NULL,
    preferred_language VARCHAR(5)   NOT NULL DEFAULT 'hi',
    status             VARCHAR(20)  NOT NULL DEFAULT 'ACTIVE',
    failed_login_count TINYINT UNSIGNED NOT NULL DEFAULT 0,
    locked_until       DATETIME(3)  NULL,
    last_login_at      DATETIME(3)  NULL,
    created_at         DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at         DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT uq_users_mobile_role UNIQUE (mobile, role),
    CONSTRAINT fk_users_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT ck_users_role CHECK (role IN ('OWNER','FARM_STAFF','RETAILER','CUSTOMER')),
    CONSTRAINT ck_users_status CHECK (status IN ('ACTIVE','INACTIVE','LOCKED'))
);

CREATE TABLE customer_addresses (
    id            BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id       BIGINT UNSIGNED NOT NULL,
    label         VARCHAR(30)  NULL,
    address_line1 VARCHAR(200) NOT NULL,
    address_line2 VARCHAR(200) NULL,
    landmark      VARCHAR(100) NULL,
    locality      VARCHAR(100) NULL,
    city          VARCHAR(60)  NOT NULL,
    pincode       CHAR(6)      NOT NULL,
    latitude      DECIMAL(9,6) NOT NULL,
    longitude     DECIMAL(9,6) NOT NULL,
    is_default    BOOLEAN      NOT NULL DEFAULT FALSE,
    is_deleted    BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_addr_user FOREIGN KEY (user_id) REFERENCES users(id),
    INDEX ix_addr_pincode (pincode)
);

CREATE TABLE retailer_service_areas (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    retailer_id BIGINT UNSIGNED NOT NULL,
    pincode     CHAR(6)      NOT NULL,
    locality    VARCHAR(100) NOT NULL DEFAULT '',
    is_active   BOOLEAN      NOT NULL DEFAULT TRUE,
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_rsa_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT uq_rsa UNIQUE (retailer_id, pincode, locality),
    INDEX ix_rsa_pincode (pincode)
);

CREATE TABLE products (
    id                  BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    name                VARCHAR(60)  NOT NULL UNIQUE,
    name_hi             VARCHAR(60)  NULL,
    description         VARCHAR(500) NULL,
    sale_unit           VARCHAR(20)  NOT NULL,
    unit_size           SMALLINT UNSIGNED NOT NULL,
    current_price       DECIMAL(10,2) NOT NULL,
    image_url           VARCHAR(300) NULL,
    low_stock_threshold INT UNSIGNED NOT NULL DEFAULT 60,
    near_expiry_days    TINYINT UNSIGNED NOT NULL DEFAULT 3,
    status              VARCHAR(20)  NOT NULL DEFAULT 'ACTIVE',
    created_at          DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at          DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT ck_prod_unit CHECK (sale_unit IN ('PIECE','PACK_6','PACK_12','TRAY_30')),
    CONSTRAINT ck_prod_price CHECK (current_price > 0),
    CONSTRAINT ck_prod_status CHECK (status IN ('ACTIVE','INACTIVE'))
);

CREATE TABLE product_prices (
    id             BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    product_id     BIGINT UNSIGNED NOT NULL,
    price          DECIMAL(10,2) NOT NULL,
    effective_from DATETIME(3)   NOT NULL,
    created_by     BIGINT UNSIGNED NOT NULL,
    created_at     DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_pp_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT fk_pp_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT uq_pp UNIQUE (product_id, effective_from)
);

CREATE TABLE egg_batches (
    id               BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    batch_code       VARCHAR(40)  NOT NULL UNIQUE,
    product_id       BIGINT UNSIGNED NOT NULL,
    collection_date  DATE         NOT NULL,
    packing_date     DATE         NULL,
    best_before_date DATE         NOT NULL,
    initial_qty      INT UNSIGNED NOT NULL,
    status           VARCHAR(20)  NOT NULL DEFAULT 'ACTIVE',
    remarks          VARCHAR(300) NULL,
    created_by       BIGINT UNSIGNED NOT NULL,
    created_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_batch_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT fk_batch_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT ck_batch_status CHECK (status IN ('ACTIVE','BLOCKED','EXPIRED','CLOSED')),
    CONSTRAINT ck_batch_qty CHECK (initial_qty > 0),
    INDEX ix_batch_bb (best_before_date)
);

CREATE TABLE farm_inventory (
    id             BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    batch_id       BIGINT UNSIGNED NOT NULL UNIQUE,
    product_id     BIGINT UNSIGNED NOT NULL,
    on_hand_qty    INT UNSIGNED NOT NULL DEFAULT 0,
    blocked_qty    INT UNSIGNED NOT NULL DEFAULT 0,
    in_transit_qty INT UNSIGNED NOT NULL DEFAULT 0,
    version        INT UNSIGNED NOT NULL DEFAULT 0,
    updated_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_fi_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id),
    CONSTRAINT fk_fi_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT ck_fi_qty CHECK (blocked_qty <= on_hand_qty)
);

CREATE TABLE retailer_inventory (
    id               BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    retailer_id      BIGINT UNSIGNED NOT NULL,
    batch_id         BIGINT UNSIGNED NOT NULL,
    product_id       BIGINT UNSIGNED NOT NULL,
    best_before_date DATE         NOT NULL,
    on_hand_qty      INT UNSIGNED NOT NULL DEFAULT 0,
    reserved_qty     INT UNSIGNED NOT NULL DEFAULT 0,
    blocked_qty      INT UNSIGNED NOT NULL DEFAULT 0,
    version          INT UNSIGNED NOT NULL DEFAULT 0,
    updated_at       DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_ri_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_ri_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id),
    CONSTRAINT fk_ri_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT uq_ri UNIQUE (retailer_id, batch_id),
    CONSTRAINT ck_ri_qty CHECK (reserved_qty + blocked_qty <= on_hand_qty),
    INDEX ix_ri_fefo (retailer_id, product_id, best_before_date)
);

CREATE TABLE stock_dispatches (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    dispatch_no     VARCHAR(30)  NOT NULL UNIQUE,
    retailer_id     BIGINT UNSIGNED NOT NULL,
    status          VARCHAR(25)  NOT NULL,
    dispatched_at   DATETIME(3)  NULL,
    dispatched_by   BIGINT UNSIGNED NULL,
    received_at     DATETIME(3)  NULL,
    received_by     BIGINT UNSIGNED NULL,
    vehicle_or_note VARCHAR(200) NULL,
    remarks         VARCHAR(300) NULL,
    created_at      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_sd_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_sd_by FOREIGN KEY (dispatched_by) REFERENCES users(id),
    CONSTRAINT fk_sd_rcv FOREIGN KEY (received_by) REFERENCES users(id),
    CONSTRAINT ck_sd_status CHECK (status IN ('DRAFT','DISPATCHED','RECEIVED','PARTIALLY_RECEIVED','CLOSED','CANCELLED'))
);

CREATE TABLE stock_dispatch_items (
    id                     BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    dispatch_id            BIGINT UNSIGNED NOT NULL,
    batch_id               BIGINT UNSIGNED NOT NULL,
    product_id             BIGINT UNSIGNED NOT NULL,
    dispatched_qty         INT UNSIGNED NOT NULL,
    received_qty           INT UNSIGNED NULL,
    damaged_qty            INT UNSIGNED NULL,
    short_qty              INT UNSIGNED NULL,
    discrepancy_resolution VARCHAR(30)  NULL,
    CONSTRAINT fk_sdi_dispatch FOREIGN KEY (dispatch_id) REFERENCES stock_dispatches(id),
    CONSTRAINT fk_sdi_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id),
    CONSTRAINT fk_sdi_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT uq_sdi UNIQUE (dispatch_id, batch_id),
    CONSTRAINT ck_sdi_qty CHECK (dispatched_qty > 0)
);

CREATE TABLE orders (
    id                        BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_no                  VARCHAR(30)  NOT NULL UNIQUE,
    customer_id               BIGINT UNSIGNED NOT NULL,
    address_id                BIGINT UNSIGNED NOT NULL,
    delivery_address_snapshot JSON         NOT NULL,
    retailer_id               BIGINT UNSIGNED NOT NULL,
    status                    VARCHAR(30)  NOT NULL,
    payment_method            VARCHAR(10)  NOT NULL,
    payment_status            VARCHAR(20)  NOT NULL,
    items_total               DECIMAL(10,2) NOT NULL,
    delivery_charge           DECIMAL(10,2) NOT NULL,
    grand_total               DECIMAL(10,2) NOT NULL,
    idempotency_key           VARCHAR(64)  NOT NULL,
    delivery_code             CHAR(4)      NULL,
    cancel_reason             VARCHAR(200) NULL,
    confirmed_at              DATETIME(3)  NOT NULL,
    accepted_at               DATETIME(3)  NULL,
    preparing_at              DATETIME(3)  NULL,
    out_for_delivery_at       DATETIME(3)  NULL,
    delivered_at              DATETIME(3)  NULL,
    failed_at                 DATETIME(3)  NULL,
    cancelled_at              DATETIME(3)  NULL,
    created_at                DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at                DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_o_customer FOREIGN KEY (customer_id) REFERENCES users(id),
    CONSTRAINT fk_o_address FOREIGN KEY (address_id) REFERENCES customer_addresses(id),
    CONSTRAINT fk_o_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT uq_o_idem UNIQUE (customer_id, idempotency_key),
    CONSTRAINT ck_o_status CHECK (status IN ('CONFIRMED','ACCEPTED_BY_RETAILER','PREPARING','OUT_FOR_DELIVERY','DELIVERED','DELIVERY_FAILED','CANCELLED')),
    CONSTRAINT ck_o_pm CHECK (payment_method IN ('COD','ONLINE')),
    CONSTRAINT ck_o_ps CHECK (payment_status IN ('PENDING','PAID','FAILED','REFUND_PENDING','REFUNDED','CANCELLED')),
    INDEX ix_o_retailer_status (retailer_id, status),
    INDEX ix_o_status (status),
    INDEX ix_o_confirmed (confirmed_at)
);

CREATE TABLE order_items (
    id                    BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id              BIGINT UNSIGNED NOT NULL,
    product_id            BIGINT UNSIGNED NOT NULL,
    product_name_snapshot VARCHAR(60)  NOT NULL,
    unit_count            INT UNSIGNED NOT NULL,
    egg_qty               INT UNSIGNED NOT NULL,
    unit_price            DECIMAL(10,2) NOT NULL,
    line_total            DECIMAL(10,2) NOT NULL,
    CONSTRAINT fk_oi_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_oi_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT uq_oi UNIQUE (order_id, product_id),
    CONSTRAINT ck_oi_qty CHECK (unit_count > 0)
);

CREATE TABLE order_item_batches (
    id                    BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_item_id         BIGINT UNSIGNED NOT NULL,
    retailer_inventory_id BIGINT UNSIGNED NOT NULL,
    batch_id              BIGINT UNSIGNED NOT NULL,
    qty                   INT UNSIGNED NOT NULL,
    CONSTRAINT fk_oib_item FOREIGN KEY (order_item_id) REFERENCES order_items(id),
    CONSTRAINT fk_oib_ri FOREIGN KEY (retailer_inventory_id) REFERENCES retailer_inventory(id),
    CONSTRAINT fk_oib_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id),
    CONSTRAINT uq_oib UNIQUE (order_item_id, batch_id)
);

CREATE TABLE retailer_allocations (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id        BIGINT UNSIGNED NOT NULL,
    retailer_id     BIGINT UNSIGNED NOT NULL,
    allocation_type VARCHAR(10)  NOT NULL,
    distance_km     DECIMAL(6,2) NULL,
    allocated_by    BIGINT UNSIGNED NULL,
    status          VARCHAR(15)  NOT NULL DEFAULT 'ACTIVE',
    reason          VARCHAR(200) NULL,
    allocated_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    released_at     DATETIME(3)  NULL,
    CONSTRAINT fk_ra_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_ra_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_ra_user FOREIGN KEY (allocated_by) REFERENCES users(id),
    CONSTRAINT ck_ra_type CHECK (allocation_type IN ('AUTO','MANUAL')),
    CONSTRAINT ck_ra_status CHECK (status IN ('ACTIVE','RELEASED'))
);

CREATE TABLE deliveries (
    id                   BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id             BIGINT UNSIGNED NOT NULL,
    retailer_id          BIGINT UNSIGNED NOT NULL,
    attempt_no           TINYINT UNSIGNED NOT NULL,
    delivered_by_user_id BIGINT UNSIGNED NULL,
    out_for_delivery_at  DATETIME(3)  NULL,
    delivered_at         DATETIME(3)  NULL,
    failed_at            DATETIME(3)  NULL,
    failure_reason       VARCHAR(30)  NULL,
    remarks              VARCHAR(300) NULL,
    CONSTRAINT fk_d_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_d_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_d_user FOREIGN KEY (delivered_by_user_id) REFERENCES users(id),
    CONSTRAINT uq_d UNIQUE (order_id, attempt_no)
);

CREATE TABLE payments (
    id                 BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id           BIGINT UNSIGNED NOT NULL,
    method             VARCHAR(10)   NOT NULL,
    amount             DECIMAL(10,2) NOT NULL,
    status             VARCHAR(20)   NOT NULL,
    gateway_order_id   VARCHAR(50)   NULL UNIQUE,
    gateway_payment_id VARCHAR(50)   NULL UNIQUE,
    gateway_refund_id  VARCHAR(50)   NULL,
    collected_by       BIGINT UNSIGNED NULL,
    collected_mode     VARCHAR(10)   NULL,
    paid_at            DATETIME(3)   NULL,
    failure_reason     VARCHAR(200)  NULL,
    created_at         DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    updated_at         DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_p_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_p_user FOREIGN KEY (collected_by) REFERENCES users(id),
    CONSTRAINT ck_p_method CHECK (method IN ('COD','ONLINE')),
    CONSTRAINT ck_p_status CHECK (status IN ('PENDING','PAID','FAILED','REFUND_PENDING','REFUNDED','CANCELLED')),
    INDEX ix_p_order (order_id)
);

CREATE TABLE payment_events (
    id               BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    gateway_event_id VARCHAR(80)  NOT NULL UNIQUE,
    event_type       VARCHAR(50)  NOT NULL,
    payload          JSON         NOT NULL,
    processed        BOOLEAN      NOT NULL DEFAULT FALSE,
    received_at      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3)
);

CREATE TABLE order_status_history (
    id              BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    order_id        BIGINT UNSIGNED NOT NULL,
    from_status     VARCHAR(30)  NULL,
    to_status       VARCHAR(30)  NOT NULL,
    changed_by      BIGINT UNSIGNED NULL,
    changed_by_role VARCHAR(20)  NOT NULL,
    reason          VARCHAR(200) NULL,
    changed_at      DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_osh_order FOREIGN KEY (order_id) REFERENCES orders(id),
    CONSTRAINT fk_osh_user FOREIGN KEY (changed_by) REFERENCES users(id),
    INDEX ix_osh_order (order_id)
);

-- Insert-only stock ledger. Application never updates or deletes rows here.
CREATE TABLE stock_transactions (
    id             BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    txn_type       VARCHAR(25)  NOT NULL,
    location_type  VARCHAR(10)  NOT NULL,
    retailer_id    BIGINT UNSIGNED NULL,
    batch_id       BIGINT UNSIGNED NOT NULL,
    product_id     BIGINT UNSIGNED NOT NULL,
    qty            INT UNSIGNED NOT NULL,
    on_hand_after  INT UNSIGNED NOT NULL,
    reserved_after INT UNSIGNED NOT NULL,
    blocked_after  INT UNSIGNED NOT NULL,
    ref_type       VARCHAR(20)  NULL,
    ref_id         BIGINT UNSIGNED NULL,
    reason         VARCHAR(200) NULL,
    created_by     BIGINT UNSIGNED NULL,
    created_at     DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_st_retailer FOREIGN KEY (retailer_id) REFERENCES retailers(id),
    CONSTRAINT fk_st_batch FOREIGN KEY (batch_id) REFERENCES egg_batches(id),
    CONSTRAINT fk_st_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT fk_st_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT ck_st_loc CHECK (location_type IN ('FARM','RETAILER')),
    CONSTRAINT ck_st_qty CHECK (qty > 0),
    INDEX ix_st_type (txn_type),
    INDEX ix_st_created (created_at),
    INDEX ix_st_ref (ref_type, ref_id)
);

CREATE TABLE notifications (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id     BIGINT UNSIGNED NOT NULL,
    type        VARCHAR(40)  NOT NULL,
    title       VARCHAR(120) NOT NULL,
    body        VARCHAR(500) NOT NULL,
    ref_type    VARCHAR(20)  NULL,
    ref_id      BIGINT UNSIGNED NULL,
    channel     VARCHAR(10)  NOT NULL DEFAULT 'PUSH',
    send_status VARCHAR(15)  NOT NULL DEFAULT 'QUEUED',
    is_read     BOOLEAN      NOT NULL DEFAULT FALSE,
    sent_at     DATETIME(3)  NULL,
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_n_user FOREIGN KEY (user_id) REFERENCES users(id),
    INDEX ix_n_user (user_id, is_read)
);

CREATE TABLE device_tokens (
    id           BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id      BIGINT UNSIGNED NOT NULL,
    token        VARCHAR(255) NOT NULL UNIQUE,
    platform     VARCHAR(10)  NOT NULL DEFAULT 'ANDROID',
    last_seen_at DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_dt_user FOREIGN KEY (user_id) REFERENCES users(id)
);

CREATE TABLE otp_requests (
    id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    mobile     VARCHAR(15)  NOT NULL,
    otp_hash   VARCHAR(100) NOT NULL,
    expires_at DATETIME(3)  NOT NULL,
    attempts   TINYINT UNSIGNED NOT NULL DEFAULT 0,
    consumed   BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    INDEX ix_otp_mobile (mobile, created_at)
);

CREATE TABLE refresh_tokens (
    id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id    BIGINT UNSIGNED NOT NULL,
    token_hash CHAR(64)     NOT NULL UNIQUE,
    expires_at DATETIME(3)  NOT NULL,
    revoked    BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_rt_user FOREIGN KEY (user_id) REFERENCES users(id)
);

CREATE TABLE settings (
    setting_key VARCHAR(60)  PRIMARY KEY,
    value       VARCHAR(500) NOT NULL,
    updated_by  BIGINT UNSIGNED NULL,
    updated_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3) ON UPDATE CURRENT_TIMESTAMP(3)
);

CREATE TABLE audit_logs (
    id         BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    user_id    BIGINT UNSIGNED NULL,
    action     VARCHAR(60)  NOT NULL,
    entity     VARCHAR(40)  NOT NULL,
    entity_id  BIGINT UNSIGNED NULL,
    old_value  JSON         NULL,
    new_value  JSON         NULL,
    created_at DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    INDEX ix_audit_entity (entity, entity_id)
);

CREATE TABLE order_rejections (
    id            BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    customer_id   BIGINT UNSIGNED NULL,
    pincode       CHAR(6)      NULL,
    product_id    BIGINT UNSIGNED NULL,
    requested_qty INT UNSIGNED NULL,
    reason        VARCHAR(40)  NOT NULL,
    created_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    INDEX ix_rej_pin (pincode, created_at)
);

-- Proposed defaults from SRS Section 9 (owner can change via settings API).
INSERT INTO settings (setting_key, value) VALUES
 ('min_order_value', '50.00'),
 ('free_delivery_above', '200.00'),
 ('delivery_charge', '20.00'),
 ('max_units_per_item', '50'),
 ('retailer_accept_timeout_min', '5'),
 ('customer_cancel_until', 'PREPARING'),
 ('unpaid_online_auto_cancel_min', '0'),
 ('unpaid_online_convert_to_cod', 'true'),
 ('expected_delivery_text', '30-60 min');
