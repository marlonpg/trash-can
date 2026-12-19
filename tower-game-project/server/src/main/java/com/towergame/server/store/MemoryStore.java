package com.towergame.server.store;

import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** Everything in RAM, lost when the server stops. For tests and quick local runs (STORAGE=memory). */
public class MemoryStore implements CharacterStore {
    private final Map<String, Account> accounts = new ConcurrentHashMap<>();
    private final Map<Long, String> characters = new ConcurrentHashMap<>();
    private final AtomicLong nextId = new AtomicLong(1);

    @Override
    public Account createAccount(String username, String passwordHash) {
        String key = username.toLowerCase();
        Account fresh = new Account(nextId.getAndIncrement(), username, passwordHash);
        return accounts.putIfAbsent(key, fresh) == null ? fresh : null;
    }

    @Override
    public Account findAccount(String username) {
        return accounts.get(username.toLowerCase());
    }

    @Override
    public String loadCharacter(long accountId) {
        return characters.get(accountId);
    }

    @Override
    public void saveCharacter(long accountId, String name, int level, long gold, String saveJson) {
        characters.put(accountId, saveJson);
    }
}
