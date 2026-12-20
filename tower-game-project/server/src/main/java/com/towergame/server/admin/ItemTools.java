package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.towergame.server.game.Character;
import com.towergame.server.game.Items;
import com.towergame.server.game.MonsterType;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;
import com.towergame.server.world.FloorDef;
import com.towergame.server.world.World;

import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * The Items tab of the Tower Studio (the item workshop, moved in): list, edit, create, publish and retire
 * items, preview their numbers, and export them for the next build (data/items.json). Edits are documents
 * "item/&lt;id&gt;" in game_data and apply at once: a published item drops, sells and can be a monster's named
 * drop from then on (the game learns it at login and with every floor).
 *
 * The life of an item: a draft (only the studio sees it: art is made for it through the local helper) ->
 * in the game -> retired (it stops dropping, but stays known: players may hold one). A published item is
 * never removed nor changes slot, since the server would turn the ones in bags into another item.
 */
final class ItemTools {
    private final World world;
    private final CharacterStore store;

    ItemTools(World world, CharacterStore store) {
        this.world = world;
        this.store = store;
    }

    /** What the editor offers: slots (and their numbers), sets, body parts, rarities. */
    static JsonObject meta() {
        JsonObject o = new JsonObject();
        JsonArray slots = new JsonArray();
        for (Items.Slot s : Items.SLOTS.values()) {
            JsonObject j = new JsonObject();
            j.addProperty("id", s.id());
            j.addProperty("chance", s.chance());
            j.addProperty("armor", s.armor());
            j.addProperty("jewelry", s.jewelry());
            slots.add(j);
        }
        o.add("slots", slots);
        o.add("sets", strings(Items.SETS));
        o.add("hides", strings(Items.HIDES));
        o.add("rarities", strings(Items.RARITIES));
        return o;
    }

    JsonArray list() {
        JsonArray a = new JsonArray();
        Map<String, JsonObject> shipped = Items.defaults();
        for (var e : Items.DEFS.entrySet()) {
            String id = e.getKey();
            JsonObject d = e.getValue();
            JsonObject m = new JsonObject();
            m.addProperty("id", id);
            m.addProperty("name", Items.str(d, "name", id));
            m.addProperty("slot", Items.str(d, "slot", ""));
            m.addProperty("model", Items.str(d, "model", ""));
            m.addProperty("min_level", (int) Items.num(d, "min_level", 1));
            m.addProperty("builtIn", Items.BUILT_IN.contains(id));
            m.addProperty("state", state(d));
            m.addProperty("edited", shipped.containsKey(id) && !Items.gameEntry(id, d).equals(Items.gameEntry(id, shipped.get(id))));
            a.add(m);
        }
        return a;
    }

    JsonObject get(String id) {
        JsonObject d = Items.DEFS.get(id);
        if (d == null) throw new IllegalArgumentException("no item " + id);
        JsonObject o = new JsonObject();
        o.addProperty("id", id);
        o.add("def", d);
        o.addProperty("builtIn", Items.BUILT_IN.contains(id));
        o.addProperty("state", state(d));
        JsonObject shipped = Items.defaults().get(id);
        if (shipped != null) o.add("shipped", shipped);
        o.add("droppedBy", droppedBy(id));
        o.add("entry", Items.gameEntry(id, d));
        return o;
    }

    /** Checks it, writes it to the database, uses it now. */
    JsonObject save(String id, JsonObject def) throws CharacterStore.StoreException {
        def.remove("id");
        if (List.of("export", "preview", "import").contains(id)) throw new IllegalArgumentException("\"" + id + "\" is a reserved word: pick another id");
        for (String k : List.of("draft", "retired")) if (def.has(k) && !def.get(k).getAsBoolean()) def.remove(k);
        Items.check(id, def);
        JsonObject was = Items.DEFS.get(id);
        boolean live = Items.BASES.containsKey(id);
        if (Items.BUILT_IN.contains(id) && Items.bool(def, "draft")) throw new IllegalArgumentException("an item of the build can't become a draft: retire it instead");
        if (live && Items.bool(def, "draft"))
            throw new IllegalArgumentException("it is in the game already (players may hold one): it can't go back to a draft. Retire it instead.");
        if (live && !Items.str(was, "slot", "").equals(Items.str(def, "slot", "")))
            throw new IllegalArgumentException("it is in the game already: its slot can't change (the ones players hold would break). Make a new item instead.");
        JsonArray monsters = droppedBy(id);
        if (!monsters.isEmpty() && (Items.bool(def, "retired") || Items.bool(def, "draft")))
            throw new IllegalArgumentException("monster(s) " + monsters + " drop it: take it out of their named drops first");
        store.saveDoc(Items.DOC_PREFIX + id, def.toString());
        AdminServer.reloadData(world, store);
        Log.info("admin", "item " + id + " saved (" + state(def) + ")");
        JsonObject o = get(id);
        o.addProperty("msg", switch (state(def)) {
            case "draft" -> "Saved as a draft: only the studio sees it. Make its art, then Put in the game.";
            case "retired" -> "Saved: retired, it no longer drops or sells (the ones players hold stay).";
            default -> "Saved. It drops and sells from now on (the build gets it with Export).";
        });
        return o;
    }

    /** A built-in item goes back to the build's version; a draft is removed; a published studio item stays. */
    JsonObject remove(String id) throws CharacterStore.StoreException {
        JsonObject d = Items.DEFS.get(id);
        if (d == null) throw new IllegalArgumentException("no item " + id);
        boolean builtIn = Items.BUILT_IN.contains(id);
        if (!builtIn && !Items.bool(d, "draft"))
            throw new IllegalArgumentException("it has been in the game (players may hold one): it can't be removed. Retire it instead.");
        if (builtIn) {
            JsonObject shipped = Items.defaults().get(id);
            JsonArray monsters = droppedBy(id);
            if (Items.bool(shipped, "retired") && !monsters.isEmpty())
                throw new IllegalArgumentException("the build's version is retired and monster(s) " + monsters + " drop it");
        }
        store.deleteDoc(Items.DOC_PREFIX + id);
        AdminServer.reloadData(world, store);
        Log.info("admin", "item " + id + (builtIn ? " back to the build's version" : " (draft) removed"));
        JsonObject o = new JsonObject();
        o.addProperty("ok", true);
        o.addProperty("removed", !builtIn);
        return o;
    }

    /** Its numbers at a level, by rarity; how often it drops; one sample of each rarity. */
    JsonObject preview(JsonObject def, int level) {
        level = Math.max(1, Math.min(100, level));
        String id = def.has("id") ? def.remove("id").getAsString() : "preview";
        JsonObject check = def.deepCopy();
        check.addProperty("draft", true);  // (a draft needs no description yet)
        check.remove("retired");
        Items.check(id.matches("[a-z][a-z0-9_]{1,40}") ? id : "preview", check);
        Items.Base b = Items.base(id, def);
        Items.Slot slot = Items.SLOTS.get(b.slot());
        JsonObject o = new JsonObject();
        o.addProperty("level", level);
        o.addProperty("canDrop", level >= b.minLevel());
        // the main stat by rarity: lowest and highest roll (Items.weaponOf / armorOf)
        JsonArray rar = new JsonArray();
        for (String r : Items.RARITIES) {
            JsonObject x = new JsonObject();
            x.addProperty("rarity", r);
            if (b.slot().equals("weapon")) {
                double lo = (5.0 + 1.6 * level) * b.damage() * Items.RARITY_DAMAGE.get(r);
                double hi = (5.0 + 1.6 * level + 2.0) * b.damage() * Items.RARITY_DAMAGE.get(r);
                x.addProperty("min", round1(lo));
                x.addProperty("max", round1(hi));
            } else if (!slot.jewelry()) {
                double lo = (b.armor() + 1.2 * level + Items.RARITY_ARMOR.get(r)) * slot.armor();
                double hi = (b.armor() + 1.2 * level + 1.5 + Items.RARITY_ARMOR.get(r)) * slot.armor();
                x.addProperty("min", round1(lo));
                x.addProperty("max", round1(hi));
            }
            x.addProperty("durability", Items.MAX_DURABILITY.get(r));
            JsonObject sample = Items.itemOf(b, level, new Random(level * 977L + r.hashCode()), 0, r);
            x.addProperty("sell", Items.itemValue(sample));
            x.addProperty("buy", Character.buyPrice(sample));
            x.add("sample", sample);
            rar.add(x);
        }
        o.add("rarities", rar);
        o.addProperty("stat", b.slot().equals("weapon") ? "damage" : slot.jewelry() ? "" : "armor");
        // the others of this slot at this level (to compare)
        JsonArray others = new JsonArray();
        int sameSlot = 0;
        for (Items.Base x : Items.BASES.values()) {
            if (!x.slot().equals(b.slot()) || x.id().equals(id)) continue;
            JsonObject j = new JsonObject();
            j.addProperty("id", x.id());
            j.addProperty("name", x.name());
            j.addProperty("value", b.slot().equals("weapon") ? x.damage() : x.armor());
            j.addProperty("min_level", x.minLevel());
            j.addProperty("retired", x.retired());
            others.add(j);
            if (!x.retired() && level >= x.minLevel()) sameSlot++;
        }
        o.add("others", others);
        // its share of the random drops at this level: the slot's share, split among the bases that can drop
        boolean rolls = level >= b.minLevel() && !b.retired();
        o.addProperty("randomShare", rolls ? slot.chance() / (sameSlot + 1) : 0);
        // the floors whose monsters are of its level
        JsonArray floors = new JsonArray();
        for (var f : world.floors().all().entrySet()) {
            FloorDef fd = f.getValue();
            JsonObject j = new JsonObject();
            j.addProperty("n", f.getKey());
            j.addProperty("name", fd.name);
            j.addProperty("lvlMin", fd.lvlMin);
            j.addProperty("lvlMax", fd.lvlMax);
            j.addProperty("drops", fd.lvlMax + 2 >= b.minLevel() && !b.retired());  // (bosses roll +2 item levels)
            floors.add(j);
        }
        o.add("floors", floors);
        o.add("droppedBy", droppedBy(id));
        return o;
    }

    /** The data/items.json of the next build (drafts left out) and the workshop's catalog (everything). */
    static JsonObject export() {
        JsonArray items = new JsonArray();
        JsonArray catalog = new JsonArray();
        int sort = 0;
        for (var e : Items.DEFS.entrySet()) {
            if (!Items.bool(e.getValue(), "draft")) items.add(Items.gameEntry(e.getKey(), e.getValue()));
            JsonObject c = new JsonObject();
            c.addProperty("id", e.getKey());
            for (var f : e.getValue().entrySet()) c.add(f.getKey(), f.getValue().deepCopy());
            c.addProperty("sort", sort);
            sort += 10;
            catalog.add(c);
        }
        JsonObject o = new JsonObject();
        o.addProperty("version", 1);
        o.add("items", items);
        o.add("catalog", catalog);
        return o;
    }

    static String state(JsonObject d) {
        return Items.bool(d, "draft") ? "draft" : Items.bool(d, "retired") ? "retired" : "live";
    }

    /** The monsters that name it in their drops. */
    static JsonArray droppedBy(String id) {
        JsonArray a = new JsonArray();
        for (MonsterType t : MonsterType.ALL.values())
            for (MonsterType.Drop d : t.drops()) if (d.item().equals(id)) {
                JsonObject m = new JsonObject();
                m.addProperty("id", t.id);
                m.addProperty("name", t.name);
                m.addProperty("chance", d.chance());
                m.addProperty("rarity", d.rarity());
                a.add(m);
                break;
            }
        return a;
    }

    private static JsonArray strings(List<String> l) {
        JsonArray a = new JsonArray();
        for (String s : l) a.add(s);
        return a;
    }

    private static double round1(double v) {
        return Math.round(v * 10) / 10.0;
    }
}
