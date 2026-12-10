CREATE TABLE IF NOT EXISTS network_message_hidden (
    network_message_id INT NOT NULL,
    user_id INT NOT NULL,
    hidden_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (network_message_id, user_id),
    KEY idx_network_message_hidden_user (user_id, network_message_id)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
