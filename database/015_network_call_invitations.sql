ALTER TABLE app_notifications
    ADD COLUMN IF NOT EXISTS call_room VARCHAR(64) NULL,
    ADD COLUMN IF NOT EXISTS call_type ENUM('audio', 'video') NULL;
