-- Items other than eggs, sold by piece, weight or volume. Stock stays a whole number: eggs, pieces, grams or millilitres.
ALTER TABLE products
    ADD COLUMN base_unit VARCHAR(10) NOT NULL DEFAULT 'EGG' AFTER description,
    ADD CONSTRAINT ck_prod_base CHECK (base_unit IN ('EGG','PIECE','GRAM','ML')),
    DROP CHECK ck_prod_unit;
-- Which sizes exist is checked by the backend (CatalogService).
ALTER TABLE product_sizes DROP CHECK ck_ps_unit;
