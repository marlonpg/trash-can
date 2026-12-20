-- Tower game schema. The server also creates these tables on start (MySqlStore.createTables),
-- so this file is for reference and for a fresh Docker volume.

CREATE TABLE IF NOT EXISTS accounts (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  username VARCHAR(16) NOT NULL UNIQUE,
  password_hash VARCHAR(255) NOT NULL,          -- pbkdf2$iterations$salt$hash, never the password
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  last_login TIMESTAMP NULL
) CHARACTER SET utf8mb4;

-- One character per account for now. save_json is the game's own save (GameState.to_dict);
-- level and gold are copied out of it for queries (rankings, the backoffice).
CREATE TABLE IF NOT EXISTS characters (
  account_id BIGINT PRIMARY KEY,
  name VARCHAR(16) NOT NULL,
  level INT NOT NULL DEFAULT 1,
  gold BIGINT NOT NULL DEFAULT 0,
  save_json MEDIUMTEXT NOT NULL,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
  FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
) CHARACTER SET utf8mb4;

-- Game data the backoffice edits without a new build: the tower's floors ("floor/1".."floor/5",
-- JSON, see world/FloorDef.java). Missing rows = the defaults in resources/floors.
CREATE TABLE IF NOT EXISTS game_data (
  name VARCHAR(64) PRIMARY KEY,
  body MEDIUMTEXT NOT NULL,
  updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
) CHARACTER SET utf8mb4;

-- Support (the Tower Studio's Players tab): bans, and the log of every change support makes to a player.
CREATE TABLE IF NOT EXISTS bans (
  account_id BIGINT PRIMARY KEY,
  until_ms BIGINT NOT NULL,                      -- epoch ms; 9223372036854775807 = for good
  reason VARCHAR(255) NOT NULL,
  by_name VARCHAR(32) NOT NULL,
  created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
) CHARACTER SET utf8mb4;

CREATE TABLE IF NOT EXISTS support_log (
  id BIGINT AUTO_INCREMENT PRIMARY KEY,
  at TIMESTAMP(3) DEFAULT CURRENT_TIMESTAMP(3),
  by_name VARCHAR(32) NOT NULL,
  account_id BIGINT NOT NULL,
  action VARCHAR(32) NOT NULL,
  detail MEDIUMTEXT NOT NULL,                    -- JSON: the reason, what changed, removed items (to give back)
  INDEX (account_id, id)
) CHARACTER SET utf8mb4;
