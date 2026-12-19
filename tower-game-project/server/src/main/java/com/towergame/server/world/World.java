package com.towergame.server.world;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.net.Connection;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentLinkedQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;

/**
 * All heroes and zones. Single-threaded: network threads only post() work, which the game loop
 * runs at the start of each tick, so game state never needs locks.
 */
public final class World {
    public static final String CAMP = "camp";
    /** Biggest save a client may send (the game's own saves are ~10-40 KB). */
    public static final int MAX_SAVE_CHARS = 256 * 1024;
    /** Extra speed allowed over Hero.SPEED (frame timing, network bunching). */
    private static final double SPEED_SLACK = 1.35;
    private static final double MAX_BUDGET = 3.0;
    private static final double OVERLAP_TOLERANCE = 0.2;

    private final ConcurrentLinkedQueue<Runnable> inbox = new ConcurrentLinkedQueue<>();
    private final Map<String, Zone> zones = new HashMap<>();
    private final Map<Long, Hero> byAccount = new HashMap<>();
    private final Map<Connection, Hero> byConnection = new HashMap<>();
    private final CharacterStore store;
    private final ExecutorService saver = Executors.newSingleThreadExecutor(r -> new Thread(r, "saver"));
    private final StateSync sync = new StateSync();
    private int nextHeroId = 1;
    private long tick;

    public World(CharacterStore store, WalkMap campMap) {
        this.store = store;
        zones.put(CAMP, new Zone(CAMP, campMap, true));
    }

    /** Thread-safe: run this on the game loop thread at the next tick. */
    public void post(Runnable work) {
        inbox.add(work);
    }

    public Zone camp() {
        return zones.get(CAMP);
    }

    public int heroCount() {
        return byAccount.size();
    }

    public Hero heroOf(Connection c) {
        return byConnection.get(c);
    }

    /** One game tick. */
    public void tick(double dt) {
        tick++;
        Runnable work;
        while ((work = inbox.poll()) != null) {
            try {
                work.run();
            } catch (RuntimeException e) {
                Log.error("world", "message failed", e);
            }
        }
        for (Zone z : zones.values()) sync.send(z, tick);
    }

    // ------------------------------------------------------------------ joining and leaving

    /** A client logged in: put his hero in the camp. `saveJson` is null for a new character. */
    public void join(Connection conn, CharacterStore.Account account, String saveJson) {
        Hero old = byAccount.get(account.id());
        if (old != null) {  // the same account logged in again (e.g. the phone reconnected)
            old.conn.send(Msg.obj("type", "kicked", "reason", "Logged in from another device."));
            leave(old.conn);
            old.conn.close();
        }
        if (conn.isClosed()) return;
        Hero h = new Hero(nextHeroId++, account.id(), account.username(), conn);
        JsonObject save = null;
        if (saveJson != null) {
            save = JsonParser.parseString(saveJson).getAsJsonObject();
            readLook(h, save);
        }
        byAccount.put(account.id(), h);
        byConnection.put(conn, h);
        enter(h, camp());
        JsonObject welcome = new JsonObject();
        welcome.addProperty("type", "welcome");
        welcome.addProperty("id", h.id);
        welcome.addProperty("name", h.name);
        welcome.add("save", save);
        welcome.addProperty("x", h.x);
        welcome.addProperty("z", h.z);
        welcome.addProperty("online", byAccount.size());
        conn.send(welcome.toString());
        Log.info("world", h.name + " joined (" + byAccount.size() + " online)");
    }

    public void leave(Connection conn) {
        Hero h = byConnection.remove(conn);
        if (h == null) return;
        byAccount.remove(h.accountId);
        exitZone(h);
        sync.forget(h.id);
        Log.info("world", h.name + " left (" + byAccount.size() + " online)");
    }

    private void enter(Hero h, Zone z) {
        exitZone(h);
        h.zone = z;
        z.heroes.put(h.id, h);
        if (z.map != null) {
            double[] p = z.map.freeSpotNear(z.map.spawnX, z.map.spawnZ, h.id);
            h.x = p[0];
            h.z = p[1];
        }
        h.moveBudget = MAX_BUDGET;
        h.lastMoveMs = System.currentTimeMillis();
    }

    private void exitZone(Hero h) {
        if (h.zone == null) return;
        h.zone.heroes.remove(h.id);
        if (!h.zone.shared && h.zone.heroes.isEmpty()) zones.remove(h.zone.id);
        h.zone = null;
    }

    // ------------------------------------------------------------------ client messages

    public void handle(Connection conn, JsonObject msg) {
        Hero h = byConnection.get(conn);
        if (h == null) return;
        switch (Msg.str(msg, "type")) {
            case "move" -> onMove(h, msg);
            case "zone" -> onZone(h, msg);
            case "save" -> onSave(h, msg);
            default -> Log.debug("world", "unknown message from " + h.name + ": " + msg);
        }
    }

    /**
     * The client moves its own hero (no input lag on a phone) and reports where he is; the
     * server checks every step: not faster than he can run, not through rocks, NPCs or walls.
     * A bad step is answered with "correct" and the hero is put back where he last was valid.
     */
    void onMove(Hero h, JsonObject msg) {
        double x = Msg.num(msg, "x"), z = Msg.num(msg, "z");
        if (!Double.isFinite(x) || !Double.isFinite(z)) return;
        long now = System.currentTimeMillis();
        double dt = Math.min(2.0, (now - h.lastMoveMs) / 1000.0);
        h.lastMoveMs = now;
        h.moveBudget = Math.min(MAX_BUDGET, h.moveBudget + Hero.SPEED * SPEED_SLACK * dt);
        double dist = Math.hypot(x - h.x, z - h.z);
        boolean ok = dist <= h.moveBudget
                && (h.zone.map == null || !h.zone.map.blocked(x, z, OVERLAP_TOLERANCE));
        if (!ok) {
            if (now - h.lastCorrectionMs > 250) {  // one correction is enough until it arrives
                h.lastCorrectionMs = now;
                h.conn.send(Msg.obj("type", "correct", "x", h.x, "z", h.z));
                Log.debug("world", h.name + " bad move: " + String.format("%.2f m, budget %.2f", dist, h.moveBudget));
            }
            return;
        }
        h.moveBudget -= dist;
        h.x = x;
        h.z = z;
        double fx = Msg.num(msg, "fx"), fz = Msg.num(msg, "fz");
        double fl = Math.hypot(fx, fz);
        if (Double.isFinite(fl) && fl > 0.01) {
            h.fx = fx / fl;
            h.fz = fz / fl;
        }
        h.moving = msg.has("m") && msg.get("m").getAsBoolean();
    }

    /** The hero takes the tower gate ("tower", floor n) or comes back to the camp. */
    void onZone(Hero h, JsonObject msg) {
        String where = Msg.str(msg, "zone");
        if (where.equals(CAMP)) {
            if (h.zone != camp()) enter(h, camp());
        } else if (where.equals("tower")) {
            int floor = (int) Msg.num(msg, "floor");
            if (floor < 1 || floor > 5) return;
            String id = "climb-" + h.accountId + "-" + floor;
            Zone z = zones.computeIfAbsent(id, k -> new Zone(k, null, false));
            enter(h, z);
        }
        h.conn.send(Msg.obj("type", "zone", "zone", h.zone.id, "x", h.x, "z", h.z));
    }

    /**
     * Phase 1: the game's rules still run on the phone, so the client sends its character
     * (GameState.to_dict) and the server stores it. Phase 3 moves the item rules (shop, upgrades,
     * vault...) here and this message goes away.
     */
    void onSave(Hero h, JsonObject msg) {
        JsonElement data = msg.get("data");
        if (data == null || !data.isJsonObject()) return;
        String json = data.toString();
        if (json.length() > MAX_SAVE_CHARS) {
            Log.warn("world", h.name + " sent a save of " + json.length() + " chars; ignored");
            return;
        }
        JsonObject save = data.getAsJsonObject();
        readLook(h, save);
        int level = h.level;
        long gold = save.has("gold") ? (long) Msg.num(save, "gold") : 0;
        long account = h.accountId;
        String name = h.name;
        saver.submit(() -> {
            try {
                store.saveCharacter(account, name, level, gold, json);
            } catch (CharacterStore.StoreException e) {
                Log.error("db", "save failed for " + name, e);
            }
        });
    }

    /** What others see of him: his level and what he wears. */
    private static void readLook(Hero h, JsonObject save) {
        JsonObject worn = save.has("equipment") && save.get("equipment").isJsonObject()
                ? save.getAsJsonObject("equipment") : new JsonObject();
        int level = save.has("level") ? (int) Msg.num(save, "level") : 1;
        if (level != h.level || !worn.equals(h.worn)) {
            h.level = level;
            h.worn = worn;
            h.lookVersion++;
        }
    }

    /** Waits for pending saves (server shutting down). */
    public void shutdown() {
        saver.shutdown();
        try {
            saver.awaitTermination(10, TimeUnit.SECONDS);
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }

    List<Hero> heroesIn(Zone z) {
        return new ArrayList<>(z.heroes.values());
    }
}
