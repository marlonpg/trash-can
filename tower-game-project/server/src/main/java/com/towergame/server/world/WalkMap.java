package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;

import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

/**
 * Where a hero may stand, seen from above (x, z in metres, like Godot's ground plane).
 * Built from the colliders the Godot game itself uses: tools/export_walk_map.gd writes
 * maps/<zone>.json (circles for rocks, NPCs and the fire; oriented boxes for the gate and
 * the anvil; a bound radius for the cave wall).
 */
public final class WalkMap {
    /** Same as the hero's capsule radius in player.gd. */
    public static final double HERO_RADIUS = 0.45;

    record Circle(double x, double z, double r) {}

    /** Box centre, half sizes along its own axes, and those axes (unit vectors on the ground). */
    record Box(double x, double z, double hx, double hz, double ax, double az, double bx, double bz) {}

    private final List<Circle> circles = new ArrayList<>();
    private final List<Box> boxes = new ArrayList<>();
    private final double boundRadius;
    public final double spawnX;
    public final double spawnZ;

    private WalkMap(double boundRadius, double spawnX, double spawnZ) {
        this.boundRadius = boundRadius;
        this.spawnX = spawnX;
        this.spawnZ = spawnZ;
    }

    public static WalkMap load(String resource) throws IOException {
        try (InputStream in = WalkMap.class.getResourceAsStream(resource)) {
            if (in == null) throw new IOException("missing resource " + resource);
            return parse(JsonParser.parseReader(new InputStreamReader(in, StandardCharsets.UTF_8)).getAsJsonObject());
        }
    }

    public static WalkMap parse(JsonObject o) {
        JsonArray spawn = o.getAsJsonArray("spawn");
        WalkMap m = new WalkMap(o.get("bound_radius").getAsDouble(), spawn.get(0).getAsDouble(), spawn.get(1).getAsDouble());
        for (JsonElement e : o.getAsJsonArray("circles")) {
            JsonArray a = e.getAsJsonArray();
            m.circles.add(new Circle(a.get(0).getAsDouble(), a.get(1).getAsDouble(), a.get(2).getAsDouble()));
        }
        for (JsonElement e : o.getAsJsonArray("boxes")) {
            JsonArray a = e.getAsJsonArray();
            m.boxes.add(new Box(a.get(0).getAsDouble(), a.get(1).getAsDouble(), a.get(2).getAsDouble(),
                    a.get(3).getAsDouble(), a.get(4).getAsDouble(), a.get(5).getAsDouble(),
                    a.get(6).getAsDouble(), a.get(7).getAsDouble()));
        }
        return m;
    }

    public int shapeCount() {
        return circles.size() + boxes.size();
    }

    /**
     * True when a hero centred at (x, z) overlaps a collider by more than `tolerance` metres or is
     * outside the bound. The client moves with Godot's physics; small differences are allowed.
     */
    public boolean blocked(double x, double z, double tolerance) {
        if (Math.hypot(x, z) > boundRadius + tolerance) return true;
        double r = HERO_RADIUS - tolerance;
        for (Circle c : circles) {
            double d = Math.hypot(x - c.x, z - c.z);
            if (d < c.r + r) return true;
        }
        for (Box b : boxes) {
            double dx = x - b.x, dz = z - b.z;
            double u = dx * b.ax + dz * b.az;   // along the box's first axis
            double v = dx * b.bx + dz * b.bz;   // along its second axis
            double cu = Math.max(-b.hx, Math.min(b.hx, u));
            double cv = Math.max(-b.hz, Math.min(b.hz, v));
            if (Math.hypot(u - cu, v - cv) < r) return true;
        }
        return false;
    }

    /** A free spot near (x, z): tries rings around it. Used to place heroes arriving together. */
    public double[] freeSpotNear(double x, double z, int salt) {
        for (int ring = 0; ring < 6; ring++) {
            for (int k = 0; k < 8; k++) {
                double a = (k + salt * 0.37) * Math.PI / 4;
                double px = x + Math.cos(a) * ring * 0.9;
                double pz = z + Math.sin(a) * ring * 0.9;
                if (!blocked(px, pz, 0.0)) return new double[] {px, pz};
            }
        }
        return new double[] {x, z};
    }
}
