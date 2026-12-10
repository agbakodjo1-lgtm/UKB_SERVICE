CREATE TABLE IF NOT EXISTS coupon_payments (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    order_id CHAR(32) NOT NULL,
    user_id INT NOT NULL,
    coupon_id INT NOT NULL,
    provider VARCHAR(32) NOT NULL,
    phone_number VARCHAR(20) NOT NULL,
    amount INT NOT NULL,
    callback_token_hash CHAR(64) NOT NULL,
    provider_reference VARCHAR(100) NULL,
    status ENUM('PENDING', 'SUCCESSFUL', 'FAILED') NOT NULL DEFAULT 'PENDING',
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_coupon_payment_order (order_id),
    KEY idx_coupon_payment_user_coupon_status (user_id, coupon_id, status),
    KEY idx_coupon_payment_created_status (created_at, status)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
