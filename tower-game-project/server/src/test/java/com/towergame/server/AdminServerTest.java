package com.towergame.server;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.Items;
import com.towergame.server.world.FloorBook;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.util.Base64;

import static org.junit.jupiter.api.Assertions.*;

/** The map editor's API: floors edited as data, saved to the database, used by the next climb. */
class AdminServerTest {
    static TowerServer server;
    static String base;
    static final HttpClient http = HttpClient.newHttpClient();
    static final String AUTH = "Basic " + Base64.getEncoder().encodeToString("admin:secret".getBytes(StandardCharsets.UTF_8));

    @BeforeAll
    static void start() throws Exception {
        server = new TowerServer(new ServerConfig(0, 20, "memory", "", 0, "", "", "", 50));
        server.start();
        base = "http://127.0.0.1:" + server.startAdmin(0, "secret") + "/admin/";
    }

    @AfterAll
    static void stop() {
        server.stop();
    }

    static HttpResponse<String> call(String method, String path, String body, String auth) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create(base + path))
                .method(method, body == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(body));
        if (auth != null) b.header("Authorization", auth);
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

    static JsonObject ok(String method, String path, String body) throws Exception {
        HttpResponse<String> r = call(method, path, body, AUTH);
        assertEquals(200, r.statusCode(), r.body());
        return JsonParser.parseString(r.body()).getAsJsonObject();
    }

    @Test
    void itNeedsThePassword() throws Exception {
        assertEquals(401, call("GET", "api/floors", null, null).statusCode());
        String wrong = "Basic " + Base64.getEncoder().encodeToString("admin:nope".getBytes(StandardCharsets.UTF_8));
        assertEquals(401, call("GET", "api/floors", null, wrong).statusCode());
        assertEquals(401, call("GET", "", null, null).statusCode());
        HttpResponse<String> page = call("GET", "", null, AUTH);
        assertEquals(200, page.statusCode());
        assertTrue(page.body().contains("map editor"));
        assertEquals(200, call("GET", "editor.js", null, AUTH).statusCode());
        assertEquals(404, call("GET", "../../etc/passwd", null, AUTH).statusCode());
    }

    @Test
    void writesFromAnotherSiteAreRefused() throws Exception {
        HttpRequest r = HttpRequest.newBuilder(URI.create(base + "api/floors/2")).header("Authorization", AUTH)
                .header("Origin", "http://evil.example").method("DELETE", HttpRequest.BodyPublishers.noBody()).build();
        assertEquals(403, http.send(r, HttpResponse.BodyHandlers.ofString()).statusCode());
    }

    @Test
    void floorsCanBePreviewedBakedEditedAndReset() throws Exception {
        JsonObject meta = ok("GET", "api/meta", null);
        assertTrue(meta.getAsJsonArray("monsters").size() >= 12);
        assertTrue(meta.getAsJsonArray("props").toString().contains("kapok"));

        JsonObject f3 = ok("GET", "api/floors/3", null).getAsJsonObject("def");
        assertEquals("wilds", f3.getAsJsonObject("map").get("kind").getAsString());

        JsonObject req = new JsonObject();
        req.addProperty("n", 3);
        req.add("def", f3);
        req.addProperty("seed", 42);
        JsonObject prev = ok("POST", "api/preview", req.toString());
        assertTrue(prev.getAsJsonArray("mobs").size() > 20);
        assertFalse(prev.has("problem"), prev.toString());
        assertTrue(prev.get("grid").getAsString().contains("W"), "floor 3 has water");

        // bake it into a hand-made map, rename it, add a chest, save it
        JsonObject baked = ok("POST", "api/bake", req.toString());
        assertEquals("painted", baked.getAsJsonObject("map").get("kind").getAsString());
        baked.addProperty("name", "Igapó do Editor");
        JsonObject chest = new JsonObject();
        chest.addProperty("t", "chest");
        JsonObject start = baked.getAsJsonArray("objects").get(0).getAsJsonObject();
        chest.addProperty("x", start.get("x").getAsDouble());
        chest.addProperty("z", start.get("z").getAsDouble());
        baked.getAsJsonArray("objects").add(chest);
        JsonObject saved = ok("PUT", "api/floors/3", baked.toString());
        assertTrue(saved.get("ok").getAsBoolean());
        assertEquals("Igapó do Editor", server.world().floors().get(3).name, "the live game uses it at once");
        assertTrue(server.store().loadDocs().containsKey(FloorBook.docName(3)), "it is in the database");
        assertTrue(ok("GET", "api/floors/3", null).get("custom").getAsBoolean());

        // a broken floor is refused and the game keeps the last good one
        JsonObject broken = baked.deepCopy();
        broken.getAsJsonObject("map").addProperty("grid", "F" + (broken.getAsJsonObject("map").get("w").getAsInt() * broken.getAsJsonObject("map").get("h").getAsInt() * 4));
        HttpResponse<String> r = call("PUT", "api/floors/3", broken.toString(), AUTH);
        assertEquals(400, r.statusCode());
        assertTrue(r.body().contains("can't be reached") || r.body().contains("forest"), r.body());
        assertEquals("Igapó do Editor", server.world().floors().get(3).name);

        // back to the default
        JsonObject reset = ok("DELETE", "api/floors/3", null);
        assertFalse(reset.get("custom").getAsBoolean());
        assertEquals(FloorBook.defaults().get(3).name, server.world().floors().get(3).name);
    }

    @Test
    void theEditorGetsCheckedSeeds() throws Exception {
        JsonObject req = new JsonObject();
        req.addProperty("n", 3);
        req.add("def", FloorBook.defaultJson(3));
        req.addProperty("count", 4);
        HttpResponse<String> r = call("POST", "api/seeds", req.toString(), AUTH);
        assertEquals(200, r.statusCode(), r.body());
        var seeds = JsonParser.parseString(r.body()).getAsJsonArray();
        assertEquals(4, seeds.size());
        req.add("def", FloorBook.defaultJson(5));  // a hand-made floor has no generator
        assertEquals(400, call("POST", "api/seeds", req.toString(), AUTH).statusCode());
    }

    @Test
    void everyDefaultFloorBakesIntoAPlayableHandMadeMap() throws Exception {
        for (int n = 1; n <= FloorBook.FLOORS; n++) {
            JsonObject req = new JsonObject();
            req.addProperty("n", n);
            req.add("def", FloorBook.defaultJson(n));
            req.addProperty("seed", 7);
            JsonObject baked = ok("POST", "api/bake", req.toString());
            FloorBook.check(n, baked);
            req.add("def", baked);
            JsonObject prev = ok("POST", "api/preview", req.toString());
            assertFalse(prev.has("problem"), "floor " + n + ": " + prev);
        }
    }

    /** The Monsters tab: a new monster is saved, shows up for the Maps tab, can be placed on a floor, and is protected while used. */
    @Test
    void monstersAreMadeInTheStudioAndUsedOnFloors() throws Exception {
        try {
            assertEquals(12, JsonParser.parseString(call("GET", "api/monsters", null, AUTH).body()).getAsJsonArray().size());
            JsonObject ant = ok("GET", "api/monsters/ant", null).getAsJsonObject("def");
            assertEquals("Formiga-bala", ant.get("name").getAsString());

            JsonObject queen = ant.deepCopy();
            queen.addProperty("name", "Rainha-bala");
            queen.addProperty("rank", "elite");
            queen.add("drops", JsonParser.parseString("[{\"item\":\"facao\",\"chance\":0.5,\"rarity\":\"rare\"}]"));
            JsonObject saved = ok("PUT", "api/monsters/ant_queen", queen.toString());
            assertFalse(saved.get("builtIn").getAsBoolean());
            assertTrue(ok("GET", "api/meta", null).getAsJsonArray("monsters").toString().contains("ant_queen"), "the Maps tab offers it");
            assertTrue(ok("GET", "api/meta", null).getAsJsonObject("studio").getAsJsonArray("items").toString().contains("facao"),
                    "the drops offer the items");

            JsonObject pv = new JsonObject();
            pv.add("def", queen);
            pv.addProperty("level", 10);
            JsonObject numbers = ok("POST", "api/monsters/preview", pv.toString());
            assertTrue(numbers.get("hp").getAsDouble() > 0 && numbers.get("swingsToKill").getAsInt() > 0, numbers.toString());
            assertEquals("rare", numbers.getAsJsonArray("dropSample").get(0).getAsJsonObject().get("rarity").getAsString());

            // a broken one is refused, with the reason
            JsonObject bad = queen.deepCopy();
            bad.addProperty("behavior", "teleporter");
            HttpResponse<String> r = call("PUT", "api/monsters/ant_queen", bad.toString(), AUTH);
            assertEquals(400, r.statusCode());
            assertTrue(r.body().contains("behavior"), r.body());
            assertEquals(400, call("PUT", "api/monsters/export", queen.toString(), AUTH).statusCode(), "a reserved id");

            // on floor 1 next to the ants; while it's there it can't be removed
            JsonObject f1 = ok("GET", "api/floors/1", null).getAsJsonObject("def");
            f1.getAsJsonObject("spawns").getAsJsonObject("pool").addProperty("ant_queen", 0.2);
            ok("PUT", "api/floors/1", f1.toString());
            assertTrue(ok("GET", "api/monsters/ant_queen", null).getAsJsonArray("usedBy").toString().contains("1"));
            assertEquals(400, call("DELETE", "api/monsters/ant_queen", null, AUTH).statusCode(), "floor 1 uses it");
            assertEquals(13, ok("GET", "api/monsters/export", null).getAsJsonArray("monsters").size());

            ok("DELETE", "api/floors/1", null);
            assertTrue(ok("DELETE", "api/monsters/ant_queen", null).get("removed").getAsBoolean());
            assertEquals(400, call("GET", "api/monsters/ant_queen", null, AUTH).statusCode(), "it is gone");

            // a built-in one: edited, then back to the build's version
            JsonObject tougher = ant.deepCopy();
            tougher.addProperty("hp_mult", 0.6);
            ok("PUT", "api/monsters/ant", tougher.toString());
            assertEquals(0.6, com.towergame.server.game.MonsterType.ALL.get("ant").hpMult, "the server uses it at once");
            assertFalse(ok("DELETE", "api/monsters/ant", null).get("removed").getAsBoolean());
            assertEquals(0.35, com.towergame.server.game.MonsterType.ALL.get("ant").hpMult);
        } finally {
            call("DELETE", "api/floors/1", null, AUTH);
            call("DELETE", "api/monsters/ant", null, AUTH);
            com.towergame.server.game.MonsterType.load(java.util.Map.of());
        }
    }

    /** The Items tab: a draft, published (drops, a monster can drop it), protected, retired; built-in items reset. */
    @Test
    void itemsAreMadeInTheStudioPublishedAndRetired() throws Exception {
        try {
            int n = Items.BUILT_IN.size();
            assertEquals(n, JsonParser.parseString(call("GET", "api/items", null, AUTH).body()).getAsJsonArray().size());
            assertTrue(ok("GET", "api/meta", null).getAsJsonObject("itemMeta").getAsJsonArray("sets").toString().contains("couro"));

            JsonObject bow = JsonParser.parseString("{\"slot\":\"weapon\",\"name\":\"Arco Curto\",\"model\":\"arco_curto\","
                    + "\"damage\":0.95,\"art_brief\":\"a short curved bow\",\"draft\":true}").getAsJsonObject();
            JsonObject saved = ok("PUT", "api/items/arco_curto", bow.toString());
            assertEquals("draft", saved.get("state").getAsString());
            assertFalse(Items.BASES.containsKey("arco_curto"));
            assertFalse(ok("GET", "api/meta", null).getAsJsonObject("studio").getAsJsonArray("items").toString().contains("arco_curto"),
                    "monsters can't drop a draft");

            JsonObject pv = new JsonObject();
            pv.add("def", bow);
            pv.addProperty("level", 10);
            JsonObject numbers = ok("POST", "api/items/preview", pv.toString());
            assertEquals(4, numbers.getAsJsonArray("rarities").size());
            assertTrue(numbers.getAsJsonArray("rarities").get(3).getAsJsonObject().get("min").getAsDouble()
                    > numbers.getAsJsonArray("rarities").get(0).getAsJsonObject().get("min").getAsDouble(), "unique hits harder");

            // into the game: a description first
            JsonObject live = bow.deepCopy();
            live.remove("draft");
            assertEquals(400, call("PUT", "api/items/arco_curto", live.toString(), AUTH).statusCode(), "no description");
            live.addProperty("desc", "A hunter's short bow.");
            assertEquals("live", ok("PUT", "api/items/arco_curto", live.toString()).get("state").getAsString());
            assertTrue(Items.BASES.containsKey("arco_curto"));
            assertTrue(Items.STUDIO.has("arco_curto"), "the game learns it at login and with the floors");
            assertTrue(ok("GET", "api/meta", null).getAsJsonObject("studio").getAsJsonArray("items").toString().contains("arco_curto"),
                    "monsters can drop it now");

            // it can't go back, change slot or be removed
            assertEquals(400, call("PUT", "api/items/arco_curto", bow.toString(), AUTH).statusCode(), "back to a draft");
            JsonObject helm = live.deepCopy();
            helm.addProperty("slot", "helmet");
            helm.remove("damage");
            helm.addProperty("armor", 3);
            assertEquals(400, call("PUT", "api/items/arco_curto", helm.toString(), AUTH).statusCode(), "slot change");
            assertEquals(400, call("DELETE", "api/items/arco_curto", null, AUTH).statusCode(), "players may hold one");

            // a monster drops it: it can't be retired until that's undone
            JsonObject ant = ok("GET", "api/monsters/ant", null).getAsJsonObject("def");
            ant.add("drops", JsonParser.parseString("[{\"item\":\"arco_curto\",\"chance\":0.1}]"));
            ok("PUT", "api/monsters/ant", ant.toString());
            assertEquals("ant", ok("GET", "api/items/arco_curto", null).getAsJsonArray("droppedBy").get(0).getAsJsonObject().get("id").getAsString());
            JsonObject retired = live.deepCopy();
            retired.addProperty("retired", true);
            assertEquals(400, call("PUT", "api/items/arco_curto", retired.toString(), AUTH).statusCode(), "the ant drops it");
            ok("DELETE", "api/monsters/ant", null);
            assertEquals("retired", ok("PUT", "api/items/arco_curto", retired.toString()).get("state").getAsString());
            assertTrue(Items.BASES.get("arco_curto").retired());

            JsonObject export = ok("GET", "api/items/export", null);
            assertEquals(n + 1, export.getAsJsonArray("items").size());
            assertEquals(n + 1, export.getAsJsonArray("catalog").size());
            assertTrue(export.toString().contains("a short curved bow"), "the catalog keeps the art brief");

            // a built-in item: edited, then back to the build's version
            JsonObject facao = ok("GET", "api/items/facao", null).getAsJsonObject("def");
            facao.addProperty("damage", 1.3);
            ok("PUT", "api/items/facao", facao.toString());
            assertEquals(1.3, Items.BASES.get("facao").damage());
            assertFalse(ok("DELETE", "api/items/facao", null).get("removed").getAsBoolean());
            assertEquals(1.0, Items.BASES.get("facao").damage());

            // a draft can be removed
            ok("PUT", "api/items/bolsa", "{\"slot\":\"amulet\",\"name\":\"Bolsa\",\"model\":\"bolsa\",\"draft\":true}");
            assertTrue(ok("DELETE", "api/items/bolsa", null).get("removed").getAsBoolean());
        } finally {
            call("DELETE", "api/monsters/ant", null, AUTH);
            Items.load(java.util.Map.of());
            com.towergame.server.game.MonsterType.load(java.util.Map.of());
        }
    }

    /** The Loot tab: the rules, the simulator (on rules not saved yet), saving live and back to the build's. */
    @Test
    void lootRulesAreTunedAndSimulated() throws Exception {
        try {
            JsonObject r = ok("GET", "api/loot", null);
            JsonObject def = r.getAsJsonObject("def");
            assertFalse(r.get("custom").getAsBoolean());
            assertTrue(r.getAsJsonObject("jewels").has("obsidian"));

            JsonObject sim = new JsonObject();
            sim.addProperty("what", "monster");
            sim.addProperty("id", "jararaca");
            sim.addProperty("level", 13);
            sim.addProperty("runs", 300);
            JsonObject res = ok("POST", "api/loot/simulate", sim.toString());
            assertEquals(300, res.get("runs").getAsInt());
            assertTrue(res.get("items").getAsInt() >= 300, "a boss always drops an item: " + res);
            assertTrue(res.getAsJsonObject("jewels").get("obsidian").getAsInt() > 12, "bosses drop precious jewels: " + res);

            // try rules without saving: no jewels at all from normal monsters
            JsonObject dry = def.deepCopy();
            dry.getAsJsonObject("tables").getAsJsonObject("swarm").addProperty("jewel", 0.0);
            sim.add("def", dry);
            sim.addProperty("id", "ant");
            sim.addProperty("level", 2);
            sim.addProperty("runs", 2000);
            JsonObject none = ok("POST", "api/loot/simulate", sim.toString());
            int jewels = 0;
            for (var e : none.getAsJsonObject("jewels").entrySet()) jewels += e.getValue().getAsInt();
            assertEquals(0, jewels, none.toString());
            assertEquals(1.0, com.towergame.server.game.Items.upgradeRule(1).chance(), "the live rules didn't change");

            JsonObject floor = new JsonObject();
            floor.addProperty("what", "floor");
            floor.addProperty("id", 1);
            floor.addProperty("runs", 3);
            JsonObject climbs = ok("POST", "api/loot/simulate", floor.toString());
            assertTrue(climbs.get("kills").getAsInt() >= 3 * 50, "54 ants and Tityus a climb: " + climbs.get("kills"));
            assertTrue(climbs.get("chests").getAsInt() >= 3, "the secret chest of each full clear");

            // save: live at once; broken: refused; reset: the build's
            JsonObject better = def.deepCopy();
            better.getAsJsonArray("upgrades").get(1).getAsJsonObject().addProperty("chance", 0.6);
            ok("PUT", "api/loot", better.toString());
            assertEquals(0.6, com.towergame.server.game.Items.upgradeRule(6).chance(), 1e-9);
            JsonObject bad = def.deepCopy();
            bad.getAsJsonObject("precious_jewels").addProperty("obsidian", 0.9);
            HttpResponse<String> refused = call("PUT", "api/loot", bad.toString(), AUTH);
            assertEquals(400, refused.statusCode());
            assertTrue(refused.body().contains("100%"), refused.body());
            assertTrue(ok("GET", "api/loot", null).get("custom").getAsBoolean());
            ok("DELETE", "api/loot", null);
            assertEquals(0.5, com.towergame.server.game.Items.upgradeRule(6).chance(), 1e-9);
        } finally {
            call("DELETE", "api/loot", null, AUTH);
        }
    }
}
