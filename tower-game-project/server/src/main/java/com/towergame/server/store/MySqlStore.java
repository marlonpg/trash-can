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

    @Override
    public void close() {
        pool.close();
    }
}
