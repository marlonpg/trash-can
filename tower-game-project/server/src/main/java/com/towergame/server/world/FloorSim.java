package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.towergame.server.game.Character;
import com.towergame.server.game.Items;
import com.towergame.server.game.MonsterType;
import com.towergame.server.game.Rules;

import java.util.ArrayList;
import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * A tower floor the server runs (phase 2): the maze, its monsters and the fight. Port of the
 * floor part of scripts/main.gd (_build_maze_floor, _on_enemy_died, the key and the stairs),
 * scripts/player.gd (attack, skill, taking damage, venom) and scripts/enemy.gd (Monster).
 *
 * The client gets the layout once ("floor" inside the "zone" reply), then:
 *   "mobs" (replaceable, 20 Hz): [id, x, z, fx, fz, moving] of the monsters that moved lately
 *   "ev"   (ordered): what happened this tick, a list of {k: ...}:
 *          tele (a monster winds up an attack), hit (a monster is hurt), die (+ the XP it gave),
 *          hurt / heal / you (the hero's life and venom), dead (the hero), keydrop, key (taken),
 *          drop (loot on the ground, rolled here), gone (loot taken)
 * Loot is rolled and kept here; the client asks to pick it up ("pick", see World) and the server
 * checks he stands next to it. His character (Character) only changes on the server.
 */
public final class FloorSim {
    /** One floor of main.gd FLOORS (only the ones the server runs). */
    record Spec(String name, int cols, int rows, double braid, int enemies, int groupMin, int groupMax,
                int lvlMin, int lvlMax, String[] pool, String boss, int bossLevel) {}

    static final Map<Integer, Spec> SPECS = Map.of(
            1, new Spec("Chão da Floresta", 7, 7, 0.06, 54, 3, 5, 1, 3, new String[] {"ant"}, "tityus", 5));

    /** player.gd numbers. */
    static final double ATTACK_RANGE = 2.6, SKILL_RADIUS = 3.8, SKILL_COOLDOWN = 5.0, SKILL_MULT = 1.8;
    /** Network slack: positions on the two sides are ~0.1 s apart. */
    static final double REACH_SLACK = 0.5, COOLDOWN_SLACK = 0.8;
    static final double POTION_HEAL = 0.45;
    /** How close the hero must be to pick up the key / to use the stairs (m). */
    static final double KEY_DIST = 3.0, DOOR_DIST = 6.0;
    /** A monster that moved within this many seconds is in the "mobs" state. */
    static final double SEND_AFTER_CHANGE = 0.5;
    /** How close he must be to loot to take it (pickup.gd magnet 3 m, main.gd PICK_DIST 1.8 m, + lag). */
    static final double PICK_DIST = 3.6;
    /** player.gd WEAR_PER_HIT: durability lost by a swing that hits. */
    static final double WEAR_PER_HIT = 0.35;

    public static boolean runs(int floor) {
        return SPECS.containsKey(floor);
    }

    final int floor;
    final Spec spec;
    final Zone zone;
    final long seed;
    final Random rng;
    final Maze maze;
    final FloorMap map;
    final Map<Integer, Monster> mobs = new LinkedHashMap<>();
    Monster guardian;
    boolean keyOnGround, keyTaken;
    double keyX, keyZ;
    double time;
    private int nextMobId = 1;
    /** Loot on the ground: gold, potions, jewels, items, the secret chest, his remains. */
    final Map<Integer, Drop> drops = new LinkedHashMap<>();
    private int nextDropId = 1;
    boolean secretFound;

    /** data: the client's pickup data ({type, amount | jewel | item}). */
    record Drop(int id, String type, JsonObject data, double x, double z) {}
    private final Map<Hero, JsonArray> events = new HashMap<>();
    /** Tests (and later bots) see what each hero is sent here; heroes without a connection are fine. */
    java.util.function.BiConsumer<Hero, String> tap;

    FloorSim(int floor, Zone zone, long seed) {
        this.floor = floor;
        this.spec = SPECS.get(floor);
        this.zone = zone;
        this.seed = seed;
        this.rng = new Random(seed);
        this.maze = Maze.generate(spec.cols, spec.rows, spec.braid, rng);
        this.map = new FloorMap(maze);
        populate();
    }

    // ------------------------------------------------------------------ building the floor

    /** main.gd _level_at: equal bands by depth, weakest near the start. */
    int levelAt(int dist, int maxDist) {
        double t = Math.max(0, Math.min(0.999, (dist - 2) / Math.max(1.0, maxDist - 2)));
        return spec.lvlMin + (int) (t * (spec.lvlMax - spec.lvlMin + 1));
    }

    private void populate() {
        int maxDist = maze.maxDist();
        guardian = spawn(spec.boss, maze.key.x(), maze.key.z(), "", spec.bossLevel);
        List<Maze.Cell> spawnCells = new ArrayList<>();
        for (Maze.Cell c : maze.cells())
            if (maze.distFromStart.getOrDefault(c, 0) >= 2 && !c.equals(maze.key)) spawnCells.add(c);
        int left = spec.enemies;
        while (left > 0) {
            String type = spec.pool[rng.nextInt(spec.pool.length)];
            Maze.Cell cell = spawnCells.get(rng.nextInt(spawnCells.size()));
            int lvl = levelAt(maze.distFromStart.getOrDefault(cell, 0), maxDist);
            int n = Math.min(left, spec.groupMin + rng.nextInt(spec.groupMax - spec.groupMin + 1));
            int champIndex = rng.nextDouble() < Rules.CHAMPION_CHANCE * (n > 2 ? 2.0 : 1.0) ? rng.nextInt(n) : -1;
            double spread = Math.min(2.0, Maze.CELL * 0.5 * 0.55);
            for (int k = 0; k < n; k++) {
                String champ = k == champIndex ? Rules.CHAMPIONS[rng.nextInt(Rules.CHAMPIONS.length)] : "";
                double jx = (rng.nextDouble() * 2 - 1) * spread, jz = (rng.nextDouble() * 2 - 1) * spread;
                spawn(type, cell.x() + jx, cell.z() + jz, champ, lvl);
            }
            left -= n;
        }
    }

    private Monster spawn(String type, double x, double z, String champion, int level) {
        MonsterType t = MonsterType.ALL.get(type);
        double[] p = map.freeSpot(x, z, t.radius() * (champion.isEmpty() ? 1.0 : 1.15));
        Monster m = new Monster(nextMobId++, t, level, champion, p[0], p[1]);
        mobs.put(m.id, m);
        return m;
    }

    /** His remains, if he died on this floor before: about as deep in the maze as he fell. */
    void placeRemains(Hero h) {
        Character c = h.ch;
        if (!c.hasCorpse() || (int) Items.num(c.corpse, "floor", 0) != floor) return;
        int target = (int) Items.num(c.corpse, "dist", 0);
        int best = Integer.MAX_VALUE;
        List<Maze.Cell> options = new ArrayList<>();
        for (Maze.Cell cell : maze.cells()) {
            int d = Math.abs(maze.distFromStart.getOrDefault(cell, 0) - target);
            if (d < best) {
                best = d;
                options.clear();
            }
            if (d == best) options.add(cell);
        }
        Maze.Cell cell = options.get(rng.nextInt(options.size()));
        addDrop("corpse", new JsonObject(), cell.x() + 1.2, cell.z() - 1.2, false);
    }

    /** Where a hero arriving on this floor stands: the start cell (the client puts him on the steps). */
    double[] arrival() {
        return new double[] {maze.start.x(), maze.start.z()};
    }

    /** Everything the client needs to build the floor and its monsters. */
    JsonObject layout(Hero h) {
        JsonObject o = new JsonObject();
        o.addProperty("n", floor);
        o.addProperty("name", spec.name);
        o.addProperty("seed", seed);
        o.addProperty("cols", maze.cols);
        o.addProperty("rows", maze.rows);
        JsonArray v = new JsonArray(), hz = new JsonArray();
        maze.wallRows(true).forEach(v::add);
        maze.wallRows(false).forEach(hz::add);
        o.add("v", v);
        o.add("h", hz);
        o.add("start", cell(maze.start));
        o.add("key", cell(maze.key));
        o.add("door", cell(maze.door));
        JsonArray blobs = new JsonArray();
        for (Maze.Blob b : maze.blobs) {
            JsonArray a = new JsonArray();
            a.add(r2(b.x()));
            a.add(r2(b.z()));
            a.add(r2(b.r()));
            a.add(b.kind());
            blobs.add(a);
        }
        o.add("blobs", blobs);
        JsonArray list = new JsonArray();
        for (Monster m : mobs.values()) if (!m.dead) list.add(mobInfo(m));
        o.add("mobs", list);
        JsonArray loot = new JsonArray();
        for (Drop d : drops.values()) loot.add(dropInfo(d));
        o.add("drops", loot);
        o.addProperty("guardian", guardian.id);
        o.addProperty("hp", r2(h.hp));
        o.addProperty("max", r2(h.stats.maxHp()));
        return o;
    }

    private static JsonArray cell(Maze.Cell c) {
        JsonArray a = new JsonArray();
        a.add(c.c());
        a.add(c.r());
        return a;
    }

    /** [id, type, level, champion, x, z, hp, max hp] */
    private static JsonArray mobInfo(Monster m) {
        JsonArray a = new JsonArray();
        a.add(m.id);
        a.add(m.type.id());
        a.add(m.level);
        a.add(m.champion);
        a.add(r2(m.x));
        a.add(r2(m.z));
        a.add(r2(m.hp));
        a.add(r2(m.maxHp));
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
        for (Monster m : mobs.values()) {
            if (m.dead) continue;
            m.tick(this, dt, nearestHero(m));
        }
        separate();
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

    /** Monsters don't stack on each other (the client's capsules push apart the same way). */
    private void separate() {
        List<Monster> list = new ArrayList<>();
        for (Monster m : mobs.values()) if (!m.dead && (m.aggro || m.stun > 0)) list.add(m);
        for (int i = 0; i < list.size(); i++) {
            Monster a = list.get(i);
            for (Monster b : mobs.values()) {
                if (b == a || b.dead) continue;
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
        if (changed || (Math.abs(h.hp - h.hpSent) > 0.05 && time - h.hpSentAt >= 0.25)) you(h);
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

    // ------------------------------------------------------------------ the hero fights

    /** Basic attack (player.gd attack): every monster in a frontal cone. Client sends his aim. */
    void attack(Hero h, double fx, double fz) {
        if (h.dead || h.effects.containsKey("stun") || time < h.nextAttack) return;
        h.nextAttack = time + h.stats.attackCooldown() * COOLDOWN_SLACK;
        double len = Math.hypot(fx, fz);
        if (Double.isFinite(len) && len > 0.01) {
            h.fx = fx / len;
            h.fz = fz / len;
        }
        boolean hit = false;
        for (Monster m : new ArrayList<>(mobs.values())) {
            if (m.dead) continue;
            double tx = m.x - h.x, tz = m.z - h.z;
            double d = Math.hypot(tx, tz);
            double reach = ATTACK_RANGE + m.radius() + REACH_SLACK;
            boolean front = d < 0.8 + REACH_SLACK || (tx * h.fx + tz * h.fz) / d > 0.2;
            if (d <= reach && front && canReach(h, m, d)) {
                strike(h, m, h.stats.damage());
                hit = true;
            }
        }
        if (hit) wear(h);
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
        boolean hit = false;
        for (Monster m : new ArrayList<>(mobs.values())) {
            if (m.dead) continue;
            double d = Math.hypot(m.x - h.x, m.z - h.z);
            if (d <= SKILL_RADIUS + m.radius() + REACH_SLACK && canReach(h, m, d)) {
                strike(h, m, h.stats.damage() * SKILL_MULT);
                hit = true;
            }
        }
        if (hit) wear(h);
    }

    private boolean canReach(Hero h, Monster m, double d) {
        return d < 1.2 + REACH_SLACK || map.los(h.x, h.z, m.x, m.z);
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
        double before = h.hp;
        h.hp = Math.min(h.stats.maxHp(), h.hp + h.stats.maxHp() * POTION_HEAL);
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

    /** Can he take the stairs up? Needs the key and to stand at them. */
    boolean atDoor(Hero h) {
        return !h.dead && h.hasKey && Math.hypot(h.x - maze.door.x(), h.z - maze.door.z()) <= DOOR_DIST;
    }

    // ------------------------------------------------------------------ monsters get hurt

    void damageMonster(Monster m, double amount, boolean crit, Hero from) {
        if (m.dead) return;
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
        if (from == null) return;
        double d = Math.hypot(from.x - m.x, from.z - m.z);
        if (m.type.counter() && m.counterCd <= 0 && m.pending == null && !from.dead && d <= m.meleeReach() + 0.5) {
            m.counterCd = 2.5;
            m.windUp(this, from, new Monster.Attack(false, m.meleeReach(), 90.0, 0.8,
                    m.type.stingHit().isEmpty() ? m.type.onHit() : m.type.stingHit(), 0, 0,
                    m.type.behavior().equals("scorpion") ? "sting" : "melee", 0.3));
        }
        if (m.normalRank() && d > 0.01) {  // small knockback
            m.kbx = (m.x - from.x) / d * 6.0;
            m.kbz = (m.z - from.z) / d * 6.0;
            m.stun = 0.12;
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
        m.pending = null;
        for (Hero h : zone.heroes.values()) {
            long xp = Math.max(1, Math.round(m.xp * Rules.xpLevelFactor(h.stats.level(), m.level)));
            JsonObject e = ev("die");
            e.addProperty("id", m.id);
            e.addProperty("xp", xp);
            to(h, e);
            if (!h.dead) gainXp(h, xp);
        }
        dropLoot(m);
        if (m == guardian) {
            keyOnGround = true;
            keyX = m.x;
            keyZ = m.z;
            JsonObject e = ev("keydrop");
            e.addProperty("x", r2(keyX));
            e.addProperty("z", r2(keyZ));
            all(e);
        }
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

    // ------------------------------------------------------------------ loot

    /** main.gd _on_enemy_died: the monster's loot table, champions roll extra. */
    private void dropLoot(Monster m) {
        Hero h = nearestHero(m);
        double mf = h != null ? h.ch.worn("mf") : 0;
        String table = m.type.loot();
        List<JsonObject> loot = new ArrayList<>(Items.rollLoot(m.level, rng, table, mf));
        if (!m.champion.isEmpty()) {
            loot.addAll(Items.rollLoot(m.level + 1, rng, "normal", mf + 50.0));
            loot.addAll(Items.rollLoot(m.level + 1, rng, "normal", mf + 50.0));
            if (rng.nextDouble() < 0.4) loot.add(Items.drop("jewel", "jewel", Items.rollJewel(m.level, rng, false)));
        }
        scatter(loot, m.x, m.z);
        // Druaga-style secret: clear the whole floor and a chest appears far from you
        if (!secretFound && mobs.values().stream().allMatch(o -> o.dead)) {
            secretFound = true;
            List<Maze.Cell> far = new ArrayList<>();
            for (Maze.Cell c : maze.cells()) if (h == null || Math.hypot(c.x() - h.x, c.z() - h.z) > 8.0) far.add(c);
            if (far.isEmpty()) far = maze.cells();
            Maze.Cell c = far.get(rng.nextInt(far.size()));
            addDrop("chest", new JsonObject(), c.x(), c.z(), false);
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
        if (d == null || h.dead || Math.hypot(h.x - d.x(), h.z - d.z()) > PICK_DIST) return null;
        Character c = h.ch;
        String msg = "";
        switch (d.type()) {
            case "gold" -> {
                long amount = (long) (Items.num(d.data(), "amount", 0) * (1.0 + c.worn("gold") / 100.0));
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
                int ilvl = spec.lvlMax + 1;
                List<JsonObject> loot = new ArrayList<>();
                for (int i = 0; i < 3; i++) loot.addAll(Items.rollLoot(ilvl, rng, "normal", 0));
                loot.add(Items.drop("jewel", "jewel", Items.rollJewel(ilvl, rng, false)));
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

    /** How deep in the maze a spot is (cells from the start), for where his remains will lie. */
    int cellDist(double x, double z) {
        Maze.Cell best = null;
        double bestD = Double.MAX_VALUE;
        for (Maze.Cell c : maze.cells()) {
            double d = Math.hypot(c.x() - x, c.z() - z);
            if (d < bestD) {
                bestD = d;
                best = c;
            }
        }
        return best == null ? 0 : maze.distFromStart.getOrDefault(best, 0);
    }

    // ------------------------------------------------------------------ the hero gets hurt

    /** Shows the client the wind-up of a monster's attack (its marker on the ground). */
    void telegraph(Monster m) {
        Monster.Attack a = m.pending;
        JsonObject e = ev("tele");
        e.addProperty("id", m.id);
        e.addProperty("s", a.line() ? "line" : "cone");
        e.addProperty("r", r2(a.reach()));
        e.addProperty("w", r2(a.size()));
        e.addProperty("dx", r2(a.dx()));
        e.addProperty("dz", r2(a.dz()));
        e.addProperty("t", r2(a.windup()));
        e.addProperty("anim", a.anim());
        all(e);
    }

    /** A wind-up ended: whoever is still inside the marked shape takes the hit. */
    void resolveAttack(Monster m, Monster.Attack a) {
        if (m.dead) return;
        for (Hero h : new ArrayList<>(zone.heroes.values())) {
            if (h.dead || !map.los(m.x, m.z, h.x, h.z)) continue;  // the thicket took the blow
            if (m.inShape(a, h.x, h.z)) hurtHero(h, m.damage * a.mult(), m, a.effects());
        }
    }

    void hurtHero(Hero h, double amount, Monster src, Map<String, double[]> effects) {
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
        for (var en : effects.entrySet()) {
            double[] spec = en.getValue();  // {dps x damage, seconds}
            double power = src != null ? src.damage * spec[0] : spec[0];
            double[] old = h.effects.get(en.getKey());
            if (old == null) {
                h.effects.put(en.getKey(), new double[] {spec[1], power});
                fresh = true;
            } else {
                old[0] = Math.max(old[0], spec[1]);
                old[1] = Math.max(old[1], power);
            }
        }
        if (fresh) you(h);
    }

    /** Hardcore: everything he carries stays here (Character.die). */
    private void heroDies(Hero h) {
        h.dead = true;
        h.hp = 0;
        h.effects.clear();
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

    /** Tiny reader for numbers in the save (shared with HeroStats' rules). */
    static final class HeroStatsNum {
        static double of(JsonObject o, String key, double fallback) {
            var e = o.get(key);
            if (e == null || !e.isJsonPrimitive() || !e.getAsJsonPrimitive().isNumber()) return fallback;
            double v = e.getAsDouble();
            return Double.isFinite(v) ? v : fallback;
        }
    }
}
