ALTER TABLE users
    ADD COLUMN IF NOT EXISTS referral_code VARCHAR(24) NULL,
    ADD COLUMN IF NOT EXISTS referred_by_user_id INT NULL,
    ADD KEY IF NOT EXISTS idx_users_referred_by (referred_by_user_id);

UPDATE users
SET referral_code = CONCAT('UKB', LPAD(UPPER(HEX(id)), 10, '0'))
WHERE referral_code IS NULL OR referral_code = '';

ALTER TABLE users
    ADD UNIQUE KEY IF NOT EXISTS uq_users_referral_code (referral_code);

CREATE TABLE IF NOT EXISTS network_coupon_wins (
    id BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
    network_code VARCHAR(50) CHARACTER SET utf8mb4 COLLATE utf8mb4_general_ci NOT NULL,
    owner_user_id INT NOT NULL,
    coupon_title VARCHAR(255) NOT NULL,
    comment TEXT NULL,
    image_filename VARCHAR(80) NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_network_coupon_wins_network (network_code, id),
    KEY idx_network_coupon_wins_owner (owner_user_id, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS network_coupon_win_reactions (
    win_id BIGINT UNSIGNED NOT NULL,
    user_id INT NOT NULL,
    emoji VARCHAR(16) NOT NULL,
    updated_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
        ON UPDATE CURRENT_TIMESTAMP,
    PRIMARY KEY (win_id, user_id),
    KEY idx_network_win_reactions_user (user_id, win_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
