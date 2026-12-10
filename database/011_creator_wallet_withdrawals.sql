ALTER TABLE coupon_payments
    ADD COLUMN IF NOT EXISTS seller_user_id INT NULL,
    ADD COLUMN IF NOT EXISTS network_code_snapshot VARCHAR(50) NULL,
    ADD COLUMN IF NOT EXISTS coupon_title_snapshot VARCHAR(255) NULL,
    ADD KEY IF NOT EXISTS idx_coupon_payment_seller_status (seller_user_id, status);

UPDATE coupon_payments
INNER JOIN coupons ON coupons.id = coupon_payments.coupon_id
INNER JOIN networks ON networks.network_code = coupons.network_code
SET coupon_payments.seller_user_id = networks.owner_id,
    coupon_payments.network_code_snapshot = networks.network_code,
    coupon_payments.coupon_title_snapshot = coupons.title
WHERE coupon_payments.seller_user_id IS NULL
  AND coupons.network_code IS NOT NULL
  AND coupons.network_code <> '';

CREATE TABLE IF NOT EXISTS creator_wallets (
    user_id INT NOT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS creator_wallet_transactions (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    owner_user_id INT NOT NULL,
    transaction_type ENUM('COUPON_SALE', 'WITHDRAWAL_REQUEST', 'WITHDRAWAL_REFUND') NOT NULL,
    amount BIGINT NOT NULL,
    coupon_payment_id BIGINT UNSIGNED NULL,
    withdrawal_id BIGINT UNSIGNED NULL,
    network_code VARCHAR(50) NULL,
    coupon_id INT NULL,
    coupon_title VARCHAR(255) NULL,
    buyer_user_id INT NULL,
    buyer_name VARCHAR(255) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_wallet_tx_payment (coupon_payment_id),
    UNIQUE KEY uq_wallet_tx_withdrawal_type (withdrawal_id, transaction_type),
    KEY idx_wallet_tx_owner_created (owner_user_id, created_at, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS creator_withdrawals (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    user_id INT NOT NULL,
    requested_amount BIGINT UNSIGNED NOT NULL,
    fee_amount BIGINT UNSIGNED NOT NULL,
    payout_amount BIGINT UNSIGNED NOT NULL,
    provider VARCHAR(32) NOT NULL,
    phone_number VARCHAR(20) NOT NULL,
    status ENUM('REQUESTED', 'APPROVED', 'REJECTED', 'PAID') NOT NULL DEFAULT 'REQUESTED',
    admin_user_id INT NULL,
    admin_note VARCHAR(500) NULL,
    payout_reference VARCHAR(100) NULL,
    created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    paid_at TIMESTAMP NULL DEFAULT NULL,
    PRIMARY KEY (id),
    KEY idx_creator_withdrawal_user_created (user_id, created_at, id),
    KEY idx_creator_withdrawal_status_created (status, created_at, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO creator_wallets (user_id)
SELECT DISTINCT coupon_payments.seller_user_id
FROM coupon_payments
WHERE coupon_payments.status = 'SUCCESSFUL'
  AND coupon_payments.seller_user_id IS NOT NULL
  AND coupon_payments.network_code_snapshot IS NOT NULL
  AND coupon_payments.network_code_snapshot <> '';

INSERT IGNORE INTO creator_wallet_transactions (
    owner_user_id,
    transaction_type,
    amount,
    coupon_payment_id,
    network_code,
    coupon_id,
    coupon_title,
    buyer_user_id,
    buyer_name
)
SELECT
    coupon_payments.seller_user_id,
    'COUPON_SALE',
    coupon_payments.amount,
    coupon_payments.id,
    coupon_payments.network_code_snapshot,
    coupon_payments.coupon_id,
    coupon_payments.coupon_title_snapshot,
    coupon_payments.user_id,
    COALESCE(users.name, '')
FROM coupon_payments
LEFT JOIN users ON users.id = coupon_payments.user_id
WHERE coupon_payments.status = 'SUCCESSFUL'
  AND coupon_payments.seller_user_id IS NOT NULL
  AND coupon_payments.network_code_snapshot IS NOT NULL
  AND coupon_payments.network_code_snapshot <> '';
