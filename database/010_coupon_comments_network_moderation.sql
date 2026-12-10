ALTER TABLE networks
    ADD COLUMN IF NOT EXISTS is_closed TINYINT(1) NOT NULL DEFAULT 0;

CREATE TABLE IF NOT EXISTS coupon_comments (
    id INT NOT NULL AUTO_INCREMENT,
    coupon_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_coupon_comments_coupon (coupon_id, id),
    KEY idx_coupon_comments_user (user_id, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;

CREATE TABLE IF NOT EXISTS network_member_blocks (
    network_code VARCHAR(50) NOT NULL,
    user_id INT NOT NULL,
    blocked_by INT NOT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (network_code, user_id),
    KEY idx_network_member_blocks_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
