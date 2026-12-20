package com.towergame.server.world;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.Character;
import com.towergame.server.game.Items;
import com.towergame.server.net.Connection;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;
import com.towergame.server.util.Metrics;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;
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
    /** Biggest message a client may send (they are all small: the client never sends its character). */
    public static final int MAX_MESSAGE_CHARS = 16 * 1024;
    /** How often a changed character is written to the database (also on leaving and dying). */
    static final long SAVE_EVERY_MS = 10_000;
    /** At most this often a "inv" update (gold, potions, xp, durability) during a fight. */
    static final long INV_EVERY_MS = 250;
    /** The river trader: how many goods, at the item level of the best floor reached (main.gd). */
    static final int STOCK_SIZE = 4;
    /** Item level of the trader's goods before any floor is reached (main.gd floor_item_level(1)). */
    static final int FIRST_ITEM_LEVEL = 3;
    /** Extra speed allowed over Hero.SPEED (frame timing, network bunching). */
    private static final double SPEED_SLACK = 1.35;
    private static final double MAX_BUDGET = 3.0;
    /** After a zone change, bad steps are dropped without a correction this long (ms). */
    private static final long ZONE_GRACE_MS = 1500;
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
    private final Random rng = new Random();
    /** The tower's floors as data (the map editor replaces it; new climbs use the new one). */
    private volatile FloorBook floors = FloorBook.defaults();

    public World(CharacterStore store, WalkMap campMap) {
        this.store = store;
        zones.put(CAMP, new Zone(CAMP, campMap, true));
    }

    /** Thread-safe: run this on the game loop thread at the next tick. */
    public void post(Runnable work) {
        inbox.add(work);
    }

    public FloorBook floors() {
        return floors;
    }

    /** New floor data (start, or the map editor saved): climbs from now on use it. */
    public void setFloors(FloorBook book) {
        floors = book;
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
        long now = System.currentTimeMillis();
        for (Hero h : byAccount.values()) {
            if (h.charDirty) {
                sendChar(h, null);
            } else if (h.invDirty && now - h.invSentMs >= INV_EVERY_MS) {
                sendInv(h);
            }
            if (h.unsaved && now - h.savedMs >= SAVE_EVERY_MS) persist(h);
        }
    }

    // ------------------------------------------------------------------ the character, from the server

    /** The whole character (GameState.to_dict format) + the trader's stock; `result` answers an "act". */
    void sendChar(Hero h, JsonObject result) {
        h.charDirty = false;
        h.invDirty = false;
        h.invSentMs = System.currentTimeMillis();
        h.unsaved = true;
        readLook(h);
        JsonObject m = new JsonObject();
        m.addProperty("type", "char");
        m.add("save", h.ch.toJson());
        com.google.gson.JsonArray stock = new com.google.gson.JsonArray();
        for (JsonObject item : h.stock) {
            JsonObject o = item.deepCopy();
            o.addProperty("price", Character.buyPrice(item));
            stock.add(o);
        }
        m.add("stock", stock);
        if (result != null) m.add("res", result);
        if (Items.STUDIO.size() > 0) m.add("items", Items.STUDIO);  // studio items the build may not know
        if (com.towergame.server.game.Loot.studio() != null) m.add("loot", com.towergame.server.game.Loot.studio());  // (upgrade chances)
        h.conn.send(m.toString());
    }

    /** What changes all the time in a fight: small, sent often. */
    private void sendInv(Hero h) {
        h.invDirty = false;
        h.invSentMs = System.currentTimeMillis();
        h.unsaved = true;
        JsonObject m = new JsonObject();
        m.addProperty("type", "inv");
        m.addProperty("gold", h.ch.gold);
        m.addProperty("potions", h.ch.potions);
        m.addProperty("xp", h.ch.xp);
        m.addProperty("level", h.ch.level);
        m.addProperty("points", h.ch.points);
        m.addProperty("dur", Items.num(h.ch.weapon(), "durability", 0));
        h.conn.send(m.toString());
    }

    /** Writes his character to the database (on the saver thread). */
    void persist(Hero h) {
        h.unsaved = false;
        h.savedMs = System.currentTimeMillis();
        String json = h.ch.toJson().toString();
        int level = h.ch.level;
        long gold = h.ch.gold;
        long account = h.accountId;
        String name = h.name;
        saver.submit(() -> {
            try {
                store.saveCharacter(account, name, level, gold, json);
                Metrics.count("save");
            } catch (CharacterStore.StoreException e) {
                Metrics.count("save.failed");
                Log.error("db", "save failed for " + name, e);
            }
        });
    }

    private void restock(Hero h) {
        h.stock.clear();
        FloorDef best = floors.get(Math.max(1, Math.min(FloorBook.FLOORS, h.ch.bestFloor)));
        int ilvl = best != null ? Math.max(FIRST_ITEM_LEVEL, best.itemLevel()) : FIRST_ITEM_LEVEL;
        for (int i = 0; i < STOCK_SIZE; i++) h.stock.add(Items.randomItem(ilvl, rng, 0));
    }

    // ------------------------------------------------------------------ joining and leaving

    /** A client logged in: put his hero in the camp. `saveJson` is null for a new character. */
    public void join(Connection conn, CharacterStore.Account account, String saveJson) {
        Hero old = byAccount.get(account.id());
        if (old != null) {  // the same account logged in again (e.g. the phone reconnected)
            old.conn.send(Msg.obj("type", "kicked", "reason", "Logged in from another device."));
            leave(old.conn);
            old.conn.closeAfterSending();
        }
        if (conn.isClosed()) return;
        Hero h = new Hero(nextHeroId++, account.id(), account.username(), conn);
        if (saveJson != null) {
            try {
                h.ch = Character.fromJson(JsonParser.parseString(saveJson).getAsJsonObject());
            } catch (RuntimeException e) {  // never overwrite a character we can't read
                Log.error("world", "can't read the character of " + account.username(), e);
                conn.send(Msg.obj("type", "error", "message", "Your character could not be loaded. Please contact us."));
                conn.close();
                return;
            }
        } else {
            h.unsaved = true;  // a new character: store it soon
        }
        h.stats = h.ch.heroStats();
        h.hp = h.stats.maxHp();
        readLook(h);
        restock(h);
        byAccount.put(account.id(), h);
        byConnection.put(conn, h);
        enter(h, camp());
        JsonObject welcome = new JsonObject();
        welcome.addProperty("type", "welcome");
        welcome.addProperty("id", h.id);
        welcome.addProperty("name", h.name);
        welcome.add("items", Items.STUDIO);  // items made or changed in the studio since this build (before the save)
        welcome.add("loot", com.towergame.server.game.Loot.book().json());  // the loot rules the server uses (upgrade chances shown)
        welcome.add("save", h.ch.toJson());
        com.google.gson.JsonArray names = new com.google.gson.JsonArray();
        for (var e : floors.all().entrySet()) names.add(e.getValue().name);
        welcome.add("floors", names);  // the gate's floor names, as the editor left them
        welcome.addProperty("x", h.x);
        welcome.addProperty("z", h.z);
        welcome.addProperty("online", byAccount.size());
        conn.send(welcome.toString());
        sendChar(h, null);  // + the trader's stock
        Metrics.count("login");
        Log.info("world", h.name + " joined (" + byAccount.size() + " online)");
    }

    public void leave(Connection conn) {
        Hero h = byConnection.remove(conn);
        if (h == null) return;
        byAccount.remove(h.accountId);
        if (h.unsaved) persist(h);
        exitZone(h);
        sync.forget(h.id);
        Log.info("world", h.name + " left (" + byAccount.size() + " online)");
    }

    private void enter(Hero h, Zone z) {
        exitZone(h);
        h.zone = z;
        h.zoneChangedMs = System.currentTimeMillis();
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
        h.oldX = h.x;  // (steps still in flight from here are dropped quietly in the next zone)
        h.oldZ = h.z;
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
            case "act" -> onAct(h, msg);
            case "pick" -> onPick(h, msg);
            case "save" -> Log.debug("world", h.name + " sent a save; ignored (the server owns characters)");
            case "attack" -> {
                // the swing says where he stands: checked like any step (same budget), so it starts from there
                if (msg.has("x") && msg.has("z")) onMove(h, msg);
                if (h.zone.sim != null) h.zone.sim.attack(h, Msg.num(msg, "fx"), Msg.num(msg, "fz"));
            }
            case "skill" -> {
                if (msg.has("x") && msg.has("z")) onMove(h, msg);
                if (h.zone.sim != null) h.zone.sim.skill(h);
            }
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
        double mult = h.zone.sim != null ? Math.max(0.2, h.zone.sim.moveMult(h)) : 1.0;  // (some slack: the client learns late)
        h.moveBudget = Math.min(MAX_BUDGET, h.moveBudget + Hero.SPEED * SPEED_SLACK * mult * dt);
        double dist = Math.hypot(x - h.x, z - h.z);
        boolean ok = dist <= h.moveBudget && !blocked(h.zone, x, z);
        if (!ok) {
            // still in flight from where he was before the zone change (a phone on Wi-Fi): not a cheat, just old
            if (now - h.zoneChangedMs < ZONE_GRACE_MS && Math.hypot(x - h.oldX, z - h.oldZ) < 4.0) return;
            if (now - h.lastCorrectionMs > 250) {  // one correction is enough until it arrives
                h.lastCorrectionMs = now;
                Metrics.count("step.corrected");
                h.conn.send(Msg.obj("type", "correct", "x", h.x, "z", h.z));
                Log.debug("world", h.name + " bad move: " + String.format("%.2f m, budget %.2f, to (%.1f, %.1f) from (%.1f, %.1f), zone %s %d ms ago, old (%.1f, %.1f)",
                        dist, h.moveBudget, x, z, h.x, h.z, h.zone.id, now - h.zoneChangedMs, h.oldX, h.oldZ));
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
            boolean back = h.zone != camp();
            if (back) enter(h, camp());
            h.dead = false;
            h.effects.clear();
            h.hp = h.stats.maxHp();  // rested by the fire
            if (back) {
                restock(h);  // the river trader restocks after every climb
                h.charDirty = true;
            }
        } else if (where.equals("tower")) {
            int floor = (int) Msg.num(msg, "floor");
            String refused = climbProblem(h, floor);
            if (refused != null) {
                Metrics.count("climb.refused");
                h.conn.send(Msg.obj("type", "zone", "zone", h.zone.id, "refused", refused));
                return;
            }
            Metrics.count("climb");
            if (h.zone == camp()) {
                h.dead = false;
                h.effects.clear();
                h.hp = h.stats.maxHp();
            }
            h.hasKey = false;
            h.dmgBuff = 1.0;
            h.goldBonus = 0.0;
            String id = "climb-" + h.accountId + "-" + floor;
            exitZone(h);
            Zone z = new Zone(id, null, false);
            z.floor = floor;
            FloorDef def = floors.get(floor);
            if (def != null) def = def.pick(java.util.concurrent.ThreadLocalRandom.current());
            if (def != null) z.sim = new FloorSim(def, z, System.nanoTime() ^ (h.accountId * 31L + floor));
            zones.put(id, z);
            enter(h, z);
            h.ch.bestFloor = Math.max(h.ch.bestFloor, floor);
            h.charDirty = true;
            if (z.sim != null) {
                z.sim.arrive(h);
                z.sim.placeRemains(h);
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
        if (floor < 1 || floor > FloorBook.FLOORS) return "There is no such floor.";
        String closed = floors.has(floor) ? null : "Floor " + floor + " is closed.";
        if (h.zone == camp()) return closed != null ? closed : floor <= h.ch.bestFloor ? null : "You haven't reached that floor yet.";
        if (floor != h.zone.floor + 1) return "The stairs only go up one floor.";
        if (h.zone.sim != null && !h.zone.sim.atDoor(h)) {
            return h.dead ? "You are dead." : (h.hasKey ? "Walk to the stairs." : "The door is locked. Find the key!");
        }
        return closed;  // (floors the server doesn't run yet are not played online: it couldn't vouch for them)
    }

    /**
     * The client asks for something to be done with his character: {type: "act", op, ...}.
     * The server checks it with the same rules as game_state.gd and answers with the whole
     * character ("char", with "res": {op, ok, msg, result}). Camp-only actions (merchant,
     * healer, blacksmith, vault) are refused anywhere else.
     */
    void onAct(Hero h, JsonObject msg) {
        String op = Msg.str(msg, "op");
        Character c = h.ch;
        boolean inCamp = h.zone == camp();
        String err = "";
        String text = "";
        String result = "";
        if (h.dead) {
            err = "You are dead.";
        } else if (CAMP_ONLY.contains(op) && !inCamp) {
            err = "You can only do that in the camp.";
        } else {
            switch (op) {
                case "stat" -> err = c.addStat(Msg.str(msg, "id"), (int) Msg.num(msg, "n"));
                case "equip" -> err = c.equip(index(msg, "i"));
                case "unequip" -> err = c.unequip(Msg.str(msg, "slot"));
                case "bagmove" -> c.moveInBag(index(msg, "from"), index(msg, "to"));
                case "sell" -> {
                    int value = c.sell(index(msg, "i"));
                    if (value <= 0) err = "Not available.";
                    else text = "Sold for " + value + " gold.";
                }
                case "buy" -> err = c.buy(h.stock, index(msg, "i"));
                case "potion" -> err = c.buyPotion();
                case "repair" -> err = c.repair();
                case "store" -> err = c.store(index(msg, "i"));
                case "storeworn" -> err = c.storeWorn(Msg.str(msg, "slot"));
                case "take" -> err = c.take(index(msg, "i"));
                case "gold" -> {
                    long moved = c.moveGold(Msg.num(msg, "dir") > 0 ? Long.MAX_VALUE / 4 : -(Long.MAX_VALUE / 4));
                    text = moved > 0 ? "Deposited " + moved + " gold." : "Withdrew " + (-moved) + " gold.";
                }
                case "jewel" -> c.moveJewel(Msg.str(msg, "id"), msg.has("deposit") && msg.get("deposit").getAsBoolean());
                case "jewels" -> c.moveJewels(msg.has("deposit") && msg.get("deposit").getAsBoolean());
                case "craft", "upgrade" -> {
                    String jewel = Msg.str(msg, "jewel");
                    Items.Jewel j = Items.JEWELS.get(jewel);
                    Character.Result r = j != null && j.upgrade()
                            ? c.upgrade(Msg.str(msg, "where"), msg.get("key"), jewel, rng)
                            : c.useJewel(Msg.str(msg, "where"), msg.get("key"), jewel, rng);
                    result = r.result();
                    if (r.ok()) text = r.message();
                    else err = r.message();
                }
                case "drop", "dropworn" -> {
                    if (h.zone.sim == null) {
                        err = "Drop it in the tower.";
                    } else {
                        JsonObject item = null;
                        if (op.equals("drop")) item = c.takeFromBag(index(msg, "i"));
                        else if (!Msg.str(msg, "slot").equals("weapon")) item = c.equipment.remove(Msg.str(msg, "slot"));
                        if (item == null) err = "Nothing to drop.";
                        else {
                            h.zone.sim.dropItem(h, item);
                            text = "Dropped " + Items.str(item, "name", "it") + " on the ground.";
                        }
                    }
                }
                default -> err = "Unknown action.";
            }
        }
        double ratio = h.stats.maxHp() > 0 ? h.hp / h.stats.maxHp() : 1.0;
        h.stats = c.heroStats();
        if (!h.dead) h.hp = Math.max(1.0, Math.min(h.stats.maxHp(), h.stats.maxHp() * ratio));
        JsonObject res = new JsonObject();
        res.addProperty("op", op);
        res.addProperty("ok", err.isEmpty());
        res.addProperty("msg", err.isEmpty() ? text : err);
        if (!result.isEmpty()) res.addProperty("result", result);
        if (msg.has("n")) res.add("n", msg.get("n"));
        sendChar(h, res);
        if (err.isEmpty() && SAVE_NOW.contains(op)) persist(h);  // gold and items changing hands
    }

    private static final java.util.Set<String> CAMP_ONLY = java.util.Set.of(
            "sell", "buy", "potion", "repair", "store", "storeworn", "take", "gold", "jewel", "jewels");
    private static final java.util.Set<String> SAVE_NOW = java.util.Set.of(
            "sell", "buy", "potion", "repair", "store", "storeworn", "take", "gold", "jewel", "jewels", "craft", "upgrade");

    private static int index(JsonObject msg, String key) {
        double v = Msg.num(msg, key);
        return Double.isFinite(v) ? (int) v : -1;
    }

    /** He wants loot from the ground: {type: "pick", id}. */
    void onPick(Hero h, JsonObject msg) {
        if (h.zone.sim == null) return;
        String text = h.zone.sim.pick(h, index(msg, "id"));
        if (text == null) return;
        h.stats = h.ch.heroStats();
        JsonObject res = new JsonObject();
        res.addProperty("op", "pick");
        res.addProperty("ok", !text.startsWith("Bag full"));
        res.addProperty("msg", text);
        res.addProperty("id", index(msg, "id"));
        sendChar(h, res);
    }

    /** What others see of him: his level and what he wears. */
    private static void readLook(Hero h) {
        JsonObject worn = new JsonObject();
        for (var e : h.ch.equipment.entrySet()) worn.add(e.getKey(), e.getValue().deepCopy());
        if (h.ch.level != h.level || !worn.equals(h.worn)) {
            h.level = h.ch.level;
            h.worn = worn;
            h.lookVersion++;
        }
    }

    // ------------------------------------------------------------------ support (the Tower Studio's Players tab)

    /** Accounts logging in now (network threads) and accounts support is editing offline: never both at once. */
    private final java.util.Set<Long> joining = java.util.concurrent.ConcurrentHashMap.newKeySet();
    private final java.util.Set<Long> supportBusy = java.util.concurrent.ConcurrentHashMap.newKeySet();

    /** Login: false while support is changing this character in the database (the login would load the old one). */
    public boolean beginJoin(long accountId) {
        joining.add(accountId);
        if (supportBusy.contains(accountId)) {
            joining.remove(accountId);
            return false;
        }
        return true;
    }

    public void endJoin(long accountId) {
        joining.remove(accountId);
    }

    /** Runs `work` on the game loop thread and hands back what it returns (or what it threw). */
    public <T> java.util.concurrent.CompletableFuture<T> ask(java.util.function.Supplier<T> work) {
        var f = new java.util.concurrent.CompletableFuture<T>();
        post(() -> {
            try {
                f.complete(work.get());
            } catch (RuntimeException e) {
                f.completeExceptionally(e);
            }
        });
        return f;
    }

    /** Who is online and where: accountId -> {zone, x, z, hp, maxHp, ...}. Game loop thread only (use ask()). */
    public Map<Long, JsonObject> onlineNow() {
        Map<Long, JsonObject> out = new HashMap<>();
        long now = System.currentTimeMillis();
        for (Hero h : byAccount.values()) {
            JsonObject o = new JsonObject();
            o.addProperty("name", h.name);
            o.addProperty("zone", h.zone == null ? "" : h.zone.id);
            o.addProperty("floor", h.zone == null || h.zone.sim == null ? 0 : h.zone.sim.floor);
            o.addProperty("x", Math.round(h.x * 10) / 10.0);
            o.addProperty("z", Math.round(h.z * 10) / 10.0);
            o.addProperty("hp", Math.round(h.hp));
            o.addProperty("maxHp", Math.round(h.stats.maxHp()));
            o.addProperty("level", h.ch.level);
            o.addProperty("idleMs", now - h.conn.lastHeardMs());
            out.put(h.accountId, o);
        }
        return out;
    }

    /** The zones now: the camp and every climb (floor, heroes, monsters left, loot on the ground). Game loop thread only. */
    public com.google.gson.JsonArray zonesNow() {
        com.google.gson.JsonArray out = new com.google.gson.JsonArray();
        for (Zone z : zones.values()) {
            JsonObject o = new JsonObject();
            o.addProperty("id", z.id);
            o.addProperty("shared", z.shared);
            com.google.gson.JsonArray names = new com.google.gson.JsonArray();
            for (Hero h : z.heroes.values()) names.add(h.name);
            o.add("heroes", names);
            if (z.sim != null) {
                int alive = 0;
                for (Monster m : z.sim.mobs.values()) if (!m.dead) alive++;
                o.addProperty("floor", z.sim.floor);
                o.addProperty("monsters", alive);
                o.addProperty("drops", z.sim.drops.size());
            }
            out.add(o);
        }
        return out;
    }

    /** The live character of an online player (null if offline). Game loop thread only (use ask()). */
    public JsonObject saveOf(long accountId) {
        Hero h = byAccount.get(accountId);
        return h == null ? null : h.ch.toJson();
    }

    /** What a support change did: the character after it, and whether the player was online (they see it at once). */
    public record SupportResult(String msg, JsonObject save, boolean online) {}

    /**
     * A change support makes to a character (give back an item, gold, ...). Online: on the live hero, at the
     * next tick, and the player's game shows it at once. Offline: in the database, on the saver thread
     * (after any save still pending), while a login of that account waits. `edit` returns a message, or throws
     * IllegalArgumentException to refuse (nothing changes).
     */
    public java.util.concurrent.CompletableFuture<SupportResult> supportEdit(long accountId, String username,
                                                                           java.util.function.Function<Character, String> edit) {
        var f = new java.util.concurrent.CompletableFuture<SupportResult>();
        post(() -> {
            Hero h = byAccount.get(accountId);
            if (h != null) {
                try {
                    String msg = edit.apply(h.ch);
                    h.stats = h.ch.heroStats();
                    h.hp = Math.min(h.hp, h.stats.maxHp());
                    h.charDirty = true;
                    persist(h);
                    f.complete(new SupportResult(msg, h.ch.toJson(), true));
                } catch (RuntimeException e) {
                    f.completeExceptionally(e);
                }
                return;
            }
            supportBusy.add(accountId);
            if (joining.contains(accountId)) {
                supportBusy.remove(accountId);
                f.completeExceptionally(new IllegalStateException("The player is logging in right now: try again in a few seconds."));
                return;
            }
            saver.submit(() -> {
                try {
                    String json = store.loadCharacter(accountId);
                    if (json == null) throw new IllegalArgumentException("This account has no character yet.");
                    Character ch = Character.fromJson(JsonParser.parseString(json).getAsJsonObject());
                    String msg = edit.apply(ch);
                    store.saveCharacter(accountId, username, ch.level, ch.gold, ch.toJson().toString());
                    f.complete(new SupportResult(msg, ch.toJson(), false));
                } catch (Exception e) {
                    f.completeExceptionally(e);
                } finally {
                    supportBusy.remove(accountId);
                }
            });
        });
        return f;
    }

    /** Throws the player out of the game (a ban): they see `reason`. */
    public java.util.concurrent.CompletableFuture<Boolean> kick(long accountId, String reason) {
        return ask(() -> {
            Hero h = byAccount.get(accountId);
            if (h == null) return false;
            h.conn.send(Msg.obj("type", "kicked", "reason", reason));
            leave(h.conn);
            h.conn.closeAfterSending();
            Metrics.count("kick");
            Log.info("world", h.name + " kicked: " + reason);
            return true;
        });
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
