package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.towergame.server.game.Character;
import com.towergame.server.game.Items;
import com.towergame.server.game.MonsterType;
import com.towergame.server.game.MonsterType.Effect;
import com.towergame.server.game.Rules;
import com.towergame.server.util.Log;
import com.towergame.server.util.Metrics;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * A tower floor the server runs: its map (FloorPlan, built from the floor's data, FloorDef), its
 * monsters and the fight. Port of the floor part of scripts/main.gd (_build_maze_floor,
 * _on_enemy_died, the key, the stairs, the altar, burning ground, the Curupira's floor),
 * scripts/player.gd (attack, skill, taking damage, venom) and scripts/enemy.gd (Monster).
 *
 * The client gets the layout once ("floor" inside the "zone" reply), then:
 *   "mobs" (replaceable, 20 Hz): [id, x, z, fx, fz, moving] of the monsters that moved lately
 *   "ev"   (ordered): what happened this tick, a list of {k: ...}:
 *          tele (a monster winds up an attack), hit (a monster is hurt), die (+ the XP it gave),
 *          hurt / heal / you (the hero's life and venom), dead (the hero), keydrop, key (taken),
 *          drop (loot on the ground, rolled here), gone (loot taken), fx (a monster's show:
 *          reveal, hide, roar, zap, pulse, summon, enrage, free), spawn (new monsters), vines
 *          (the Curupira's circles), fire (burning ground), altar (it woke), won (last boss down)
 * Loot is rolled and kept here; the client asks to pick it up ("pick", see World) and the server
 * checks he stands next to it. His character (Character) only changes on the server.
 */
public final class FloorSim {
    /** player.gd numbers. */
    static final double ATTACK_RANGE = 2.6, SKILL_RADIUS = 3.8, SKILL_COOLDOWN = 5.0, SKILL_MULT = 1.8;
    /** Network slack: positions on the two sides are ~0.1 s apart. */
    static final double REACH_SLACK = 0.5, COOLDOWN_SLACK = 0.8;
    /** How far back a swing may meet a monster (s): the network plus the client's smoothing. */
    static final double LAG_WINDOW = 0.3;
    static final double POTION_HEAL = 0.45;
    /** How close the hero must be to pick up the key / to use the stairs (m): maze cell centre, doorway. */
    static final double KEY_DIST = 3.0, DOOR_DIST = 6.0, STAIRS_DIST = 4.0;
    /** A monster that moved within this many seconds is in the "mobs" state. */
    static final double SEND_AFTER_CHANGE = 0.5;
    /** How close he must be to loot to take it (pickup.gd magnet 3 m, main.gd PICK_DIST 1.8 m, + lag). */
    static final double PICK_DIST = 3.6;
    /** player.gd WEAR_PER_HIT: durability lost by a swing that hits. */
    static final double WEAR_PER_HIT = 0.35;
    /** main.gd: walking onto the altar wakes it; burning ground of an Ardente champion. */
    static final double ALTAR_DIST = 1.6, FIRE_RADIUS = 2.0, FIRE_TIME = 4.0;
    /** player.gd MAX_POISON_STACK: a swarm's venom adds up to this many stings. */
    static final double MAX_POISON_STACK = 5.0;
    /** main.gd: water slows the hero. */
    public static final double WATER_SLOW = 0.65;
    static final String[] ALTARS = {"sussurrante", "lua", "ossos", "encharcado", "sangue", "esquecido"};

    /** Default floors (tests): resources/floors. */
    public static boolean runs(int floor) {
        return FloorBook.defaults().has(floor);
    }

    final int floor;
    final FloorDef def;
    final Zone zone;
    final long seed;
    final Random rng;
    final FloorPlan plan;
    final Maze maze;
    final FloorMap map;
    final Map<Integer, Monster> mobs = new LinkedHashMap<>();
    Monster guardian, elite;
    boolean keyOnGround, keyTaken, won;
    double keyX, keyZ;
    double time;
    private int nextMobId = 1;
    /** Loot on the ground: gold, potions, jewels, items, chests, his remains. */
    final Map<Integer, Drop> drops = new LinkedHashMap<>();
    private int nextDropId = 1;
    boolean secretFound;
    /** The floor's altar (null = none) and burning ground / vines waiting to erupt. */
    Altar altar;
    final List<double[]> fires = new ArrayList<>();      // {x, z, time left, damage tick}
    final List<Vine> vines = new ArrayList<>();
    private int maxDist = 1;

    /** data: the client's pickup data ({type, amount | jewel | item}). */
    record Drop(int id, String type, JsonObject data, double x, double z) {}

    static final class Altar {
        final String id;
        final double x, z;
        boolean used;

        Altar(String id, double x, double z) {
            this.id = id;
            this.x = x;
            this.z = z;
        }
    }

    record Vine(Monster src, double x, double z, double r, double damage, double[] left) {}

    private final Map<Hero, JsonArray> events = new HashMap<>();
    /** Tests (and later bots) see what each hero is sent here; heroes without a connection are fine. */
    java.util.function.BiConsumer<Hero, String> tap;

    /** A default floor (tests). */
    FloorSim(int floor, Zone zone, long seed) {
        this(FloorBook.defaults().get(floor), zone, seed);
    }

    /**
     * A generated floor is checked before anyone climbs it: the boss and the stairs must be
     * walkable from the start (with the hero's body). A bad roll is thrown away and rolled again.
     */
    static FloorPlan buildPlan(FloorDef def, Random rng) {
        FloorPlan p = null;
        for (int attempt = 0; attempt < 12; attempt++) {
            p = FloorPlan.build(def, rng);
            String problem = FloorBook.problems(p);
            if (problem == null) return p;
            Log.warn("floors", "floor " + def.n + ": rolled again (" + problem + ")");
            if (def.kind.equals("painted")) break;  // the same every time
        }
        return p;
    }

    FloorSim(FloorDef def, Zone zone, long seed) {
        this.floor = def.n;
        this.def = def;
        this.zone = zone;
        this.seed = seed;
        this.rng = new Random(seed);
        // a fixed map is the same every time (checked when it was saved); else a checked random roll
        this.plan = def.seed != null ? FloorPlan.build(def, new Random(def.seed)) : buildPlan(def, rng);
        this.maze = plan.maze;
        this.map = plan.map;
        for (FloorPlan.Area a : plan.areas) maxDist = Math.max(maxDist, a.dist());
        populate();
    }

    Iterable<Hero> heroes() {
        return zone.heroes.values();
    }

    // ------------------------------------------------------------------ building the floor

    /** main.gd _level_at: equal bands by depth, weakest near the start, within the type's range (spawns.levels). */
    int levelAt(int dist, String type) {
        int[] r = def.levelsOf(type);
        double t = Math.max(0, Math.min(0.999, (dist - 2) / Math.max(1.0, maxDist - 2)));
        return r[0] + (int) (t * (r[1] - r[0] + 1));
    }

    int levelNear(double x, double z, String type) {
        return levelAt(plan.areas.get(plan.nearestArea(x, z)).dist(), type);
    }

    private void populate() {
        FloorPlan.Area keyArea = plan.areas.get(plan.key);
        JsonObject bossAt = def.find("boss");
        if (!def.boss.isEmpty()) {
            double bx = bossAt != null ? FloorDef.num(bossAt, "x", keyArea.x()) : keyArea.x();
            double bz = bossAt != null ? FloorDef.num(bossAt, "z", keyArea.z()) : keyArea.z();
            guardian = spawn(def.boss, bx, bz, "", def.bossLevel);
        }
        List<FloorPlan.Area> spawnAreas = new ArrayList<>(), wetAreas = new ArrayList<>();
        for (int i = 0; i < plan.areas.size(); i++) {
            FloorPlan.Area a = plan.areas.get(i);
            if (a.dist() >= 2 && i != plan.key && i != plan.start) {
                spawnAreas.add(a);
                if (a.wet()) wetAreas.add(a);
            }
        }
        if (spawnAreas.isEmpty()) spawnAreas.addAll(plan.areas);
        // an elite halfway in (the jacaré waits in the water when there is some)
        if (!def.elite.isEmpty()) {
            List<FloorPlan.Area> mid = new ArrayList<>();
            for (FloorPlan.Area a : wetAreas.isEmpty() ? spawnAreas : wetAreas)
                if (Math.abs(a.dist() - maxDist / 2) <= 1) mid.add(a);
            if (mid.isEmpty()) mid = spawnAreas;
            FloorPlan.Area a = mid.get(rng.nextInt(mid.size()));
            elite = spawn(def.elite, a.x(), a.z(), "", def.eliteLevel);
            elite.homeX = a.x();
            elite.homeZ = a.z();
        }
        // packs at random places (main.gd), water animals only in flooded areas
        int left = def.spawnCount;
        while (left > 0 && !def.pool.isEmpty()) {
            String type = def.pool.get(rng.nextInt(def.pool.size()));
            MonsterType t = MonsterType.ALL.get(type);
            if (t.water() && wetAreas.isEmpty()) {
                String dry = def.pool.stream().filter(s -> !MonsterType.ALL.get(s).water()).findFirst().orElse("armadeira");
                type = dry;
                t = MonsterType.ALL.get(type);
            }
            List<FloorPlan.Area> from = t.water() ? wetAreas : spawnAreas;
            FloorPlan.Area a = from.get(rng.nextInt(from.size()));
            int n = type.equals("poraque") ? 1 : Math.min(left, def.groupMin + rng.nextInt(def.groupMax - def.groupMin + 1));
            spawnPack(type, n, a.x(), a.z(), Math.min(2.0, a.r() * 0.55), levelAt(a.dist(), type), packChampion(n, Rules.CHAMPION_CHANCE), false);
            left -= n;
        }
        // placed objects: packs (and landmark guards), chests, the altar
        for (JsonObject o : plan.objects) {
            double x = FloorDef.num(o, "x", 0), z = FloorDef.num(o, "z", 0);
            switch (FloorDef.str(o, "t", "")) {
                case "pack" -> {
                    String type = FloorDef.str(o, "mob", "ant");
                    if (!MonsterType.ALL.containsKey(type)) continue;
                    int n = FloorDef.clamp((int) FloorDef.num(o, "n", 1), 1, 30);
                    int lvl = o.has("lvl") ? FloorDef.clamp((int) FloorDef.num(o, "lvl", 1), 1, 100) : levelNear(x, z, type);
                    int champ = FloorDef.bool(o, "lead") ? 0 : packChampion(n, FloorDef.num(o, "champ", Rules.CHAMPION_CHANCE));
                    spawnPack(type, n, x, z, FloorDef.num(o, "r", 2.0), lvl, champ, FloorDef.bool(o, "ring"));
                }
                case "chest" -> addDrop("chest", new JsonObject(), x, z, false);
                case "altar" -> {
                    String id = FloorDef.str(o, "id", "");
                    if (!List.of(ALTARS).contains(id)) id = ALTARS[rng.nextInt(ALTARS.length)];
                    o.addProperty("id", id);
                    altar = new Altar(id, x, z);
                }
                default -> { }
            }
        }
    }

    /** Which one of a pack of n leads it as a champion (-1 = none). */
    private int packChampion(int n, double chance) {
        return rng.nextDouble() < chance * (n > 2 ? 2.0 : 1.0) ? rng.nextInt(n) : -1;
    }

    /** n monsters around (x, z): scattered in a square of `spread`, or in a ring (landmark guards). */
    private void spawnPack(String type, int n, double x, double z, double spread, int lvl, int champIndex, boolean ring) {
        MonsterType t = MonsterType.ALL.get(type);
        for (int k = 0; k < n; k++) {
            String champ = k == champIndex ? Rules.CHAMPIONS[rng.nextInt(Rules.CHAMPIONS.length)] : "";
            double px, pz;
            if (ring) {
                double a = Math.PI * 2 * k / n + rng.nextDouble();
                px = x + Math.cos(a) * spread;
                pz = z + Math.sin(a) * spread;
            } else {
                px = x + (rng.nextDouble() * 2 - 1) * spread;
                pz = z + (rng.nextDouble() * 2 - 1) * spread;
            }
            Monster m = spawn(type, px, pz, champ, lvl);
            if (t.water()) {  // its pool is home
                m.homeX = x;
                m.homeZ = z;
            }
        }
    }

    private Monster spawn(String type, double x, double z, String champion, int level) {
        MonsterType t = MonsterType.ALL.get(type);
        double[] p = t.flying() ? new double[] {x, z} : map.freeSpot(x, z, t.radius() * (champion.isEmpty() ? 1.0 : 1.15));
        Monster m = new Monster(nextMobId++, t, level, champion, p[0], p[1]);
        mobs.put(m.id, m);
        return m;
    }

    /** His remains, if he died on this floor before: about as deep in it as he fell. */
    void placeRemains(Hero h) {
        Character c = h.ch;
        if (!c.hasCorpse() || (int) Items.num(c.corpse, "floor", 0) != floor) return;
        int target = (int) Items.num(c.corpse, "dist", 0);
        int best = Integer.MAX_VALUE;
        List<FloorPlan.Area> options = new ArrayList<>();
        for (FloorPlan.Area a : plan.areas) {
            int d = Math.abs(a.dist() - target);
            if (d < best) {
                best = d;
                options.clear();
            }
            if (d == best) options.add(a);
        }
        FloorPlan.Area a = options.get(rng.nextInt(options.size()));
        double[] p = map.freeSpot(a.x() + 1.2, a.z() - 1.2, 0.3);
        addDrop("corpse", new JsonObject(), p[0], p[1], false);
    }

    /** Where a hero arriving on this floor stands (on the steps of the stairs he came up by). */
    double[] arrival() {
        return plan.arrivalPoint();
    }

    /** Everything the client needs to build the floor and its monsters. */
    JsonObject layout(Hero h) {
        JsonObject o = plan.toJson();
        o.addProperty("n", floor);
        o.addProperty("variant", def.variant + 1);  // which of the floor's maps (0: a random one)
        o.addProperty("name", def.name);
        o.addProperty("intro", def.intro);
        o.add("theme", def.theme);
        JsonArray lv = new JsonArray();
        lv.add(def.lvlMin);
        lv.add(def.lvlMax);
        o.add("levels", lv);
        o.addProperty("last", def.last);
        o.addProperty("seed", seed);
        o.add("defs", com.towergame.server.game.MonsterType.STUDIO);
        o.add("items", com.towergame.server.game.Items.STUDIO);  // items made or changed in the studio since this build
        JsonArray list = new JsonArray();
        for (Monster m : mobs.values()) if (!m.dead) list.add(mobInfo(m));
        o.add("mobs", list);
        JsonArray loot = new JsonArray();
        for (Drop d : drops.values()) loot.add(dropInfo(d));
        o.add("drops", loot);
        o.addProperty("guardian", guardian != null ? guardian.id : -1);
        o.addProperty("elite", elite != null ? elite.id : -1);
        if (altar != null) {
            JsonObject a = new JsonObject();
            a.addProperty("id", altar.id);
            a.addProperty("x", r2(altar.x));
            a.addProperty("z", r2(altar.z));
            a.addProperty("used", altar.used);
            o.add("altar", a);
        }
        o.addProperty("hp", r2(h.hp));
        o.addProperty("max", r2(h.stats.maxHp()));
        return o;
    }

    /** [id, type, level, champion, x, z, hp, max hp, hidden] */
    private static JsonArray mobInfo(Monster m) {
        JsonArray a = new JsonArray();
        a.add(m.id);
        a.add(m.type.id);
        a.add(m.level);
        a.add(m.champion);
        a.add(r2(m.x));
        a.add(r2(m.z));
        a.add(r2(m.hp));
        a.add(r2(m.maxHp));
        a.add(m.hidden ? 1 : 0);
        return a;
    }

    // ------------------------------------------------------------------ the tick

    void tick(double dt, long tick) {
        time += dt;
        Hero first = null;
        for (Hero h : zone.heroes.values()) {
            tickHero(h, dt);
            if (first == null && !h.dead) first = h;
        }
        if (first != null) map.updateFlow(first.x, first.z);
        for (Monster m : new ArrayList<>(mobs.values())) {
            if (m.dead) continue;
            m.tick(this, dt, nearestHero(m));
        }
        separate();
        for (Monster m : mobs.values()) m.remember(time);
        tickVines(dt);
        tickFires(dt);
        mobs.values().removeIf(m -> m.dead);
        flush(tick);
    }

    private Hero nearestHero(Monster m) {
        Hero best = null;
        double bestD = Double.MAX_VALUE;
        for (Hero h : zone.heroes.values()) {
            if (h.dead) continue;
            double d = Math.hypot(h.x - m.x, h.z - m.z);
            if (d < bestD) {
                bestD = d;
                best = h;
            }
        }
        return best;
    }

    /** Monsters don't stack on each other (the client's capsules push apart the same way). Bees fly through. */
    private void separate() {
        List<Monster> list = new ArrayList<>();
        for (Monster m : mobs.values()) if (!m.dead && !m.type.flying() && (m.aggro || m.stun > 0)) list.add(m);
        for (Monster a : list) {
            for (Monster b : mobs.values()) {
                if (b == a || b.dead || b.type.flying()) continue;
                double dx = b.x - a.x, dz = b.z - a.z;
                double d = Math.hypot(dx, dz);
                double need = a.radius() + b.radius();
                if (d >= need || d < 1e-6) continue;
                double push = (need - d) * 0.5;
                double[] p = map.slide(a.x, a.z, -dx / d * push, -dz / d * push, a.radius());
                a.x = p[0];
                a.z = p[1];
                a.changedAt = time;
            }
        }
    }

    private void tickHero(Hero h, double dt) {
        if (h.dead) return;
        double dps = 0;
        var it = h.effects.entrySet().iterator();
        boolean changed = false;
        while (it.hasNext()) {
            var e = it.next();
            double[] v = e.getValue();
            v[0] -= dt;
            if (v[0] <= 0) {
                it.remove();
                changed = true;
            } else if (e.getKey().equals("poison") || e.getKey().equals("bleed")) {
                dps += v[1];
            }
        }
        if (dps > 0) h.hp -= dps * dt;  // venom ignores defense and armor
        if (h.stats.regen() > 0 && h.hp < h.stats.maxHp()) {
            h.regenAcc += h.stats.regen() * dt;
            if (h.regenAcc >= 1.0) {
                h.hp = Math.min(h.stats.maxHp(), h.hp + Math.floor(h.regenAcc));
                h.regenAcc -= Math.floor(h.regenAcc);
            }
        }
        if (h.hp <= 0) {
            heroDies(h);
            return;
        }
        if (altar != null && !altar.used && Math.hypot(h.x - altar.x, h.z - altar.z) <= ALTAR_DIST) activateAltar(h);
        if (changed || (Math.abs(h.hp - h.hpSent) > 0.05 && time - h.hpSentAt >= 0.25)) you(h);
    }

    /** How fast he may move now (World checks his steps): water, numbness, stun, the sucuri's hold. */
    public double moveMult(Hero h) {
        if (h.effects.containsKey("stun") || h.effects.containsKey("grab")) return 0.0;
        double m = map.inWater(h.x, h.z) ? WATER_SLOW + 0.15 : 1.0;  // (slack: pond edges are soft on the phone)
        double[] slow = h.effects.get("slow");
        return slow != null ? m * slow[1] : m;
    }

    /** Tell him his life and effects now. */
    void status(Hero h) {
        you(h);
    }

    /** The hero's life, max life and venom, for his HUD. */
    private void you(Hero h) {
        JsonObject e = ev("you");
        e.addProperty("hp", r2(h.hp));
        e.addProperty("max", r2(h.stats.maxHp()));
        JsonObject fx = new JsonObject();
        for (var en : h.effects.entrySet()) {
            JsonArray a = new JsonArray();
            a.add(r2(en.getValue()[0]));
            a.add(r2(en.getValue()[1]));
            fx.add(en.getKey(), a);
        }
        e.add("fx", fx);
        to(h, e);
        h.hpSent = h.hp;
        h.hpSentAt = time;
    }

    private void flush(long tick) {
        for (Hero h : zone.heroes.values()) {
            JsonArray list = events.remove(h);
            if (list != null && !list.isEmpty()) {
                JsonObject msg = new JsonObject();
                msg.addProperty("type", "ev");
                msg.add("e", list);
                deliver(h, msg.toString(), false);
            }
        }
        events.clear();
        JsonArray moved = new JsonArray();
        for (Monster m : mobs.values()) {
            if (m.changedAt < 0 || time - m.changedAt > SEND_AFTER_CHANGE) continue;
            JsonArray a = new JsonArray();
            a.add(m.id);
            a.add(r2(m.x));
            a.add(r2(m.z));
            a.add(r2(m.fx));
            a.add(r2(m.fz));
            a.add(m.moving ? 1 : 0);
            moved.add(a);
        }
        if (moved.isEmpty()) return;
        JsonObject msg = new JsonObject();
        msg.addProperty("type", "mobs");
        msg.addProperty("t", tick);
        msg.add("m", moved);
        String json = msg.toString();
        // (a climb has one hero; when parties come, this joins the heroes' "state" message)
        for (Hero h : zone.heroes.values()) deliver(h, json, true);
    }

    private void deliver(Hero h, String json, boolean replaceable) {
        if (tap != null) tap.accept(h, json);
        if (h.conn == null) return;
        if (replaceable) h.conn.sendState(json);
        else h.conn.send(json);
    }

    // ------------------------------------------------------------------ events

    private static JsonObject ev(String kind) {
        JsonObject e = new JsonObject();
        e.addProperty("k", kind);
        return e;
    }

    private void to(Hero h, JsonObject e) {
        events.computeIfAbsent(h, k -> new JsonArray()).add(e);
    }

    private void all(JsonObject e) {
        for (Hero h : zone.heroes.values()) to(h, e);
    }

    /** A monster's show for the client (reveal, hide, roar, zap, pulse, summon, enrage, free). */
    void fx(Monster m, String what) {
        JsonObject e = ev("fx");
        e.addProperty("id", m.id);
        e.addProperty("f", what);
        all(e);
    }

    // ------------------------------------------------------------------ the hero fights

    /**
     * He arrives on this floor. His cooldowns are counted in floor time, and every floor's clock
     * starts at 0: the ones from the floor he left must go, or a long stay on floor 1 would block
     * his swings, spin and potions on floor 2 for just as long (and his life bar updates).
     */
    void arrive(Hero h) {
        h.nextAttack = 0;
        h.nextSkill = 0;
        h.nextPotion = 0;
        h.hpSentAt = -1;
        h.hpSent = -1;
    }

    /** Basic attack (player.gd attack): every monster in a frontal cone. Client sends his aim. */
    void attack(Hero h, double fx, double fz) {
        if (h.dead || h.effects.containsKey("stun")) return;
        if (time < h.nextAttack) {
            Metrics.count("swing.refused");
            Log.debug("fight", String.format("%s swing refused: cooldown, %.3f s early", h.name, h.nextAttack - time));
            return;
        }
        h.nextAttack = time + h.stats.attackCooldown() * COOLDOWN_SLACK;
        double len = Math.hypot(fx, fz);
        if (Double.isFinite(len) && len > 0.01) {
            h.fx = fx / len;
            h.fz = fz / len;
        }
        boolean hit = false;
        for (Monster m : new ArrayList<>(mobs.values())) {
            if (!m.dead && inReach(h, m, ATTACK_RANGE, true)) {
                strike(h, m, h.stats.damage() * h.dmgBuff);
                hit = true;
            }
        }
        Metrics.count("swing");
        if (hit) {
            Metrics.count("swing.hit");
            wear(h);
        } else {
            logMiss(h);
        }
    }

    /** A swing that met nothing while a monster was close: what the server saw (to find out why). */
    private void logMiss(Hero h) {
        for (Monster m : mobs.values()) {  // a monster was close: the Live tab watches these (lag? aim?)
            if (!m.dead && Math.hypot(m.x - h.x, m.z - h.z) <= ATTACK_RANGE + m.radius() + REACH_SLACK + 1.5) {
                Metrics.count("swing.near_miss");
                break;
            }
        }
        if (!Log.debugOn()) return;
        for (Monster m : mobs.values()) {
            double tx = m.x - h.x, tz = m.z - h.z, d = Math.hypot(tx, tz);
            if (m.dead || d > ATTACK_RANGE + m.radius() + REACH_SLACK + 6.0) continue;
            Log.debug("fight", String.format("%s missed %s: %.2f m (reach %.2f), facing dot %.2f, los %b, hero (%.2f, %.2f) moving %b",
                    h.name, m.type.id, d, ATTACK_RANGE + m.radius() + REACH_SLACK, d > 0 ? (tx * h.fx + tz * h.fz) / d : 1, map.los(h.x, h.z, m.x, m.z), h.x, h.z, h.moving));
        }
    }

    /**
     * Lag compensation: the player's screen shows monsters a little behind the server (the
     * network and the smoothing), so a swing counts if it reaches the monster where it is now
     * or where it was in the last LAG_WINDOW seconds, the way shooters do it. Never older.
     */
    private boolean inReach(Hero h, Monster m, double range, boolean cone) {
        for (int k = -1; k < m.histN; k++) {
            if (k >= 0 && time - m.histT[k] > LAG_WINDOW) continue;
            double mx = k < 0 ? m.x : m.histX[k], mz = k < 0 ? m.z : m.histZ[k];
            double tx = mx - h.x, tz = mz - h.z;
            double d = Math.hypot(tx, tz);
            if (d > range + m.radius() + REACH_SLACK) continue;
            boolean front = !cone || d < 0.8 + REACH_SLACK || (tx * h.fx + tz * h.fz) / d > 0.2;
            if (front && (d < 1.2 + REACH_SLACK || m.type.flying() || map.los(h.x, h.z, mx, mz))) return true;
        }
        return false;
    }

    /** Every swing that connects wears the weapon (player.gd wear_weapon); broken = half damage. */
    private void wear(Hero h) {
        if (h.ch.wearWeapon(WEAR_PER_HIT)) {
            h.stats = h.ch.heroStats();
            h.charDirty = true;
        }
        h.invDirty = true;
    }

    /** Spinning strike (player.gd skill_spin): everything around the hero. */
    void skill(Hero h) {
        if (h.dead || h.effects.containsKey("stun") || time < h.nextSkill) return;
        h.nextSkill = time + SKILL_COOLDOWN * 0.9;
        Metrics.count("skill");
        boolean hit = false;
        for (Monster m : new ArrayList<>(mobs.values())) {
            if (!m.dead && inReach(h, m, SKILL_RADIUS, false)) {
                strike(h, m, h.stats.damage() * h.dmgBuff * SKILL_MULT);
                hit = true;
            }
        }
        if (hit) wear(h);
    }

    private void strike(Hero h, Monster m, double amount) {
        boolean crit = rng.nextDouble() < h.stats.crit();
        if (crit) amount *= 2.0;
        damageMonster(m, amount, crit, h);
        if (h.stats.leech() > 0 && h.hp < h.stats.maxHp()) {
            h.hp = Math.min(h.stats.maxHp(), h.hp + amount * h.stats.leech() / 100.0);
        }
    }

    /** A red potion from his belt: 45% of his life back. */
    void potion(Hero h) {
        if (h.dead || time < h.nextPotion || h.hp >= h.stats.maxHp() || h.ch.potions <= 0) return;
        h.nextPotion = time + 0.4;
        h.ch.potions--;
        h.invDirty = true;
        heal(h, h.stats.maxHp() * POTION_HEAL);
    }

    private void heal(Hero h, double amount) {
        double before = h.hp;
        h.hp = Math.min(h.stats.maxHp(), h.hp + amount);
        JsonObject e = ev("heal");
        e.addProperty("a", r2(h.hp - before));
        e.addProperty("hp", r2(h.hp));
        to(h, e);
    }

    void takeKey(Hero h) {
        if (h.dead || !keyOnGround || keyTaken || Math.hypot(h.x - keyX, h.z - keyZ) > KEY_DIST) return;
        keyTaken = true;
        for (Hero other : zone.heroes.values()) other.hasKey = true;
        all(ev("key"));
    }

    /** Can he take the stairs up? Needs the key (or the last boss dead) and to stand at them. */
    boolean atDoor(Hero h) {
        if (h.dead || !(h.hasKey || won)) return false;
        if (plan.stairs != null) return Math.hypot(h.x - plan.stairs.x(), h.z - plan.stairs.z()) <= STAIRS_DIST;
        FloorPlan.Area d = plan.areas.get(plan.door);
        return Math.hypot(h.x - d.x(), h.z - d.z()) <= DOOR_DIST;
    }

    // ------------------------------------------------------------------ the altar (Diablo 1 shrines)

    private void activateAltar(Hero h) {
        altar.used = true;
        String msg = "";
        Character c = h.ch;
        switch (altar.id) {
            case "sussurrante" -> h.dmgBuff = 1.5;
            case "lua" -> { }  // his light reaches further: the client's business
            case "ossos" -> {
                heal(h, h.stats.maxHp());
                c.potions = Math.min(Character.MAX_POTIONS, c.potions + 2);
                h.invDirty = true;
            }
            case "encharcado" -> {
                c.weapon().addProperty("durability", Items.num(c.weapon(), "max_durability", 40));
                h.stats = c.heroStats();
                h.charDirty = true;
            }
            case "sangue" -> {
                double cost = Math.max(0, Math.min(h.hp - 1.0, h.stats.maxHp() * 0.3));
                h.hp -= cost;
                JsonObject e = ev("hurt");
                e.addProperty("a", r2(cost));
                e.addProperty("hp", r2(h.hp));
                to(h, e);
                h.goldBonus = 100.0;
            }
            case "esquecido" -> {
                if (rng.nextDouble() < 0.5) {
                    addDrop("jewel", Items.drop("jewel", "jewel", Items.rollJewel(def.itemLevel(), rng, false)), altar.x, altar.z + 1.2, false);
                    msg = "Under the altar, a forgotten jewel glimmers.";
                } else {
                    for (int i = 0; i < 3; i++) {
                        double a = Math.PI * 2 * i / 3.0;
                        String type = ambushType();
                        String champ = i == 0 && rng.nextDouble() < 0.3 ? "ardente" : "";
                        Monster m = spawn(type, h.x + Math.cos(a) * 3.5, h.z + Math.sin(a) * 3.5, champ, def.itemLevel());
                        m.aggro = true;
                        m.hidden = false;
                        announce(m);
                    }
                    msg = "Something was sleeping under the altar... AMBUSH!";
                }
            }
            default -> { }
        }
        JsonObject e = ev("altar");
        e.addProperty("id", altar.id);
        if (!msg.isEmpty()) e.addProperty("msg", msg);
        all(e);
    }

    /** What lives on this floor (no water animals on dry land). */
    private String ambushType() {
        List<String> dry = new ArrayList<>();
        for (String s : def.pool.isEmpty() ? def.summons : def.pool) if (!MonsterType.ALL.get(s).water()) dry.add(s);
        return dry.isEmpty() ? "armadeira" : dry.get(rng.nextInt(dry.size()));
    }

    /** A monster that appeared during the fight: the client spawns it. */
    private void announce(Monster m) {
        JsonObject e = ev("spawn");
        e.add("m", mobInfo(m));
        all(e);
    }

    // ------------------------------------------------------------------ monsters get hurt

    void damageMonster(Monster m, double amount, boolean crit, Hero from) {
        if (m.dead) return;
        if (m.hidden) {
            m.hidden = false;
            fx(m, "reveal");
        }
        if (!m.aggro && m.type.alarm()) alarm(m);
        m.aggro = true;
        amount *= m.armor;
        m.hp -= amount;
        JsonObject e = ev("hit");
        e.addProperty("id", m.id);
        e.addProperty("a", Math.round(amount));
        if (crit) e.addProperty("c", 1);
        e.addProperty("hp", r2(Math.max(0, m.hp)));
        all(e);
        if (m.hp <= 0) {
            die(m);
            return;
        }
        if (m.grabbed != null) {  // hit her hard enough and she lets go
            m.grabTaken += amount;
            if (m.grabTaken >= m.maxHp * 0.06) {
                m.release(this);
                fx(m, "free");
            }
        }
        if (m.is("boss")) curupiraHurt(m);
        if (from == null) return;
        double d = Math.hypot(from.x - m.x, from.z - m.z);
        if (m.type.counter() && m.counterCd <= 0 && m.pending == null && !from.dead && d <= m.meleeReach() + 0.5) {
            m.counterCd = 2.5;
            List<Effect> fxs = m.type.stingHit().isEmpty() ? m.type.onHit() : m.type.stingHit();
            m.windUp(this, from, Monster.cone(m.meleeReach(), 90.0, 0.3, 0.8, fxs, m.is("scorpion") ? "sting" : "melee"));
        }
        if (m.normalRank() && m.grabbed == null && d > 0.01) {  // small knockback
            m.kbx = (m.x - from.x) / d * 6.0;
            m.kbz = (m.z - from.z) / d * 6.0;
            m.stun = 0.12;
        }
    }

    /** At 70% and 35% he calls the animals; under 35% he is enraged (curupira.gd take_damage). */
    private void curupiraHurt(Monster m) {
        double ratio = m.hp / m.maxHp;
        while (!m.summonAt.isEmpty() && ratio <= m.summonAt.get(0)) {
            m.summonAt.remove(0);
            fx(m, "summon");
            List<String> pool = def.summons.isEmpty() ? def.pool : def.summons;
            for (int i = 0; i < 3 && !pool.isEmpty(); i++) {
                double a = Math.PI * 2 * i / 3;
                double x = Math.max(1.5, Math.min(map.width - 1.5, m.x + Math.cos(a) * 3.0));
                double z = Math.max(1.5, Math.min(map.height - 1.5, m.z + Math.sin(a) * 3.0));
                Monster s = spawn(pool.get(rng.nextInt(pool.size())), x, z, "", Math.max(1, m.level - 1));
                s.aggro = true;
                s.hidden = false;
                announce(s);
            }
        }
        if (!m.enraged && ratio <= 0.35) {
            m.enraged = true;
            m.speed *= 1.3;
            fx(m, "enrage");
        }
    }

    /** Alarm pheromones: hitting one alerts every one of its kind nearby. */
    private void alarm(Monster m) {
        for (Monster o : mobs.values()) {
            if (o == m || o.dead || o.type != m.type) continue;
            double d = Math.hypot(o.x - m.x, o.z - m.z);
            if (d < 12.0 && (d < 4.0 || map.los(m.x, m.z, o.x, o.z))) o.aggro = true;
        }
    }

    private void die(Monster m) {
        m.dead = true;
        Metrics.count("kill");
        m.pending = null;
        if (m.grabbed != null) m.release(this);
        for (Hero h : zone.heroes.values()) {
            long xp = Math.max(1, Math.round(m.xp * Rules.xpLevelFactor(h.stats.level(), m.level)));
            JsonObject e = ev("die");
            e.addProperty("id", m.id);
            e.addProperty("xp", xp);
            to(h, e);
            if (!h.dead) gainXp(h, xp);
        }
        dropLoot(m);
        if (m.champion.equals("ardente")) fire(m.x, m.z);
        if (m == guardian && def.last) {
            win();
        } else if (m == guardian) {
            keyOnGround = true;
            keyX = m.x;
            keyZ = m.z;
            JsonObject e = ev("keydrop");
            e.addProperty("x", r2(keyX));
            e.addProperty("z", r2(keyZ));
            all(e);
        }
    }

    /** The last guardian fell: his animals are freed (they die), the way out opens. */
    private void win() {
        won = true;
        for (Monster o : new ArrayList<>(mobs.values())) if (!o.dead) damageMonster(o, 1e9, false, null);
        for (Hero h : zone.heroes.values()) {
            h.ch.curupiraDefeated = true;
            h.charDirty = true;
        }
        all(ev("won"));
    }

    /** game_state.gd add_xp: a level up heals him fully (player.gd add_xp). */
    private void gainXp(Hero h, long amount) {
        int gained = h.ch.addXp(amount);
        h.invDirty = true;
        if (gained > 0) {
            h.stats = h.ch.heroStats();
            h.hp = h.stats.maxHp();
            h.level = h.ch.level;
            h.lookVersion++;
            h.charDirty = true;
            you(h);
        }
    }

    // ------------------------------------------------------------------ burning ground, vines

    /** An Ardente champion leaves burning ground for 4 s (main.gd _spawn_fire). */
    private void fire(double x, double z) {
        fires.add(new double[] {x, z, FIRE_TIME, 0.5});
        JsonObject e = ev("fire");
        e.addProperty("x", r2(x));
        e.addProperty("z", r2(z));
        e.addProperty("t", FIRE_TIME);
        all(e);
    }

    private void tickFires(double dt) {
        for (var it = fires.iterator(); it.hasNext(); ) {
            double[] f = it.next();
            f[2] -= dt;
            f[3] -= dt;
            if (f[2] <= 0) {
                it.remove();
                continue;
            }
            if (f[3] > 0) continue;
            f[3] = 0.5;
            for (Hero h : new ArrayList<>(zone.heroes.values()))
                if (!h.dead && Math.hypot(h.x - f[0], h.z - f[1]) < FIRE_RADIUS) hurtHero(h, 5.0 + 2.0 * floor, null, List.of());
        }
    }

    /** The Curupira whistles: circles on the ground, then thorny vines erupt from them. */
    void vines(Monster src, List<double[]> spots, double r, double delay, double damage) {
        JsonObject e = ev("vines");
        e.addProperty("id", src.id);
        e.addProperty("r", r);
        e.addProperty("t", delay);
        JsonArray ps = new JsonArray();
        for (double[] s : spots) {
            vines.add(new Vine(src, s[0], s[1], r, damage, new double[] {delay}));
            JsonArray p = new JsonArray();
            p.add(r2(s[0]));
            p.add(r2(s[1]));
            ps.add(p);
        }
        e.add("p", ps);
        all(e);
    }

    private void tickVines(double dt) {
        for (var it = vines.iterator(); it.hasNext(); ) {
            Vine v = it.next();
            v.left()[0] -= dt;
            if (v.left()[0] > 0) continue;
            it.remove();
            if (v.src().dead) continue;
            for (Hero h : new ArrayList<>(zone.heroes.values()))
                if (!h.dead && Math.hypot(h.x - v.x(), h.z - v.z()) <= v.r()) hurtHero(h, v.damage(), v.src(), List.of());
        }
    }

    // ------------------------------------------------------------------ loot

    /** main.gd _on_enemy_died: the monster's loot table, champions roll extra. */
    private void dropLoot(Monster m) {
        Hero h = nearestHero(m);
        double mf = h != null ? h.ch.worn("mf") : 0;
        String table = m.type.loot;
        List<JsonObject> loot = new ArrayList<>(Items.rollLoot(m.level, rng, table, mf));
        loot.addAll(Items.namedDrops(m.type.drops(), m.level, rng, mf));
        if (!m.champion.isEmpty()) loot.addAll(Items.championLoot(m.level, rng, mf));  // (Loot champion)
        scatter(loot, m.x, m.z);
        // Druaga-style secret: clear the whole floor and a chest appears far from you
        if (!secretFound && !def.last && mobs.values().stream().allMatch(o -> o.dead)) {
            secretFound = true;
            List<FloorPlan.Area> far = new ArrayList<>();
            for (FloorPlan.Area a : plan.areas) if (h == null || Math.hypot(a.x() - h.x, a.z() - h.z) > 8.0) far.add(a);
            if (far.isEmpty()) far = plan.areas;
            FloorPlan.Area a = far.get(rng.nextInt(far.size()));
            double[] p = map.freeSpot(a.x(), a.z(), 0.5);
            addDrop("chest", new JsonObject(), p[0], p[1], false);
        }
    }

    private void scatter(List<JsonObject> loot, double x, double z) {
        for (JsonObject d : loot) {
            double ox = (rng.nextDouble() * 2 - 1) * 1.2, oz = (rng.nextDouble() * 2 - 1) * 1.2;
            double[] p = map.freeSpot(x + ox, z + oz, 0.3);
            addDrop(Items.str(d, "type", "gold"), d, p[0], p[1], false);
        }
    }

    Drop addDrop(String type, JsonObject data, double x, double z, boolean dropped) {
        JsonObject d = data.deepCopy();
        d.addProperty("type", type);
        if (dropped) d.addProperty("dropped", true);
        Drop drop = new Drop(nextDropId++, type, d, x, z);
        drops.put(drop.id(), drop);
        JsonObject e = ev("drop");
        e.add("d", dropInfo(drop));
        all(e);
        return drop;
    }

    /** [id, type, x, z, data] */
    private static JsonArray dropInfo(Drop d) {
        JsonArray a = new JsonArray();
        a.add(d.id());
        a.add(d.type());
        a.add(r2(d.x()));
        a.add(r2(d.z()));
        a.add(d.data());
        return a;
    }

    /** He threw an item from his bag (or worn) on the ground: it lands in front of him. */
    void dropItem(Hero h, JsonObject item) {
        double[] p = map.freeSpot(h.x + h.fx * 1.3, h.z + h.fz * 1.3, 0.3);
        addDrop("item", Items.itemDrop(item), p[0], p[1], true);
    }

    /**
     * He wants loot `id`: he must be alive and next to it. Returns the message for him ("" for
     * none), or null when it was refused without a word (too far, already gone).
     */
    String pick(Hero h, int id) {
        Drop d = drops.get(id);
        if (d == null || h.dead || Math.hypot(h.x - d.x(), h.z - d.z()) > PICK_DIST) {
            Metrics.count("pickup.refused");
            return null;
        }
        Metrics.count("pickup");
        Character c = h.ch;
        String msg = "";
        switch (d.type()) {
            case "gold" -> {
                long amount = (long) (Items.num(d.data(), "amount", 0) * (1.0 + (c.worn("gold") + h.goldBonus) / 100.0));
                c.gold += amount;
                msg = "+" + amount + " gold";
            }
            case "potion" -> {
                if (c.potions < Character.MAX_POTIONS) {
                    c.potions++;
                    msg = "+1 potion";
                } else {
                    c.gold += 10;
                    msg = "potion belt full: +10 gold";
                }
            }
            case "jewel" -> c.addJewel(Items.str(d.data(), "jewel", "lapis"), 1);
            case "item" -> {
                if (!c.addToBag(d.data().getAsJsonObject("item").deepCopy()))
                    return "Bag full (" + c.bagUsed() + "/" + Character.BAG_SIZE + ")";
            }
            case "chest" -> {
                List<JsonObject> loot = Items.rollLoot(def.itemLevel() + 1, rng, "chest", 0);  // (Loot "chest" table)
                removeDrop(d);
                scatter(loot, d.x(), d.z());
                return "";
            }
            case "corpse" -> {
                Character.Recovery r = c.recoverCorpse();
                h.stats = c.heroStats();
                msg = "You recover your remains: " + r.items() + " items, " + r.gold() + " gold.";
                removeDrop(d);
                if (r.left() > 0) {
                    msg += "\nYour bag is full: " + r.left() + " items stay here.";
                    addDrop("corpse", new JsonObject(), d.x(), d.z(), true);
                }
                h.charDirty = true;
                return msg;
            }
            default -> {
                return null;
            }
        }
        removeDrop(d);
        h.charDirty = true;
        return msg;
    }

    private void removeDrop(Drop d) {
        drops.remove(d.id());
        JsonObject e = ev("gone");
        e.addProperty("id", d.id());
        all(e);
    }

    /** How deep in the floor a spot is (areas from the start), for where his remains will lie. */
    int cellDist(double x, double z) {
        return plan.areas.get(plan.nearestArea(x, z)).dist();
    }

    // ------------------------------------------------------------------ the hero gets hurt

    /** Shows the client the wind-up of a monster's attack (its marker on the ground). */
    void telegraph(Monster m) {
        Monster.Attack a = m.pending;
        JsonObject e = ev("tele");
        e.addProperty("id", m.id);
        e.addProperty("s", switch (a.shape()) {
            case LINE -> "line";
            case CIRCLE -> "circle";
            default -> "cone";
        });
        e.addProperty("r", r2(a.reach()));
        e.addProperty("w", r2(a.size()));
        e.addProperty("dx", r2(a.dx()));
        e.addProperty("dz", r2(a.dz()));
        e.addProperty("t", r2(a.windup()));
        e.addProperty("anim", a.anim());
        all(e);
    }

    /** A wind-up ended: whoever is still inside the marked shape takes the hit (leaps start now). */
    void resolveAttack(Monster m, Monster.Attack a) {
        if (m.dead) return;
        if (!a.pounce()) {
            for (Hero h : new ArrayList<>(zone.heroes.values())) {
                if (h.dead) continue;
                boolean circle = a.shape() == Monster.Shape.CIRCLE;
                if (!circle && !m.type.flying() && !map.los(m.x, m.z, h.x, h.z)) continue;  // the thicket took the blow
                if (!m.inShape(a, h.x, h.z)) continue;
                hurtHero(h, m.damage * a.mult(), m, a.effects());
                if (a.grab() && !h.dead && m.grabbed == null) m.grab(this, h);
            }
        }
        m.afterAttack(a);
    }

    void hurtHero(Hero h, double amount, Monster src, List<Effect> effects) {
        if (h.dead) return;
        if (h.stats.thorns() > 0 && src != null && !src.dead) damageMonster(src, h.stats.thorns(), false, null);
        double taken = amount * (1.0 - Rules.defenseReduction(h.stats.defense(), src != null ? src.level : h.stats.level()));
        h.hp = Math.max(0, h.hp - taken);
        JsonObject e = ev("hurt");
        e.addProperty("a", r2(taken));
        e.addProperty("hp", r2(h.hp));
        if (src != null) e.addProperty("src", src.id);
        to(h, e);
        h.hpSent = h.hp;
        h.hpSentAt = time;
        if (src != null && src.champion.equals("vampirico") && !src.dead) src.hp = Math.min(src.maxHp, src.hp + amount * 0.5);
        if (h.hp <= 0) {
            heroDies(h);
            return;
        }
        boolean fresh = false;
        for (Effect fx : effects) {
            double power = switch (fx.id()) {
                case "poison", "bleed" -> src != null ? src.damage * fx.power() : fx.power();
                case "slow" -> fx.power();
                default -> 0;
            };
            double[] old = h.effects.get(fx.id());
            if (old == null) {
                h.effects.put(fx.id(), new double[] {fx.time(), power});
                fresh = true;
            } else {
                old[0] = Math.max(old[0], fx.time());
                if (fx.stack()) old[1] = Math.min(old[1] + power, power * MAX_POISON_STACK);
                else if (fx.id().equals("slow")) old[1] = Math.min(old[1], power);
                else old[1] = Math.max(old[1], power);
                fresh |= fx.stack();
            }
        }
        if (fresh) you(h);
    }

    /** Hardcore: everything he carries stays here (Character.die). */
    private void heroDies(Hero h) {
        h.dead = true;
        Metrics.count("hero.death");
        h.hp = 0;
        h.effects.clear();
        for (Monster m : mobs.values()) if (m.grabbed == h) m.release(this);
        Character.Death d = h.ch.die(floor, cellDist(h.x, h.z));
        h.stats = h.ch.heroStats();
        h.charDirty = true;
        h.unsaved = true;
        h.savedMs = 0;  // save it right away
        JsonObject e = ev("dead");
        e.addProperty("items", d.items());
        e.addProperty("gold", d.gold());
        e.addProperty("lost_old", d.lostOld());
        e.addProperty("corpse", h.ch.hasCorpse());
        to(h, e);
    }

    static double r2(double v) {
        return Math.round(v * 100.0) / 100.0;
    }
}
