package com.towergame.server.game;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Everything a player owns and has achieved, owned by the SERVER (port of scripts/game_state.gd).
 * The client never sends its character: it asks for actions ("equip bag square 3", "buy the
 * second item"...), the server runs the same rules as game_state.gd here and sends the result
 * back (toJson, the same format as GameState.to_dict). Keep the two in sync.
 *
 * Every method returns "" on success or the reason it failed (shown to the player).
 */
public final class Character {
    public static final int BAG_SIZE = 24, POTION_PRICE = 25, MAX_POTIONS = 10, VAULT_SIZE = 40, SAVE_VERSION = 3;
    public static final int POINTS_PER_LEVEL = 5, MAX_FLOOR = 5;
    public static final List<String> STATS = List.of("str", "agi", "vit");

    public long gold;
    public int potions = 3;
    public final Map<String, Integer> jewels = jewelDict();
    public final Map<String, JsonObject> equipment = new LinkedHashMap<>();
    public final List<JsonObject> bag = new ArrayList<>();
    public int level = 1;
    public long xp;
    public final Map<String, Integer> stats = new LinkedHashMap<>();
    public int points;
    public final List<JsonObject> vault = new ArrayList<>();
    public long vaultGold;
    public final Map<String, Integer> vaultJewels = jewelDict();
    /** Hardcore death: what stays on the floor (null = nothing). */
    public JsonObject corpse;
    public int bestFloor = 1;
    public boolean curupiraDefeated;

    public Character() {
        equipment.put("weapon", Items.starterWeapon());
        for (String s : STATS) stats.put(s, 20);
    }

    static Map<String, Integer> jewelDict() {
        Map<String, Integer> d = new LinkedHashMap<>();
        for (String id : Items.JEWELS.keySet()) d.put(id, 0);
        return d;
    }

    public JsonObject weapon() {
        return equipment.get("weapon");
    }

    public HeroStats heroStats() {
        return HeroStats.from(toJson());
    }

    // ------------------------------------------------------------------ attributes and xp

    public String addStat(String id, int amount) {
        if (!stats.containsKey(id)) return "Unknown attribute.";
        amount = Math.min(amount, points);
        if (amount <= 0) return "No points left. You get " + POINTS_PER_LEVEL + " on every level up.";
        stats.put(id, stats.get(id) + amount);
        points -= amount;
        return "";
    }

    /** Returns how many levels were gained. */
    public int addXp(long amount) {
        int levels = 0;
        xp += Math.max(0, amount);
        while (xp >= Rules.xpToNext(level) && level < Rules.MAX_LEVEL) {
            xp -= Rules.xpToNext(level);
            level++;
            levels++;
            points += POINTS_PER_LEVEL;
        }
        return levels;
    }

    /** The sum of one affix over everything worn (gold find, magic find...). */
    public int worn(String affix) {
        int total = 0;
        for (JsonObject item : equipment.values()) total += Items.affixValue(item, affix);
        return total;
    }

    // ------------------------------------------------------------------ bag

    public static int jewelStacks(Map<String, Integer> d) {
        int n = 0;
        for (int v : d.values()) if (v > 0) n++;
        return n;
    }

    public int bagUsed() {
        return bag.size() + jewelStacks(jewels);
    }

    public boolean bagFull() {
        return bagUsed() >= BAG_SIZE;
    }

    public boolean addToBag(JsonObject item) {
        if (bagFull()) return false;
        bag.add(item);
        return true;
    }

    public void addJewel(String kind, int amount) {
        if (Items.JEWELS.containsKey(kind)) jewels.merge(kind, amount, Integer::sum);
    }

    boolean validBag(int i) {
        return i >= 0 && i < bag.size();
    }

    /** "bag" + index or "worn" + slot. Null when there is nothing there. */
    public JsonObject itemAt(String where, JsonElement key) {
        if (key == null || !key.isJsonPrimitive()) return null;
        if (where.equals("bag")) {
            if (!key.getAsJsonPrimitive().isNumber()) return null;
            int i = key.getAsInt();
            return validBag(i) ? bag.get(i) : null;
        }
        if (where.equals("worn") && key.getAsJsonPrimitive().isString()) return equipment.get(key.getAsString());
        return null;
    }

    public void moveInBag(int from, int to) {
        if (!validBag(from)) return;
        JsonObject item = bag.remove(from);
        bag.add(Math.max(0, Math.min(to, bag.size())), item);
    }

    public JsonObject takeFromBag(int index) {
        return validBag(index) ? bag.remove(index) : null;
    }

    // ------------------------------------------------------------------ gear

    public String equip(int index) {
        if (!validBag(index)) return "Not available.";
        JsonObject item = bag.get(index);
        JsonObject old = equipment.put(Items.slotOf(item), item);
        if (old == null) bag.remove(index);
        else bag.set(index, old);
        return "";
    }

    public String unequip(String slot) {
        if (slot.equals("weapon")) return "You can't fight with bare hands in the tower.";
        if (!equipment.containsKey(slot)) return "Nothing to take off.";
        if (bagFull()) return "Your bag is full.";
        bag.add(equipment.remove(slot));
        return "";
    }

    public double armor() {
        double total = 0;
        for (JsonObject item : equipment.values()) total += Items.armorValue(item);
        return total;
    }

    /** Wears the weapon down. True the moment it breaks. */
    public boolean wearWeapon(double amount) {
        JsonObject w = weapon();
        double before = Items.num(w, "durability", 0);
        double after = Math.max(0, before - amount);
        w.addProperty("durability", Math.round(after * 1000.0) / 1000.0);
        return before > 0 && after <= 0;
    }

    // ------------------------------------------------------------------ merchant, healer, blacksmith

    public int sell(int index) {
        if (!validBag(index)) return 0;
        int value = Items.itemValue(bag.get(index));
        gold += value;
        bag.remove(index);
        return value;
    }

    public static int buyPrice(JsonObject item) {
        return Items.itemValue(item) * 3;
    }

    public String buy(List<JsonObject> stock, int index) {
        if (index < 0 || index >= stock.size()) return "Not available.";
        int price = buyPrice(stock.get(index));
        if (gold < price) return "Not enough gold.";
        if (bagFull()) return "Your bag is full.";
        gold -= price;
        bag.add(stock.remove(index));
        return "";
    }

    public String buyPotion() {
        if (potions >= MAX_POTIONS) return "You can't carry more potions.";
        if (gold < POTION_PRICE) return "Not enough gold.";
        gold -= POTION_PRICE;
        potions++;
        return "";
    }

    public int repairCost() {
        JsonObject w = weapon();
        double missing = Items.num(w, "max_durability", 40) - Items.num(w, "durability", 40);
        if (missing <= 0) return 0;
        return (int) Math.ceil(missing * 0.6 * (1.0 + 0.3 * Items.num(w, "plus", 0))
                * Items.RARITY_VALUE.getOrDefault(Items.str(w, "rarity", "common"), 1.0));
    }

    public String repair() {
        int cost = repairCost();
        if (cost == 0) return "Your weapon is already in perfect shape.";
        if (gold < cost) return "Not enough gold.";
        gold -= cost;
        weapon().addProperty("durability", Items.num(weapon(), "max_durability", 40));
        return "";
    }

    /** {ok, message} of a crafting jewel used on an item. */
    public record Result(String result, String message) {
        public boolean ok() {
            return !result.equals("error");
        }
    }

    public Result useJewel(String where, JsonElement key, String jewel, Random rng) {
        JsonObject item = itemAt(where, key);
        if (jewels.getOrDefault(jewel, 0) <= 0) {
            Items.Jewel j = Items.JEWELS.get(jewel);
            return new Result("error", "You have no " + (j != null ? j.name() : "jewel") + ".");
        }
        String problem = Items.craftProblem(item, jewel);
        if (!problem.isEmpty()) return new Result("error", problem);
        jewels.merge(jewel, -1, Integer::sum);
        return new Result("success", Items.craft(item, jewel, rng));
    }

    /**
     * An upgrade jewel dropped on an item (worn or in the bag). `jewel` is the one the player
     * dropped: the wrong one for the item's + is refused. Results: success | fail | drop | destroyed | error.
     */
    public Result upgrade(String where, JsonElement key, String jewel, Random rng) {
        JsonObject item = itemAt(where, key);
        if (item == null) return new Result("error", "Nothing to upgrade.");
        if (!Items.canUpgrade(item)) return new Result("error", "Amulets and rings can't be upgraded.");
        int plus = (int) Items.num(item, "plus", 0);
        Items.UpgradeRule rule = Items.upgradeRule(plus);
        if (rule == null) return new Result("error", "This can't be improved any further.");
        String need = Items.JEWELS.get(rule.jewel()).name();
        if (jewel != null && !jewel.equals(rule.jewel())) {
            Items.Jewel had = Items.JEWELS.get(jewel);
            return new Result("error", "+" + plus + " → +" + (plus + 1) + " needs a " + need
                    + " (that was " + (had != null ? had.name() : jewel) + ").");
        }
        if (jewels.getOrDefault(rule.jewel(), 0) <= 0) return new Result("error", "You need a " + need + ".");
        if (gold < rule.fee()) return new Result("error", "Not enough gold.");
        jewels.merge(rule.jewel(), -1, Integer::sum);
        gold -= rule.fee();
        if (rng.nextDouble() < rule.chance()) {
            item.addProperty("plus", plus + 1);
            return new Result("success", "Success! " + Items.str(item, "name", "?") + " +" + (plus + 1));
        }
        switch (rule.fail()) {
            case "drop" -> {
                item.addProperty("plus", Math.max(0, plus - 1));
                return new Result("drop", "The jewel cracked... it dropped to +" + Math.max(0, plus - 1) + ".");
            }
            case "destroy" -> {
                String lost = Items.str(item, "name", "item");
                if (where.equals("worn") && key.getAsString().equals("weapon")) {
                    equipment.put("weapon", Items.starterWeapon());
                    return new Result("destroyed", "The Abyss consumed your " + lost + "! You're left with a rusty facão.");
                }
                if (where.equals("worn")) equipment.remove(key.getAsString());
                else bag.remove(key.getAsInt());
                return new Result("destroyed", "The Abyss consumed your " + lost + "!");
            }
            default -> {
                return new Result("fail", "The upgrade failed.");
            }
        }
    }

    // ------------------------------------------------------------------ vault (camp only)

    public int vaultUsed() {
        return vault.size() + jewelStacks(vaultJewels);
    }

    public boolean vaultFull() {
        return vaultUsed() >= VAULT_SIZE;
    }

    public String store(int index) {
        if (!validBag(index)) return "Not available.";
        if (vaultFull()) return "The vault is full.";
        vault.add(bag.remove(index));
        return "";
    }

    public String storeWorn(String slot) {
        if (slot.equals("weapon")) return "Keep your weapon. Store a weapon from your bag instead.";
        if (!equipment.containsKey(slot)) return "Nothing worn there.";
        if (vaultFull()) return "The vault is full.";
        vault.add(equipment.remove(slot));
        return "";
    }

    public String take(int index) {
        if (index < 0 || index >= vault.size()) return "Not available.";
        if (bagFull()) return "Your bag is full.";
        bag.add(vault.remove(index));
        return "";
    }

    /** Positive = deposit, negative = withdraw. Returns what moved. */
    public long moveGold(long amount) {
        if (amount > 0) amount = Math.min(amount, gold);
        else amount = -Math.min(-amount, vaultGold);
        gold -= amount;
        vaultGold += amount;
        return amount;
    }

    public void moveJewel(String id, boolean deposit) {
        if (!Items.JEWELS.containsKey(id)) return;
        if (deposit) {
            vaultJewels.merge(id, jewels.get(id), Integer::sum);
            jewels.put(id, 0);
        } else {
            jewels.merge(id, vaultJewels.get(id), Integer::sum);
            vaultJewels.put(id, 0);
        }
    }

    public void moveJewels(boolean deposit) {
        for (String id : Items.JEWELS.keySet()) moveJewel(id, deposit);
    }

    // ------------------------------------------------------------------ hardcore death

    /** {items, gold, lost_old} */
    public record Death(int items, long gold, boolean lostOld) {}

    public Death die(int floor, int dist) {
        boolean lostOld = hasCorpse();
        JsonObject worn = new JsonObject();
        for (var e : equipment.entrySet()) if (!Items.isStarter(e.getValue())) worn.add(e.getKey(), e.getValue());
        JsonObject c = new JsonObject();
        c.addProperty("floor", floor);
        c.addProperty("dist", dist);
        c.add("equipment", worn);
        c.add("bag", array(bag));
        c.addProperty("gold", gold);
        c.add("jewels", jewelsJson(jewels));
        c.addProperty("potions", potions);
        int count = worn.size() + bag.size();
        long g = gold;
        corpse = c;
        equipment.clear();
        equipment.put("weapon", Items.starterWeapon());
        bag.clear();
        gold = 0;
        for (String k : jewels.keySet()) jewels.put(k, 0);
        potions = 0;
        if (!hasCorpse()) corpse = null;
        return new Death(count, g, lostOld);
    }

    public boolean hasCorpse() {
        if (corpse == null) return false;
        int jewelTotal = 0;
        JsonObject j = corpse.getAsJsonObject("jewels");
        if (j != null) for (String k : j.keySet()) jewelTotal += (int) Items.num(j, k, 0);
        return corpse.getAsJsonObject("equipment").size() > 0 || corpse.getAsJsonArray("bag").size() > 0
                || Items.num(corpse, "gold", 0) > 0 || jewelTotal > 0 || Items.num(corpse, "potions", 0) > 0;
    }

    /** {items taken, gold, items left in the corpse} */
    public record Recovery(int items, long gold, int left) {}

    public Recovery recoverCorpse() {
        if (corpse == null) return new Recovery(0, 0, 0);
        long gotGold = (long) Items.num(corpse, "gold", 0);
        gold += gotGold;
        JsonObject cj = corpse.getAsJsonObject("jewels");
        for (String k : cj.keySet()) addJewel(k, (int) Items.num(cj, k, 0));
        int cp = (int) Items.num(corpse, "potions", 0);
        int spare = cp - (MAX_POTIONS - potions);
        potions = Math.min(MAX_POTIONS, potions + cp);
        gold += Math.max(0, spare) * 10L;
        int taken = 0;
        List<JsonObject> leftovers = new ArrayList<>();
        JsonObject worn = corpse.getAsJsonObject("equipment");
        for (String slot : worn.keySet()) {
            JsonObject current = equipment.get(slot);
            JsonObject item = worn.getAsJsonObject(slot);
            if (current == null || Items.isStarter(current)) {
                equipment.put(slot, item);
                taken++;
            } else {
                leftovers.add(item);
            }
        }
        for (JsonElement e : corpse.getAsJsonArray("bag")) leftovers.add(e.getAsJsonObject());
        List<JsonObject> left = new ArrayList<>();
        for (JsonObject item : leftovers) {
            if (bagFull()) left.add(item);
            else {
                bag.add(item);
                taken++;
            }
        }
        if (left.isEmpty()) {
            corpse = null;
        } else {
            JsonObject c = new JsonObject();
            c.addProperty("floor", Items.num(corpse, "floor", 1));
            c.addProperty("dist", Items.num(corpse, "dist", 0));
            c.add("equipment", new JsonObject());
            c.add("bag", array(left));
            c.addProperty("gold", 0);
            c.add("jewels", new JsonObject());
            c.addProperty("potions", 0);
            corpse = c;
        }
        return new Recovery(taken, gotGold, left.size());
    }

    // ------------------------------------------------------------------ to / from JSON

    static JsonArray array(List<JsonObject> items) {
        JsonArray a = new JsonArray();
        for (JsonObject o : items) a.add(o.deepCopy());
        return a;
    }

    static JsonObject jewelsJson(Map<String, Integer> d) {
        JsonObject o = new JsonObject();
        for (var e : d.entrySet()) o.addProperty(e.getKey(), e.getValue());
        return o;
    }

    /** GameState.to_dict: what the client shows and what the database keeps. */
    public JsonObject toJson() {
        JsonObject o = new JsonObject();
        o.addProperty("version", SAVE_VERSION);
        o.addProperty("gold", gold);
        o.addProperty("potions", potions);
        o.add("jewels", jewelsJson(jewels));
        JsonObject eq = new JsonObject();
        for (var e : equipment.entrySet()) eq.add(e.getKey(), e.getValue().deepCopy());
        o.add("equipment", eq);
        o.add("bag", array(bag));
        o.addProperty("level", level);
        o.addProperty("xp", xp);
        JsonObject st = new JsonObject();
        for (var e : stats.entrySet()) st.addProperty(e.getKey(), e.getValue());
        o.add("stats", st);
        o.addProperty("points", points);
        o.add("vault", array(vault));
        o.addProperty("vault_gold", vaultGold);
        o.add("vault_jewels", jewelsJson(vaultJewels));
        o.add("corpse", corpse == null ? new JsonObject() : corpse.deepCopy());
        o.addProperty("best_floor", bestFloor);
        o.addProperty("curupira_defeated", curupiraDefeated);
        return o;
    }

    /**
     * GameState.from_dict, from the database. Every number is clamped and every item cleaned, so
     * a character stored before the server owned it (when the phone sent it) can't carry
     * impossible values: the level is checked against the points it gave, and so on.
     */
    public static Character fromJson(JsonObject d) {
        Character c = new Character();
        if (d == null) return c;
        c.gold = (long) clamp(Items.num(d, "gold", 0), 0, 1e12);
        c.potions = (int) clamp(Items.num(d, "potions", 3), 0, MAX_POTIONS);
        readJewels(d.get("jewels"), c.jewels);
        JsonElement eq = d.get("equipment");
        if (eq != null && eq.isJsonObject()) {
            for (String slot : eq.getAsJsonObject().keySet()) {
                JsonObject item = Items.fixItem(eq.getAsJsonObject().get(slot));
                if (item != null && Items.SLOTS.containsKey(slot) && Items.slotOf(item).equals(slot)) c.equipment.put(slot, item);
            }
        }
        if (!c.equipment.containsKey("weapon")) c.equipment.put("weapon", Items.starterWeapon());
        readItems(d.get("bag"), c.bag, BAG_SIZE);
        c.level = (int) clamp(Items.num(d, "level", 1), 1, Rules.MAX_LEVEL);
        c.xp = (long) clamp(Items.num(d, "xp", 0), 0, Rules.xpToNext(c.level) - 1);
        JsonElement st = d.get("stats");
        int spent = 0;
        if (st != null && st.isJsonObject()) {
            for (String k : STATS) {
                int v = (int) clamp(Items.num(st.getAsJsonObject(), k, 20), 20, 20 + POINTS_PER_LEVEL * (Rules.MAX_LEVEL - 1));
                c.stats.put(k, v);
                spent += v - 20;
            }
        }
        // attribute points can never add up to more than the levels gave
        int earned = POINTS_PER_LEVEL * (c.level - 1);
        if (spent > earned) {
            for (String k : STATS) c.stats.put(k, 20);
            spent = 0;
        }
        c.points = st != null && st.isJsonObject() ? (int) clamp(Items.num(d, "points", 0), 0, earned - spent) : earned;
        readItems(d.get("vault"), c.vault, VAULT_SIZE);
        c.vaultGold = (long) clamp(Items.num(d, "vault_gold", 0), 0, 1e12);
        readJewels(d.get("vault_jewels"), c.vaultJewels);
        JsonElement ce = d.get("corpse");
        if (ce != null && ce.isJsonObject() && ce.getAsJsonObject().size() > 0) {
            JsonObject src = ce.getAsJsonObject();
            JsonObject corpse = new JsonObject();
            corpse.addProperty("floor", (int) clamp(Items.num(src, "floor", 1), 1, MAX_FLOOR));
            corpse.addProperty("dist", (int) clamp(Items.num(src, "dist", 0), 0, 1000));
            JsonObject worn = new JsonObject();
            JsonElement we = src.get("equipment");
            if (we != null && we.isJsonObject()) {
                for (String slot : we.getAsJsonObject().keySet()) {
                    JsonObject item = Items.fixItem(we.getAsJsonObject().get(slot));
                    if (item != null && Items.SLOTS.containsKey(slot)) worn.add(slot, item);
                }
            }
            corpse.add("equipment", worn);
            List<JsonObject> cbag = new ArrayList<>();
            readItems(src.get("bag"), cbag, BAG_SIZE);
            corpse.add("bag", array(cbag));
            corpse.addProperty("gold", (long) clamp(Items.num(src, "gold", 0), 0, 1e12));
            Map<String, Integer> cj = jewelDict();
            readJewels(src.get("jewels"), cj);
            corpse.add("jewels", jewelsJson(cj));
            corpse.addProperty("potions", (int) clamp(Items.num(src, "potions", 0), 0, MAX_POTIONS));
            c.corpse = corpse;
            if (!c.hasCorpse()) c.corpse = null;
        }
        c.bestFloor = (int) clamp(Items.num(d, "best_floor", 1), 1, MAX_FLOOR);
        c.curupiraDefeated = Items.bool(d, "curupira_defeated");
        return c;
    }

    private static void readJewels(JsonElement e, Map<String, Integer> into) {
        if (e == null || !e.isJsonObject()) return;
        for (String k : into.keySet()) into.put(k, (int) clamp(Items.num(e.getAsJsonObject(), k, 0), 0, 1_000_000));
    }

    private static void readItems(JsonElement e, List<JsonObject> into, int max) {
        if (e == null || !e.isJsonArray()) return;
        for (JsonElement w : e.getAsJsonArray()) {
            JsonObject item = Items.fixItem(w);
            if (item != null && into.size() < max) into.add(item);
        }
    }

    static double clamp(double v, double lo, double hi) {
        return Math.max(lo, Math.min(hi, v));
    }
}
