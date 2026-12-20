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
 * The item rules of scripts/game_data.gd: item bases (data/items.json, the same file the game
 * loads), slots, affixes, jewels, random items, crafting, upgrades, prices and loot tables.
 * Items are kept as JSON objects in exactly the game's format, so the client can show them.
 * Keep this in sync with game_data.gd.
 */
public final class Items {
    private Items() {}

    // ------------------------------------------------------------------ data

    /** id, slot, name, damage multiplier (weapons) or base armor, min level. */
    public record Base(String id, String slot, String name, double damage, double armor, int minLevel) {}

    /** chance: share of random drops; armor: slot multiplier; jewelry: amulet / ring. */
    public record Slot(String id, double chance, double armor, boolean jewelry) {}

    public record Affix(String id, boolean prefix, int min, int max, int perFloor) {}

    public record Jewel(String id, String name, boolean upgrade, double weight, int minLevel) {}

    public static final Map<String, Slot> SLOTS = new LinkedHashMap<>();
    public static final Map<String, Affix> AFFIXES = new LinkedHashMap<>();
    public static final Map<String, Jewel> JEWELS = new LinkedHashMap<>();
    public static final Map<String, Base> BASES = loadBases();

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

        jewel("lapis", "Lapis of Dawn", true, 40, 1);
        jewel("carnelian", "Carnelian of Fate", true, 20, 5);
        jewel("obsidian", "Obsidian of the Abyss", true, 3, 5);
        jewel("jade", "Jade of Awakening", false, 22, 1);
        jewel("amber", "Amber of Change", false, 14, 1);
        jewel("pearl", "Pearl of the River", false, 9, 2);
        jewel("emerald", "Emerald of Ascension", false, 5, 3);
        jewel("garnet", "Garnet of Life", false, 4, 3);
    }

    public static final double UNIQUE_CHANCE = 0.01, RARE_CHANCE = 0.07, MAGIC_CHANCE = 0.3;
    public static final int MAX_PLUS = 15, MAX_LIFE_JEWELS = 3;
    public static final List<String> RARITIES = List.of("common", "magic", "rare", "unique");
    static final Map<String, Double> RARITY_DAMAGE = Map.of("common", 1.0, "magic", 1.1, "rare", 1.2, "unique", 1.35);
    static final Map<String, Double> RARITY_ARMOR = Map.of("common", 0.0, "magic", 1.0, "rare", 2.0, "unique", 3.5);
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

    private static void jewel(String id, String name, boolean upgrade, double weight, int minLevel) {
        JEWELS.put(id, new Jewel(id, name, upgrade, weight, minLevel));
    }

    /** items.json, in its order (the game picks bases by index, so the order matters to nobody but is kept). */
    private static Map<String, Base> loadBases() {
        Map<String, Base> out = new LinkedHashMap<>();
        try (InputStream in = Items.class.getResourceAsStream("/items.json")) {
            if (in == null) throw new IllegalStateException("items.json missing from the server's resources");
            JsonObject root = JsonParser.parseReader(new InputStreamReader(in, StandardCharsets.UTF_8)).getAsJsonObject();
            for (JsonElement e : root.getAsJsonArray("items")) {
                JsonObject b = e.getAsJsonObject();
                String id = b.get("id").getAsString();
                out.put(id, new Base(id, b.get("slot").getAsString(), b.get("name").getAsString(),
                        num(b, "damage", 1.0), num(b, "armor", 0.0), (int) num(b, "min_level", 1)));
            }
        } catch (IOException e) {
            throw new IllegalStateException("can't read items.json", e);
        }
        return Collections.unmodifiableMap(out);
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
        a.addProperty("slot", BASES.get(base).slot());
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
        for (Base b : BASES.values()) if (b.slot().equals(slot) && ilvl >= b.minLevel()) out.add(b.id());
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
        double u = UNIQUE_CHANCE * mf;
        double r = u + RARE_CHANCE * mf;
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
        } else if (roll < r + MAGIC_CHANCE * mf) {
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
        Quality q = rollQuality("weapon", ilvl, rng, magicFind, rarity);
        double dmg = (5.0 + 1.6 * ilvl + rng.nextDouble() * 2.0) * BASES.get(base).damage();
        dmg *= RARITY_DAMAGE.get(q.rarity());
        JsonObject w = makeWeapon(BASES.get(base).name(), dmg, q.rarity(), q.affixes(), base);
        w.addProperty("ilvl", ilvl);
        return w;
    }

    public static JsonObject randomArmor(String slot, int ilvl, Random rng, double magicFind) {
        return randomArmor(slot, ilvl, rng, magicFind, null, "");
    }

    static JsonObject randomArmor(String slot, int ilvl, Random rng, double magicFind, String base, String rarity) {
        if (base == null) {
            List<String> bases = basesFor(slot, ilvl);
            base = bases.get(rng.nextInt(bases.size()));
        }
        Quality q = rollQuality(slot, ilvl, rng, magicFind, rarity);
        double armor = 0;
        Slot s = SLOTS.get(slot);
        if (!s.jewelry()) {
            armor = BASES.get(base).armor() + 1.2 * ilvl + rng.nextDouble() * 1.5;
            armor += RARITY_ARMOR.get(q.rarity());
            armor *= s.armor();
        }
        JsonObject item = makeArmor(base, BASES.get(base).name(), armor, q.rarity(), q.affixes());
        item.addProperty("ilvl", ilvl);
        return item;
    }

    /** An item of one base (rarity "" = rolled with magic find): game_data.gd item_of_base. */
    public static JsonObject itemOfBase(String base, int ilvl, Random rng, double magicFind, String rarity) {
        String slot = BASES.get(base).slot();
        return slot.equals("weapon") ? randomWeapon(ilvl, rng, magicFind, base, rarity)
                : randomArmor(slot, ilvl, rng, magicFind, base, rarity);
    }

    /** A monster's named drops, on top of its loot table: game_data.gd named_drops. */
    public static List<JsonObject> namedDrops(List<MonsterType.Drop> drops, int level, Random rng, double magicFind) {
        List<JsonObject> out = new ArrayList<>();
        for (MonsterType.Drop d : drops) {
            if (!BASES.containsKey(d.item()) || rng.nextDouble() >= d.chance()) continue;
            out.add(itemDrop(itemOfBase(d.item(), level, rng, magicFind, d.rarity())));
        }
        return out;
    }

    // ------------------------------------------------------------------ what items are worth

    public static double armorValue(JsonObject item) {
        double a = num(item, "armor", 0) * (1.0 + 0.1 * num(item, "plus", 0));
        if (num(item, "durability", 1.0) <= 0) a *= 0.5;
        return a;
    }

    public static double weaponDamage(JsonObject w) {
        double d = num(w, "damage", 6.0) * (1.0 + 0.1 * num(w, "plus", 0));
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

    public static UpgradeRule upgradeRule(int plus) {
        if (plus >= MAX_PLUS) return null;
        if (plus < 6) return new UpgradeRule("lapis", 1.0, "none");
        if (plus < 9) return new UpgradeRule("carnelian", 0.5, "drop");
        return new UpgradeRule("obsidian", 0.4 - 0.05 * (plus - 9), "destroy");
    }

    public static String rollJewel(int level, Random rng, boolean boss) {
        if (boss) {
            double r = rng.nextDouble();
            if (r < 0.35) return "obsidian";
            return r < 0.65 ? "carnelian" : (r < 0.85 ? "emerald" : "garnet");
        }
        double total = 0;
        for (Jewel j : JEWELS.values()) if (level >= j.minLevel()) total += j.weight();
        double pick = rng.nextDouble() * total;
        for (Jewel j : JEWELS.values()) {
            if (level >= j.minLevel()) {
                pick -= j.weight();
                if (pick < 0) return j.id();
            }
        }
        return "lapis";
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

    /** rolls, chances of gold / potion / jewel / item, a sure item and jewel, item level bonus, magic find. */
    record LootTable(int rolls, double gold, double potion, double jewel, double item, boolean sure, int ilvlBonus, double mf) {}

    static final Map<String, LootTable> LOOT_TABLES = Map.of(
            "swarm", new LootTable(1, 0.25, 0.04, 0.03, 0.05, false, 0, 0),
            "normal", new LootTable(1, 0.5, 0.1, 0.1, 0.12, false, 0, 0),
            "elite", new LootTable(4, 0.45, 0.15, 0.15, 0.2, true, 1, 100),
            "boss", new LootTable(6, 0.45, 0.1, 0.15, 0.3, true, 2, 100));

    public static int goldAmount(int level, Random rng) {
        return Math.max(1, (int) Math.round((0.6 + rng.nextDouble() * 0.8) * (3.0 + 2.0 * level)));
    }

    /** What a killed monster of `level` drops: {type: gold|potion|jewel|item, amount|jewel|item}. */
    public static List<JsonObject> rollLoot(int level, Random rng, String table, double magicFind) {
        LootTable t = LOOT_TABLES.getOrDefault(table, LOOT_TABLES.get("normal"));
        int ilvl = level + t.ilvlBonus();
        double mf = magicFind + t.mf();
        List<JsonObject> drops = new ArrayList<>();
        boolean gotItem = false;
        for (int i = 0; i < t.rolls(); i++) {
            double r = rng.nextDouble();
            double edge = t.gold();
            if (r < edge) {
                drops.add(drop("gold", "amount", goldAmount(level, rng)));
                continue;
            }
            edge += t.potion();
            if (r < edge) {
                drops.add(drop("potion", null, null));
                continue;
            }
            edge += t.jewel();
            if (r < edge) {
                drops.add(drop("jewel", "jewel", rollJewel(level, rng, t.sure())));
                continue;
            }
            edge += t.item();
            if (r < edge) {
                drops.add(itemDrop(randomItem(ilvl, rng, mf)));
                gotItem = true;
            }
        }
        if (t.sure() && !gotItem) drops.add(itemDrop(randomItem(ilvl, rng, mf)));
        if (t.sure()) drops.add(drop("jewel", "jewel", rollJewel(level, rng, true)));
        return drops;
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
