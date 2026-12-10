ALTER TABLE networks
    ADD COLUMN IF NOT EXISTS call_room VARCHAR(64) NULL DEFAULT NULL;

INSERT IGNORE INTO network_members (network_code, user_id)
SELECT network_code, owner_id FROM networks;

CREATE TABLE IF NOT EXISTS app_notifications (
    id INT NOT NULL AUTO_INCREMENT,
    user_id INT NOT NULL,
    actor_user_id INT DEFAULT NULL,
    network_code VARCHAR(50) DEFAULT NULL,
    event_type VARCHAR(40) NOT NULL,
    title VARCHAR(160) NOT NULL,
    body VARCHAR(500) NOT NULL,
    related_id INT DEFAULT NULL,
    is_read TINYINT(1) NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_app_notifications_user (user_id, id),
    KEY idx_app_notifications_unread (user_id, is_read, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;

CREATE TABLE IF NOT EXISTS network_messages (
    id INT NOT NULL AUTO_INCREMENT,
    network_code VARCHAR(50) NOT NULL,
    user_id INT NOT NULL,
    message_type VARCHAR(10) NOT NULL,
    content TEXT DEFAULT NULL,
    audio_filename VARCHAR(80) DEFAULT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (id),
    KEY idx_network_messages_network (network_code, id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
