package com.towergame.server.world;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * One place heroes can be in: the shared camp, or a private climb of the tower.
 * The camp is shared by everyone (like a Diablo 2 town); each climb belongs to one hero
 * (later: one party). Floors the server runs (FloorSim.SPECS) have a `sim`: the maze, its
 * monsters and the fight; the others still run on the phone (moving over floor by floor).
 */
public final class Zone {
    public final String id;
    public final WalkMap map;    // null: the server doesn't check movement here (yet)
    public final boolean shared;
    final Map<Integer, Hero> heroes = new LinkedHashMap<>();
    /** Tower floor number (0 = the camp) and its simulation (null = not run by the server). */
    int floor;
    FloorSim sim;

    Zone(String id, WalkMap map, boolean shared) {
        this.id = id;
        this.map = map;
        this.shared = shared;
    }

    public int population() {
        return heroes.size();
    }
}
