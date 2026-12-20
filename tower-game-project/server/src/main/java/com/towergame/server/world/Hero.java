package com.towergame.server.world;

import com.google.gson.JsonObject;
import com.towergame.server.game.HeroStats;
import com.towergame.server.net.Connection;

import java.util.HashMap;
import java.util.Map;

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
    /** When he last changed zone: steps sent before he knew are dropped quietly, not corrected. */
    public long zoneChangedMs;
    /** Where he stood in the zone he left (NaN: he came from nowhere, e.g. a login). */
    public double oldX = Double.NaN, oldZ = Double.NaN;

    /** His character: owned by the server, the client only asks for actions (World.onAct). */
    public com.towergame.server.game.Character ch = new com.towergame.server.game.Character();
    public HeroStats stats = HeroStats.NEW_HERO;
    /** The river trader's goods for him (rolled on the server each time he comes back to the camp). */
    public final java.util.List<JsonObject> stock = new java.util.ArrayList<>();
    /** The client needs the whole character ("char") / only gold, potions, xp, durability ("inv"). */
    public boolean charDirty, invDirty;
    /** The database copy is older than ch. */
    public boolean unsaved;
    public long invSentMs, savedMs;

    // ---- in a fight (floors the server runs, see FloorSim)
    public double hp = HeroStats.NEW_HERO.maxHp();
    public boolean dead;
    public boolean hasKey;
    /** This floor only: the altars' gifts (Altar Sussurrante: x1.5 damage; Altar de Sangue: +100% gold). */
    public double dmgBuff = 1.0, goldBonus;
    /** Venom and the like: id -> {seconds left, power}. poison/bleed power = damage per second. */
    final Map<String, double[]> effects = new HashMap<>();
    double nextAttack, nextSkill, nextPotion, regenAcc, hpSentAt = -1, hpSent = -1;

    public Hero(int id, long accountId, String name, Connection conn) {
        this.id = id;
        this.accountId = accountId;
        this.name = name;
        this.conn = conn;
        this.lastMoveMs = System.currentTimeMillis();
    }
}
