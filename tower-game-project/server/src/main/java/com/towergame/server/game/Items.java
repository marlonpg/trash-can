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
import java.util.Set;

/**
 * The item rules of scripts/game_data.gd: item bases (data/items.json, the same file the game
 * loads), slots, affixes, jewels, random items, crafting, upgrades, prices and loot tables.
 * Items are kept as JSON objects in exactly the game's format, so the client can show them.
 * Keep this in sync with game_data.gd.
 */
public final class Items {
    private Items() {}

    // ------------------------------------------------------------------ data

    /**
     * id, slot, name, damage multiplier (weapons) or base armor, min level; retired: still known (players may
     * hold one) but no longer dropped, sold or rolled.
     */
    public record Base(String id, String slot, String name, double damage, double armor, int minLevel, boolean retired) {}

    /** chance: share of random drops; armor: slot multiplier; jewelry: amulet / ring. */
    public record Slot(String id, double chance, double armor, boolean jewelry) {}

    public record Affix(String id, boolean prefix, int min, int max, int perFloor) {}

    public record Jewel(String id, String name, boolean upgrade) {}  // (drop weights and levels: Loot)

    public static final Map<String, Slot> SLOTS = new LinkedHashMap<>();
    public static final Map<String, Affix> AFFIXES = new LinkedHashMap<>();
    public static final Map<String, Jewel> JEWELS = new LinkedHashMap<>();
    static {
        slot("weapon", 0.34, 1.0, false);
        slot("helmet", 0.12, 1.0, false);
        slot("armor", 0.12, 1.2, false);
        slot("gloves", 0.1, 0.4, false);
        slot("pants", 0.1, 0.6, false);
        slot("boots", 0.1, 0.45, false);
        slot("amulet", 0.06, 1.0, true);
        slot("ring", 0.06, 1.0, true);

        affix("dmg_pct", true, 10, 25, 4);
        affix("crit", true, 3, 7, 1);
        affix("life", true, 10, 20, 5);
        affix("light", true, 1, 3, 0);
        affix("leech", false, 2, 5, 1);
        affix("speed", false, 8, 18, 2);
        affix("gold", false, 20, 50, 10);
        affix("mf", false, 10, 25, 5);
        affix("thorns", false, 3, 7, 2);
        affix("regen", false, 1, 2, 1);

        jewel("lapis", "Lapis of Dawn", true);
        jewel("carnelian", "Carnelian of Fate", true);
        jewel("obsidian", "Obsidian of the Abyss", true);
        jewel("jade", "Jade of Awakening", false);
        jewel("amber", "Amber of Change", false);
        jewel("pearl", "Pearl of the River", false);
        jewel("emerald", "Emerald of Ascension", false);
        jewel("garnet", "Garnet of Life", false);
    }

    // ------------------------------------------------------------------ item bases: data + the studio's edits

    /** The armor sets of game_data.gd SETS (a new set needs a build: its aura color lives there). */
    public static final List<String> SETS = List.of("couro", "bronze", "escamas", "ferro");
    /** Body parts of the hero an item may hide (character_rig.gd): the slot's "hides" unless the item says. */
    public static final List<String> HIDES = List.of("Hood", "Sleeves", "Hands", "Feet");
    /** What data/items.json stores of an item, in this key order (backoffice store.GAME_FIELDS + retired). */
    public static final List<String> GAME_FIELDS = List.of("id", "slot", "name", "model", "damage", "armor", "set", "min_level",
            "hides", "desc", "retired");
    public static final String DOC_PREFIX = "item/";

    /** data/items.json as the server ships it, by id (without the "id" field). */
    public static Map<String, JsonObject> defaults() {
        Map<String, JsonObject> out = new LinkedHashMap<>();
        try (InputStream in = Items.class.getResourceAsStream("/items.json")) {
            if (in == null) throw new IllegalStateException("items.json missing from the server's resources");
            JsonObject root = JsonParser.parseReader(new InputStreamReader(in, StandardCharsets.UTF_8)).getAsJsonObject();
            for (JsonElement e : root.getAsJsonArray("items")) {
                JsonObject b = e.getAsJsonObject().deepCopy();
                out.put(b.remove("id").getAsString(), b);
            }
        } catch (IOException e) {
            throw new IllegalStateException("can't read items.json", e);
        }
        return out;
    }

    /** The ids that ship with the game (data/items.json); the others were made in the studio. */
    public static final Set<String> BUILT_IN = Collections.unmodifiableSet(defaults().keySet());

    /**
     * Every item definition, drafts included (id -> the studio's form: the game fields plus art_brief, notes,
     * draft). Replaced as a whole by {@link #load}.
     */
    public static volatile Map<String, JsonObject> DEFS = Collections.unmodifiableMap(defaults());

    /** The items in the game: every definition but the drafts. Replaced as a whole by {@link #load}. */
    public static volatile Map<String, Base> BASES = bases(DEFS);

    /**
     * The items made or changed in the studio since this build (id -> data/items.json entry, drafts left out).
     * Sent to the game at login, with every floor and with the character, so it can show them before the next build.
     */
    public static volatile JsonObject STUDIO = new JsonObject();

    /** Uses the studio's edits (documents "item/&lt;id&gt;"); a broken one is skipped and returned for the log. */
    public static List<String> load(Map<String, String> docs) {
        List<String> problems = new ArrayList<>();
        Map<String, JsonObject> shipped = defaults();
        Map<String, JsonObject> all = new LinkedHashMap<>(shipped);
        for (var e : docs.entrySet()) {
            if (!e.getKey().startsWith(DOC_PREFIX)) continue;
            String id = e.getKey().substring(DOC_PREFIX.length());
            try {
                JsonObject d = JsonParser.parseString(e.getValue()).getAsJsonObject();
                check(id, d);
                if (shipped.containsKey(id) && bool(d, "draft")) throw new IllegalArgumentException("a built-in item can't be a draft");
                all.put(id, d);
            } catch (RuntimeException ex) {
                problems.add(id + ": " + ex.getMessage());
            }
        }
        JsonObject studio = new JsonObject();
        for (var e : all.entrySet()) {
            if (bool(e.getValue(), "draft")) continue;
            JsonObject entry = gameEntry(e.getKey(), e.getValue());
            JsonObject was = shipped.get(e.getKey());
            if (was == null || !entry.equals(gameEntry(e.getKey(), was))) {
                entry.remove("id");
                studio.add(e.getKey(), entry);
            }
        }
        DEFS = Collections.unmodifiableMap(all);
        BASES = bases(all);
        STUDIO = studio;
        return problems;
    }

    private static Map<String, Base> bases(Map<String, JsonObject> defs) {
        Map<String, Base> out = new LinkedHashMap<>();
        for (var e : defs.entrySet()) if (!bool(e.getValue(), "draft")) out.put(e.getKey(), base(e.getKey(), e.getValue()));
        return Collections.unmodifiableMap(out);
    }

    /** The base of a definition (also for one not saved yet: the studio's preview). */
    public static Base base(String id, JsonObject b) {
        return new Base(id, str(b, "slot", "weapon"), str(b, "name", id), num(b, "damage", 1.0), num(b, "armor", 0.0),
                (int) num(b, "min_level", 1), bool(b, "retired"));
    }

    /** A definition as data/items.json stores it: the game's fields only, in their order. */
    public static JsonObject gameEntry(String id, JsonObject d) {
        JsonObject o = new JsonObject();
        o.addProperty("id", id);
        for (String k : GAME_FIELDS) {
            if (k.equals("id") || !d.has(k) || d.get(k).isJsonNull()) continue;
            JsonElement v = d.get(k);
            if (k.equals("min_level") && v.getAsInt() <= 1) continue;
            if (k.equals("retired") && !v.getAsBoolean()) continue;
            if (v.isJsonPrimitive() && v.getAsJsonPrimitive().isString() && v.getAsString().isEmpty()) continue;
            if (k.equals("min_level")) o.addProperty(k, v.getAsInt());
            else if (k.equals("damage")) o.addProperty(k, v.getAsDouble());
            else if (k.equals("armor")) {
                double a = v.getAsDouble();
                if (a == Math.rint(a)) o.addProperty(k, (long) a); else o.addProperty(k, a);
            } else o.add(k, v.deepCopy());
        }
        return o;
    }

    /** Refuses a definition the game could not use. Throws IllegalArgumentException with the reason. */
    public static void check(String id, JsonObject d) {
        if (id == null || !id.matches("[a-z][a-z0-9_]{1,40}"))
            throw new IllegalArgumentException("the id must be 2-41 lowercase letters, digits or _, starting with a letter");
        if (str(d, "name", "").isBlank()) throw new IllegalArgumentException("it needs a name");
        if (str(d, "name", "").length() > 40) throw new IllegalArgumentException("the name is too long (40 letters at most)");
        String slot = str(d, "slot", "");
        if (!SLOTS.containsKey(slot)) throw new IllegalArgumentException("slot must be one of " + SLOTS.keySet() + " (was \"" + slot + "\")");
        if (!str(d, "model", "").matches("[a-z][a-z0-9_]{1,40}"))
            throw new IllegalArgumentException("model: the name of its 3D model (lowercase letters, digits, _)");
        boolean jewelry = SLOTS.get(slot).jewelry();
        if (slot.equals("weapon")) {
            double dmg = num(d, "damage", -1);
            if (dmg < 0.1 || dmg > 5) throw new IllegalArgumentException("a weapon needs a damage multiplier from 0.1 to 5 (1 = a machete)");
            if (d.has("armor")) throw new IllegalArgumentException("a weapon has damage, not armor");
        } else {
            if (d.has("damage")) throw new IllegalArgumentException("only weapons have damage");
            if (jewelry && d.has("armor")) throw new IllegalArgumentException("amulets and rings have no armor");
            if (!jewelry) {
                double a = num(d, "armor", -1);
                if (a < 0 || a > 500) throw new IllegalArgumentException("an armor piece needs base armor from 0 to 500");
            }
        }
        String set = str(d, "set", "");
        if (!set.isEmpty()) {
            if (!SETS.contains(set)) throw new IllegalArgumentException("set must be one of " + SETS + " (a new set needs a build)");
            if (slot.equals("weapon") || jewelry) throw new IllegalArgumentException("only helmets, armor, gloves, pants and boots belong to sets");
        }
        if (d.has("min_level")) {
            double l = num(d, "min_level", 0);
            if (l < 1 || l > 100 || l != Math.rint(l)) throw new IllegalArgumentException("min level must be a whole number from 1 to 100");
        }
        if (d.has("hides")) {
            if (!d.get("hides").isJsonArray()) throw new IllegalArgumentException("hides: a list of body parts");
            for (JsonElement h : d.getAsJsonArray("hides"))
                if (!h.isJsonPrimitive() || !HIDES.contains(h.getAsString())) throw new IllegalArgumentException("hides: body parts are " + HIDES);
        }
        if (str(d, "desc", "").length() > 400) throw new IllegalArgumentException("the description is too long (400 letters at most)");
        for (String k : List.of("art_brief", "notes")) if (str(d, k, "").length() > 4000) throw new IllegalArgumentException(k + " is too long");
        if (bool(d, "draft") && bool(d, "retired")) throw new IllegalArgumentException("a draft can't be retired");
        if (!bool(d, "draft") && str(d, "desc", "").isBlank())
            throw new IllegalArgumentException("write its description (shown on the item card) before it goes into the game");
    }

    public static final int MAX_PLUS = 15, MAX_LIFE_JEWELS = 3;
    public static final List<String> RARITIES = List.of("common", "magic", "rare", "unique");
    public static final Map<String, Double> RARITY_DAMAGE = Map.of("common", 1.0, "magic", 1.1, "rare", 1.2, "unique", 1.35);
    public static final Map<String, Double> RARITY_ARMOR = Map.of("common", 0.0, "magic", 1.0, "rare", 2.0, "unique", 3.5);
    public static final Map<String, Double> MAX_DURABILITY = Map.of("common", 40.0, "magic", 50.0, "rare", 60.0, "unique", 80.0);
    public static final Map<String, Double> RARITY_VALUE = Map.of("common", 1.0, "magic", 1.6, "rare", 2.8, "unique", 4.5);
    static final Map<String, Integer> MAX_AFFIXES = Map.of("common", 0, "magic", 2, "rare", 4, "unique", 5);
    static final Map<String, Integer> MAX_PREFIXES = Map.of("common", 0, "magic", 1, "rare", 2, "unique", 2);
    static final Map<String, Integer> MAX_SUFFIXES = Map.of("common", 0, "magic", 1, "rare", 3, "unique", 3);

    private static void slot(String id, double chance, double armor, boolean jewelry) {
        SLOTS.put(id, new Slot(id, chance, armor, jewelry));
    }

    private static void affix(String id, boolean prefix, int min, int max, int perFloor) {
        AFFIXES.put(id, new Affix(id, prefix, min, max, perFloor));
    }

    private static void jewel(String id, String name, boolean upgrade) {
        JEWELS.put(id, new Jewel(id, name, upgrade));
    }

    // ------------------------------------------------------------------ helpers

    public static double num(JsonObject o, String key, double fallback) {
        if (o == null) return fallback;
        JsonElement e = o.get(key);
        if (e == null || !e.isJsonPrimitive() || !e.getAsJsonPrimitive().isNumber()) return fallback;
        double v = e.getAsDouble();
        return Double.isFinite(v) ? v : fallback;
    }

    public static String str(JsonObject o, String key, String fallback) {
        if (o == null) return fallback;
        JsonElement e = o.get(key);
        return e != null && e.isJsonPrimitive() && e.getAsJsonPrimitive().isString() ? e.getAsString() : fallback;
    }

    public static boolean bool(JsonObject o, String key) {
        JsonElement e = o == null ? null : o.get(key);
        return e != null && e.isJsonPrimitive() && e.getAsJsonPrimitive().isBoolean() && e.getAsBoolean();
    }

    /** rng.randi_range(a, b): both ends included. */
    static int range(Random rng, int a, int b) {
        return a + rng.nextInt(b - a + 1);
    }

    static double snap(double v, double step) {
        return Math.round(v / step) * step;
    }

    public static String slotOf(JsonObject item) {
        return str(item, "slot", "weapon");
    }

    public static boolean isJewelry(JsonObject item) {
        Slot s = SLOTS.get(slotOf(item));
        return s != null && s.jewelry();
    }

    public static boolean canUpgrade(JsonObject item) {
        return item != null && item.size() > 0 && !isJewelry(item);
    }

    public static JsonArray affixes(JsonObject item) {
        JsonElement e = item.get("affixes");
        if (e == null || !e.isJsonArray()) {
            JsonArray a = new JsonArray();
            item.add("affixes", a);
            return a;
        }
        return e.getAsJsonArray();
    }

    public static int affixValue(JsonObject item, String id) {
        int total = 0;
        for (JsonElement e : affixes(item)) {
            JsonObject a = e.getAsJsonObject();
            if (id.equals(str(a, "id", ""))) total += (int) num(a, "value", 0);
        }
        return total;
    }

    // ------------------------------------------------------------------ making items

    public static JsonObject makeWeapon(String name, double dmg, String rarity, JsonArray affixes, String base) {
        double dur = MAX_DURABILITY.get(rarity);
        JsonObject w = new JsonObject();
        w.addProperty("base", base);
        w.addProperty("slot", "weapon");
        w.addProperty("name", name);
        w.addProperty("damage", snap(dmg, 0.1));
        w.addProperty("rarity", rarity);
        w.addProperty("plus", 0);
        w.addProperty("durability", dur);
        w.addProperty("max_durability", dur);
        w.add("affixes", affixes);
        return w;
    }

    public static JsonObject makeArmor(String base, String name, double armor, String rarity, JsonArray affixes) {
        double dur = MAX_DURABILITY.get(rarity);
        JsonObject a = new JsonObject();
        a.addProperty("base", base);
        Base b = BASES.get(base);
        a.addProperty("slot", b != null ? b.slot() : "armor");
        a.addProperty("name", name);
        a.addProperty("armor", snap(armor, 0.1));
        a.addProperty("rarity", rarity);
        a.addProperty("plus", 0);
        a.addProperty("durability", dur);
        a.addProperty("max_durability", dur);
        a.add("affixes", affixes);
        return a;
    }

    public static JsonObject starterWeapon() {
        JsonObject w = makeWeapon(BASES.get("facao").name(), 6.0, "common", new JsonArray(), "facao");
        w.addProperty("starter", true);
        return w;
    }

    public static boolean isStarter(JsonObject item) {
        return bool(item, "starter") && num(item, "plus", 0) == 0 && affixes(item).isEmpty();
    }

    static List<String> basesFor(String slot, int ilvl) {
        List<String> out = new ArrayList<>();
        for (Base b : BASES.values()) if (b.slot().equals(slot) && ilvl >= b.minLevel() && !b.retired()) out.add(b.id());
        return out;
    }

    static JsonObject rollAffix(String id, int ilvl, Random rng) {
        Affix a = AFFIXES.get(id);
        int grow = a.perFloor() * Math.max(0, ilvl - 1) / 2;
        JsonObject o = new JsonObject();
        o.addProperty("id", id);
        o.addProperty("value", range(rng, a.min() + grow, a.max() + grow));
        return o;
    }

    static List<String> pickAffixes(boolean prefix, int count, Random rng) {
        List<String> pool = new ArrayList<>();
        for (Affix a : AFFIXES.values()) if (a.prefix() == prefix) pool.add(a.id());
        List<String> out = new ArrayList<>();
        for (int i = 0; i < Math.min(count, pool.size()); i++) out.add(pool.remove(rng.nextInt(pool.size())));
        return out;
    }

    /** Any random item of item level `ilvl` (the level of the monster that dropped it). */
    public static JsonObject randomItem(int ilvl, Random rng, double magicFind) {
        double r = rng.nextDouble();
        String slot = "weapon";
        for (Slot s : SLOTS.values()) {
            r -= s.chance();
            if (r < 0) {
                slot = s.id();
                break;
            }
        }
        if (slot.equals("weapon") || basesFor(slot, ilvl).isEmpty()) return randomWeapon(ilvl, rng, magicFind);
        return randomArmor(slot, ilvl, rng, magicFind);
    }

    private record Quality(String rarity, JsonArray affixes) {}

    private static Quality rollQuality(String slot, int ilvl, Random rng, double magicFind, String forced) {
        double roll = rng.nextDouble();
        double mf = 1.0 + magicFind / 100.0;
        Loot.Book lb = Loot.book();
        double u = lb.unique() * mf;
        double r = u + lb.rare() * mf;
        switch (forced == null ? "" : forced) {  // a named drop with a set rarity (monster "drops")
            case "unique" -> roll = 0.0;
            case "rare" -> roll = u;
            case "magic" -> roll = r;
            case "common" -> roll = 2.0;
            default -> { }
        }
        if (SLOTS.get(slot).jewelry() && roll >= r) roll = r + 0.001;  // jewelry is at least magic
        String rarity = "common";
        List<String> ids = new ArrayList<>();
        if (roll < u) {
            rarity = "unique";
            ids.addAll(pickAffixes(true, 2, rng));
            ids.addAll(pickAffixes(false, 3, rng));
        } else if (roll < r) {
            rarity = "rare";
            int pre = range(rng, 1, 2);
            ids.addAll(pickAffixes(true, pre, rng));
            ids.addAll(pickAffixes(false, range(rng, 3, 4) - pre, rng));
        } else if (roll < r + lb.magic() * mf) {
            rarity = "magic";
            double r2 = rng.nextDouble();
            List<String> pre = r2 < 0.7 ? pickAffixes(true, 1, rng) : List.of();
            List<String> suf = (r2 > 0.4 || pre.isEmpty()) ? pickAffixes(false, 1, rng) : List.of();
            ids.addAll(pre);
            ids.addAll(suf);
        }
        JsonArray affixes = new JsonArray();
        for (String id : ids) affixes.add(rollAffix(id, ilvl, rng));
        return new Quality(rarity, affixes);
    }

    public static JsonObject randomWeapon(int ilvl, Random rng, double magicFind) {
        return randomWeapon(ilvl, rng, magicFind, null, "");
    }

    static JsonObject randomWeapon(int ilvl, Random rng, double magicFind, String base, String rarity) {
        if (base == null) {
            List<String> bases = basesFor("weapon", ilvl);
            base = bases.get(rng.nextInt(bases.size()));
        }
        return weaponOf(BASES.get(base), ilvl, rng, magicFind, rarity);
    }

    private static JsonObject weaponOf(Base b, int ilvl, Random rng, double magicFind, String rarity) {
        Quality q = rollQuality("weapon", ilvl, rng, magicFind, rarity);
        double dmg = (5.0 + 1.6 * ilvl + rng.nextDouble() * 2.0) * b.damage();
        dmg *= RARITY_DAMAGE.get(q.rarity());
        JsonObject w = makeWeapon(b.name(), dmg, q.rarity(), q.affixes(), b.id());
        w.addProperty("ilvl", ilvl);
        return w;
    }

    public static JsonObject randomArmor(String slot, int ilvl, Random rng, double magicFind) {
        return randomArmor(slot, ilvl, rng, magicFind, null, "");
    }

    static JsonObject randomArmor(String slot, int ilvl, Random rng, double magicFind, String base, String rarity) {
        if (base == null) {
            List<String> bases = basesFor(slot, ilvl);
            if (bases.isEmpty()) return randomWeapon(ilvl, rng, magicFind);  // nothing of this slot drops this low
            base = bases.get(rng.nextInt(bases.size()));
        }
        return armorOf(BASES.get(base), ilvl, rng, magicFind, rarity);
    }

    private static JsonObject armorOf(Base b, int ilvl, Random rng, double magicFind, String rarity) {
        Quality q = rollQuality(b.slot(), ilvl, rng, magicFind, rarity);
        double armor = 0;
        Slot s = SLOTS.get(b.slot());
        if (!s.jewelry()) {
            armor = b.armor() + RARITY_ARMOR.get(q.rarity());  // game_data.gd: the piece's own defense + rarity
        }
        JsonObject item = makeArmor(b.id(), b.name(), armor, q.rarity(), q.affixes());
        item.addProperty("slot", b.slot());
        item.addProperty("ilvl", ilvl);
        return item;
    }

    /** An item of one base (rarity "" = rolled with magic find): game_data.gd item_of_base. */
    public static JsonObject itemOfBase(String base, int ilvl, Random rng, double magicFind, String rarity) {
        return itemOf(BASES.get(base), ilvl, rng, magicFind, rarity);
    }

    /** An item of a base that may not be in the game yet (the studio's preview). */
    public static JsonObject itemOf(Base b, int ilvl, Random rng, double magicFind, String rarity) {
        return b.slot().equals("weapon") ? weaponOf(b, ilvl, rng, magicFind, rarity) : armorOf(b, ilvl, rng, magicFind, rarity);
    }

    /** A monster's named drops, on top of its loot table: game_data.gd named_drops. */
    public static List<JsonObject> namedDrops(List<MonsterType.Drop> drops, int level, Random rng, double magicFind) {
        List<JsonObject> out = new ArrayList<>();
        for (MonsterType.Drop d : drops) {
            Base b = BASES.get(d.item());
            if (b == null || b.retired() || rng.nextDouble() >= d.chance()) continue;
            out.add(itemDrop(itemOfBase(d.item(), level, rng, magicFind, d.rarity())));
        }
        return out;
    }

    // ------------------------------------------------------------------ what items are worth

    /** game_data.gd armor_value: each upgrade level adds its step's armor_pct of the armor so far plus armor_flat. */
    public static double armorValue(JsonObject item) {
        double a = Loot.book().upgradedArmor(num(item, "armor", 0), (int) num(item, "plus", 0));
        if (num(item, "durability", 1.0) <= 0) a *= 0.5;
        return a;
    }

    public static double weaponDamage(JsonObject w) {
        double d = Loot.book().upgradedDamage(num(w, "damage", 6.0), (int) num(w, "plus", 0));
        if (num(w, "durability", 1.0) <= 0) d *= 0.5;
        return d;
    }

    /** Gold the merchant pays. Buying from him costs 3x this. */
    public static int itemValue(JsonObject w) {
        double affixBonus = 1.0 + 0.2 * affixes(w).size();
        double power = num(w, "damage", 0) * 2.0 + num(w, "armor", 0) * 3.0;
        if (isJewelry(w)) power = 12.0;
        return (int) (power * (1.0 + 0.5 * num(w, "plus", 0)) * RARITY_VALUE.getOrDefault(str(w, "rarity", "common"), 1.0) * affixBonus);
    }

    // ------------------------------------------------------------------ upgrades and crafting

    /** jewel, chance, fail ("none" | "drop" | "destroy"). Null at +15. The jewel is the whole price (no gold). */
    public record UpgradeRule(String jewel, double chance, String fail) {}

    /** The upgrade table: Loot (data/loot.json or the studio's). */
    public static UpgradeRule upgradeRule(int plus) {
        return Loot.book().upgradeRule(plus);
    }

    /** A jewel for a kill of `level`: weighted (Loot jewels), or the precious odds (bosses, elites). */
    public static String rollJewel(int level, Random rng, boolean precious) {
        return Loot.book().rollJewel(level, rng, precious);
    }

    private static List<String> affixIds(JsonObject item, boolean prefix) {
        List<String> out = new ArrayList<>();
        for (JsonElement e : affixes(item)) {
            Affix a = AFFIXES.get(str(e.getAsJsonObject(), "id", ""));
            if (a != null && a.prefix() == prefix) out.add(a.id());
        }
        return out;
    }

    private static String newAffix(JsonObject item, boolean prefix, Random rng) {
        List<String> have = new ArrayList<>(affixIds(item, true));
        have.addAll(affixIds(item, false));
        List<String> pool = new ArrayList<>();
        for (Affix a : AFFIXES.values()) if (a.prefix() == prefix && !have.contains(a.id())) pool.add(a.id());
        return pool.isEmpty() ? "" : pool.get(rng.nextInt(pool.size()));
    }

    /** "prefix" / "suffix" that can still be added at `rarity`, "" when the item is full. */
    private static String openKind(JsonObject item, String rarity, Random rng) {
        if (affixes(item).size() >= MAX_AFFIXES.get(rarity)) return "";
        List<String> kinds = new ArrayList<>();
        if (affixIds(item, true).size() < MAX_PREFIXES.get(rarity)) kinds.add("prefix");
        if (affixIds(item, false).size() < MAX_SUFFIXES.get(rarity)) kinds.add("suffix");
        return kinds.isEmpty() ? "" : kinds.get(rng.nextInt(kinds.size()));
    }

    private static boolean addAffix(JsonObject item, String rarity, int ilvl, Random rng) {
        String kind = openKind(item, rarity, rng);
        String id = kind.isEmpty() ? "" : newAffix(item, kind.equals("prefix"), rng);
        if (id.isEmpty()) return false;
        affixes(item).add(rollAffix(id, ilvl, rng));
        return true;
    }

    /** Why `jewel` can't be used on `item` ("" = it can). */
    public static String craftProblem(JsonObject item, String jewel) {
        Jewel j = JEWELS.get(jewel);
        if (item == null || item.size() == 0 || j == null || j.upgrade()) return "That jewel is not for crafting.";
        String rarity = str(item, "rarity", "common");
        int n = affixes(item).size();
        switch (jewel) {
            case "jade" -> {
                if (!rarity.equals("common") && n >= MAX_AFFIXES.get(rarity))
                    return "No room for another affix" + (rarity.equals("magic") ? " (an Emerald makes it rare)." : ".");
            }
            case "emerald" -> {
                if (!rarity.equals("magic")) return "Only a magic (blue) item can ascend.";
            }
            case "amber" -> {
                if (rarity.equals("common")) return "A plain item has no affixes to change.";
            }
            case "pearl" -> {
                if (n == 0) return "It has no affixes.";
            }
            case "garnet" -> {
                if (n == 0) return "It has no affixes.";
                if (num(item, "life", 0) >= MAX_LIFE_JEWELS) return "It already holds " + MAX_LIFE_JEWELS + " Garnets.";
            }
            default -> { }
        }
        return "";
    }

    /** Uses a crafting jewel on `item` (in place). Returns what happened, for the player. */
    public static String craft(JsonObject item, String jewel, Random rng) {
        int ilvl = (int) num(item, "ilvl", 1);
        switch (jewel) {
            case "jade" -> {
                if (str(item, "rarity", "common").equals("common")) item.addProperty("rarity", "magic");
                boolean added = addAffix(item, str(item, "rarity", "magic"), ilvl, rng);
                rename(item);
                return "The jade wakes the item: " + (added ? affixText(last(item)) : "nothing") + ".";
            }
            case "emerald" -> {
                item.addProperty("rarity", "rare");
                addAffix(item, "rare", ilvl, rng);
                rename(item);
                item.addProperty("max_durability", MAX_DURABILITY.get("rare"));
                return "It ascends: " + str(item, "name", "?") + " is now rare!";
            }
            case "amber" -> {
                int n = affixes(item).size();
                item.add("affixes", new JsonArray());
                item.addProperty("life", 0);
                for (int i = 0; i < n; i++) addAffix(item, str(item, "rarity", "magic"), ilvl, rng);
                rename(item);
                return "The amber melts the old powers away: new affixes.";
            }
            case "pearl" -> {
                JsonArray a = affixes(item);
                for (int i = 0; i < a.size(); i++) a.set(i, rollAffix(str(a.get(i).getAsJsonObject(), "id", "dmg_pct"), ilvl, rng));
                item.addProperty("life", 0);
                return "The river reshapes it: new values.";
            }
            case "garnet" -> {
                JsonArray list = affixes(item);
                JsonObject a = list.get(rng.nextInt(list.size())).getAsJsonObject();
                Affix d = AFFIXES.get(str(a, "id", "dmg_pct"));
                int step = Math.max(1, (int) Math.ceil((d.max() - d.min()) / 2.0)) + d.perFloor();
                a.addProperty("value", (int) num(a, "value", 0) + step);
                int life = (int) num(item, "life", 0) + 1;
                item.addProperty("life", life);
                return "Life flows into it: " + affixText(a) + " (" + life + "/" + MAX_LIFE_JEWELS + ").";
            }
            default -> {
                return "";
            }
        }
    }

    private static JsonObject last(JsonObject item) {
        JsonArray a = affixes(item);
        return a.get(a.size() - 1).getAsJsonObject();
    }

    private static final Map<String, String> AFFIX_TEXT = Map.of(
            "dmg_pct", "+%d%% damage", "crit", "+%d%% critical chance", "life", "+%d life", "light", "+%d light radius",
            "leech", "%d%% of damage heals you", "speed", "+%d%% attack speed", "gold", "+%d%% gold found",
            "mf", "+%d%% better items found", "thorns", "attackers take %d damage", "regen", "+%d life per second");

    static String affixText(JsonObject a) {
        return String.format(AFFIX_TEXT.getOrDefault(str(a, "id", ""), "%d"), (int) num(a, "value", 0));
    }

    private static void rename(JsonObject item) {
        Base b = BASES.get(str(item, "base", ""));
        if (b != null) item.addProperty("name", b.name());
    }

    // ------------------------------------------------------------------ loot

    public static int goldAmount(int level, Random rng) {
        return Loot.book().goldAmount(level, rng);
    }

    /** What a killed monster of `level` drops (Loot tables): {type: gold|potion|jewel|item, amount|jewel|item}. */
    public static List<JsonObject> rollLoot(int level, Random rng, String table, double magicFind) {
        return rollLoot(Loot.book(), level, rng, table, magicFind);
    }

    /** The same with given rules (the studio's simulator tries rules before they are saved). */
    public static List<JsonObject> rollLoot(Loot.Book book, int level, Random rng, String table, double magicFind) {
        Loot.Book live = Loot.book();
        if (book != live) return withBook(book, () -> rollLoot(book, level, rng, table, magicFind));
        Loot.Table t = book.table(table);
        int ilvl = level + t.ilvlBonus();
        double mf = magicFind + t.mf();
        List<JsonObject> drops = new ArrayList<>();
        boolean gotItem = false;
        for (int i = 0; i < t.rolls(); i++) {
            double r = rng.nextDouble();
            double edge = t.gold();
            if (r < edge) {
                drops.add(drop("gold", "amount", book.goldAmount(level, rng)));
                continue;
            }
            edge += t.potion();
            if (r < edge) {
                drops.add(drop("potion", null, null));
                continue;
            }
            edge += t.jewel();
            if (r < edge) {
                drops.add(drop("jewel", "jewel", book.rollJewel(level, rng, t.precious())));
                continue;
            }
            edge += t.item();
            if (r < edge) {
                drops.add(itemDrop(randomItem(ilvl, rng, mf)));
                gotItem = true;
            }
        }
        if (t.sureItem() && !gotItem) drops.add(itemDrop(randomItem(ilvl, rng, mf)));
        if (t.sureJewel()) drops.add(drop("jewel", "jewel", book.rollJewel(level, rng, t.precious())));
        if (t.extraJewel()) drops.add(drop("jewel", "jewel", book.rollJewel(level, rng, t.precious())));
        return drops;
    }

    /** A champion's extras: more rolls of a table, a level up, more magic find, maybe a jewel (game_data.gd champion_loot). */
    public static List<JsonObject> championLoot(int level, Random rng, double magicFind) {
        Loot.Champion c = Loot.book().champion();
        List<JsonObject> out = new ArrayList<>();
        for (int i = 0; i < c.times(); i++) out.addAll(rollLoot(level + c.levelBonus(), rng, c.table(), magicFind + c.mf()));
        if (rng.nextDouble() < c.jewel()) out.add(drop("jewel", "jewel", rollJewel(level, rng, false)));
        return out;
    }

    /** Runs with other loot rules for the rarity rolls too (the simulator; one at a time). */
    static <T> T withBook(Loot.Book book, java.util.function.Supplier<T> f) {
        return Loot.withBook(book, f);
    }

    public static JsonObject drop(String type, String key, Object value) {
        JsonObject d = new JsonObject();
        d.addProperty("type", type);
        if (key != null) {
            if (value instanceof Number n) d.addProperty(key, n);
            else d.addProperty(key, String.valueOf(value));
        }
        return d;
    }

    public static JsonObject itemDrop(JsonObject item) {
        JsonObject d = drop("item", null, null);
        d.add("item", item);
        return d;
    }

    // ------------------------------------------------------------------ cleaning items

    /**
     * game_state.gd _fix_item: an item in the game's format with every field checked. Anything
     * the server did not make itself (old saves) goes through here, so nothing odd survives.
     * Returns null for something that isn't an item.
     */
    public static JsonObject fixItem(JsonElement e) {
        if (e == null || !e.isJsonObject()) return null;
        JsonObject w = e.getAsJsonObject();
        String slot = str(w, "slot", "weapon");
        if (!SLOTS.containsKey(slot)) return null;
        String base = str(w, "base", "");
        if (!BASES.containsKey(base) || !BASES.get(base).slot().equals(slot)) {
            base = null;
            for (Base b : BASES.values()) if (b.slot().equals(slot)) {
                base = b.id();
                break;
            }
            if (base == null) return null;
        }
        String rarity = str(w, "rarity", "common");
        if (!RARITIES.contains(rarity)) rarity = "common";
        double maxDur = clamp(num(w, "max_durability", MAX_DURABILITY.get(rarity)), 1, 200);
        JsonArray affixes = new JsonArray();
        JsonElement ae = w.get("affixes");
        if (ae != null && ae.isJsonArray()) {
            for (JsonElement a : ae.getAsJsonArray()) {
                if (!a.isJsonObject() || affixes.size() >= 6) continue;
                String id = str(a.getAsJsonObject(), "id", "");
                if (!AFFIXES.containsKey(id)) continue;
                JsonObject clean = new JsonObject();
                clean.addProperty("id", id);
                clean.addProperty("value", (int) clamp(num(a.getAsJsonObject(), "value", 0), 0, 10000));
                affixes.add(clean);
            }
        }
        JsonObject item = new JsonObject();
        item.addProperty("base", base);
        item.addProperty("slot", slot);
        item.addProperty("name", BASES.get(base).name());
        item.addProperty("rarity", rarity);
        item.addProperty("plus", (int) clamp(num(w, "plus", 0), 0, MAX_PLUS));
        item.addProperty("durability", clamp(num(w, "durability", maxDur), 0, maxDur));
        item.addProperty("max_durability", maxDur);
        item.add("affixes", affixes);
        item.addProperty("ilvl", (int) clamp(num(w, "ilvl", 1), 1, 200));
        item.addProperty("life", (int) clamp(num(w, "life", 0), 0, MAX_LIFE_JEWELS));
        if (bool(w, "starter")) item.addProperty("starter", true);
        if (slot.equals("weapon")) item.addProperty("damage", clamp(num(w, "damage", 8.0), 0, 100000));
        else item.addProperty("armor", clamp(num(w, "armor", 3.0), 0, 100000));
        return item;
    }

    static double clamp(double v, double lo, double hi) {
        return Math.max(lo, Math.min(hi, v));
    }
}
