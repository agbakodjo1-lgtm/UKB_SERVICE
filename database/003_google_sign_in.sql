ALTER TABLE users
    ADD COLUMN IF NOT EXISTS google_id VARCHAR(255) NULL,
    ADD UNIQUE KEY IF NOT EXISTS uq_users_google_id (google_id);
