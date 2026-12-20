package com.towergame.server.game;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Set;

/**
 * A monster: what the server needs to run it. Monsters are data, the same file as the game's
 * (data/monsters.json, copied to the server's resources), plus the edits made in the Tower Studio
 * (MySQL game_data "monster/&lt;id&gt;", the whole definition): {@link #load} applies them live.
 * Behaviors (the AI presets of enemy.gd / curupira.gd / FloorSim): melee, pouncer, scorpion,
 * ambusher (jararaca), eel (poraquê), constrictor (sucuri), croc (jacaré), stalker (onça), boss (Curupira).
 */
public final class MonsterType {
    /**
     * Venom and the like a hit leaves on the hero (enemy.gd _deal_damage):
     * poison / bleed: power = damage per second as a share of the monster's damage;
     * slow: power = speed multiplier; stun: no power. stack: poison from many adds up (bees).
     */
    public record Effect(String id, double power, double time, boolean stack) {}

    /** A named drop, on top of the loot table: an item of this base, `chance` per kill, optionally of a set rarity. */
    public record Drop(String item, double chance, String rarity) {}

    public static final List<String> BEHAVIORS = List.of("melee", "pouncer", "scorpion", "ambusher", "eel",
            "constrictor", "croc", "stalker", "boss");
    public static final List<String> RANKS = List.of("normal", "elite", "boss");
    public static final List<String> LOOT = List.of("swarm", "normal", "elite", "boss");
    public static final List<String> EFFECTS = List.of("poison", "bleed", "slow", "stun");
    public static final List<String> RARITIES = List.of("", "common", "magic", "rare", "unique");
    public static final String DOC_PREFIX = "monster/";

    public final String id, name, rank, loot, behavior;
    public final double hpMult, dmgMult, xpMult, speed, attackRange, attackCooldown, aggroRange, size;
    double windupMelee = 0.5, windupPounce = 0.6, reveal = 4.0, leash = 0, turn = 0.25;
    double pounceMin = 3.0, pounceMax = 7.5;
    boolean alarm, counter, camouflage, water, flying;
    List<Effect> onHit = List.of(), stingHit = List.of();
    List<Drop> drops = List.of();
    /** The definition as JSON (data/monsters.json form): what the studio edits and the game gets. */
    public final JsonObject json;

    private MonsterType(String id, JsonObject d) {
        this.id = id;
        this.json = d;
        name = str(d, "name", id);
        rank = str(d, "rank", "normal");
        loot = str(d, "loot", "normal");
        behavior = str(d, "behavior", "melee");
        hpMult = num(d, "hp_mult", 1.0);
        dmgMult = num(d, "dmg_mult", 1.0);
        xpMult = num(d, "xp_mult", 1.0);
        speed = num(d, "speed", 3.0);
        attackRange = num(d, "attack_range", 1.2);
        attackCooldown = num(d, "attack_cooldown", 1.2);
        aggroRange = num(d, "aggro_range", 9.0);
        size = num(d, "size", 1.0);
        if (d.has("windup") && d.get("windup").isJsonObject()) {
            JsonObject w = d.getAsJsonObject("windup");
            windupMelee = num(w, "melee", windupMelee);
            windupPounce = num(w, "pounce", windupPounce);
        }
        reveal = num(d, "reveal", reveal);
        leash = num(d, "leash", leash);
        turn = num(d, "turn", turn);
        if (d.has("pounce_range") && d.get("pounce_range").isJsonArray()) {
            JsonArray pr = d.getAsJsonArray("pounce_range");
            pounceMin = pr.get(0).getAsDouble();
            pounceMax = pr.get(1).getAsDouble();
        }
        alarm = flag(d, "alarm");
        counter = flag(d, "counter");
        camouflage = flag(d, "camouflage");
        water = flag(d, "water");
        flying = flag(d, "flying");
        onHit = effects(d, "on_hit");
        stingHit = effects(d, "sting_effects");
        List<Drop> dl = new ArrayList<>();
        if (d.has("drops") && d.get("drops").isJsonArray())
            for (JsonElement e : d.getAsJsonArray("drops")) {
                JsonObject o = e.getAsJsonObject();
                dl.add(new Drop(str(o, "item", ""), num(o, "chance", 0), str(o, "rarity", "")));
            }
        drops = List.copyOf(dl);
    }

    private static List<Effect> effects(JsonObject d, String key) {
        if (!d.has(key) || !d.get(key).isJsonObject()) return List.of();
        List<Effect> out = new ArrayList<>();
        for (var e : d.getAsJsonObject(key).entrySet()) {
            JsonObject o = e.getValue().getAsJsonObject();
            double power = switch (e.getKey()) {
                case "slow" -> num(o, "mult", 0.6);
                case "stun" -> 0;
                default -> num(o, "dps", 0.2);
            };
            out.add(new Effect(e.getKey(), power, num(o, "time", 2.0), flag(o, "stack")));
        }
        return List.copyOf(out);
    }

    // ------------------------------------------------------------------ the book

    /** Every monster, in order. Replaced as a whole by {@link #load} (monsters already alive keep their type). */
    public static volatile Map<String, MonsterType> ALL = build(defaults(), Map.of());

    /** The ids that ship with the game (data/monsters.json); the others were made in the studio. */
    public static final Set<String> BUILT_IN = Collections.unmodifiableSet(defaults().keySet());

    /** Uses the studio's edits (documents "monster/&lt;id&gt;"); a broken one is skipped and logged by the caller. */
    public static List<String> load(Map<String, String> docs) {
        List<String> problems = new ArrayList<>();
        Map<String, JsonObject> edits = new LinkedHashMap<>();
        for (var e : docs.entrySet()) {
            if (!e.getKey().startsWith(DOC_PREFIX)) continue;
            String id = e.getKey().substring(DOC_PREFIX.length());
            try {
                JsonObject d = JsonParser.parseString(e.getValue()).getAsJsonObject();
                check(id, d);
                edits.put(id, d);
            } catch (RuntimeException ex) {
                problems.add(id + ": " + ex.getMessage());
            }
        }
        ALL = build(defaults(), edits);
        Map<String, JsonObject> shipped = defaults();
        JsonObject studio = new JsonObject();
        for (MonsterType t : ALL.values())
            if (!t.json.equals(shipped.get(t.id))) studio.add(t.id, t.json);
        STUDIO = studio;
        return problems;
    }

    /**
     * The monsters made or changed in the studio since this build (id -> definition). Sent with every floor,
     * so the game shows them right away (on a model the build already has); the next build bakes them in.
     */
    public static volatile JsonObject STUDIO = new JsonObject();

    private static Map<String, MonsterType> build(Map<String, JsonObject> base, Map<String, JsonObject> edits) {
        Map<String, MonsterType> out = new LinkedHashMap<>();
        for (var e : base.entrySet()) out.put(e.getKey(), new MonsterType(e.getKey(), edits.getOrDefault(e.getKey(), e.getValue())));
        for (var e : edits.entrySet()) if (!out.containsKey(e.getKey())) out.put(e.getKey(), new MonsterType(e.getKey(), e.getValue()));
        return Collections.unmodifiableMap(out);
    }

    /** data/monsters.json as the server ships it, by id (without the "id" field). */
    public static Map<String, JsonObject> defaults() {
        Map<String, JsonObject> out = new LinkedHashMap<>();
        try (InputStream in = MonsterType.class.getResourceAsStream("/monsters.json")) {
            if (in == null) throw new IllegalStateException("monsters.json missing from the server's resources");
            JsonObject root = JsonParser.parseReader(new InputStreamReader(in, StandardCharsets.UTF_8)).getAsJsonObject();
            for (JsonElement e : root.getAsJsonArray("monsters")) {
                JsonObject d = e.getAsJsonObject().deepCopy();
                String id = d.remove("id").getAsString();
                out.put(id, d);
            }
        } catch (IOException e) {
            throw new IllegalStateException("can't read monsters.json", e);
        }
        return out;
    }

    /** Refuses a definition the game could not run. Throws IllegalArgumentException with the reason. */
    public static void check(String id, JsonObject d) {
        if (id == null || !id.matches("[a-z][a-z0-9_]{1,31}"))
            throw new IllegalArgumentException("the id must be 2-32 lowercase letters, digits or _, starting with a letter");
        if (str(d, "name", "").isBlank()) throw new IllegalArgumentException("it needs a name");
        oneOf("behavior", str(d, "behavior", "melee"), BEHAVIORS);
        oneOf("rank", str(d, "rank", "normal"), RANKS);
        oneOf("loot", str(d, "loot", "normal"), LOOT);
        range(d, "hp_mult", 0.05, 50);
        range(d, "dmg_mult", 0, 20);
        range(d, "xp_mult", 0, 20);
        range(d, "speed", 0, 15);
        range(d, "attack_range", 0.3, 10);
        range(d, "attack_cooldown", 0.2, 10);
        range(d, "aggro_range", 1, 60);
        range(d, "size", 0.2, 5);
        range(d, "height", 0.1, 5);
        range(d, "reveal", 0, 20);
        range(d, "leash", 0, 30);
        range(d, "turn", 0.01, 1);
        if (d.has("pounce_range")) {
            JsonArray pr = d.getAsJsonArray("pounce_range");
            if (pr.size() != 2 || pr.get(0).getAsDouble() < 0.5 || pr.get(1).getAsDouble() <= pr.get(0).getAsDouble()
                    || pr.get(1).getAsDouble() > 20)
                throw new IllegalArgumentException("pounce range: two distances, the first at least 0.5 m and smaller than the second (max 20 m)");
        }
        if (d.has("windup")) for (var e : d.getAsJsonObject("windup").entrySet()) {
            oneOf("wind-up", e.getKey(), List.of("melee", "pounce"));
            double v = e.getValue().getAsDouble();
            if (v < 0.1 || v > 3) throw new IllegalArgumentException("wind-up " + e.getKey() + " must be 0.1 to 3 s");
        }
        for (String key : List.of("on_hit", "sting_effects")) {
            if (!d.has(key)) continue;
            for (var e : d.getAsJsonObject(key).entrySet()) {
                oneOf("effect", e.getKey(), EFFECTS);
                JsonObject o = e.getValue().getAsJsonObject();
                double t = num(o, "time", 0);
                if (t <= 0 || t > 20) throw new IllegalArgumentException(e.getKey() + ": the time must be above 0 and at most 20 s");
                if (e.getKey().equals("slow") && (num(o, "mult", 0) <= 0 || num(o, "mult", 0) >= 1))
                    throw new IllegalArgumentException("slow: the speed multiplier must be between 0 and 1");
                if ((e.getKey().equals("poison") || e.getKey().equals("bleed")) && (num(o, "dps", 0) <= 0 || num(o, "dps", 0) > 5))
                    throw new IllegalArgumentException(e.getKey() + ": damage per second must be above 0 and at most 5 (x the monster's damage)");
            }
        }
        if (d.has("drops")) for (JsonElement e : d.getAsJsonArray("drops")) {
            JsonObject o = e.getAsJsonObject();
            String item = str(o, "item", "");
            if (!Items.BASES.containsKey(item)) throw new IllegalArgumentException("drops: unknown item \"" + item + "\"");
            double c = num(o, "chance", -1);
            if (c <= 0 || c > 1) throw new IllegalArgumentException("drops: the chance of " + item + " must be above 0 and at most 1");
            oneOf("drop rarity", str(o, "rarity", ""), RARITIES);
        }
    }

    private static void oneOf(String what, String v, List<String> allowed) {
        if (!allowed.contains(v)) throw new IllegalArgumentException(what + " must be one of " + allowed + " (was \"" + v + "\")");
    }

    private static void range(JsonObject d, String key, double lo, double hi) {
        if (!d.has(key)) return;
        double v = d.get(key).getAsDouble();
        if (v < lo || v > hi) throw new IllegalArgumentException(key + " must be " + lo + " to " + hi + " (was " + v + ")");
    }

    private static String str(JsonObject o, String key, String fallback) {
        return o.has(key) && o.get(key).isJsonPrimitive() ? o.get(key).getAsString() : fallback;
    }

    private static double num(JsonObject o, String key, double fallback) {
        return o.has(key) && o.get(key).isJsonPrimitive() ? o.get(key).getAsDouble() : fallback;
    }

    private static boolean flag(JsonObject o, String key) {
        return o.has(key) && o.get(key).isJsonPrimitive() && o.get(key).getAsBoolean();
    }

    public double radius() {
        return 0.5 * size;
    }

    public boolean water() { return water; }
    public boolean flying() { return flying; }
    public boolean alarm() { return alarm; }
    public boolean counter() { return counter; }
    public boolean camouflage() { return camouflage; }
    public double leash() { return leash; }
    public double reveal() { return reveal; }
    public double turn() { return turn; }
    public double windupMelee() { return windupMelee; }
    public double windupPounce() { return windupPounce; }
    public double pounceMin() { return pounceMin; }
    public double pounceMax() { return pounceMax; }
    public List<Effect> onHit() { return onHit; }
    public List<Effect> stingHit() { return stingHit; }
    public List<Drop> drops() { return drops; }
}
