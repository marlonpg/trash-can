package com.towergame.server.store;

/**
 * Accounts and their characters. One character per account for now; its whole state is the
 * game's own save format (GameState.to_dict) as JSON, plus a few columns pulled out of it.
 * All methods may block (database), so never call them from the game loop thread.
 */
public interface CharacterStore {

    record Account(long id, String username, String passwordHash) {}

    /** Creates the account; null if the username is taken. */
    Account createAccount(String username, String passwordHash) throws StoreException;

    /** Null if there is no such account. */
    Account findAccount(String username) throws StoreException;

    /** The character's save JSON, or null for a new character. */
    String loadCharacter(long accountId) throws StoreException;

    void saveCharacter(long accountId, String name, int level, long gold, String saveJson) throws StoreException;

    /**
     * Game data documents (the "game_data" table): the floors ("floor/N") the map editor edits.
     * Name -> JSON text.
     */
    java.util.Map<String, String> loadDocs() throws StoreException;

    void saveDoc(String name, String body) throws StoreException;

    void deleteDoc(String name) throws StoreException;

    // ---------------------------------------------------------------- support (the Tower Studio's Players tab)

    /** A row of the player list: the account, its character (name, level, gold; 0 without one) and its ban. */
    record Player(long accountId, String username, int level, long gold, boolean hasCharacter,
                  long createdMs, long lastLoginMs, long savedMs, Ban ban) {}

    /** A ban: until (epoch ms; Long.MAX_VALUE = for good), why, and who did it. */
    record Ban(long untilMs, String reason, String by) {
        public boolean active(long nowMs) {
            return untilMs > nowMs;
        }
    }

    /** One line of the support log: every change support makes to a player. */
    record Audit(long id, long atMs, String by, long accountId, String username, String action, String detail) {}

    /** Accounts whose name contains `query` (all when empty), most recent logins first. */
    java.util.List<Player> findPlayers(String query, int limit) throws StoreException;

    /** Null if there is no such account. */
    Player player(long accountId) throws StoreException;

    /** The account's ban, or null (also when it ran out). */
    Ban ban(long accountId) throws StoreException;

    /** Null lifts the ban. */
    void setBan(long accountId, Ban ban) throws StoreException;

    void setPassword(long accountId, String passwordHash) throws StoreException;

    void audit(String by, long accountId, String action, String detail) throws StoreException;

    /** Newest first; accountId 0 = everyone's. */
    java.util.List<Audit> auditLog(long accountId, int limit) throws StoreException;

    default void close() {}

    class StoreException extends Exception {
        public StoreException(String message, Throwable cause) { super(message, cause); }
    }
}
