ALTER TABLE coupons
    ADD COLUMN author_user_id INT NULL DEFAULT NULL,
    ADD KEY idx_coupons_author_user_id (author_user_id);

UPDATE coupons
INNER JOIN (
    SELECT name, MIN(id) AS user_id
    FROM users
    GROUP BY name
    HAVING COUNT(*) = 1
) AS unique_users ON unique_users.name = coupons.publisher_name
SET coupons.author_user_id = unique_users.user_id
WHERE coupons.author_user_id IS NULL
  AND coupons.publisher_type IN ('USER', 'NETWORK');
