package com.towergame.server.world;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * One place heroes can be in: the shared camp, or a private climb of the tower.
 * The camp is shared by everyone (like a Diablo 2 town); each climb belongs to one hero
 * (later: one party). Climbs are not simulated on the server yet (phase 2: floors, monsters,
 * combat and loot move here); for now a hero in a climb is simply out of the camp.
 */
public final class Zone {
    public final String id;
    public final WalkMap map;    // null: the server doesn't check movement here (yet)
    public final boolean shared;
    final Map<Integer, Hero> heroes = new LinkedHashMap<>();

    Zone(String id, WalkMap map, boolean shared) {
        this.id = id;
        this.map = map;
        this.shared = shared;
    }

    public int population() {
        return heroes.size();
    }
}
