-- Until when the owner and the shops may use the app. The newest row counts; no row or no date means no limit.
CREATE TABLE app_validity (
    id          BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY,
    action      VARCHAR(10)  NOT NULL,
    valid_until DATE         NULL,
    created_by  BIGINT UNSIGNED NOT NULL,
    created_at  DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    CONSTRAINT fk_av_user FOREIGN KEY (created_by) REFERENCES users(id),
    CONSTRAINT ck_av_action CHECK (action IN ('SET','STOP','NO_LIMIT'))
);
