package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;

/**
 * What the map editor needs from the server: a preview of a floor (the map exactly as the
 * server builds it, with its monsters and chests), and "bake": a procedural floor turned into a
 * hand-made one, so it can be painted and edited from there.
 */
public final class FloorTools {
    private FloorTools() {}

    /** The map as a grid (a maze is drawn into one), the objects, monsters, chests and any problem. */
    public static JsonObject preview(int n, JsonObject json, long seed) {
        FloorDef def = new FloorDef(n, json);
        FloorSim sim = sim(def, seed);
        FloorPlan p = sim.plan;
        Terrain t = raster(p);
        JsonObject o = new JsonObject();
        o.addProperty("kind", def.kind);
        o.addProperty("w", p.width);
        o.addProperty("h", p.height);
        o.addProperty("ppm", t.ppm);
        o.addProperty("grid", t.encode());
        JsonArray ar = new JsonArray();
        for (FloorPlan.Area a : p.areas) {
            JsonArray e = new JsonArray();
            e.add(FloorSim.r2(a.x()));
            e.add(FloorSim.r2(a.z()));
            e.add(FloorSim.r2(a.r()));
            e.add(a.dist());
            e.add(a.wet() ? 1 : 0);
            ar.add(e);
        }
        o.add("areas", ar);
        double[] a = arrival(p);
        o.add("arrival", pair(a[0], a[1]));
        double[] s = stairs(p);
        o.add("stairs", pair(s[0], s[1]));
        JsonArray objects = new JsonArray();
        p.objects.forEach(objects::add);
        o.add("objects", objects);
        JsonArray mobs = new JsonArray();
        for (Monster m : sim.mobs.values()) {
            JsonArray e = new JsonArray();
            e.add(m.type.id);
            e.add(FloorSim.r2(m.x));
            e.add(FloorSim.r2(m.z));
            e.add(m.level);
            e.add(m == sim.guardian ? "boss" : m == sim.elite ? "elite" : m.champion);
            mobs.add(e);
        }
        o.add("mobs", mobs);
        JsonArray chests = new JsonArray();
        for (FloorSim.Drop d : sim.drops.values())
            if (d.type().equals("chest")) chests.add(pair(d.x(), d.z()));
        o.add("chests", chests);
        String problem = p.terrain != null ? FloorBook.problems(p) : null;
        if (problem != null) o.addProperty("problem", problem);
        return o;
    }

    /**
     * The floor as a hand-made map: this seed's ground, its landmarks and altar as objects, the
     * start, stairs and boss where they fell. Random packs stay random (the "spawns" settings).
     */
    public static JsonObject bake(int n, JsonObject json, long seed) {
        FloorDef def = new FloorDef(n, json);
        FloorSim sim = sim(def, seed);
        FloorPlan p = sim.plan;
        Terrain t = raster(p);
        JsonObject out = json.deepCopy();
        out.remove("seed");
        out.remove("variants");
        JsonObject map = new JsonObject();
        map.addProperty("kind", "painted");
        map.addProperty("w", (int) Math.ceil(p.width));
        map.addProperty("h", (int) Math.ceil(p.height));
        map.addProperty("ppm", (int) t.ppm);
        map.addProperty("grid", t.encode());
        out.add("map", map);
        out.add("landmarks", new JsonArray());
        JsonArray objects = new JsonArray();
        double[] a = arrival(p);
        objects.add(FloorPlan.obj("start", a[0], a[1]));
        double[] s = stairs(p);
        objects.add(FloorPlan.obj("stairs", s[0], s[1]));
        if (sim.guardian != null && !def.last)
            objects.add(FloorPlan.obj("boss", sim.guardian.homeX, sim.guardian.homeZ));
        for (JsonObject o : p.objects) {
            String type = FloorDef.str(o, "t", "");
            if (type.equals("start") || type.equals("stairs") || (type.equals("boss") && !def.last && sim.guardian != null)) continue;
            objects.add(o.deepCopy());
        }
        out.add("objects", objects);
        return out;
    }

    /**
     * `count` seeds of a generated floor that are checked (the boss and the stairs walkable from
     * the start), to be its fixed maps.
     */
    public static JsonArray goodSeeds(int n, JsonObject json, int count) {
        JsonObject base = json.deepCopy();
        base.remove("variants");
        base.remove("seed");
        FloorDef def = new FloorDef(n, base);
        if (def.kind.equals("painted")) throw new IllegalArgumentException("seeds need a generated map (maze or wilds) in the floor settings");
        JsonArray out = new JsonArray();
        java.util.Random pickSeeds = new java.util.Random();
        for (int tries = 0; out.size() < Math.clamp(count, 1, FloorDef.MAX_VARIANTS) && tries < 300; tries++) {
            long s = pickSeeds.nextInt(1_000_000_000);
            if (FloorBook.problems(FloorPlan.build(def, new Random(s))) == null) out.add(s);
        }
        if (out.isEmpty()) throw new IllegalArgumentException("no working map in 300 rolls: try wider paths or fewer islands");
        return out;
    }

    /** A monster of a climb, for the loot simulator. */
    public record CensusMob(String type, int level, boolean champion) {}

    /**
     * One climb of a floor, for the loot simulator: every monster at its level (champions marked), the chests,
     * and whether clearing it all brings the secret chest (not on the last floor). Summons are not counted.
     */
    public record Census(List<CensusMob> mobs, int chests, boolean secretChest, int itemLevel) {}

    public static Census census(FloorDef def, long seed) {
        FloorDef d = def.pick(new Random(seed));
        FloorSim s = sim(d, seed);
        List<CensusMob> mobs = new ArrayList<>();
        for (Monster m : s.mobs.values()) mobs.add(new CensusMob(m.type.id, m.level, !m.champion.isEmpty()));
        int chests = (int) s.drops.values().stream().filter(x -> x.type().equals("chest")).count();
        return new Census(mobs, chests, !d.last, d.itemLevel());
    }

    private static FloorSim sim(FloorDef def, long seed) {
        Zone zone = new Zone("editor", null, false);
        zone.floor = def.n;
        return new FloorSim(def, zone, seed);
    }

    /** The ground at 2 pixels a metre; a maze is drawn from its walls and trees. */
    static Terrain raster(FloorPlan p) {
        if (p.terrain != null) return p.terrain;
        int ppm = 2;
        Terrain t = new Terrain((int) Math.ceil(p.width * ppm), (int) Math.ceil(p.height * ppm), ppm);
        for (int y = 0; y < t.h; y++)
            for (int x = 0; x < t.w; x++)
                t.px[y * t.w + x] = p.map.navBlockedAt((x + 0.5) / ppm, (y + 0.5) / ppm) ? Terrain.FOREST : Terrain.GROUND;
        return t;
    }

    /** Where he comes up (on the floor, just off the stairs down). */
    private static double[] arrival(FloorPlan p) {
        if (p.arrival != null) return new double[] {p.arrival.x(), p.arrival.z()};
        FloorPlan.Area a = p.areas.get(p.start);
        return new double[] {a.x(), a.z()};
    }

    private static double[] stairs(FloorPlan p) {
        if (p.stairs != null) return new double[] {p.stairs.x(), p.stairs.z()};
        FloorPlan.Area a = p.areas.get(p.door);
        return new double[] {a.x(), a.z()};
    }

    private static JsonArray pair(double x, double z) {
        JsonArray a = new JsonArray();
        a.add(FloorSim.r2(x));
        a.add(FloorSim.r2(z));
        return a;
    }
}
