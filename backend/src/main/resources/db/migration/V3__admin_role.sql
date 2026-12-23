-- The admin holds the technical controls; the owner keeps the daily farm work.
ALTER TABLE users DROP CHECK ck_users_role;
ALTER TABLE users ADD CONSTRAINT ck_users_role CHECK (role IN ('ADMIN','OWNER','FARM_STAFF','RETAILER','CUSTOMER'));
