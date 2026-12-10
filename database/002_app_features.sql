ALTER TABLE users
    ADD COLUMN IF NOT EXISTS notifications_enabled TINYINT(1) NOT NULL DEFAULT 1,
    ADD COLUMN IF NOT EXISTS updated_at DATETIME NULL DEFAULT NULL;

ALTER TABLE network_members
    ADD UNIQUE KEY IF NOT EXISTS uq_network_member (network_code, user_id),
    ADD KEY IF NOT EXISTS idx_network_members_user (user_id);
