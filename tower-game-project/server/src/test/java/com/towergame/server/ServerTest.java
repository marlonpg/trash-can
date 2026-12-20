package com.towergame.server;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.store.PasswordHasher;
import com.towergame.server.world.WalkMap;
import org.junit.jupiter.api.AfterAll;
import org.junit.jupiter.api.BeforeAll;
import org.junit.jupiter.api.Test;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.io.PrintWriter;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.function.Predicate;

import static org.junit.jupiter.api.Assertions.*;

/** Starts a real server (in-memory storage, any free port) and talks to it like the game does. */
class ServerTest {
    static TowerServer server;
    static int port;

    @BeforeAll
    static void start() throws Exception {
        server = new TowerServer(new ServerConfig(0, 20, "memory", "", 0, "", "", "", 50));
        port = server.start();
    }

    @AfterAll
    static void stop() {
        server.stop();
    }

    /** A bare-bones game client. */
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

        void send(String json) {
            out.println(json);
        }

        /** Reads messages until one matches (fails after 5 s). */
        JsonObject await(Predicate<JsonObject> match) throws Exception {
            long end = System.currentTimeMillis() + 5000;
            while (System.currentTimeMillis() < end) {
                JsonObject m = JsonParser.parseString(in.readLine()).getAsJsonObject();
                if (match.test(m)) return m;
            }
            throw new AssertionError("no matching message");
        }

        JsonObject await(String type) throws Exception {
            return await(m -> m.get("type").getAsString().equals(type));
        }

        JsonObject login(String kind, String user, String pass) throws Exception {
            send("{\"type\":\"" + kind + "\",\"protocol\":" + ServerConfig.PROTOCOL
                    + ",\"username\":\"" + user + "\",\"password\":\"" + pass + "\"}");
            return await(m -> m.get("type").getAsString().matches("welcome|error"));
        }

        @Override
        public void close() throws Exception {
            s.close();
        }
    }

    @Test
    void passwordsAreHashedAndChecked() {
        String h = PasswordHasher.hash("jararaca");
        assertFalse(h.contains("jararaca"));
        assertTrue(PasswordHasher.verify("jararaca", h));
        assertFalse(PasswordHasher.verify("Jararaca", h));
        assertNotEquals(h, PasswordHasher.hash("jararaca"), "salted: same password, different hash");
    }

    @Test
    void campWalkMapBlocksRocksAndTheFire() throws Exception {
        WalkMap camp = WalkMap.load("/maps/camp.json");
        assertFalse(camp.blocked(camp.spawnX, camp.spawnZ, 0), "the spawn is free");
        assertTrue(camp.blocked(0, 0, 0), "the campfire is solid");
        assertTrue(camp.blocked(0, 30, 0), "outside the cave");
    }

    @Test
    void registerLoginAndBadPasswords() throws Exception {
        try (Client a = new Client()) {
            assertEquals("welcome", a.login("register", "Iara", "secret1").get("type").getAsString());
        }
        try (Client b = new Client()) {
            JsonObject r = b.login("register", "iara", "secret2");
            assertEquals("error", r.get("type").getAsString(), "names are unique, any case");
        }
        try (Client c = new Client()) {
            assertEquals("error", c.login("login", "Iara", "wrong!!").get("type").getAsString());
        }
        try (Client d = new Client()) {
            JsonObject r = d.login("login", "Iara", "secret1");
            assertEquals("welcome", r.get("type").getAsString());
            assertEquals(1, r.getAsJsonObject("save").get("level").getAsInt(), "a new character, made by the server");
        }
    }

    /** The client can't write its character: a "save" with level 99 and a fortune changes nothing. */
    @Test
    void theClientCannotWriteItsCharacter() throws Exception {
        try (Client a = new Client()) {
            a.login("register", "Potira", "secret1");
            a.send("{\"type\":\"save\",\"data\":{\"level\":99,\"gold\":999999,\"best_floor\":5,\"equipment\":{}}}");
            a.send("{\"type\":\"act\",\"op\":\"potion\"}");  // buy a potion: he has no gold
            JsonObject r = a.await(m -> m.get("type").getAsString().equals("char") && m.has("res"));
            assertFalse(r.getAsJsonObject("res").get("ok").getAsBoolean());
            assertEquals("Not enough gold.", r.getAsJsonObject("res").get("msg").getAsString());
            assertEquals(0, r.getAsJsonObject("save").get("gold").getAsInt());
            assertEquals(1, r.getAsJsonObject("save").get("level").getAsInt());
            // and he can't skip to a floor he never reached
            a.send("{\"type\":\"zone\",\"zone\":\"tower\",\"floor\":3}");
            assertTrue(a.await("zone").has("refused"));
        }
        Thread.sleep(200);
        try (Client a = new Client()) {
            JsonObject r = a.login("login", "Potira", "secret1");
            assertEquals(1, r.getAsJsonObject("save").get("level").getAsInt());
            assertEquals(0, r.getAsJsonObject("save").get("gold").getAsInt());
        }
    }

    /** Actions are checked by the server and what they change is kept. */
    @Test
    void actionsRunOnTheServerAndAreSaved() throws Exception {
        try (Client a = new Client()) {
            a.login("register", "Tainara", "secret1");
        }
        Thread.sleep(200);
        long id = server.store().findAccount("Tainara").id();
        server.store().saveCharacter(id, "Tainara", 2, 200,
                "{\"level\":2,\"gold\":200,\"points\":5,\"potions\":3,\"stats\":{\"str\":20,\"agi\":20,\"vit\":20}}");
        try (Client a = new Client()) {
            a.login("login", "Tainara", "secret1");
            a.send("{\"type\":\"act\",\"op\":\"potion\"}");
            JsonObject r = a.await(m -> m.get("type").getAsString().equals("char") && m.has("res"));
            assertTrue(r.getAsJsonObject("res").get("ok").getAsBoolean());
            assertEquals(175, r.getAsJsonObject("save").get("gold").getAsInt());
            assertEquals(4, r.getAsJsonObject("save").get("potions").getAsInt());
            // spend more points than he has: only the 5 he earned go in
            a.send("{\"type\":\"act\",\"op\":\"stat\",\"id\":\"str\",\"n\":500}");
            r = a.await(m -> m.get("type").getAsString().equals("char") && m.has("res"));
            assertEquals(25, r.getAsJsonObject("save").getAsJsonObject("stats").get("str").getAsInt());
            assertEquals(0, r.getAsJsonObject("save").get("points").getAsInt());
            // the trader's goods are the server's: their price comes with them
            JsonObject item = r.getAsJsonArray("stock").get(0).getAsJsonObject();
            assertTrue(item.get("price").getAsInt() > 0);
            // a bag square that doesn't exist
            a.send("{\"type\":\"act\",\"op\":\"sell\",\"i\":7}");
            r = a.await(m -> m.get("type").getAsString().equals("char") && m.has("res"));
            assertFalse(r.getAsJsonObject("res").get("ok").getAsBoolean());
            // loot can only be picked on a floor, next to it
            a.send("{\"type\":\"pick\",\"id\":1}");
        }
        Thread.sleep(300);
        try (Client a = new Client()) {
            JsonObject save = a.login("login", "Tainara", "secret1").getAsJsonObject("save");
            assertEquals(175, save.get("gold").getAsInt(), "the purchase was saved");
            assertEquals(25, save.getAsJsonObject("stats").get("str").getAsInt());
        }
    }

    /** A character stored before the server owned it can't keep impossible numbers. */
    @Test
    void impossibleStoredCharactersAreCleaned() throws Exception {
        try (Client a = new Client()) {
            a.login("register", "Jurema", "secret1");
        }
        Thread.sleep(200);
        long id = server.store().findAccount("Jurema").id();
        server.store().saveCharacter(id, "Jurema", 3, 0, "{\"level\":3,\"points\":900,\"potions\":80,\"best_floor\":40,"
                + "\"stats\":{\"str\":900,\"agi\":20,\"vit\":20},"
                + "\"bag\":[{\"slot\":\"weapon\",\"base\":\"facao\",\"damage\":9,\"plus\":99,\"affixes\":[{\"id\":\"hack\",\"value\":5}]}]}");
        try (Client a = new Client()) {
            JsonObject save = a.login("login", "Jurema", "secret1").getAsJsonObject("save");
            assertEquals(20, save.getAsJsonObject("stats").get("str").getAsInt(), "more attribute points than 2 levels give");
            assertEquals(10, save.get("points").getAsInt());
            assertEquals(10, save.get("potions").getAsInt());
            assertEquals(5, save.get("best_floor").getAsInt());
            JsonObject item = save.getAsJsonArray("bag").get(0).getAsJsonObject();
            assertEquals(15, item.get("plus").getAsInt());
            assertEquals(0, item.getAsJsonArray("affixes").size());
        }
    }

    @Test
    void heroesSeeEachOtherMoveInTheCamp() throws Exception {
        try (Client a = new Client(); Client b = new Client()) {
            int idA = a.login("register", "Ubiratan", "secret1").get("id").getAsInt();
            JsonObject wb = b.login("register", "Jaci", "secret1");
            // B learns who A is (name, level, gear) ...
            JsonObject st = b.await(m -> m.get("type").getAsString().equals("state") && m.has("new")
                    && m.getAsJsonArray("new").toString().contains("Ubiratan"));
            assertTrue(st.toString().contains("facao"), "what he wears, as the server knows it");
            assertTrue(st.toString().contains("Ubiratan"));
            // ... and sees him walk one step
            double x = wb.get("x").getAsDouble();
            a.send("{\"type\":\"move\",\"x\":" + (x + 0.3) + ",\"z\":6.0,\"fx\":1,\"fz\":0,\"m\":true}");
            JsonObject moved = b.await(m -> m.get("type").getAsString().equals("state")
                    && m.getAsJsonArray("h").toString().contains("[" + idA + ",") && m.getAsJsonArray("h").get(0).getAsJsonArray().get(5).getAsInt() == 1);
            assertNotNull(moved);
            // a teleport is refused and corrected
            a.send("{\"type\":\"move\",\"x\":0.0,\"z\":-12.0,\"m\":true}");
            JsonObject corr = a.await("correct");
            assertTrue(corr.get("z").getAsDouble() > 3, "put back where he was");
            // he takes the tower gate: he's gone from the camp for B
            a.send("{\"type\":\"zone\",\"zone\":\"tower\",\"floor\":1}");
            a.await("zone");
            b.await(m -> m.get("type").getAsString().equals("state") && m.has("gone"));
        }
    }

    @Test
    void sameAccountTwiceKicksTheOldSession() throws Exception {
        try (Client a = new Client(); Client b = new Client()) {
            a.login("register", "Caipora", "secret1");
            assertEquals("welcome", b.login("login", "Caipora", "secret1").get("type").getAsString());
            assertEquals("Logged in from another device.", a.await("kicked").get("reason").getAsString());
        }
    }

    @Test
    void oldClientsAreToldToUpdate() throws Exception {
        try (Client a = new Client()) {
            a.send("{\"type\":\"login\",\"protocol\":0,\"username\":\"Aruana\",\"password\":\"secret1\"}");
            assertTrue(a.await("error").get("message").getAsString().contains("update"));
        }
    }
}
