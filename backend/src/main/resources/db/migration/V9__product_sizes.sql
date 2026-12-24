-- One egg variety can be sold in several sizes (1, 6, 12 or 30 eggs), each with its own price.
-- All sizes use the same egg stock. products.sale_unit, unit_size and current_price stay as the main size,
-- in which shops ask the farm for eggs.
CREATE TABLE product_sizes (
    product_id BIGINT UNSIGNED   NOT NULL,
    sale_unit  VARCHAR(20)       NOT NULL,
    unit_size  SMALLINT UNSIGNED NOT NULL,
    price      DECIMAL(10,2)     NOT NULL,
    PRIMARY KEY (product_id, sale_unit),
    CONSTRAINT fk_ps_product FOREIGN KEY (product_id) REFERENCES products(id),
    CONSTRAINT ck_ps_unit CHECK (sale_unit IN ('PIECE','PACK_6','PACK_12','TRAY_30')),
    CONSTRAINT ck_ps_price CHECK (price > 0)
);

INSERT INTO product_sizes (product_id, sale_unit, unit_size, price)
SELECT id, sale_unit, unit_size, current_price FROM products;

ALTER TABLE product_prices ADD COLUMN sale_unit VARCHAR(20) NULL AFTER product_id;
UPDATE product_prices pp JOIN products p ON p.id = pp.product_id SET pp.sale_unit = p.sale_unit;
ALTER TABLE product_prices
    MODIFY sale_unit VARCHAR(20) NOT NULL,
    ADD CONSTRAINT uq_pp_size UNIQUE (product_id, sale_unit, effective_from),
    DROP INDEX uq_pp;

-- The size comes from the order itself, because the product's size may have been changed since.
ALTER TABLE order_items ADD COLUMN sale_unit VARCHAR(20) NULL AFTER product_name_snapshot;
UPDATE order_items SET sale_unit = CASE egg_qty DIV unit_count
    WHEN 6 THEN 'PACK_6' WHEN 12 THEN 'PACK_12' WHEN 30 THEN 'TRAY_30' ELSE 'PIECE' END;
ALTER TABLE order_items
    MODIFY sale_unit VARCHAR(20) NOT NULL,
    ADD CONSTRAINT uq_oi_size UNIQUE (order_id, product_id, sale_unit),
    DROP INDEX uq_oi;
