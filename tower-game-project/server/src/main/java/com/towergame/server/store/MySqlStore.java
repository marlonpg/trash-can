package com.towergame.server.store;

import com.towergame.server.ServerConfig;
import com.towergame.server.util.Log;
import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.SQLIntegrityConstraintViolationException;
import java.sql.Statement;

/** Accounts and characters in MySQL, through a HikariCP pool (same setup as Vampire Raiders). */
public class MySqlStore implements CharacterStore {
    private final HikariDataSource pool;

    public MySqlStore(ServerConfig cfg) throws StoreException {
        HikariConfig hc = new HikariConfig();
        hc.setJdbcUrl(String.format(
                "jdbc:mysql://%s:%d/%s?useSSL=false&allowPublicKeyRetrieval=true&serverTimezone=UTC&characterEncoding=utf8",
                cfg.dbHost(), cfg.dbPort(), cfg.dbName()));
        hc.setUsername(cfg.dbUser());
        hc.setPassword(cfg.dbPassword());
        hc.setMaximumPoolSize(10);
        hc.setMinimumIdle(2);
        hc.setConnectionTimeout(10_000);
        hc.setInitializationFailTimeout(60_000);  // the database container may still be starting
        try {
            pool = new HikariDataSource(hc);
        } catch (RuntimeException e) {
            throw new StoreException("cannot reach MySQL at " + cfg.dbHost() + ":" + cfg.dbPort(), e);
        }
        createTables();
        Log.info("db", "MySQL ready: " + cfg.dbHost() + ":" + cfg.dbPort() + "/" + cfg.dbName());
    }

    /** The schema (also in server/database/init.sql); safe to run on every start. */
    private void createTables() throws StoreException {
        try (Connection c = pool.getConnection(); Statement s = c.createStatement()) {
            s.execute("""
                    CREATE TABLE IF NOT EXISTS accounts (
                      id BIGINT AUTO_INCREMENT PRIMARY KEY,
                      username VARCHAR(16) NOT NULL UNIQUE,
                      password_hash VARCHAR(255) NOT NULL,
                      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                      last_login TIMESTAMP NULL
                    ) CHARACTER SET utf8mb4""");
            s.execute("""
                    CREATE TABLE IF NOT EXISTS characters (
                      account_id BIGINT PRIMARY KEY,
                      name VARCHAR(16) NOT NULL,
                      level INT NOT NULL DEFAULT 1,
                      gold BIGINT NOT NULL DEFAULT 0,
                      save_json MEDIUMTEXT NOT NULL,
                      updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
                      FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
                    ) CHARACTER SET utf8mb4""");
            s.execute("""
                    CREATE TABLE IF NOT EXISTS game_data (
                      name VARCHAR(64) PRIMARY KEY,
                      body MEDIUMTEXT NOT NULL,
                      updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP
                    ) CHARACTER SET utf8mb4""");
            s.execute("""
                    CREATE TABLE IF NOT EXISTS bans (
                      account_id BIGINT PRIMARY KEY,
                      until_ms BIGINT NOT NULL,
                      reason VARCHAR(255) NOT NULL,
                      by_name VARCHAR(32) NOT NULL,
                      created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
                      FOREIGN KEY (account_id) REFERENCES accounts(id) ON DELETE CASCADE
                    ) CHARACTER SET utf8mb4""");
            s.execute("""
                    CREATE TABLE IF NOT EXISTS support_log (
                      id BIGINT AUTO_INCREMENT PRIMARY KEY,
                      at TIMESTAMP(3) DEFAULT CURRENT_TIMESTAMP(3),
                      by_name VARCHAR(32) NOT NULL,
                      account_id BIGINT NOT NULL,
                      action VARCHAR(32) NOT NULL,
                      detail MEDIUMTEXT NOT NULL,
                      INDEX (account_id, id)
                    ) CHARACTER SET utf8mb4""");
        } catch (SQLException e) {
            throw new StoreException("cannot create tables", e);
        }
    }

    @Override
    public Account createAccount(String username, String passwordHash) throws StoreException {
        String sql = "INSERT INTO accounts (username, password_hash) VALUES (?, ?)";
        try (Connection c = pool.getConnection();
             PreparedStatement ps = c.prepareStatement(sql, Statement.RETURN_GENERATED_KEYS)) {
            ps.setString(1, username);
            ps.setString(2, passwordHash);
            ps.executeUpdate();
            try (ResultSet keys = ps.getGeneratedKeys()) {
                keys.next();
                return new Account(keys.getLong(1), username, passwordHash);
            }
        } catch (SQLIntegrityConstraintViolationException e) {
            return null;  // username taken
        } catch (SQLException e) {
            throw new StoreException("createAccount failed", e);
        }
    }

    @Override
    public Account findAccount(String username) throws StoreException {
        String sql = "SELECT id, username, password_hash FROM accounts WHERE username = ?";
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            ps.setString(1, username);
            try (ResultSet rs = ps.executeQuery()) {
                if (!rs.next()) return null;
                Account a = new Account(rs.getLong(1), rs.getString(2), rs.getString(3));
                try (PreparedStatement up = c.prepareStatement("UPDATE accounts SET last_login = NOW() WHERE id = ?")) {
                    up.setLong(1, a.id());
                    up.executeUpdate();
                }
                return a;
            }
        } catch (SQLException e) {
            throw new StoreException("findAccount failed", e);
        }
    }

    @Override
    public String loadCharacter(long accountId) throws StoreException {
        String sql = "SELECT save_json FROM characters WHERE account_id = ?";
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            ps.setLong(1, accountId);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? rs.getString(1) : null;
            }
        } catch (SQLException e) {
            throw new StoreException("loadCharacter failed", e);
        }
    }

    @Override
    public void saveCharacter(long accountId, String name, int level, long gold, String saveJson) throws StoreException {
        String sql = """
                INSERT INTO characters (account_id, name, level, gold, save_json) VALUES (?, ?, ?, ?, ?)
                ON DUPLICATE KEY UPDATE name = VALUES(name), level = VALUES(level), gold = VALUES(gold),
                  save_json = VALUES(save_json)""";
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            ps.setLong(1, accountId);
            ps.setString(2, name);
            ps.setInt(3, level);
            ps.setLong(4, gold);
            ps.setString(5, saveJson);
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StoreException("saveCharacter failed", e);
        }
    }

    @Override
    public java.util.Map<String, String> loadDocs() throws StoreException {
        java.util.Map<String, String> out = new java.util.TreeMap<>();
        try (Connection c = pool.getConnection(); Statement s = c.createStatement();
             ResultSet rs = s.executeQuery("SELECT name, body FROM game_data")) {
            while (rs.next()) out.put(rs.getString(1), rs.getString(2));
            return out;
        } catch (SQLException e) {
            throw new StoreException("loadDocs failed", e);
        }
    }

    @Override
    public void saveDoc(String name, String body) throws StoreException {
        String sql = "INSERT INTO game_data (name, body) VALUES (?, ?) ON DUPLICATE KEY UPDATE body = VALUES(body)";
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            ps.setString(1, name);
            ps.setString(2, body);
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StoreException("saveDoc failed", e);
        }
    }

    @Override
    public void deleteDoc(String name) throws StoreException {
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement("DELETE FROM game_data WHERE name = ?")) {
            ps.setString(1, name);
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StoreException("deleteDoc failed", e);
        }
    }

    private static final String PLAYER_SQL = """
            SELECT a.id, a.username, COALESCE(c.level, 0), COALESCE(c.gold, 0), c.account_id IS NOT NULL,
              a.created_at, a.last_login, c.updated_at, b.until_ms, b.reason, b.by_name
            FROM accounts a LEFT JOIN characters c ON c.account_id = a.id LEFT JOIN bans b ON b.account_id = a.id""";

    private static long ms(java.sql.Timestamp t) {
        return t == null ? 0 : t.getTime();
    }

    private static Player player(ResultSet rs) throws SQLException {
        long until = rs.getLong(9);
        Ban ban = rs.wasNull() || until <= System.currentTimeMillis() ? null : new Ban(until, rs.getString(10), rs.getString(11));
        return new Player(rs.getLong(1), rs.getString(2), rs.getInt(3), rs.getLong(4), rs.getBoolean(5),
                ms(rs.getTimestamp(6)), ms(rs.getTimestamp(7)), ms(rs.getTimestamp(8)), ban);
    }

    @Override
    public java.util.List<Player> findPlayers(String query, int limit) throws StoreException {
        String sql = PLAYER_SQL + " WHERE a.username LIKE ? ORDER BY a.last_login IS NULL, a.last_login DESC, a.id LIMIT ?";
        String q = query == null ? "" : query.replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_");
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            ps.setString(1, "%" + q + "%");
            ps.setInt(2, limit);
            java.util.List<Player> out = new java.util.ArrayList<>();
            try (ResultSet rs = ps.executeQuery()) {
                while (rs.next()) out.add(player(rs));
            }
            return out;
        } catch (SQLException e) {
            throw new StoreException("findPlayers failed", e);
        }
    }

    @Override
    public Player player(long accountId) throws StoreException {
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(PLAYER_SQL + " WHERE a.id = ?")) {
            ps.setLong(1, accountId);
            try (ResultSet rs = ps.executeQuery()) {
                return rs.next() ? player(rs) : null;
            }
        } catch (SQLException e) {
            throw new StoreException("player failed", e);
        }
    }

    @Override
    public Ban ban(long accountId) throws StoreException {
        try (Connection c = pool.getConnection();
             PreparedStatement ps = c.prepareStatement("SELECT until_ms, reason, by_name FROM bans WHERE account_id = ?")) {
            ps.setLong(1, accountId);
            try (ResultSet rs = ps.executeQuery()) {
                if (!rs.next()) return null;
                Ban b = new Ban(rs.getLong(1), rs.getString(2), rs.getString(3));
                return b.active(System.currentTimeMillis()) ? b : null;
            }
        } catch (SQLException e) {
            throw new StoreException("ban failed", e);
        }
    }

    @Override
    public void setBan(long accountId, Ban ban) throws StoreException {
        try (Connection c = pool.getConnection()) {
            if (ban == null) {
                try (PreparedStatement ps = c.prepareStatement("DELETE FROM bans WHERE account_id = ?")) {
                    ps.setLong(1, accountId);
                    ps.executeUpdate();
                }
                return;
            }
            String sql = """
                    INSERT INTO bans (account_id, until_ms, reason, by_name) VALUES (?, ?, ?, ?)
                    ON DUPLICATE KEY UPDATE until_ms = VALUES(until_ms), reason = VALUES(reason), by_name = VALUES(by_name)""";
            try (PreparedStatement ps = c.prepareStatement(sql)) {
                ps.setLong(1, accountId);
                ps.setLong(2, ban.untilMs());
                ps.setString(3, ban.reason());
                ps.setString(4, ban.by());
                ps.executeUpdate();
            }
        } catch (SQLException e) {
            throw new StoreException("setBan failed", e);
        }
    }

    @Override
    public void setPassword(long accountId, String passwordHash) throws StoreException {
        try (Connection c = pool.getConnection();
             PreparedStatement ps = c.prepareStatement("UPDATE accounts SET password_hash = ? WHERE id = ?")) {
            ps.setString(1, passwordHash);
            ps.setLong(2, accountId);
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StoreException("setPassword failed", e);
        }
    }

    @Override
    public void audit(String by, long accountId, String action, String detail) throws StoreException {
        try (Connection c = pool.getConnection();
             PreparedStatement ps = c.prepareStatement("INSERT INTO support_log (by_name, account_id, action, detail) VALUES (?, ?, ?, ?)")) {
            ps.setString(1, by);
            ps.setLong(2, accountId);
            ps.setString(3, action);
            ps.setString(4, detail);
            ps.executeUpdate();
        } catch (SQLException e) {
            throw new StoreException("audit failed", e);
        }
    }

    @Override
    public java.util.List<Audit> auditLog(long accountId, int limit) throws StoreException {
        String sql = "SELECT l.id, l.at, l.by_name, l.account_id, COALESCE(a.username, ''), l.action, l.detail FROM support_log l "
                + "LEFT JOIN accounts a ON a.id = l.account_id" + (accountId != 0 ? " WHERE l.account_id = ?" : "") + " ORDER BY l.id DESC LIMIT ?";
        try (Connection c = pool.getConnection(); PreparedStatement ps = c.prepareStatement(sql)) {
            int i = 1;
            if (accountId != 0) ps.setLong(i++, accountId);
            ps.setInt(i, limit);
            java.util.List<Audit> out = new java.util.ArrayList<>();
            try (ResultSet rs = ps.executeQuery()) {
                while (rs.next()) out.add(new Audit(rs.getLong(1), ms(rs.getTimestamp(2)), rs.getString(3), rs.getLong(4),
                        rs.getString(5), rs.getString(6), rs.getString(7)));
            }
            return out;
        } catch (SQLException e) {
            throw new StoreException("auditLog failed", e);
        }
    }

    @Override
    public void close() {
        pool.close();
    }
}
