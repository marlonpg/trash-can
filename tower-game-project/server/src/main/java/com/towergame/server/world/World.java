package com.towergame.server.world;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.HeroStats;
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
        for (Zone z : zones.values()) {
            if (z.sim != null) z.sim.tick(dt, tick);
            sync.send(z, tick);
        }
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
            h.save = save.deepCopy();
            h.stats = HeroStats.from(h.save);
        }
        h.hp = h.stats.maxHp();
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
            case "attack" -> { if (h.zone.sim != null) h.zone.sim.attack(h, Msg.num(msg, "fx"), Msg.num(msg, "fz")); }
            case "skill" -> { if (h.zone.sim != null) h.zone.sim.skill(h); }
            case "potion" -> { if (h.zone.sim != null) h.zone.sim.potion(h); }
            case "key" -> { if (h.zone.sim != null) h.zone.sim.takeKey(h); }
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
        if (!Double.isFinite(x) || !Double.isFinite(z) || h.dead) return;
        long now = System.currentTimeMillis();
        double dt = Math.min(2.0, (now - h.lastMoveMs) / 1000.0);
        h.lastMoveMs = now;
        h.moveBudget = Math.min(MAX_BUDGET, h.moveBudget + Hero.SPEED * SPEED_SLACK * dt);
        double dist = Math.hypot(x - h.x, z - h.z);
        boolean ok = dist <= h.moveBudget && !blocked(h.zone, x, z);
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

    private static boolean blocked(Zone z, double x, double z2) {
        if (z.sim != null) return z.sim.map.blocked(x, z2, WalkMap.HERO_RADIUS, OVERLAP_TOLERANCE);
        return z.map != null && z.map.blocked(x, z2, OVERLAP_TOLERANCE);
    }

    /**
     * The hero takes the tower gate in the camp ("tower", any floor he has reached), the stairs up
     * (the next floor: on a floor the server runs he needs its key and to stand at the stairs),
     * or goes back to the camp. Floors the server runs come with their layout ("floor").
     */
    void onZone(Hero h, JsonObject msg) {
        String where = Msg.str(msg, "zone");
        if (where.equals(CAMP)) {
            if (h.zone != camp()) enter(h, camp());
            h.dead = false;
            h.effects.clear();
            h.hp = h.stats.maxHp();  // rested by the fire
        } else if (where.equals("tower")) {
            int floor = (int) Msg.num(msg, "floor");
            String refused = climbProblem(h, floor);
            if (refused != null) {
                h.conn.send(Msg.obj("type", "zone", "zone", h.zone.id, "refused", refused));
                return;
            }
            if (h.zone == camp()) {
                h.dead = false;
                h.effects.clear();
                h.hp = h.stats.maxHp();
            }
            h.hasKey = false;
            String id = "climb-" + h.accountId + "-" + floor;
            exitZone(h);
            Zone z = new Zone(id, null, false);
            z.floor = floor;
            if (FloorSim.runs(floor)) z.sim = new FloorSim(floor, z, System.nanoTime() ^ (h.accountId * 31L + floor));
            zones.put(id, z);
            enter(h, z);
            if (z.sim != null) {
                double[] p = z.sim.arrival();
                h.x = p[0];
                h.z = p[1];
                h.moveBudget = 6.0;  // the client puts him on the steps of the stairs, ~3 m off
                JsonObject reply = new JsonObject();
                reply.addProperty("type", "zone");
                reply.addProperty("zone", z.id);
                reply.addProperty("x", h.x);
                reply.addProperty("z", h.z);
                reply.add("floor", z.sim.layout(h));
                h.conn.send(reply.toString());
                return;
            }
        }
        h.conn.send(Msg.obj("type", "zone", "zone", h.zone.id, "x", h.x, "z", h.z));
    }

    /** Why he can't go to that floor now (null = he can). */
    private String climbProblem(Hero h, int floor) {
        if (floor < 1 || floor > 5) return "There is no such floor.";
        if (h.zone == camp()) {
            int best = h.save != null ? (int) Math.max(1, FloorSim.HeroStatsNum.of(h.save, "best_floor", 1)) : 1;
            return floor <= best ? null : "You haven't reached that floor yet.";
        }
        if (floor != h.zone.floor + 1) return "The stairs only go up one floor.";
        if (h.zone.sim != null && !h.zone.sim.atDoor(h)) {
            return h.dead ? "You are dead." : (h.hasKey ? "Walk to the stairs." : "The door is locked. Find the key!");
        }
        return null;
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
        h.save = save.deepCopy();
        double ratio = h.stats.maxHp() > 0 ? h.hp / h.stats.maxHp() : 1.0;
        h.stats = HeroStats.from(h.save);
        if (!h.dead) h.hp = Math.max(1.0, Math.min(h.stats.maxHp(), h.stats.maxHp() * ratio));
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
