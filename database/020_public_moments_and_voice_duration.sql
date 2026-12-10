CREATE TABLE IF NOT EXISTS public_moments (
    id INT NOT NULL AUTO_INCREMENT,
    user_id INT NOT NULL,
    post_type VARCHAR(10) NOT NULL,
    content TEXT DEFAULT NULL,
    media_filename VARCHAR(80) DEFAULT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_public_moments_user (user_id, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

ALTER TABLE network_messages
    ADD COLUMN IF NOT EXISTS duration_seconds INT UNSIGNED DEFAULT NULL;
