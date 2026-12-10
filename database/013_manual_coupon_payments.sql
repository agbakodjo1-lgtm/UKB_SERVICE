ALTER TABLE coupon_payments
    ADD COLUMN IF NOT EXISTS payment_method ENUM('FEEXPAY', 'MANUAL') NOT NULL DEFAULT 'FEEXPAY',
    ADD COLUMN IF NOT EXISTS recipient_phone_snapshot VARCHAR(20) NULL,
    ADD COLUMN IF NOT EXISTS buyer_reference VARCHAR(100) NULL,
    ADD COLUMN IF NOT EXISTS buyer_confirmed_at TIMESTAMP NULL DEFAULT NULL,
    ADD KEY IF NOT EXISTS idx_coupon_payment_seller_manual_status
        (seller_user_id, payment_method, status, buyer_confirmed_at);
