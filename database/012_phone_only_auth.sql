ALTER TABLE users
    MODIFY email VARCHAR(255) NULL DEFAULT NULL,
    DROP INDEX email,
    ADD UNIQUE KEY uq_users_phone (phone);
