package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.towergame.server.game.Items;
import com.towergame.server.game.MonsterType;
import com.towergame.server.game.Rules;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;
import com.towergame.server.world.FloorBook;
import com.towergame.server.world.FloorDef;
import com.towergame.server.world.World;

import java.util.ArrayList;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;

/**
 * The Monsters tab of the Tower Studio: list, edit, create and remove monsters, preview their numbers,
 * and export them for the next build (data/monsters.json). Edits are documents "monster/&lt;id&gt;" in
 * game_data and apply at once (new spawns; the floors are rebuilt too, since they name monsters).
 */
final class MonsterTools {
    private final World world;
    private final CharacterStore store;

    MonsterTools(World world, CharacterStore store) {
        this.world = world;
        this.store = store;
    }

    /** What the editor needs to offer choices: behaviors, ranks, loot tables, effects, models, items. */
    static JsonObject meta() {
        JsonObject o = new JsonObject();
        o.add("behaviors", strings(MonsterType.BEHAVIORS));
        o.add("ranks", strings(MonsterType.RANKS));
        o.add("loot", strings(MonsterType.LOOT));
        o.add("effects", strings(MonsterType.EFFECTS));
        o.add("rarities", strings(MonsterType.RARITIES));
        // the models this build has (a new model needs a new build)
        Set<String> models = new LinkedHashSet<>();
        for (JsonObject d : MonsterType.defaults().values()) if (d.has("model")) models.add(d.get("model").getAsString());
        o.add("models", strings(new ArrayList<>(models)));
        JsonArray items = new JsonArray();
        for (Items.Base b : Items.BASES.values()) {
            JsonObject i = new JsonObject();
            i.addProperty("id", b.id());
            i.addProperty("name", b.name());
            i.addProperty("slot", b.slot());
            i.addProperty("min_level", b.minLevel());
            items.add(i);
        }
        o.add("items", items);
        return o;
    }

    JsonArray list() {
        JsonArray a = new JsonArray();
        Map<String, JsonObject> shipped = MonsterType.defaults();
        for (MonsterType t : MonsterType.ALL.values()) {
            JsonObject m = new JsonObject();
            m.addProperty("id", t.id);
            m.addProperty("name", t.name);
            m.addProperty("rank", t.rank);
            m.addProperty("behavior", t.behavior);
            m.addProperty("model", t.json.has("model") ? t.json.get("model").getAsString() : "");
            m.addProperty("builtIn", MonsterType.BUILT_IN.contains(t.id));
            m.addProperty("edited", !t.json.equals(shipped.get(t.id)));
            m.add("usedBy", usedBy(t.id));
            a.add(m);
        }
        return a;
    }

    JsonObject get(String id) {
        MonsterType t = MonsterType.ALL.get(id);
        if (t == null) throw new IllegalArgumentException("no monster " + id);
        JsonObject o = new JsonObject();
        o.addProperty("id", id);
        o.add("def", t.json);
        o.addProperty("builtIn", MonsterType.BUILT_IN.contains(id));
        JsonObject shipped = MonsterType.defaults().get(id);
        if (shipped != null) o.add("shipped", shipped);
        o.add("usedBy", usedBy(id));
        return o;
    }

    /** Checks it, writes it to the database, uses it now. */
    JsonObject save(String id, JsonObject def) throws CharacterStore.StoreException {
        def.remove("id");
        if (id.equals("export") || id.equals("preview")) throw new IllegalArgumentException("\"" + id + "\" is a reserved word: pick another id");
        MonsterType.check(id, def);
        store.saveDoc(MonsterType.DOC_PREFIX + id, def.toString());
        reload();
        Log.info("admin", "monster " + id + " saved");
        JsonObject o = get(id);
        o.addProperty("msg", "Saved. New spawns use it now (the build gets it with Export).");
        return o;
    }

    /** A built-in monster goes back to the build's version; a studio-made one is removed (if no floor uses it). */
    JsonObject remove(String id) throws CharacterStore.StoreException {
        if (!MonsterType.ALL.containsKey(id)) throw new IllegalArgumentException("no monster " + id);
        boolean builtIn = MonsterType.BUILT_IN.contains(id);
        if (!builtIn) {
            JsonArray used = usedBy(id);
            if (!used.isEmpty()) throw new IllegalArgumentException("floor(s) " + used + " use it: take it out of their maps first");
        }
        store.deleteDoc(MonsterType.DOC_PREFIX + id);
        reload();
        Log.info("admin", "monster " + id + (builtIn ? " back to the build's version" : " removed"));
        JsonObject o = new JsonObject();
        o.addProperty("ok", true);
        o.addProperty("removed", !builtIn);
        return o;
    }

    /** Its numbers at a level, and how it does against an average hero of that level. */
    static JsonObject preview(JsonObject def, int level) {
        level = Math.max(1, Math.min(Rules.MAX_LEVEL, level));
        MonsterType.check("preview", def);
        JsonObject o = new JsonObject();
        double hp = Rules.monsterHp(level) * num(def, "hp_mult", 1);
        double dmg = Rules.monsterDamage(level) * num(def, "dmg_mult", 1);
        String rank = def.has("rank") ? def.get("rank").getAsString() : "normal";
        double xp = Math.max(1, Math.round(Rules.monsterXp(level) * num(def, "xp_mult", 1) * Rules.rankXp(rank)));
        double cd = num(def, "attack_cooldown", 1.2);
        o.addProperty("level", level);
        o.addProperty("hp", Math.round(hp));
        o.addProperty("damage", round1(dmg));
        o.addProperty("dps", round1(dmg / cd));
        o.addProperty("xp", xp);
        // venom: what one hit adds over time
        double extra = 0;
        if (def.has("on_hit")) for (var e : def.getAsJsonObject("on_hit").entrySet()) {
            JsonObject eff = e.getValue().getAsJsonObject();
            if (e.getKey().equals("poison") || e.getKey().equals("bleed")) extra += num(eff, "dps", 0) * dmg * num(eff, "time", 0);
        }
        o.addProperty("dotPerHit", round1(extra));
        // an average hero of this level: points spread evenly, a common weapon of this level, no armor
        int vit = 20 + 5 * (level - 1) / 3, str = vit;
        double heroHp = Rules.heroMaxHp(level, vit);
        double swing = (5.0 + 1.6 * level + 1.0) * Rules.strengthMult(str);
        o.addProperty("heroHp", Math.round(heroHp));
        o.addProperty("heroSwing", round1(swing));
        o.addProperty("swingsToKill", (int) Math.ceil(hp / swing));
        o.addProperty("hitsToKillHero", (int) Math.ceil(heroHp / Math.max(0.1, dmg + extra)));
        // named drops: one roll at this level, so the editor can show what comes out
        JsonArray sample = new JsonArray();
        if (def.has("drops")) for (JsonElement e : def.getAsJsonArray("drops")) {
            JsonObject d = e.getAsJsonObject();
            String r = d.has("rarity") ? d.get("rarity").getAsString() : "";
            sample.add(Items.itemOfBase(d.get("item").getAsString(), level, new Random(level * 31L + sample.size()), 0, r));
        }
        o.add("dropSample", sample);
        return o;
    }

    /** Every monster in the data/monsters.json form, for the next build. */
    static JsonObject export() {
        JsonArray a = new JsonArray();
        for (MonsterType t : MonsterType.ALL.values()) {
            JsonObject d = new JsonObject();
            d.addProperty("id", t.id);
            for (var e : t.json.entrySet()) d.add(e.getKey(), e.getValue().deepCopy());
            a.add(d);
        }
        JsonObject o = new JsonObject();
        o.add("monsters", a);
        return o;
    }

    /** The floors whose definition names this monster (pools, packs, bosses, summons...). */
    private JsonArray usedBy(String id) {
        JsonArray a = new JsonArray();
        for (var e : world.floors().all().entrySet()) if (names(e.getValue(), id)) a.add(e.getKey());
        return a;
    }

    private static boolean names(FloorDef def, String id) {
        return mentions(def.json, id);
    }

    private static boolean mentions(JsonElement e, String id) {
        if (e == null || e.isJsonNull()) return false;
        if (e.isJsonPrimitive()) return e.getAsJsonPrimitive().isString() && e.getAsString().equals(id);
        if (e.isJsonArray()) {
            for (JsonElement x : e.getAsJsonArray()) if (mentions(x, id)) return true;
            return false;
        }
        for (var x : e.getAsJsonObject().entrySet())
            if (x.getKey().equals(id) || mentions(x.getValue(), id)) return true;  // (spawn pools: {"ant": 1})
        return false;
    }

    private void reload() throws CharacterStore.StoreException {
        var docs = store.loadDocs();
        for (String p : MonsterType.load(docs)) Log.warn("admin", "studio monster skipped: " + p);
        world.setFloors(FloorBook.from(docs));
    }

    private static JsonArray strings(List<String> l) {
        JsonArray a = new JsonArray();
        for (String s : l) a.add(s);
        return a;
    }

    private static double num(JsonObject o, String k, double f) {
        return o.has(k) && o.get(k).isJsonPrimitive() ? o.get(k).getAsDouble() : f;
    }

    private static double round1(double v) {
        return Math.round(v * 10) / 10.0;
    }
}
