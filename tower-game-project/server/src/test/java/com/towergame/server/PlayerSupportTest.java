package com.towergame.server;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.PrintWriter;
import java.net.Socket;
import java.net.URI;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.util.Base64;
import java.util.function.Predicate;

import static org.junit.jupiter.api.Assertions.*;

/** The Tower Studio's Players tab: support changes characters through the server (online and offline), logged. */
class PlayerSupportTest {
    static TowerServer server;
    static int port;
    static String base;
    static final HttpClient http = HttpClient.newHttpClient();
    static final String AUTH = "Basic " + Base64.getEncoder().encodeToString("admin:secret".getBytes(StandardCharsets.UTF_8));

    @BeforeAll
    static void start() throws Exception {
        server = new TowerServer(new ServerConfig(0, 20, "memory", "", 0, "", "", "", 50));
        port = server.start();
        base = "http://127.0.0.1:" + server.startAdmin(0, "secret") + "/admin/";
    }

    @AfterAll
    static void stop() {
        server.stop();
    }

    static HttpResponse<String> call(String method, String path, String body) throws Exception {
        HttpRequest.Builder b = HttpRequest.newBuilder(URI.create(base + path)).header("Authorization", AUTH)
                .method(method, body == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(body));
        return http.send(b.build(), HttpResponse.BodyHandlers.ofString());
    }

    static JsonObject ok(String method, String path, String body) throws Exception {
        HttpResponse<String> r = call(method, path, body);
        assertEquals(200, r.statusCode(), r.body());
        return JsonParser.parseString(r.body()).getAsJsonObject();
    }

    static JsonObject act(long id, String json) throws Exception {
        JsonObject req = JsonParser.parseString(json).getAsJsonObject();
        req.addProperty("by", "Tester");
        if (!req.has("reason")) req.addProperty("reason", "a test");
        return ok("POST", "api/players/" + id, req.toString());
    }

    static final class Client implements AutoCloseable {
        final Socket s;
        final PrintWriter out;
        final BufferedReader in;

        Client() throws Exception {
            s = new Socket("127.0.0.1", port);
            s.setSoTimeout(5000);
            out = new PrintWriter(s.getOutputStream(), true, StandardCharsets.UTF_8);
            in = new BufferedReader(new InputStreamReader(s.getInputStream(), StandardCharsets.UTF_8));
        }

        JsonObject await(Predicate<JsonObject> match) throws Exception {
            long end = System.currentTimeMillis() + 5000;
            while (System.currentTimeMillis() < end) {
                String line = in.readLine();
                if (line == null) throw new AssertionError("disconnected");
                JsonObject m = JsonParser.parseString(line).getAsJsonObject();
                if (match.test(m)) return m;
            }
            throw new AssertionError("no matching message");
        }

        JsonObject login(String kind, String user, String pass) throws Exception {
            out.println("{\"type\":\"" + kind + "\",\"protocol\":" + ServerConfig.PROTOCOL
                    + ",\"username\":\"" + user + "\",\"password\":\"" + pass + "\"}");
            return await(m -> m.get("type").getAsString().matches("welcome|error"));
        }

        @Override
        public void close() throws Exception {
            s.close();
        }
    }

    static JsonObject find(String name) throws Exception {
        for (JsonElement e : ok("GET", "api/players?q=" + name, null).getAsJsonArray("players")) {
            if (e.getAsJsonObject().get("username").getAsString().equals(name)) return e.getAsJsonObject();
        }
        throw new AssertionError("no player " + name);
    }

    static int countBase(JsonArray items, String base) {
        int n = 0;
        for (JsonElement e : items) if (e.getAsJsonObject().get("base").getAsString().equals(base)) n++;
        return n;
    }

    @Test
    void supportFixesCharactersOnlineAndOfflineAndLogsIt() throws Exception {
        JsonObject meta = ok("GET", "api/players/meta", null);
        String base = meta.getAsJsonArray("bases").get(1).getAsJsonObject().get("id").getAsString();
        long id;
        try (Client c = new Client()) {
            assertEquals("welcome", c.login("register", "Moema", "secret1").get("type").getAsString());
            JsonObject row = find("Moema");
            id = row.get("id").getAsLong();
            assertTrue(row.has("online"), "online, and where: " + row);
            assertEquals("camp", row.getAsJsonObject("online").get("zone").getAsString());

            // a change needs who and why
            HttpResponse<String> noWhy = call("POST", "api/players/" + id, "{\"action\":\"gold\",\"amount\":5,\"by\":\"Tester\",\"reason\":\"\"}");
            assertEquals(400, noWhy.statusCode());

            // online: the live hero changes, and the player's game is told at once
            JsonObject r = act(id, "{\"action\":\"gold\",\"amount\":500}");
            assertTrue(r.get("msg").getAsString().contains("online"), r.get("msg").getAsString());
            long gold = r.getAsJsonObject("save").get("gold").getAsLong();
            assertTrue(gold >= 500);
            JsonObject ch = c.await(m -> m.get("type").getAsString().equals("char") && m.getAsJsonObject("save").get("gold").getAsLong() == gold);
            assertNotNull(ch);
            assertEquals(400, call("POST", "api/players/" + id,
                    "{\"action\":\"gold\",\"amount\":-99999999,\"by\":\"Tester\",\"reason\":\"too much\"}").statusCode(), "can't go below 0");

            // give an item, take it away (kept in the log), give it back from the log
            r = act(id, "{\"action\":\"give_item\",\"base\":\"" + base + "\",\"rarity\":\"rare\",\"ilvl\":8,\"plus\":4}");
            JsonArray bag = r.getAsJsonObject("save").getAsJsonArray("bag");
            int at = bag.size() - 1;
            JsonObject given = bag.get(at).getAsJsonObject();
            assertEquals("rare", given.get("rarity").getAsString());
            r = act(id, "{\"action\":\"remove_item\",\"where\":\"bag\",\"key\":" + at + ",\"reason\":\"duplicated\"}");
            assertEquals(0, countBase(r.getAsJsonObject("save").getAsJsonArray("bag"), base));
            JsonObject entry = r.getAsJsonArray("log").get(0).getAsJsonObject();
            assertEquals("remove_item", entry.get("action").getAsString());
            assertEquals("Tester", entry.get("by").getAsString());
            assertEquals("duplicated", entry.getAsJsonObject("detail").get("reason").getAsString());
            JsonObject removed = entry.getAsJsonObject("detail").getAsJsonObject("item");
            assertEquals(given, removed, "the log keeps the whole item");
            JsonObject back = new JsonObject();
            back.addProperty("action", "give_back");
            back.add("item", removed);
            back.addProperty("where", "vault");
            r = act(id, back.toString());
            assertEquals(1, countBase(r.getAsJsonObject("save").getAsJsonArray("vault"), base));

            act(id, "{\"action\":\"jewels\",\"jewel\":\"obsidian\",\"amount\":3}");
            r = act(id, "{\"action\":\"potions\",\"amount\":7}");
            assertEquals(3, r.getAsJsonObject("save").getAsJsonObject("jewels").get("obsidian").getAsInt());
            assertEquals(7, r.getAsJsonObject("save").get("potions").getAsInt());
            assertEquals(400, call("POST", "api/players/" + id,
                    "{\"action\":\"corpse\",\"by\":\"Tester\",\"reason\":\"no corpse\"}").statusCode());
        }

        // offline: in the database (after the save the logout made)
        long end = System.currentTimeMillis() + 5000;
        while (find("Moema").has("online") && System.currentTimeMillis() < end) Thread.sleep(50);
        assertFalse(find("Moema").has("online"));
        JsonObject r = act(id, "{\"action\":\"gold\",\"amount\":100,\"where\":\"vault\"}");
        assertFalse(r.get("msg").getAsString().contains("online"));
        assertEquals(100, r.getAsJsonObject("save").get("vault_gold").getAsLong());
        try (Client c = new Client()) {
            JsonObject save = c.login("login", "Moema", "secret1").getAsJsonObject("save");
            assertEquals(100, save.get("vault_gold").getAsLong(), "the player gets it at login");
            assertEquals(7, save.get("potions").getAsInt(), "and what was given online was saved");
            assertEquals(1, countBase(save.getAsJsonArray("vault"), base));

            // ban: kicked, and can't come back; then lifted
            act(id, "{\"action\":\"ban\",\"hours\":0,\"reason\":\"cheating\"}");
            JsonObject kicked = c.await(m -> m.get("type").getAsString().equals("kicked"));
            assertTrue(kicked.get("reason").getAsString().contains("cheating"));
        }
        try (Client c = new Client()) {
            JsonObject refused = c.login("login", "Moema", "secret1");
            assertEquals("error", refused.get("type").getAsString());
            assertTrue(refused.get("message").getAsString().contains("banned"), refused.toString());
        }
        assertTrue(find("Moema").has("ban"));
        act(id, "{\"action\":\"unban\"}");
        act(id, "{\"action\":\"password\",\"password\":\"newpass9\",\"reason\":\"forgot it\"}");
        try (Client c = new Client()) {
            assertEquals("welcome", c.login("login", "Moema", "newpass9").get("type").getAsString());
        }

        JsonArray log = ok("GET", "api/support-log", null).getAsJsonArray("log");
        assertTrue(log.size() >= 9, log.toString());
        assertFalse(log.toString().contains("newpass9"), "passwords never reach the log");
        assertEquals("Moema", log.get(0).getAsJsonObject().get("username").getAsString());
    }

    /** The Live tab: who is online and where, the zones, the loop's tick time each second, counters, warnings. */
    @Test
    void theLiveTabSeesTheServer() throws Exception {
        try (Client c = new Client()) {
            c.login("register", "Ceci", "secret1");
            try (Client d = new Client()) {
                assertEquals("error", d.login("login", "Ceci", "wrong!!").get("type").getAsString());
            }
            Thread.sleep(1300);  // a sample a second
            JsonObject live = ok("GET", "api/live", null);
            assertEquals(20, live.get("tickRate").getAsInt());
            assertEquals(50.0, live.get("budgetMs").getAsDouble());
            JsonArray samples = live.getAsJsonArray("samples");
            assertTrue(samples.size() >= 1, live.toString());
            JsonObject last = samples.get(samples.size() - 1).getAsJsonObject();
            assertTrue(last.get("ticks").getAsInt() >= 15 && last.get("avg").getAsDouble() < 50, last.toString());
            assertTrue(live.getAsJsonObject("totals").get("login.failed").getAsLong() >= 1);
            assertTrue(live.getAsJsonObject("gauges").get("connections").getAsInt() >= 1);
            boolean seen = false;
            for (JsonElement e : live.getAsJsonArray("players")) {
                JsonObject p = e.getAsJsonObject();
                if (p.get("name").getAsString().equals("Ceci")) {
                    seen = true;
                    assertEquals("camp", p.get("zone").getAsString());
                }
            }
            assertTrue(seen, live.getAsJsonArray("players").toString());
            assertTrue(live.getAsJsonArray("zones").toString().contains("Ceci"));
            long t = last.get("t").getAsLong();
            assertEquals(0, ok("GET", "api/live?since=" + t, null).getAsJsonArray("samples").size(), "only what's new");
        }
    }
}
