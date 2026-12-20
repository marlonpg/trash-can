package com.towergame.server;

/** Everything the server reads from the environment (see docker-compose.yml), with dev defaults. */
public record ServerConfig(
        int port,
        int tickRate,
        String storage,      // "mysql" or "memory" (tests and quick local runs)
        String dbHost,
        int dbPort,
        String dbName,
        String dbUser,
        String dbPassword,
        int maxPlayers) {

    /** Bumped when the client/server messages change; older clients are told to update. */
    public static final int PROTOCOL = 3;  // 2: the server owns the character; 3: floors 2-5 and floors as data

    public static ServerConfig fromEnv() {
        return new ServerConfig(
                intEnv("TOWER_PORT", 7777),
                intEnv("TICK_RATE", 20),
                env("STORAGE", "mysql"),
                env("DATABASE_HOST", "localhost"),
                intEnv("DATABASE_PORT", 3306),
                env("DATABASE_NAME", "tower_game"),
                env("DATABASE_USER", "tower"),
                env("DATABASE_PASSWORD", "towerpass"),
                intEnv("MAX_PLAYERS", 200));
    }

    /** The map editor (AdminServer): its port, and its password (no password = no editor). */
    public static int adminPort() {
        return intEnv("ADMIN_PORT", 7780);
    }

    public static String adminPassword() {
        return env("ADMIN_PASSWORD", "");
    }

    private static String env(String key, String def) {
        String v = System.getenv(key);
        return (v == null || v.isBlank()) ? def : v;
    }

    private static int intEnv(String key, int def) {
        try {
            return Integer.parseInt(env(key, String.valueOf(def)));
        } catch (NumberFormatException e) {
            return def;
        }
    }
}
