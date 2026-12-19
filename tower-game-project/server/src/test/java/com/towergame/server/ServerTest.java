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
            assertTrue(r.get("save").isJsonNull(), "a new character has no save yet");
        }
    }

    @Test
    void savesComeBackOnTheNextLogin() throws Exception {
        try (Client a = new Client()) {
            a.login("register", "Potira", "secret1");
            a.send("{\"type\":\"save\",\"data\":{\"level\":7,\"gold\":120,\"equipment\":{}}}");
            Thread.sleep(300);
        }
        Thread.sleep(200);
        try (Client a = new Client()) {
            JsonObject r = a.login("login", "Potira", "secret1");
            assertEquals(7, r.getAsJsonObject("save").get("level").getAsInt());
        }
    }

    @Test
    void heroesSeeEachOtherMoveInTheCamp() throws Exception {
        try (Client a = new Client(); Client b = new Client()) {
            int idA = a.login("register", "Ubiratan", "secret1").get("id").getAsInt();
            JsonObject wb = b.login("register", "Jaci", "secret1");
            a.send("{\"type\":\"save\",\"data\":{\"level\":3,\"equipment\":{\"weapon\":{\"base\":\"faca\"}}}}");
            // B learns who A is (name, level, gear) ...
            JsonObject st = b.await(m -> m.get("type").getAsString().equals("state") && m.has("new")
                    && m.getAsJsonArray("new").toString().contains("faca"));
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
