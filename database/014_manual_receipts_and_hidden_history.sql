ALTER TABLE coupon_payments
    ADD COLUMN IF NOT EXISTS receipt_filename VARCHAR(80) NULL;

ALTER TABLE creator_wallet_transactions
    MODIFY COLUMN transaction_type ENUM(
        'COUPON_SALE',
        'MANUAL_COUPON_SALE',
        'WITHDRAWAL_REQUEST',
        'WITHDRAWAL_REFUND'
    ) NOT NULL;

CREATE TABLE IF NOT EXISTS user_hidden_history (
    user_id INT NOT NULL,
    entry_key VARCHAR(120) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    hidden_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, entry_key),
    KEY idx_hidden_history_user_time (user_id, hidden_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

INSERT IGNORE INTO creator_wallets (user_id)
SELECT DISTINCT seller_user_id
FROM coupon_payments
WHERE payment_method = 'MANUAL'
  AND status = 'SUCCESSFUL'
  AND seller_user_id IS NOT NULL;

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
    'MANUAL_COUPON_SALE',
    coupon_payments.amount,
    coupon_payments.id,
    coupon_payments.network_code_snapshot,
    coupon_payments.coupon_id,
    coupon_payments.coupon_title_snapshot,
    coupon_payments.user_id,
    COALESCE(users.name, '')
FROM coupon_payments
LEFT JOIN users ON users.id = coupon_payments.user_id
WHERE coupon_payments.payment_method = 'MANUAL'
  AND coupon_payments.status = 'SUCCESSFUL'
  AND coupon_payments.seller_user_id IS NOT NULL;
