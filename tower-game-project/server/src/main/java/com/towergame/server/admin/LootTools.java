package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.towergame.server.game.Items;
import com.towergame.server.game.Loot;
import com.towergame.server.game.MonsterType;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;
import com.towergame.server.world.FloorDef;
import com.towergame.server.world.FloorTools;
import com.towergame.server.world.World;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * The Loot tab of the Tower Studio: the loot rules (data/loot.json, or the studio's version in game_data "loot")
 * and a drop simulator that tries rules before they are saved (Loot.withBook: the live game never sees them).
 */
final class LootTools {
    static final int MAX_KILLS = 20000, MAX_CLEARS = 100;

    private final World world;
    private final CharacterStore store;

    LootTools(World world, CharacterStore store) {
        this.world = world;
        this.store = store;
    }

    JsonObject get() throws CharacterStore.StoreException {
        JsonObject o = new JsonObject();
        o.add("def", Loot.book().json());
        o.add("shipped", Loot.shipped());
        o.addProperty("custom", store.loadDocs().containsKey(Loot.DOC));
        JsonObject jewels = new JsonObject();
        for (Items.Jewel j : Items.JEWELS.values()) {
            JsonObject x = new JsonObject();
            x.addProperty("name", j.name());
            x.addProperty("upgrade", j.upgrade());
            jewels.add(j.id(), x);
        }
        o.add("jewels", jewels);
        o.addProperty("maxPlus", Items.MAX_PLUS);
        return o;
    }

    JsonObject save(JsonObject def) throws CharacterStore.StoreException {
        Loot.check(def);
        store.saveDoc(Loot.DOC, def.toString());
        AdminServer.reloadData(world, store);
        Log.info("admin", "loot rules saved");
        JsonObject o = get();
        o.addProperty("msg", "Saved. Every kill, chest and upgrade uses it now (the build gets it with Export).");
        return o;
    }

    JsonObject reset() throws CharacterStore.StoreException {
        store.deleteDoc(Loot.DOC);
        AdminServer.reloadData(world, store);
        Log.info("admin", "loot rules back to the build's");
        return get();
    }

    /**
     * Runs many kills (a monster or a loot table at a level) or climbs (a floor: every monster, champions, chests)
     * with the given rules, and counts what drops. Request: {def?, what: monster|table|floor, id, level, runs, mf, champion}.
     */
    JsonObject simulate(JsonObject req) {
        JsonObject def = req.has("def") && req.get("def").isJsonObject() ? req.getAsJsonObject("def") : Loot.book().json();
        Loot.check(def);
        Loot.Book book = Loot.parse(def);
        return Loot.withBook(book, () -> run(req));
    }

    private JsonObject run(JsonObject req) {
        String what = str(req, "what", "monster");
        double mf = Math.max(0, Math.min(1000, num(req, "mf", 0)));
        Random rng = new Random((long) num(req, "seed", 1));
        Tally t = new Tally();
        switch (what) {
            case "floor" -> {
                int n = (int) num(req, "id", 1);
                FloorDef def = world.floors().get(n);
                if (def == null) throw new IllegalArgumentException("no floor " + n);
                int runs = clamp((int) num(req, "runs", 20), 1, MAX_CLEARS);
                List<FloorTools.Census> climbs = new ArrayList<>();
                for (int i = 0; i < Math.min(runs, 8); i++) climbs.add(FloorTools.census(def, 1000L + i));
                for (int r = 0; r < runs; r++) {
                    FloorTools.Census c = climbs.get(r % climbs.size());
                    for (FloorTools.CensusMob m : c.mobs()) kill(t, m.type(), m.level(), m.champion(), mf, rng);
                    int chests = c.chests() + (c.secretChest() ? 1 : 0);
                    for (int i = 0; i < chests; i++) t.add(Items.rollLoot(c.itemLevel() + 1, rng, "chest", 0), false);
                    t.chests += chests;
                    t.runs++;
                }
                t.unit = "climb";
                t.note = "A whole climb of floor " + n + ": every monster (champions included), the chests and the secret chest"
                        + " of a full clear; " + climbs.size() + " different rolls of its maps. Summons are not counted.";
            }
            case "table" -> {
                String table = str(req, "id", "normal");
                if (!Loot.book().tables().containsKey(table)) throw new IllegalArgumentException("no loot table " + table);
                int level = clamp((int) num(req, "level", 5), 1, 100);
                int runs = clamp((int) num(req, "runs", 1000), 1, MAX_KILLS);
                for (int r = 0; r < runs; r++) {
                    t.add(Items.rollLoot(level, rng, table, mf), false);
                    t.kills++;
                    t.runs++;
                }
                t.unit = table.equals("chest") ? "chest" : "kill";
            }
            default -> {
                String id = str(req, "id", "ant");
                if (!MonsterType.ALL.containsKey(id)) throw new IllegalArgumentException("no monster " + id);
                int level = clamp((int) num(req, "level", 5), 1, 100);
                int runs = clamp((int) num(req, "runs", 1000), 1, MAX_KILLS);
                boolean champ = req.has("champion") && req.get("champion").getAsBoolean();
                for (int r = 0; r < runs; r++) {
                    kill(t, id, level, champ, mf, rng);
                    t.runs++;
                }
                t.unit = "kill";
            }
        }
        return t.json();
    }

    /** FloorSim.dropLoot: the loot table, the named drops, a champion's extras. */
    private static void kill(Tally t, String type, int level, boolean champion, double mf, Random rng) {
        MonsterType m = MonsterType.ALL.get(type);
        if (m == null) return;
        t.add(Items.rollLoot(level, rng, m.loot, mf), false);
        t.add(Items.namedDrops(m.drops(), level, rng, mf), true);
        if (champion) {
            t.add(Items.championLoot(level, rng, mf), false);
            t.champions++;
        }
        t.kills++;
    }

    private static final class Tally {
        int runs, kills, champions, chests;
        long gold, piles, potions, items, named;
        String unit = "kill", note = "";
        final Map<String, Integer> jewels = new LinkedHashMap<>(), rarity = new LinkedHashMap<>(), bases = new LinkedHashMap<>(),
                namedBases = new LinkedHashMap<>();

        Tally() {
            for (String id : Items.JEWELS.keySet()) jewels.put(id, 0);
            for (String r : Items.RARITIES) rarity.put(r, 0);
        }

        void add(List<JsonObject> drops, boolean isNamed) {
            for (JsonObject d : drops) {
                switch (Items.str(d, "type", "")) {
                    case "gold" -> {
                        gold += (long) Items.num(d, "amount", 0);
                        piles++;
                    }
                    case "potion" -> potions++;
                    case "jewel" -> jewels.merge(Items.str(d, "jewel", "lapis"), 1, Integer::sum);
                    case "item" -> {
                        JsonObject it = d.getAsJsonObject("item");
                        items++;
                        rarity.merge(Items.str(it, "rarity", "common"), 1, Integer::sum);
                        String base = Items.str(it, "base", "?");
                        bases.merge(base, 1, Integer::sum);
                        if (isNamed) {
                            named++;
                            namedBases.merge(base, 1, Integer::sum);
                        }
                    }
                    default -> { }
                }
            }
        }

        JsonObject json() {
            JsonObject o = new JsonObject();
            o.addProperty("runs", runs);
            o.addProperty("unit", unit);
            o.addProperty("kills", kills);
            o.addProperty("champions", champions);
            o.addProperty("chests", chests);
            o.addProperty("note", note);
            o.addProperty("gold", gold);
            o.addProperty("goldPiles", piles);
            o.addProperty("potions", potions);
            o.addProperty("items", items);
            o.addProperty("named", named);
            o.add("jewels", counts(jewels));
            o.add("rarity", counts(rarity));
            JsonArray b = new JsonArray();
            bases.entrySet().stream().sorted((x, y) -> y.getValue() - x.getValue()).forEach(e -> {
                JsonObject x = new JsonObject();
                x.addProperty("id", e.getKey());
                Items.Base base = Items.BASES.get(e.getKey());
                x.addProperty("name", base != null ? base.name() : e.getKey());
                x.addProperty("count", e.getValue());
                x.addProperty("named", namedBases.getOrDefault(e.getKey(), 0));
                b.add(x);
            });
            o.add("bases", b);
            return o;
        }

        private static JsonObject counts(Map<String, Integer> m) {
            JsonObject o = new JsonObject();
            m.forEach(o::addProperty);
            return o;
        }
    }

    private static int clamp(int v, int lo, int hi) {
        return Math.max(lo, Math.min(hi, v));
    }

    private static String str(JsonObject o, String k, String f) {
        return o.has(k) && o.get(k).isJsonPrimitive() ? o.get(k).getAsString() : f;
    }

    private static double num(JsonObject o, String k, double f) {
        return o.has(k) && o.get(k).isJsonPrimitive() ? o.get(k).getAsDouble() : f;
    }
}
