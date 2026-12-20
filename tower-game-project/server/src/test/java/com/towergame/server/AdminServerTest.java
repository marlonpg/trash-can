package com.towergame.server;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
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
}
