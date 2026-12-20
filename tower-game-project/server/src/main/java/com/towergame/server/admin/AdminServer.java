package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import com.towergame.server.game.Items;
import com.towergame.server.game.MonsterType;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.util.Log;
import com.towergame.server.world.FloorBook;
import com.towergame.server.world.FloorTools;
import com.towergame.server.world.World;

import java.io.IOException;
import java.io.InputStream;
import java.net.InetSocketAddress;
import java.net.URI;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.Base64;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Executors;

/**
 * The backoffice side of the game server: the TOWER STUDIO (a web page, /admin/: maps, monsters, items) and its API.
 * Whoever runs the game edits the tower's floors here: the map (procedural settings or a
 * hand-painted map), the monsters and where they live, chests, props, lights, story spots,
 * the look of the floor. Saving writes the floor to the database ("game_data") and the server
 * uses it for every climb from then on: no new build, no restart.
 *
 * Protected by a password (ADMIN_PASSWORD, HTTP Basic, user "admin"); disabled without one.
 * docker-compose publishes it on 127.0.0.1 only.
 */
public final class AdminServer {
    static final int MAX_BODY = 8 * 1024 * 1024;
    /** Prop models the editor can place (assets/models/props/*.glb; a new one needs a new build). */
    static final List<String> PROPS = List.of("boulders", "bush", "canoe_wreck", "dead_tree", "fern", "hive_tree", "kapok", "log",
            "mushrooms", "reeds", "rock", "roots", "skeleton", "spider_web", "stilt_ruin", "stump", "tapper_hut", "thicket", "totem", "urns");
    static final List<String> ALTARS = List.of("sussurrante", "lua", "ossos", "encharcado", "sangue", "esquecido");
    static final List<String> MOTES = List.of("spores", "fireflies", "insects", "pollen", "embers");

    private final World world;
    private final CharacterStore store;
    private final String password;
    private final MonsterTools monsters;
    private final ItemTools items;
    private final LootTools loot;
    private final PlayerTools players;
    private final LiveTools live;
    private HttpServer http;

    public AdminServer(World world, CharacterStore store, String password) {
        this.world = world;
        this.store = store;
        this.password = password;
        this.monsters = new MonsterTools(world, store);
        this.items = new ItemTools(world, store);
        this.loot = new LootTools(world, store);
        this.players = new PlayerTools(world, store);
        this.live = new LiveTools(world);
    }

    public int start(int port) throws IOException {
        http = HttpServer.create(new InetSocketAddress(port), 0);
        http.createContext("/admin", this::handle);
        http.setExecutor(Executors.newFixedThreadPool(2, r -> new Thread(r, "admin")));
        http.start();
        return http.getAddress().getPort();
    }

    public void stop() {
        if (http != null) http.stop(0);
    }

    private void handle(HttpExchange ex) throws IOException {
        try (ex) {
            if (!authorized(ex)) {
                ex.getResponseHeaders().add("WWW-Authenticate", "Basic realm=\"Tower admin\", charset=\"UTF-8\"");
                send(ex, 401, "text/plain", "Password needed (user: admin).");
                return;
            }
            String path = ex.getRequestURI().getPath();
            String method = ex.getRequestMethod();
            if (!method.equals("GET") && !sameOrigin(ex)) {
                send(ex, 403, "text/plain", "Refused: request from another site.");
                return;
            }
            if (path.equals("/admin")) {
                ex.getResponseHeaders().add("Location", "/admin/");
                send(ex, 302, "text/plain", "");
            } else if (path.startsWith("/admin/api/")) {
                api(ex, method, path.substring("/admin/api/".length()));
            } else {
                file(ex, path.equals("/admin/") ? "index.html" : path.substring("/admin/".length()));
            }
        } catch (RuntimeException e) {
            Log.error("admin", "request failed", e);
        }
    }

    private void api(HttpExchange ex, String method, String route) throws IOException {
        try {
            String[] parts = route.split("/");
            JsonElement out;
            if (route.equals("meta") && method.equals("GET")) {
                out = meta();
            } else if (route.equals("floors") && method.equals("GET")) {
                out = floors();
            } else if (parts[0].equals("floors") && parts.length == 2) {
                int n = Integer.parseInt(parts[1]);
                out = switch (method) {
                    case "GET" -> floor(n);
                    case "PUT" -> save(n, body(ex));
                    case "DELETE" -> reset(n);
                    default -> throw new IllegalArgumentException("method");
                };
            } else if (route.equals("preview") && method.equals("POST")) {
                JsonObject b = body(ex);
                out = FloorTools.preview((int) b.get("n").getAsDouble(), b.getAsJsonObject("def"), b.get("seed").getAsLong());
            } else if (route.equals("seeds") && method.equals("POST")) {
                JsonObject b = body(ex);
                out = FloorTools.goodSeeds((int) b.get("n").getAsDouble(), b.getAsJsonObject("def"), (int) b.get("count").getAsDouble());
            } else if (route.equals("loot")) {
                out = switch (method) {
                    case "GET" -> loot.get();
                    case "PUT" -> loot.save(body(ex));
                    case "DELETE" -> loot.reset();
                    default -> throw new IllegalArgumentException("method");
                };
            } else if (route.equals("loot/export") && method.equals("GET")) {
                out = com.towergame.server.game.Loot.book().json();
            } else if (route.equals("loot/simulate") && method.equals("POST")) {
                out = loot.simulate(body(ex));
            } else if (route.equals("monsters") && method.equals("GET")) {
                out = monsters.list();
            } else if (route.equals("monsters/export") && method.equals("GET")) {
                out = MonsterTools.export();
            } else if (route.equals("monsters/preview") && method.equals("POST")) {
                JsonObject b = body(ex);
                out = MonsterTools.preview(b.getAsJsonObject("def"), (int) b.get("level").getAsDouble());
            } else if (parts[0].equals("monsters") && parts.length == 2) {
                String id = parts[1];
                out = switch (method) {
                    case "GET" -> monsters.get(id);
                    case "PUT" -> monsters.save(id, body(ex));
                    case "DELETE" -> monsters.remove(id);
                    default -> throw new IllegalArgumentException("method");
                };
            } else if (route.equals("items") && method.equals("GET")) {
                out = items.list();
            } else if (route.equals("items/export") && method.equals("GET")) {
                out = ItemTools.export();
            } else if (route.equals("items/preview") && method.equals("POST")) {
                JsonObject b = body(ex);
                out = items.preview(b.getAsJsonObject("def"), (int) b.get("level").getAsDouble());
            } else if (parts[0].equals("items") && parts.length == 2) {
                String id = parts[1];
                out = switch (method) {
                    case "GET" -> items.get(id);
                    case "PUT" -> items.save(id, body(ex));
                    case "DELETE" -> items.remove(id);
                    default -> throw new IllegalArgumentException("method");
                };
            } else if (route.equals("players") && method.equals("GET")) {
                out = players.list(queryParam(ex, "q"));
            } else if (route.equals("live") && method.equals("GET")) {
                String since = queryParam(ex, "since");
                try {
                    out = live.live(since.isEmpty() ? 0 : Long.parseLong(since));
                } catch (IllegalArgumentException e) {
                    throw e;
                } catch (Exception e) {
                    throw new IllegalStateException("the game loop didn't answer: " + e);
                }
            } else if (route.equals("players/meta") && method.equals("GET")) {
                out = PlayerTools.meta();
            } else if (route.equals("support-log") && method.equals("GET")) {
                out = players.log(0);
            } else if (parts[0].equals("players") && parts.length == 2) {
                long id = Long.parseLong(parts[1]);
                out = switch (method) {
                    case "GET" -> players.get(id);
                    case "POST" -> players.act(id, body(ex));
                    default -> throw new IllegalArgumentException(method + "?");
                };
            } else if (route.equals("bake") && method.equals("POST")) {
                JsonObject b = body(ex);
                out = FloorTools.bake((int) b.get("n").getAsDouble(), b.getAsJsonObject("def"), b.get("seed").getAsLong());
            } else {
                send(ex, 404, "application/json", "{\"error\":\"no such thing\"}");
                return;
            }
            send(ex, 200, "application/json; charset=utf-8", out.toString());
        } catch (IllegalArgumentException | IllegalStateException | NullPointerException | ClassCastException
                 | UnsupportedOperationException | IndexOutOfBoundsException e) {
            JsonObject err = new JsonObject();
            err.addProperty("error", e.getMessage() != null ? e.getMessage() : e.toString());
            send(ex, 400, "application/json; charset=utf-8", err.toString());
        } catch (CharacterStore.StoreException e) {
            Log.error("admin", "database", e);
            send(ex, 500, "application/json", "{\"error\":\"database error, see the server log\"}");
        }
    }

    // ------------------------------------------------------------------ the API

    private JsonObject meta() {
        JsonObject o = new JsonObject();
        JsonArray mobs = new JsonArray();
        for (MonsterType t : MonsterType.ALL.values()) {
            JsonObject m = new JsonObject();
            m.addProperty("id", t.id);
            m.addProperty("name", t.name);
            m.addProperty("rank", t.rank);
            m.addProperty("behavior", t.behavior);
            m.addProperty("water", t.water());
            m.addProperty("flying", t.flying());
            mobs.add(m);
        }
        o.add("monsters", mobs);
        o.add("studio", MonsterTools.meta());
        o.add("itemMeta", ItemTools.meta());
        o.add("props", array(PROPS));
        o.add("altars", array(ALTARS));
        o.add("motes", array(MOTES));
        o.addProperty("floors", FloorBook.FLOORS);
        return o;
    }

    private JsonArray floors() throws CharacterStore.StoreException {
        Map<String, String> docs = store.loadDocs();
        JsonArray a = new JsonArray();
        for (var e : world.floors().all().entrySet()) {
            JsonObject f = new JsonObject();
            f.addProperty("n", e.getKey());
            f.addProperty("name", e.getValue().name);
            f.addProperty("kind", e.getValue().kind);
            f.addProperty("custom", docs.containsKey(FloorBook.docName(e.getKey())));
            a.add(f);
        }
        return a;
    }

    private JsonObject floor(int n) throws CharacterStore.StoreException {
        var def = world.floors().get(n);
        if (def == null) throw new IllegalArgumentException("no floor " + n);
        JsonObject o = new JsonObject();
        o.add("def", def.json);
        o.addProperty("custom", store.loadDocs().containsKey(FloorBook.docName(n)));
        return o;
    }

    /** Checks the floor (it must build and be walkable), writes it to the database, uses it now. */
    private JsonObject save(int n, JsonObject def) throws CharacterStore.StoreException {
        def.addProperty("n", n);
        FloorBook.check(n, def);
        store.saveDoc(FloorBook.docName(n), def.toString());
        reload();
        Log.info("admin", "floor " + n + " saved: " + world.floors().get(n).name);
        JsonObject o = new JsonObject();
        o.addProperty("ok", true);
        o.addProperty("msg", "Saved. New climbs of floor " + n + " use it now.");
        return o;
    }

    private JsonObject reset(int n) throws CharacterStore.StoreException {
        store.deleteDoc(FloorBook.docName(n));
        reload();
        Log.info("admin", "floor " + n + " back to its default");
        return floor(n);
    }

    private void reload() throws CharacterStore.StoreException {
        world.setFloors(FloorBook.from(store.loadDocs()));
    }

    /** The studio's data, in order: items, then monsters (their drops name items), then floors (they name monsters). */
    static void reloadData(World world, CharacterStore store) throws CharacterStore.StoreException {
        var docs = store.loadDocs();
        String lp = com.towergame.server.game.Loot.load(docs);
        if (lp != null) Log.warn("admin", "studio loot rules refused: " + lp);
        for (String p : Items.load(docs)) Log.warn("admin", "studio item skipped: " + p);
        for (String p : MonsterType.load(docs)) Log.warn("admin", "studio monster skipped: " + p);
        world.setFloors(FloorBook.from(docs));
    }

    // ------------------------------------------------------------------ http bits

    private boolean authorized(HttpExchange ex) {
        if (password == null || password.isEmpty()) return false;
        String h = ex.getRequestHeaders().getFirst("Authorization");
        if (h == null || !h.startsWith("Basic ")) return false;
        String given;
        try {
            given = new String(Base64.getDecoder().decode(h.substring(6).trim()), StandardCharsets.UTF_8);
        } catch (IllegalArgumentException e) {
            return false;
        }
        byte[] want = ("admin:" + password).getBytes(StandardCharsets.UTF_8);
        return MessageDigest.isEqual(want, given.getBytes(StandardCharsets.UTF_8));
    }

    private static String queryParam(HttpExchange ex, String name) {
        String q = ex.getRequestURI().getRawQuery();
        if (q == null) return "";
        for (String kv : q.split("&")) {
            int i = kv.indexOf('=');
            if (i > 0 && kv.substring(0, i).equals(name)) return java.net.URLDecoder.decode(kv.substring(i + 1), StandardCharsets.UTF_8);
        }
        return "";
    }

    /** Writes only from this page: a browser sends Origin on cross-site requests. */
    private static boolean sameOrigin(HttpExchange ex) {
        String origin = ex.getRequestHeaders().getFirst("Origin");
        if (origin == null) return true;
        String host = ex.getRequestHeaders().getFirst("Host");
        try {
            URI u = URI.create(origin);
            return host != null && (u.getHost() + (u.getPort() > 0 ? ":" + u.getPort() : "")).equalsIgnoreCase(host);
        } catch (IllegalArgumentException e) {
            return false;
        }
    }

    private static JsonObject body(HttpExchange ex) throws IOException {
        byte[] b = ex.getRequestBody().readNBytes(MAX_BODY + 1);
        if (b.length > MAX_BODY) throw new IllegalArgumentException("too big");
        return JsonParser.parseString(new String(b, StandardCharsets.UTF_8)).getAsJsonObject();
    }

    private static void file(HttpExchange ex, String name) throws IOException {
        if (!name.matches("[a-z_]+\\.(html|js|css)")) {
            send(ex, 404, "text/plain", "not found");
            return;
        }
        try (InputStream in = AdminServer.class.getResourceAsStream("/admin/" + name)) {
            if (in == null) {
                send(ex, 404, "text/plain", "not found");
                return;
            }
            String type = name.endsWith(".html") ? "text/html" : name.endsWith(".js") ? "text/javascript" : "text/css";
            send(ex, 200, type + "; charset=utf-8", new String(in.readAllBytes(), StandardCharsets.UTF_8));
        }
    }

    private static void send(HttpExchange ex, int code, String type, String body) throws IOException {
        byte[] b = body.getBytes(StandardCharsets.UTF_8);
        ex.getResponseHeaders().set("Content-Type", type);
        ex.getResponseHeaders().set("Cache-Control", "no-store");
        ex.getResponseHeaders().set("X-Frame-Options", "DENY");
        ex.sendResponseHeaders(code, b.length == 0 ? -1 : b.length);
        if (b.length > 0) ex.getResponseBody().write(b);
    }

    private static JsonArray array(List<String> list) {
        JsonArray a = new JsonArray();
        list.forEach(a::add);
        return a;
    }
}
