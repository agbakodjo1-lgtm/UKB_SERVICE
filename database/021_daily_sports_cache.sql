CREATE TABLE IF NOT EXISTS daily_sports_cache (
    cache_date DATE NOT NULL,
    refreshed_at DATETIME NOT NULL,
    payload_json MEDIUMTEXT NOT NULL,
    PRIMARY KEY (cache_date)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_general_ci;
