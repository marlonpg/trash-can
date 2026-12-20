package com.towergame.server.net;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.ServerConfig;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.store.PasswordHasher;
import com.towergame.server.util.Log;
import com.towergame.server.world.Msg;
import com.towergame.server.world.World;

import java.io.IOException;
import java.io.InputStream;
import java.io.ByteArrayOutputStream;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketException;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.regex.Pattern;

/**
 * TCP server, newline-delimited JSON (like Vampire Raiders' NetworkManager).
 *
 * Every connection gets a virtual reader thread. Login and register run right there (they hash
 * passwords and touch the database, which is slow); everything else is posted to the World and
 * handled on the game loop thread. ping/heartbeat are answered immediately.
 */
public final class NetworkServer {
    /** A line longer than this ends the connection (they are all small). */
    private static final int MAX_LINE_BYTES = World.MAX_MESSAGE_CHARS;
    private static final long TIMEOUT_MS = 30_000;
    private static final Pattern USERNAME = Pattern.compile("[A-Za-z0-9_]{3,16}");

    private final ServerConfig cfg;
    private final World world;
    private final CharacterStore store;
    private final Map<Integer, Connection> connections = new ConcurrentHashMap<>();
    private final AtomicInteger nextId = new AtomicInteger(1);
    private ServerSocket serverSocket;
    private volatile boolean running;

    public NetworkServer(ServerConfig cfg, World world, CharacterStore store) {
        com.towergame.server.util.Metrics.gauge("connections", connections::size);
        this.cfg = cfg;
        this.world = world;
        this.store = store;
    }

    /** Binds the port (0 = any free port, for tests) and starts accepting. */
    public int start() throws IOException {
        serverSocket = new ServerSocket(cfg.port());
        running = true;
        Thread.ofPlatform().name("accept").daemon(true).start(this::acceptLoop);
        Thread.ofPlatform().name("timeouts").daemon(true).start(this::timeoutLoop);
        Log.info("net", "listening on TCP " + serverSocket.getLocalPort());
        return serverSocket.getLocalPort();
    }

    public void stop() {
        running = false;
        try {
            serverSocket.close();
        } catch (IOException ignored) {
        }
        connections.values().forEach(Connection::close);
    }

    public int connectionCount() {
        return connections.size();
    }

    private void acceptLoop() {
        while (running) {
            try {
                Socket s = serverSocket.accept();
                s.setTcpNoDelay(true);  // small, frequent messages: don't wait to batch them
                Connection c = new Connection(nextId.getAndIncrement(), s);
                connections.put(c.id, c);
                Log.debug("net", "client " + c.id + " connected from " + c.address);
                Thread.ofVirtual().name("read-" + c.id).start(() -> readLoop(c, s));
            } catch (SocketException e) {
                if (running) Log.error("net", "accept failed", e);
            } catch (IOException e) {
                Log.error("net", "accept failed", e);
            }
        }
    }

    private void readLoop(Connection c, Socket s) {
        try (InputStream in = s.getInputStream()) {
            ByteArrayOutputStream line = new ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) {
                for (int i = 0; i < n; i++) {
                    if (buf[i] != '\n') {
                        line.write(buf[i]);
                        if (line.size() > MAX_LINE_BYTES) {
                            Log.warn("net", "client " + c.id + " sent an oversized message; closing");
                            return;
                        }
                        continue;
                    }
                    String text = line.toString(StandardCharsets.UTF_8).trim();
                    line.reset();
                    if (text.isEmpty()) continue;
                    c.lastHeard = System.currentTimeMillis();
                    if (!c.allowMessage()) continue;  // flood: drop
                    try {
                        handle(c, JsonParser.parseString(text).getAsJsonObject());
                    } catch (RuntimeException e) {
                        Log.debug("net", "bad message from " + c.id + ": " + e.getMessage());
                    }
                }
            }
        } catch (IOException ignored) {
            // connection dropped
        } finally {
            disconnect(c);
        }
    }

    private void disconnect(Connection c) {
        if (connections.remove(c.id) == null) return;
        c.close();
        world.post(() -> world.leave(c));
        Log.debug("net", "client " + c.id + " disconnected");
    }

    private void handle(Connection c, JsonObject msg) {
        String type = Msg.str(msg, "type");
        switch (type) {
            case "ping" -> c.send(Msg.obj("type", "pong", "t", msg.get("t")));
            case "heartbeat" -> { }
            case "login", "register" -> login(c, msg, type.equals("register"));
            default -> {
                if (c.isLoggedIn()) world.post(() -> world.handle(c, msg));
            }
        }
    }

    private void login(Connection c, JsonObject msg, boolean register) {
        if (c.isLoggedIn() || c.loggingIn) return;
        if ((int) Msg.num(msg, "protocol") != ServerConfig.PROTOCOL) {
            fail(c, "This game version is too old for the server. Please update.");
            return;
        }
        String user = Msg.str(msg, "username").trim();
        String pass = Msg.str(msg, "password");
        if (!USERNAME.matcher(user).matches()) {
            fail(c, "Name: 3 to 16 letters, digits or _.");
            return;
        }
        if (pass.length() < 6 || pass.length() > 64) {
            fail(c, "Password: 6 to 64 characters.");
            return;
        }
        if (connections.size() > cfg.maxPlayers()) {
            fail(c, "The server is full. Try again soon.");
            return;
        }
        c.loggingIn = true;
        try {
            CharacterStore.Account account;
            if (register) {
                account = store.createAccount(user, PasswordHasher.hash(pass));
                if (account == null) {
                    fail(c, "That name is taken.");
                    return;
                }
                Log.info("net", "new account " + user);
                com.towergame.server.util.Metrics.count("account.new");
            } else {
                account = store.findAccount(user);
                if (account == null || !PasswordHasher.verify(pass, account.passwordHash())) {
                    com.towergame.server.util.Metrics.count("login.failed");
                    fail(c, "Wrong name or password.");
                    return;
                }
            }
            CharacterStore.Ban ban = store.ban(account.id());
            if (ban != null) {
                fail(c, ban.untilMs() == Long.MAX_VALUE ? "This account is banned: " + ban.reason()
                        : "This account is banned until " + java.time.Instant.ofEpochMilli(ban.untilMs()).toString().replace('T', ' ')
                        .replaceAll(":\\d\\d(\\.\\d+)?Z$", " UTC") + ": " + ban.reason());
                return;
            }
            if (!world.beginJoin(account.id())) {
                fail(c, "Your character is being updated by support: try again in a moment.");
                return;
            }
            String save;
            try {
                save = store.loadCharacter(account.id());
            } catch (CharacterStore.StoreException | RuntimeException e) {
                world.endJoin(account.id());
                throw e;
            }
            c.accountId = account.id();
            CharacterStore.Account a = account;
            world.post(() -> {
                try {
                    world.join(c, a, save);
                } finally {
                    world.endJoin(a.id());
                }
            });
        } catch (CharacterStore.StoreException e) {
            Log.error("db", "login failed for " + user, e);
            fail(c, "The server can't reach its database. Try again soon.");
        } finally {
            c.loggingIn = false;
        }
    }

    private static void fail(Connection c, String message) {
        c.send(Msg.obj("type", "error", "message", message));
    }

    private void timeoutLoop() {
        while (running) {
            try {
                Thread.sleep(5000);
            } catch (InterruptedException e) {
                return;
            }
            long now = System.currentTimeMillis();
            for (Connection c : connections.values()) {
                if (now - c.lastHeard > TIMEOUT_MS) {
                    Log.info("net", "client " + c.id + " timed out");
                    c.close();  // the reader thread then disconnects it
                }
            }
        }
    }
}
