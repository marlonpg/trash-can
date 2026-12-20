package com.towergame.server.store;

import java.util.ArrayList;
import java.util.Comparator;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicLong;

/** Everything in RAM, lost when the server stops. For tests and quick local runs (STORAGE=memory). */
public class MemoryStore implements CharacterStore {
    private final Map<String, Account> accounts = new ConcurrentHashMap<>();
    private final Map<Long, String> characters = new ConcurrentHashMap<>();
    private final AtomicLong nextId = new AtomicLong(1);
    private final Map<String, String> docs = new ConcurrentHashMap<>();
    private final Map<Long, Long> created = new ConcurrentHashMap<>(), lastLogin = new ConcurrentHashMap<>(), saved = new ConcurrentHashMap<>();
    private final Map<Long, int[]> levels = new ConcurrentHashMap<>();
    private final Map<Long, Long> golds = new ConcurrentHashMap<>();
    private final Map<Long, Ban> bans = new ConcurrentHashMap<>();
    private final List<Audit> log = new ArrayList<>();

    @Override
    public Account createAccount(String username, String passwordHash) {
        String key = username.toLowerCase();
        Account fresh = new Account(nextId.getAndIncrement(), username, passwordHash);
        if (accounts.putIfAbsent(key, fresh) != null) return null;
        created.put(fresh.id(), System.currentTimeMillis());
        return fresh;
    }

    @Override
    public Account findAccount(String username) {
        Account a = accounts.get(username.toLowerCase());
        if (a != null) lastLogin.put(a.id(), System.currentTimeMillis());
        return a;
    }

    @Override
    public String loadCharacter(long accountId) {
        return characters.get(accountId);
    }

    @Override
    public void saveCharacter(long accountId, String name, int level, long gold, String saveJson) {
        characters.put(accountId, saveJson);
        levels.put(accountId, new int[]{level});
        golds.put(accountId, gold);
        saved.put(accountId, System.currentTimeMillis());
    }

    @Override
    public Map<String, String> loadDocs() {
        return new java.util.TreeMap<>(docs);
    }

    @Override
    public void saveDoc(String name, String body) {
        docs.put(name, body);
    }

    @Override
    public void deleteDoc(String name) {
        docs.remove(name);
    }

    private Player row(Account a) {
        long id = a.id();
        int[] lv = levels.get(id);
        return new Player(id, a.username(), lv == null ? 0 : lv[0], golds.getOrDefault(id, 0L), characters.containsKey(id),
                created.getOrDefault(id, 0L), lastLogin.getOrDefault(id, 0L), saved.getOrDefault(id, 0L), ban(id));
    }

    @Override
    public List<Player> findPlayers(String query, int limit) {
        String q = query == null ? "" : query.toLowerCase();
        return accounts.values().stream().filter(a -> a.username().toLowerCase().contains(q)).map(this::row)
                .sorted(Comparator.comparingLong(Player::lastLoginMs).reversed().thenComparingLong(Player::accountId))
                .limit(limit).toList();
    }

    @Override
    public Player player(long accountId) {
        for (Account a : accounts.values()) if (a.id() == accountId) return row(a);
        return null;
    }

    @Override
    public Ban ban(long accountId) {
        Ban b = bans.get(accountId);
        return b != null && b.active(System.currentTimeMillis()) ? b : null;
    }

    @Override
    public void setBan(long accountId, Ban ban) {
        if (ban == null) bans.remove(accountId);
        else bans.put(accountId, ban);
    }

    @Override
    public void setPassword(long accountId, String passwordHash) {
        for (var e : accounts.entrySet()) {
            if (e.getValue().id() == accountId) e.setValue(new Account(accountId, e.getValue().username(), passwordHash));
        }
    }

    @Override
    public synchronized void audit(String by, long accountId, String action, String detail) {
        Player p = player(accountId);
        log.add(new Audit(log.size() + 1, System.currentTimeMillis(), by, accountId, p == null ? "" : p.username(), action, detail));
    }

    @Override
    public synchronized List<Audit> auditLog(long accountId, int limit) {
        List<Audit> out = new ArrayList<>();
        for (int i = log.size() - 1; i >= 0 && out.size() < limit; i--) {
            if (accountId == 0 || log.get(i).accountId() == accountId) out.add(log.get(i));
        }
        return out;
    }
}
