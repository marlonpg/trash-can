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
import java.util.Random;

/**
 * The loot rules as data: data/loot.json (the game's file, copied to the server's resources) or the Tower
 * Studio's version (MySQL game_data "loot", the whole document), applied live by {@link #load}.
 * Rarity chances, gold per pile, loot tables, champion extras, jewel weights, precious-jewel odds, upgrades.
 * game_data.gd reads the same file: keep the rules in sync (roll_loot, roll_jewel, upgrade_rule...).
 */
public final class Loot {
    public static final String DOC = "loot";
    public static final List<String> FAILS = List.of("none", "drop", "destroy");

    /** rolls, chances of gold / potion / jewel / item, sure item and jewel, precious jewels, item level bonus, magic find, extra jewel. */
    public record Table(int rolls, double gold, double potion, double jewel, double item, boolean sureItem, boolean sureJewel,
                        boolean precious, int ilvlBonus, double mf, boolean extraJewel) {}

    public record Champion(String table, int times, int levelBonus, double mf, double jewel) {}

    public record Upgrade(int from, String jewel, double chance, double step, String fail, double armorPct, double armorFlat, double damagePct, double damageFlat) {}

    /** One version of the rules. */
    public record Book(JsonObject json, double unique, double rare, double magic, double goldBase, double goldPerLevel,
                       double goldMin, double goldMax, Map<String, Table> tables, Champion champion,
                       Map<String, double[]> jewels, Map<String, Double> precious, int preciousMinLevel,
                       List<Upgrade> upgrades) {

        public Table table(String id) {
            Table t = tables.get(id);
            return t != null ? t : tables.get("normal");
        }

        public int goldAmount(int level, Random rng) {
            return Math.max(1, (int) Math.round((goldMin + rng.nextDouble() * (goldMax - goldMin)) * (goldBase + goldPerLevel * level)));
        }

        /** Bosses and elites (precious) below preciousMinLevel drop from the normal list like everyone else. */
        public String rollJewel(int level, Random rng, boolean precious) {
            if (precious && level >= preciousMinLevel) {
                double r = rng.nextDouble(), edge = 0;
                String last = "obsidian";
                for (var e : this.precious.entrySet()) {
                    edge += e.getValue();
                    last = e.getKey();
                    if (r < edge) return last;
                }
                return last;
            }
            double total = 0;
            for (double[] j : jewels.values()) if (level >= j[1]) total += j[0];
            double pick = rng.nextDouble() * total;
            for (var e : jewels.entrySet()) {
                if (level >= e.getValue()[1]) {
                    pick -= e.getValue()[0];
                    if (pick < 0) return e.getKey();
                }
            }
            return "lapis";
        }

        /** game_data.gd upgraded_armor. */
        public double upgradedArmor(double base, int plus) {
            return upgraded(base, plus, false);
        }

        /** game_data.gd upgraded_damage. */
        public double upgradedDamage(double base, int plus) {
            return upgraded(base, plus, true);
        }

        private double upgraded(double base, int plus, boolean damage) {
            if (base <= 0) return 0;
            double a = base;
            for (int level = 0; level < plus; level++) {
                Upgrade rule = null;
                for (Upgrade u : upgrades) if (level >= u.from()) rule = u;
                if (rule != null) a = damage ? a * (1 + rule.damagePct()) + rule.damageFlat() : a * (1 + rule.armorPct()) + rule.armorFlat();
            }
            return a;
        }

        public Items.UpgradeRule upgradeRule(int plus) {
            if (plus >= Items.MAX_PLUS) return null;
            Upgrade rule = null;
            for (Upgrade u : upgrades) if (plus >= u.from()) rule = u;
            if (rule == null) return null;
            return new Items.UpgradeRule(rule.jewel(), rule.chance() + rule.step() * (plus - rule.from()), rule.fail());
        }
    }

    private static volatile Book book = parse(shipped());

    /** Rules being tried in the studio's simulator, on its thread only (the live game never sees them). */
    private static final ThreadLocal<Book> TRYING = new ThreadLocal<>();

    public static Book book() {
        Book t = TRYING.get();
        return t != null ? t : book;
    }

    /** Runs f with these rules on this thread only (every roll inside uses them: tables, rarity, jewels, gold). */
    public static <T> T withBook(Book b, java.util.function.Supplier<T> f) {
        Book old = TRYING.get();
        TRYING.set(b);
        try {
            return f.get();
        } finally {
            if (old == null) TRYING.remove(); else TRYING.set(old);
        }
    }

    /** The studio's version wins over the build's; a broken one is refused (the build's stays) and reported. */
    public static String load(Map<String, String> docs) {
        String doc = docs.get(DOC);
        if (doc == null) {
            book = parse(shipped());
            return null;
        }
        try {
            JsonObject d = JsonParser.parseString(doc).getAsJsonObject();
            check(d);
            book = parse(d);
            return null;
        } catch (RuntimeException e) {
            book = parse(shipped());
            return e.getMessage();
        }
    }

    /** The rules if the studio changed them since this build (sent to the game, so it shows the same chances), else null. */
    public static JsonObject studio() {
        Book b = book;
        return b.json().equals(shipped()) ? null : b.json();
    }

    /** data/loot.json as the server ships it. */
    public static JsonObject shipped() {
        try (InputStream in = Loot.class.getResourceAsStream("/loot.json")) {
            if (in == null) throw new IllegalStateException("loot.json missing from the server's resources");
            return JsonParser.parseReader(new InputStreamReader(in, StandardCharsets.UTF_8)).getAsJsonObject();
        } catch (IOException e) {
            throw new IllegalStateException("can't read loot.json", e);
        }
    }

    public static Book parse(JsonObject d) {
        JsonObject rar = d.getAsJsonObject("rarity"), g = d.getAsJsonObject("gold");
        Map<String, Table> tables = new LinkedHashMap<>();
        for (var e : d.getAsJsonObject("tables").entrySet()) {
            JsonObject t = e.getValue().getAsJsonObject();
            tables.put(e.getKey(), new Table((int) num(t, "rolls", 1), num(t, "gold", 0), num(t, "potion", 0), num(t, "jewel", 0),
                    num(t, "item", 0), flag(t, "sure_item"), flag(t, "sure_jewel"), flag(t, "precious"), (int) num(t, "ilvl_bonus", 0),
                    num(t, "mf", 0), flag(t, "extra_jewel")));
        }
        JsonObject c = d.getAsJsonObject("champion");
        Champion champ = new Champion(c.has("table") ? c.get("table").getAsString() : "normal", (int) num(c, "times", 0),
                (int) num(c, "level_bonus", 0), num(c, "mf", 0), num(c, "jewel", 0));
        Map<String, double[]> jewels = new LinkedHashMap<>();
        for (var e : d.getAsJsonObject("jewels").entrySet()) {
            JsonObject j = e.getValue().getAsJsonObject();
            jewels.put(e.getKey(), new double[]{num(j, "weight", 0), num(j, "min_level", 1)});
        }
        Map<String, Double> precious = new LinkedHashMap<>();
        for (var e : d.getAsJsonObject("precious_jewels").entrySet()) precious.put(e.getKey(), e.getValue().getAsDouble());
        List<Upgrade> ups = new ArrayList<>();
        for (JsonElement e : d.getAsJsonArray("upgrades")) {
            JsonObject u = e.getAsJsonObject();
            ups.add(new Upgrade((int) num(u, "from", 0), u.get("jewel").getAsString(), num(u, "chance", 1), num(u, "step", 0),
                    u.has("fail") ? u.get("fail").getAsString() : "none", num(u, "armor_pct", 0), num(u, "armor_flat", 0),
                    num(u, "damage_pct", 0), num(u, "damage_flat", 0)));
        }
        return new Book(d, num(rar, "unique", 0), num(rar, "rare", 0), num(rar, "magic", 0), num(g, "base", 3),
                num(g, "per_level", 2), num(g, "min", 0.6), num(g, "max", 1.4), Collections.unmodifiableMap(tables), champ,
                Collections.unmodifiableMap(jewels), Collections.unmodifiableMap(precious),
                (int) num(d, "precious_min_level", 1), List.copyOf(ups));
    }

    /** Refuses rules the game could not use. Throws IllegalArgumentException with the reason. */
    public static void check(JsonObject d) {
        for (String k : List.of("rarity", "gold", "tables", "champion", "jewels", "precious_jewels"))
            if (!d.has(k) || !d.get(k).isJsonObject()) throw new IllegalArgumentException("\"" + k + "\" is missing");
        if (!d.has("upgrades") || !d.get("upgrades").isJsonArray()) throw new IllegalArgumentException("\"upgrades\" is missing");
        JsonObject rar = d.getAsJsonObject("rarity");
        double rs = 0;
        for (String k : List.of("unique", "rare", "magic")) rs += range(rar, k, 0, 1, "rarity " + k);
        if (rs > 1) throw new IllegalArgumentException("unique + rare + magic can't be above 100% (before magic find)");
        JsonObject g = d.getAsJsonObject("gold");
        range(g, "base", 0, 1000, "gold base");
        range(g, "per_level", 0, 1000, "gold per level");
        if (range(g, "min", 0.01, 10, "gold min") > range(g, "max", 0.01, 10, "gold max"))
            throw new IllegalArgumentException("gold: min must not be above max");
        JsonObject tables = d.getAsJsonObject("tables");
        for (String need : List.of("swarm", "normal", "elite", "boss", "chest"))
            if (!tables.has(need)) throw new IllegalArgumentException("the \"" + need + "\" table is missing (monsters and chests use it)");
        for (var e : tables.entrySet()) {
            JsonObject t = e.getValue().getAsJsonObject();
            String n = e.getKey();
            range(t, "rolls", 0, 20, n + " rolls");
            double sum = 0;
            for (String k : List.of("gold", "potion", "jewel", "item")) sum += range(t, k, 0, 1, n + " " + k);
            if (sum > 1.0000001) throw new IllegalArgumentException(n + ": gold + potion + jewel + item can't be above 100% per roll");
            if (t.has("ilvl_bonus")) range(t, "ilvl_bonus", 0, 10, n + " item level bonus");
            if (t.has("mf")) range(t, "mf", 0, 1000, n + " magic find");
        }
        JsonObject c = d.getAsJsonObject("champion");
        String ct = c.has("table") ? c.get("table").getAsString() : "normal";
        if (!tables.has(ct)) throw new IllegalArgumentException("champion: no table \"" + ct + "\"");
        range(c, "times", 0, 10, "champion extra rolls");
        if (c.has("level_bonus")) range(c, "level_bonus", 0, 10, "champion level bonus");
        if (c.has("mf")) range(c, "mf", 0, 1000, "champion magic find");
        range(c, "jewel", 0, 1, "champion jewel chance");
        JsonObject jw = d.getAsJsonObject("jewels");
        for (String id : Items.JEWELS.keySet())
            if (!jw.has(id)) throw new IllegalArgumentException("jewels: " + id + " is missing (a new jewel needs code)");
        boolean lowOk = false;
        for (var e : jw.entrySet()) {
            if (!Items.JEWELS.containsKey(e.getKey())) throw new IllegalArgumentException("jewels: unknown jewel " + e.getKey());
            JsonObject j = e.getValue().getAsJsonObject();
            double w = range(j, "weight", 0, 1000, e.getKey() + " weight");
            double ml = j.has("min_level") ? range(j, "min_level", 1, 100, e.getKey() + " min level") : 1;
            if (w > 0 && ml <= 1) lowOk = true;
        }
        if (!lowOk) throw new IllegalArgumentException("jewels: at least one must drop from level 1 (weight above 0, min level 1)");
        double ps = 0;
        for (var e : d.getAsJsonObject("precious_jewels").entrySet()) {
            if (!Items.JEWELS.containsKey(e.getKey())) throw new IllegalArgumentException("precious jewels: unknown jewel " + e.getKey());
            double v = e.getValue().getAsDouble();
            if (v < 0 || v > 1) throw new IllegalArgumentException("precious jewels: " + e.getKey() + " must be 0 to 100%");
            ps += v;
        }
        if (d.has("precious_min_level")) range(d, "precious_min_level", 1, 100, "precious jewels from level");
        if (d.getAsJsonObject("precious_jewels").isEmpty() || Math.abs(ps - 1) > 0.001)
            throw new IllegalArgumentException("precious jewels must add up to 100% (now " + Math.round(ps * 1000) / 10.0 + "%)");
        JsonArray ups = d.getAsJsonArray("upgrades");
        int prev = -1;
        for (int i = 0; i < ups.size(); i++) {
            JsonObject u = ups.get(i).getAsJsonObject();
            int from = (int) range(u, "from", 0, Items.MAX_PLUS - 1, "upgrade step from");
            if (i == 0 && from != 0) throw new IllegalArgumentException("upgrades: the first step must start at +0");
            if (from <= prev) throw new IllegalArgumentException("upgrades: the steps must go up (+" + from + " after +" + prev + ")");
            int to = i + 1 < ups.size() ? (int) num(ups.get(i + 1).getAsJsonObject(), "from", Items.MAX_PLUS) : Items.MAX_PLUS;
            String jewel = u.has("jewel") ? u.get("jewel").getAsString() : "";
            Items.Jewel j = Items.JEWELS.get(jewel);
            if (j == null || !j.upgrade()) throw new IllegalArgumentException("upgrades +" + from + ": \"" + jewel + "\" is not an upgrade jewel");
            String fail = u.has("fail") ? u.get("fail").getAsString() : "none";
            if (!FAILS.contains(fail)) throw new IllegalArgumentException("upgrades +" + from + ": a failure must be one of " + FAILS);
            if (u.has("armor_pct")) range(u, "armor_pct", 0, 1, "upgrades +" + from + " armor %");
            if (u.has("armor_flat")) range(u, "armor_flat", 0, 1000, "upgrades +" + from + " flat armor");
            if (u.has("damage_pct")) range(u, "damage_pct", 0, 1, "upgrades +" + from + " damage %");
            if (u.has("damage_flat")) range(u, "damage_flat", 0, 1000, "upgrades +" + from + " flat damage");
            double ch = num(u, "chance", -1), step = num(u, "step", 0);
            for (int p = from; p < to; p++) {
                double v = ch + step * (p - from);
                if (v < 0.01 || v > 1.0000001)
                    throw new IllegalArgumentException("upgrades: the chance at +" + p + " would be " + Math.round(v * 1000) / 10.0 + "% (must be 1 to 100%)");
            }
            prev = from;
        }
        if (ups.isEmpty()) throw new IllegalArgumentException("upgrades: at least one step");
    }

    private static double range(JsonObject o, String k, double lo, double hi, String what) {
        if (!o.has(k) || !o.get(k).isJsonPrimitive() || !o.get(k).getAsJsonPrimitive().isNumber())
            throw new IllegalArgumentException(what + ": a number is needed");
        double v = o.get(k).getAsDouble();
        if (v < lo || v > hi) throw new IllegalArgumentException(what + " must be " + fmt(lo) + " to " + fmt(hi) + " (was " + fmt(v) + ")");
        return v;
    }

    private static String fmt(double v) {
        return v == Math.rint(v) ? String.valueOf((long) v) : String.valueOf(v);
    }

    private static double num(JsonObject o, String k, double f) {
        return o != null && o.has(k) && o.get(k).isJsonPrimitive() ? o.get(k).getAsDouble() : f;
    }

    private static boolean flag(JsonObject o, String k) {
        return o.has(k) && o.get(k).isJsonPrimitive() && o.get(k).getAsBoolean();
    }

    private Loot() {}
}
