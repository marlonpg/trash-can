package com.towergame.server;

import com.towergame.server.net.NetworkServer;
import com.towergame.server.store.CharacterStore;
import com.towergame.server.store.MemoryStore;
import com.towergame.server.store.MySqlStore;
import com.towergame.server.util.Log;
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
        net = new NetworkServer(cfg, world, store);
        port = net.start();
        loop = new GameLoop(world, cfg.tickRate());
        Thread.ofPlatform().name("game-loop").start(loop);
        Log.info("server", "Tower server ready on port " + port + " (protocol " + ServerConfig.PROTOCOL + ")");
        return port;
    }

    public void stop() {
        Log.info("server", "stopping");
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
