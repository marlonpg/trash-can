package com.towergame.server.world;

import com.google.gson.JsonObject;
import com.towergame.server.net.Connection;

/** A logged-in player's hero. Only touched on the game loop thread. */
public final class Hero {
    /** Same as Player.SPEED in player.gd (m/s). */
    public static final double SPEED = 6.0;

    public final int id;            // session id, what other clients see
    public final long accountId;
    public final String name;
    public final Connection conn;

    public Zone zone;
    public double x, z;
    public double fx = 0, fz = 1;   // facing on the ground
    public boolean moving;
    public int level = 1;
    public JsonObject worn = new JsonObject();  // slot -> item, exactly as the game saves it
    public int lookVersion = 0;     // bumped when level or gear change, so others redraw him

    /** Movement check: metres he may still cover, refilled with time (see World.onMove). */
    public double moveBudget = 2.0;
    public long lastMoveMs;
    public long lastCorrectionMs;

    public Hero(int id, long accountId, String name, Connection conn) {
        this.id = id;
        this.accountId = accountId;
        this.name = name;
        this.conn = conn;
        this.lastMoveMs = System.currentTimeMillis();
    }
}
