CREATE TABLE IF NOT EXISTS network_followers (
    id INT NOT NULL AUTO_INCREMENT,
    network_code VARCHAR(50) NOT NULL,
    user_id INT NOT NULL,
    followed_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    UNIQUE KEY uq_network_follower (network_code, user_id),
    KEY idx_network_followers_user (user_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;