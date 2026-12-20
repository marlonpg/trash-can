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

    default void close() {}

    class StoreException extends Exception {
        public StoreException(String message, Throwable cause) { super(message, cause); }
    }
}
