package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.towergame.server.game.MonsterType;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * One tower floor as DATA (the "floor/N" documents in the database, edited with the map editor
 * in /admin): its name and look, how its map is made, which monsters live there and where.
 * The defaults are server/src/main/resources/floors/floor-N.json (port of main.gd FLOORS).
 *
 * map.kind:
 *   maze    — floor 1 style: a grid maze grown over with forest (cols, rows, braid)
 *   wilds   — open forest: clearings joined by winding paths (size, glades, glade_radius,
 *             path_width, loops, water = share of flooded clearings)
 *   painted — a hand-made map: a terrain grid painted in the editor (w, h metres, ppm, grid)
 *             plus "objects" placed by hand (start, stairs, boss, packs, chests, props...)
 * Procedural maps are different on every climb; spawns/boss/elite/landmarks/altar place their
 * monsters on them at random. Painted maps are the same every time, monsters where they were put.
 */
public final class FloorDef {
    public final int n;
    public final JsonObject json;
    public final String name, intro, kind;
    public final int lvlMin, lvlMax;
    public final JsonObject map, theme;
    /** Random packs: how many monsters, pack size, weighted pool. */
    public final int spawnCount, groupMin, groupMax;
    public final List<String> pool = new ArrayList<>();
    /** Optional level range of one pool monster ("spawns.levels": {"piranha": [11, 13]}); others use the floor's. */
    public final java.util.Map<String, int[]> poolLevels = new java.util.LinkedHashMap<>();
    public final String boss, elite;
    public final int bossLevel, eliteLevel;
    /** Killing the boss ends the tower (no key; the stairs out appear). */
    public final boolean last;
    public final List<String> summons = new ArrayList<>();
    public final boolean altar;
    public final List<JsonObject> landmarks = new ArrayList<>();
    public final List<JsonObject> objects = new ArrayList<>();
    /**
     * The floor's fixed maps ("variants"): each climb picks one. A variant is a checked seed of
     * the generator ({"seed": N}: the same map every time) or a hand-made map ({"map", "objects"}).
     * Name, monsters, boss and look are the floor's. No variants: a new random map every climb.
     */
    public final List<FloorDef> variants = new ArrayList<>();
    /** A variant's generator seed (null: random, or a hand-made map). */
    public final Long seed;
    /** Which variant this is (-1: the floor itself). */
    public final int variant;
    public static final int MAX_VARIANTS = 20;

    public FloorDef(int n, JsonObject json) {
        this(n, json, -1);
    }

    private FloorDef(int n, JsonObject json, int variant) {
        this.n = n;
        this.json = json;
        this.variant = variant;
        seed = json.has("seed") && !json.get("seed").isJsonNull() ? json.get("seed").getAsLong() : null;
        name = str(json, "name", "Floor " + n);
        intro = str(json, "intro", "");
        JsonArray lv = arr(json, "levels");
        int a = lv != null && lv.size() > 0 ? lv.get(0).getAsInt() : 1;
        int b = lv != null && lv.size() > 1 ? lv.get(1).getAsInt() : a;
        lvlMin = clamp(Math.min(a, b), 1, 100);
        lvlMax = clamp(Math.max(a, b), 1, 100);
        map = obj(json, "map");
        kind = str(map, "kind", "maze");
        if (!List.of("maze", "wilds", "painted").contains(kind)) throw new IllegalArgumentException("unknown map kind: " + kind);
        theme = obj(json, "theme");
        JsonObject sp = obj(json, "spawns");
        spawnCount = clamp((int) num(sp, "count", 0), 0, 400);
        JsonArray g = arr(sp, "groups");
        int g0 = g != null && g.size() > 0 ? g.get(0).getAsInt() : 1;
        int g1 = g != null && g.size() > 1 ? g.get(1).getAsInt() : g0;
        groupMin = clamp(Math.min(g0, g1), 1, 30);
        groupMax = clamp(Math.max(g0, g1), 1, 30);
        JsonObject p = obj(sp, "pool");
        for (var e : p.entrySet()) {
            monster(e.getKey());
            int w = clamp(e.getValue().getAsInt(), 0, 100);
            for (int i = 0; i < w; i++) pool.add(e.getKey());
        }
        if (spawnCount > 0 && pool.isEmpty()) throw new IllegalArgumentException("spawns: the pool is empty");
        JsonObject pl = obj(sp, "levels");
        for (var e : pl.entrySet()) {
            monster(e.getKey());
            JsonArray r = e.getValue().isJsonArray() ? e.getValue().getAsJsonArray() : null;
            if (r == null || r.isEmpty()) throw new IllegalArgumentException("spawns.levels." + e.getKey() + ": [min, max] is needed");
            int x = clamp(r.get(0).getAsInt(), 1, 100), y = clamp(r.size() > 1 ? r.get(1).getAsInt() : x, 1, 100);
            poolLevels.put(e.getKey(), new int[]{Math.min(x, y), Math.max(x, y)});
        }
        JsonObject bo = obj(json, "boss");
        boss = bo.has("type") ? monster(str(bo, "type", "")) : "";
        bossLevel = clamp((int) num(bo, "level", lvlMax + 2), 1, 100);
        JsonObject el = obj(json, "elite");
        elite = el.has("type") ? monster(str(el, "type", "")) : "";
        eliteLevel = clamp((int) num(el, "level", lvlMax), 1, 100);
        last = bool(json, "last");
        JsonArray su = arr(json, "summons");
        if (su != null) for (JsonElement e : su) summons.add(monster(e.getAsString()));
        altar = bool(json, "altar");
        JsonArray lm = arr(json, "landmarks");
        if (lm != null) for (JsonElement e : lm) landmarks.add(e.getAsJsonObject());
        JsonArray ob = arr(json, "objects");
        if (ob != null) for (JsonElement e : ob) objects.add(e.getAsJsonObject());
        if (kind.equals("painted")) {
            if (find("start") == null) throw new IllegalArgumentException("a hand-made map needs a start");
            if (find("stairs") == null) throw new IllegalArgumentException("a hand-made map needs the stairs");
            if (find("boss") == null && !last) throw new IllegalArgumentException("a hand-made map needs a boss (he carries the key)");
            for (JsonObject o : objects) {
                String m = str(o, "mob", "");
                if (!m.isEmpty()) monster(m);
            }
        }
        JsonArray vs = variant < 0 ? arr(json, "variants") : null;
        if (vs != null) {
            if (vs.size() > MAX_VARIANTS) throw new IllegalArgumentException("at most " + MAX_VARIANTS + " maps per floor");
            for (int i = 0; i < vs.size(); i++) variants.add(new FloorDef(n, variantJson(json, vs.get(i).getAsJsonObject(), i), i));
        }
    }

    /** The floor with one of its maps in place of its own. */
    static JsonObject variantJson(JsonObject floor, JsonObject v, int i) {
        JsonObject m = floor.deepCopy();
        m.remove("variants");
        m.remove("seed");
        if (v.has("map")) {
            m.add("map", v.getAsJsonObject("map"));
            m.add("objects", v.has("objects") ? v.getAsJsonArray("objects") : new JsonArray());
            m.add("landmarks", new JsonArray());
        } else if (v.has("seed")) {
            if (str(obj(floor, "map"), "kind", "maze").equals("painted"))
                throw new IllegalArgumentException("map " + (i + 1) + ": a seed needs a generated map (maze or wilds) in the floor settings");
            m.add("seed", v.get("seed"));
        } else {
            throw new IllegalArgumentException("map " + (i + 1) + " has neither a seed nor a hand-made map");
        }
        return m;
    }

    /** The map for a climb: one of the fixed maps, or the floor itself (random every time). */
    public FloorDef pick(java.util.Random rng) {
        return variants.isEmpty() ? this : variants.get(rng.nextInt(variants.size()));
    }

    /** Item level of chests and of the trader's goods when this is the best floor reached. */
    public int itemLevel() {
        return lvlMax;
    }

    JsonObject find(String type) {
        for (JsonObject o : objects) if (str(o, "t", "").equals(type)) return o;
        return null;
    }

    private static String monster(String id) {
        if (!MonsterType.ALL.containsKey(id)) throw new IllegalArgumentException("unknown monster: " + id);
        return id;
    }

    // ------------------------------------------------------------------ JSON helpers

    static JsonObject obj(JsonObject o, String k) {
        JsonElement e = o == null ? null : o.get(k);
        return e != null && e.isJsonObject() ? e.getAsJsonObject() : new JsonObject();
    }

    static JsonArray arr(JsonObject o, String k) {
        JsonElement e = o == null ? null : o.get(k);
        return e != null && e.isJsonArray() ? e.getAsJsonArray() : null;
    }

    static double num(JsonObject o, String k, double def) {
        JsonElement e = o == null ? null : o.get(k);
        if (e == null || !e.isJsonPrimitive() || !e.getAsJsonPrimitive().isNumber()) return def;
        double v = e.getAsDouble();
        return Double.isFinite(v) ? v : def;
    }

    static String str(JsonObject o, String k, String def) {
        JsonElement e = o == null ? null : o.get(k);
        return e != null && e.isJsonPrimitive() ? e.getAsString() : def;
    }

    static boolean bool(JsonObject o, String k) {
        JsonElement e = o == null ? null : o.get(k);
        return e != null && e.isJsonPrimitive() && e.getAsJsonPrimitive().isBoolean() && e.getAsBoolean();
    }

    static double[] pair(JsonObject o, String k, double a, double b) {
        JsonArray v = arr(o, k);
        if (v == null || v.size() < 2) return new double[] {a, b};
        return new double[] {v.get(0).getAsDouble(), v.get(1).getAsDouble()};
    }

    static int clamp(int v, int lo, int hi) {
        return Math.max(lo, Math.min(hi, v));
    }

    /** {"armadeira": 2, "coral": 1} as a map (for the editor). */
    /** The level range of a monster type on this floor: its own (spawns.levels) or the floor's. */
    public int[] levelsOf(String type) {
        int[] r = poolLevels.get(type);
        return r != null ? r : new int[]{lvlMin, lvlMax};
    }

    public Map<String, Integer> poolWeights() {
        Map<String, Integer> m = new LinkedHashMap<>();
        for (String s : pool) m.merge(s, 1, Integer::sum);
        return m;
    }
}
