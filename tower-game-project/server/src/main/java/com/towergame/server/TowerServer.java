package com.towergame.server;

import com.towergame.server.admin.AdminServer;
import com.towergame.server.net.NetworkServer;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.store.MemoryStore;
import com.towergame.server.store.MySqlStore;
import com.towergame.server.util.Log;
import com.towergame.server.world.FloorBook;
import com.towergame.server.world.WalkMap;
import com.towergame.server.world.World;

/**
 * The tower game's server: accounts and characters (MySQL), the shared camp, and (next phases)
 * the tower floors with their monsters, combat and loot.
 */
public final class TowerServer {
    private final ServerConfig cfg;
    private CharacterStore store;
    private World world;
    private NetworkServer net;
    private GameLoop loop;
    private AdminServer admin;
    private int port;

    public TowerServer(ServerConfig cfg) {
        this.cfg = cfg;
    }

    public static void main(String[] args) throws Exception {
        TowerServer server = new TowerServer(ServerConfig.fromEnv());
        server.start();
        Runtime.getRuntime().addShutdownHook(new Thread(server::stop, "shutdown"));
        Thread.currentThread().join();
    }

    /** Starts everything; returns the TCP port. */
    public int start() throws Exception {
        store = cfg.storage().equals("memory") ? new MemoryStore() : new MySqlStore(cfg);
        if (store instanceof MemoryStore) Log.warn("db", "STORAGE=memory: accounts are lost when the server stops");
        WalkMap camp = WalkMap.load("/maps/camp.json");
        Log.info("world", "camp walk map: " + camp.shapeCount() + " colliders");
        world = new World(store, camp);
        var docs = store.loadDocs();
        String lootProblem = com.towergame.server.game.Loot.load(docs);
        if (lootProblem != null) Log.warn("world", "studio loot rules refused (the build's apply): " + lootProblem);
        for (String p : com.towergame.server.game.Items.load(docs)) Log.warn("world", "studio item skipped: " + p);
        Log.info("world", "items: " + com.towergame.server.game.Items.BASES.size());
        for (String p : com.towergame.server.game.MonsterType.load(docs)) Log.warn("world", "studio monster skipped: " + p);
        Log.info("world", "monsters: " + com.towergame.server.game.MonsterType.ALL.size());
        world.setFloors(FloorBook.from(docs));  // (after the monsters: floors name them)
        Log.info("world", "floors: " + world.floors().summary());
        net = new NetworkServer(cfg, world, store);
        port = net.start();
        loop = new GameLoop(world, cfg.tickRate());
        Thread.ofPlatform().name("game-loop").start(loop);
        Log.info("server", "Tower server ready on port " + port + " (protocol " + ServerConfig.PROTOCOL + ")");
        if (!ServerConfig.adminPassword().isEmpty() && cfg.port() != 0) startAdmin(ServerConfig.adminPort(), ServerConfig.adminPassword());
        else if (cfg.port() != 0) Log.info("admin", "map editor off (set ADMIN_PASSWORD to turn it on)");
        return port;
    }

    /** The map editor (a web page) on its own port; returns the port. */
    public int startAdmin(int adminPort, String password) throws java.io.IOException {
        admin = new AdminServer(world, store, password);
        int p = admin.start(adminPort);
        Log.info("admin", "map editor on http://localhost:" + p + "/admin/ (user admin)");
        return p;
    }

    public void stop() {
        Log.info("server", "stopping");
        if (admin != null) admin.stop();
        if (net != null) net.stop();
        if (loop != null) loop.stop();
        if (world != null) world.shutdown();
        if (store != null) store.close();
    }

    public CharacterStore store() {
        return store;
    }

    public World world() {
        return world;
    }
}
