-- Customers register with a password; the code that confirms the account goes by email (or SMS when enabled).

ALTER TABLE users
    ADD COLUMN email_verified BOOLEAN NOT NULL DEFAULT FALSE AFTER email,
    -- only a confirmed email can be used to log in, so only those must be unique
    ADD COLUMN login_email VARCHAR(120) GENERATED ALWAYS AS (IF(email_verified, LOWER(email), NULL)) STORED,
    ADD CONSTRAINT uq_users_login_email_role UNIQUE (login_email, role);

CREATE TABLE account_otps (
    id            BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    purpose       VARCHAR(10)  NOT NULL,
    destination   VARCHAR(120) NOT NULL,          -- email address or mobile number
    user_id       BIGINT UNSIGNED NULL,           -- RESET: whose password
    -- REGISTER: the account to create once the code is confirmed
    full_name     VARCHAR(100) NULL,
    mobile        VARCHAR(15)  NULL,
    email         VARCHAR(120) NULL,
    password_hash VARCHAR(100) NULL,
    language      VARCHAR(5)   NULL,
    otp_hash      CHAR(64)     NOT NULL,
    expires_at    DATETIME(3)  NOT NULL,
    attempts      TINYINT UNSIGNED NOT NULL DEFAULT 0,
    consumed      BOOLEAN      NOT NULL DEFAULT FALSE,
    created_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT ck_account_otps_purpose CHECK (purpose IN ('REGISTER','RESET')),
    CONSTRAINT fk_account_otps_user FOREIGN KEY (user_id) REFERENCES users(id),
    INDEX ix_account_otps_dest (destination, purpose, created_at)
);
