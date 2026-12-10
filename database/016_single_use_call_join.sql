ALTER TABLE app_notifications
    ADD COLUMN IF NOT EXISTS call_joined_at DATETIME NULL;
