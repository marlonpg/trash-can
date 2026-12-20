package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.Collections;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * A floor's map, built from its FloorDef (a new one on every climb for procedural maps): the
 * ground, the colliders (what blocks, the same on the phone and here), the AREAS where things
 * spawn (maze cells or clearings, with their depth from the start), the start and the stairs,
 * and the objects placed on it (props, lights, story texts, chests, packs, the altar...).
 *
 * Two kinds for the client: "maze" (floor 1: walls grown over with forest, see Maze) and
 * "mask" (wilds and hand-made maps: a Terrain grid; the forest is everything not walkable).
 */
public final class FloorPlan {
    /** A place on the floor: centre, free radius, depth from the start (hops), flooded. */
    public record Area(double x, double z, double r, int dist, boolean wet) {}

    /** A doorway in the forest edge: where it stands and the way it looks (into the floor). */
    public record Spot(double x, double z, double fx, double fz) {}

    /** forest.gd: the blocking ring sits this far outside the walkable ground; collider radius and spacing. */
    static final double EDGE_IN = 0.55, EDGE_OUT = 1.15, COLLIDER_R = 0.75, COLLIDER_GAP = 0.6;
    /** Collider kinds (besides Maze's): the forest edge of a mask map (no dressing), a totem. */
    public static final int EDGE = 5, TOTEM = 6;
    /** main.gd ARRIVAL_STEP: the hero stands on the steps, in front of the doorway. */
    static final double ARRIVAL_STEP = 2.4;

    final FloorDef def;
    final String kind;
    final double width, height;
    Maze maze;
    Terrain terrain;
    final List<Maze.Blob> blobs = new ArrayList<>();
    final List<Area> areas = new ArrayList<>();
    int start, key, door;
    Spot arrival, stairs;
    /** Placed things (see FloorDef objects), generated ones included (landmarks, the altar). */
    final List<JsonObject> objects = new ArrayList<>();
    FloorMap map;

    private FloorPlan(FloorDef def, String kind, double width, double height) {
        this.def = def;
        this.kind = kind;
        this.width = width;
        this.height = height;
    }

    public static FloorPlan build(FloorDef def, Random rng) {
        return switch (def.kind) {
            case "maze" -> maze(def, rng);
            case "wilds" -> wilds(def, rng);
            default -> painted(def, rng);
        };
    }

    // ------------------------------------------------------------------ maze (floor 1)

    private static FloorPlan maze(FloorDef def, Random rng) {
        int cols = FloorDef.clamp((int) FloorDef.num(def.map, "cols", 7), 3, 20);
        int rows = FloorDef.clamp((int) FloorDef.num(def.map, "rows", 7), 3, 20);
        Maze m = Maze.generate(cols, rows, FloorDef.num(def.map, "braid", 0.1), rng);
        FloorPlan p = new FloorPlan(def, "maze", m.width(), m.height());
        p.maze = m;
        p.blobs.addAll(m.blobs);
        List<Maze.Cell> cells = m.cells();
        for (Maze.Cell c : cells) p.areas.add(new Area(c.x(), c.z(), Maze.CELL * 0.5, m.distFromStart.getOrDefault(c, 0), false));
        p.start = cells.indexOf(m.start);
        p.key = cells.indexOf(m.key);
        p.door = cells.indexOf(m.door);
        p.map = new FloorMap(p.width, p.height, p.blobs, null);
        if (def.altar) p.placeAltar(rng);
        return p;
    }

    // ------------------------------------------------------------------ wilds (floors 2-4)

    private static FloorPlan wilds(FloorDef def, Random rng) {
        WildsGen g = WildsGen.generate(def.map, rng);
        Terrain t = g.terrain;
        FloorPlan p = new FloorPlan(def, "mask", t.width(), t.height());
        p.terrain = t;
        // flooded clearings: a fixed share of them (at least 5), never the start or the stairs
        double wet = FloorDef.num(def.map, "water", 0.0);
        boolean[] flooded = new boolean[g.glades.size()];
        if (wet > 0) {
            List<Integer> pool = new ArrayList<>();
            for (int i = 0; i < g.glades.size(); i++) if (i != g.start && i != g.door) pool.add(i);
            Collections.shuffle(pool, rng);
            for (int i = 0; i < Math.min(pool.size(), Math.max(5, (int) Math.round(pool.size() * wet))); i++) flooded[pool.get(i)] = true;
        }
        for (int i = 0; i < g.glades.size(); i++) {
            WildsGen.Glade gl = g.glades.get(i);
            p.areas.add(new Area(gl.x(), gl.z(), gl.r(), g.dist.getOrDefault(i, 0), flooded[i]));
        }
        p.start = g.start;
        p.key = g.key;
        p.door = g.door;
        // beaten-earth trails through the clearings and along the paths (forest.gd _paint_wild_trails)
        for (WildsGen.Glade gl : g.glades) {
            double a = rng.nextDouble() * Math.PI * 2, off = gl.r() * 0.2;
            t.disc(gl.x() + Math.cos(a) * off, gl.z() + Math.sin(a) * off, gl.r() * WildsGen.range(rng, 0.35, 0.55), Terrain.TRAIL, Terrain.GROUND);
        }
        for (int i = 0; i < g.paths.size(); i++) {
            double[] pts = g.paths.get(i);
            double w = g.widths.get(i) * 0.6;
            for (int k = 0; k < pts.length / 2; k++)
                t.disc(pts[k * 2], pts[k * 2 + 1], w * (0.8 + 0.4 * Math.sin(k * 1.3)), Terrain.TRAIL, Terrain.GROUND);
        }
        // ponds (forest.gd _paint_wild_water): only on walkable ground, it never moves the forest
        for (int i = 0; i < g.glades.size(); i++) {
            if (!flooded[i]) continue;
            WildsGen.Glade gl = g.glades.get(i);
            p.pond(gl.x(), gl.z(), gl.r() * 0.75);
            for (int k = 0; k < 4; k++) {
                double a = rng.nextDouble() * Math.PI * 2, off = gl.r() * WildsGen.range(rng, 0.3, 0.7);
                p.pond(gl.x() + Math.cos(a) * off, gl.z() + Math.sin(a) * off, gl.r() * WildsGen.range(rng, 0.35, 0.6));
            }
        }
        p.edgeColliders(rng);
        // large glades get a giant tree or a boulder pile, off-centre (forest.gd build_wilds)
        for (int i = 0; i < g.glades.size(); i++) {
            WildsGen.Glade gl = g.glades.get(i);
            if (gl.r() >= 5.0 && !flooded[i] && i != g.start && i != g.key && i != g.door && rng.nextDouble() < 0.6) {
                double a = rng.nextDouble() * Math.PI * 2;
                boolean big = rng.nextDouble() < 0.65;
                p.blobs.add(new Maze.Blob(gl.x() + Math.cos(a) * gl.r() * 0.5, gl.z() + Math.sin(a) * gl.r() * 0.5,
                        big ? 1.35 : 0.95, big ? Maze.ISLAND_BIG : Maze.ISLAND_SMALL));
            }
        }
        p.finishMask(rng, null, null);
        p.placeLandmarks(rng);
        if (def.altar) p.placeAltar(rng);
        return p;
    }

    private void pond(double x, double z, double r) {
        terrain.disc(x, z, r, Terrain.WATER, Terrain.GROUND);
        terrain.disc(x, z, r, Terrain.WATER, Terrain.TRAIL);
    }

    // ------------------------------------------------------------------ hand-made maps

    private static FloorPlan painted(FloorDef def, Random rng) {
        double ppm = FloorDef.num(def.map, "ppm", 2.0);
        if (ppm != 1.0 && ppm != 2.0) throw new IllegalArgumentException("ppm must be 1 or 2");
        int w = (int) FloorDef.num(def.map, "w", 0), h = (int) FloorDef.num(def.map, "h", 0);
        if (w < 16 || h < 16 || w > 200 || h > 200) throw new IllegalArgumentException("map size must be 16..200 m");
        Terrain t = Terrain.decode(FloorDef.str(def.map, "grid", ""), (int) (w * ppm), (int) (h * ppm), ppm);
        t.closeBorder(2);
        FloorPlan p = new FloorPlan(def, "mask", w, h);
        p.terrain = t;
        for (JsonObject o : def.objects) p.objects.add(o.deepCopy());
        p.edgeColliders(rng);
        for (JsonObject o : def.objects)
            if (FloorDef.str(o, "t", "").equals("totem")) p.blobs.add(new Maze.Blob(FloorDef.num(o, "x", 0), FloorDef.num(o, "z", 0), 0.85, TOTEM));
        JsonObject s = def.find("start"), d = def.find("stairs"), b = def.find("boss");
        double[] startAt = {FloorDef.num(s, "x", 0), FloorDef.num(s, "z", 0)};
        double[] doorAt = {FloorDef.num(d, "x", 0), FloorDef.num(d, "z", 0)};
        double[] keyAt = b != null ? new double[] {FloorDef.num(b, "x", 0), FloorDef.num(b, "z", 0)} : doorAt;
        p.autoAreas(startAt);
        p.start = p.nearestArea(startAt[0], startAt[1]);
        p.key = p.nearestArea(keyAt[0], keyAt[1]);
        p.door = p.nearestArea(doorAt[0], doorAt[1]);
        p.finishMask(rng, startAt, doorAt);
        if (def.altar && def.find("altar") == null) p.placeAltar(rng);
        return p;
    }

    /**
     * Areas of a hand-made map (for random packs, his remains, the secret chest): open spots
     * about every 6 m, with their walking distance from the start (in 6 m "hops").
     */
    private void autoAreas(double[] startAt) {
        float[] clear = terrain.distance(false);
        int[] walk = walkDistance(startAt[0], startAt[1]);
        double step = 6.0;
        for (double z = step * 0.5; z < height; z += step)
            for (double x = step * 0.5; x < width; x += step) {
                // the most open pixel of this 6 m square
                int best = -1;
                float bestC = 0;
                for (int y = (int) ((z - step / 2) * terrain.ppm); y < (int) ((z + step / 2) * terrain.ppm); y++)
                    for (int xx = (int) ((x - step / 2) * terrain.ppm); xx < (int) ((x + step / 2) * terrain.ppm); xx++) {
                        if (xx < 0 || y < 0 || xx >= terrain.w || y >= terrain.h) continue;
                        int i = y * terrain.w + xx;
                        if (clear[i] > bestC && walk[i] >= 0) {
                            bestC = clear[i];
                            best = i;
                        }
                    }
                if (best < 0 || bestC < 1.5) continue;
                double ax = (best % terrain.w + 0.5) / terrain.ppm, az = (best / terrain.w + 0.5) / terrain.ppm;
                boolean wet = terrain.px[best] == Terrain.WATER;
                areas.add(new Area(ax, az, Math.min(4.0, bestC - 0.5), (int) Math.round(walk[best] / terrain.ppm / step), wet));
            }
        if (areas.isEmpty()) areas.add(new Area(startAt[0], startAt[1], 2.0, 0, false));
    }

    /** Pixels walked from a point (-1 = can't get there), over walkable ground. */
    int[] walkDistance(double x, double z) {
        int[] d = new int[terrain.w * terrain.h];
        java.util.Arrays.fill(d, -1);
        int sx = (int) (x * terrain.ppm), sy = (int) (z * terrain.ppm);
        if (sx < 0 || sy < 0 || sx >= terrain.w || sy >= terrain.h) return d;
        ArrayDeque<Integer> q = new ArrayDeque<>();
        d[sy * terrain.w + sx] = 0;
        q.add(sy * terrain.w + sx);
        while (!q.isEmpty()) {
            int i = q.poll();
            int px = i % terrain.w, py = i / terrain.w;
            int[][] steps = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
            for (int[] s : steps) {
                int nx = px + s[0], ny = py + s[1];
                if (nx < 0 || ny < 0 || nx >= terrain.w || ny >= terrain.h) continue;
                int j = ny * terrain.w + nx;
                if (d[j] < 0 && Terrain.walkable(terrain.px[j])) {
                    d[j] = d[i] + 1;
                    q.add(j);
                }
            }
        }
        return d;
    }

    int nearestArea(double x, double z) {
        int best = 0;
        for (int i = 1; i < areas.size(); i++)
            if (Math.hypot(areas.get(i).x() - x, areas.get(i).z() - z) < Math.hypot(areas.get(best).x() - x, areas.get(best).z() - z)) best = i;
        return best;
    }

    // ------------------------------------------------------------------ mask maps: colliders, stairs

    /** The forest edge (forest.gd build_wilds): colliders on a thin ring just outside the walkable ground. */
    private void edgeColliders(Random rng) {
        float[] f = terrain.distance(true);
        List<int[]> ring = new ArrayList<>();
        for (int i = 0; i < f.length; i++)
            if (f[i] >= EDGE_IN && f[i] <= EDGE_OUT) ring.add(new int[] {i % terrain.w, i / terrain.w});
        Collections.shuffle(ring, rng);
        // greedy thinning: every ring point ends up within COLLIDER_GAP of a collider
        Map<Long, List<double[]>> grid = new HashMap<>();
        for (int[] r : ring) {
            double x = (r[0] + 0.5) / terrain.ppm, z = (r[1] + 0.5) / terrain.ppm;
            long kx = (long) Math.floor(x / COLLIDER_GAP), kz = (long) Math.floor(z / COLLIDER_GAP);
            boolean ok = true;
            for (long dx = -1; dx <= 1 && ok; dx++)
                for (long dz = -1; dz <= 1 && ok; dz++)
                    for (double[] q : grid.getOrDefault(((kx + dx) << 32) ^ ((kz + dz) & 0xffffffffL), List.of()))
                        if (Math.hypot(q[0] - x, q[1] - z) < COLLIDER_GAP) {
                            ok = false;
                            break;
                        }
            if (!ok) continue;
            grid.computeIfAbsent((kx << 32) ^ (kz & 0xffffffffL), k -> new ArrayList<>()).add(new double[] {x, z});
            blobs.add(new Maze.Blob(x, z, COLLIDER_R, EDGE));
        }
    }

    /** Builds the collision map and sets the stairs into the forest edge (start and the way up). */
    private void finishMask(Random rng, double[] startAt, double[] doorAt) {
        map = new FloorMap(width, height, blobs, terrain);
        double[] sa = startAt != null ? startAt : new double[] {areas.get(start).x(), areas.get(start).z()};
        double[] da = doorAt != null ? doorAt : new double[] {areas.get(door).x(), areas.get(door).z()};
        Spot a = map.edgeSpot(sa[0], sa[1]);
        arrival = new Spot(a.x(), a.z(), a.fx(), a.fz());
        stairs = map.edgeSpot(da[0], da[1]);
    }

    /** Where the hero arrives: on the steps of the stairs he came up by. */
    /**
     * Where the hero can really walk from (x, z): a 0.25 m grid of the spots his body (with the
     * forest edge colliders, islands and totems) fits in, flooded from there.
     */
    boolean[] heroReach(double x, double z) {
        int w = (int) Math.ceil(width / REACH_STEP), h = (int) Math.ceil(height / REACH_STEP);
        byte[] state = new byte[w * h];  // 0 not looked at, 1 he stands here, 2 blocked
        boolean[] reach = new boolean[w * h];
        int sx = Math.clamp((int) (x / REACH_STEP), 0, w - 1), sz = Math.clamp((int) (z / REACH_STEP), 0, h - 1);
        ArrayDeque<Integer> q = new ArrayDeque<>();
        state[sz * w + sx] = 1;
        reach[sz * w + sx] = true;
        q.add(sz * w + sx);
        int[][] steps = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
        while (!q.isEmpty()) {
            int i = q.poll();
            for (int[] s : steps) {
                int nx = i % w + s[0], nz = i / w + s[1];
                if (nx < 0 || nz < 0 || nx >= w || nz >= h) continue;
                int j = nz * w + nx;
                if (state[j] != 0) continue;
                double cx = (nx + 0.5) * REACH_STEP, cz = (nz + 0.5) * REACH_STEP;
                if (map.blocked(cx, cz, WalkMap.HERO_RADIUS, 0.0) || !Terrain.walkable(terrain.atWorld(cx, cz))) {
                    state[j] = 2;
                } else {
                    state[j] = 1;
                    reach[j] = true;
                    q.add(j);
                }
            }
        }
        return reach;
    }

    /** Any cell he can stand in within `r` of (x, z)? */
    boolean reaches(boolean[] reach, double x, double z, double r) {
        int w = (int) Math.ceil(width / REACH_STEP), h = (int) Math.ceil(height / REACH_STEP);
        for (int cz = (int) ((z - r) / REACH_STEP); cz <= (int) ((z + r) / REACH_STEP); cz++)
            for (int cx = (int) ((x - r) / REACH_STEP); cx <= (int) ((x + r) / REACH_STEP); cx++)
                if (cx >= 0 && cz >= 0 && cx < w && cz < h && reach[cz * w + cx]
                        && Math.hypot((cx + 0.5) * REACH_STEP - x, (cz + 0.5) * REACH_STEP - z) <= r) return true;
        return false;
    }

    static final double REACH_STEP = 0.25;

    double[] arrivalPoint() {
        if (arrival == null) return new double[] {areas.get(start).x(), areas.get(start).z()};
        double[] p = map.freeSpot(arrival.x() + arrival.fx() * ARRIVAL_STEP, arrival.z() + arrival.fz() * ARRIVAL_STEP, 0.4);
        return p;
    }

    // ------------------------------------------------------------------ generated objects

    /** main.gd _pick_landmarks / _build_landmarks: set pieces in roomy clearings, each with guards and a chest. */
    private void placeLandmarks(Random rng) {
        List<Integer> used = new ArrayList<>(List.of(start, key, door));
        List<Area> placed = new ArrayList<>();
        for (JsonObject d : def.landmarks) {
            boolean wet = FloorDef.bool(d, "wet");
            int best = -1;
            double bestScore = -Double.MAX_VALUE;
            for (int i = 0; i < areas.size(); i++) {
                Area a = areas.get(i);
                if (used.contains(i) || a.dist() < 2 || a.wet() != wet) continue;
                if (!wet && !map.clearOfBlobs(a.x(), a.z(), 2.6)) continue;
                double score = a.r() + rng.nextDouble() * 1.5;
                for (Area l : placed) if (Math.hypot(l.x() - a.x(), l.z() - a.z()) < 12.0) score -= 6.0;
                if (score > bestScore) {
                    bestScore = score;
                    best = i;
                }
            }
            if (best < 0) continue;
            used.add(best);
            Area a = areas.get(best);
            placed.add(a);
            objects.addAll(landmarkObjects(d, a.x(), a.z(), Math.min(2.2, a.r() * 0.6), def.lvlMax));
        }
    }

    /** A landmark as plain objects: its props (turned to face the camera), light, story, chest and guards. */
    static List<JsonObject> landmarkObjects(JsonObject d, double x, double z, double guardRing, int level) {
        List<JsonObject> out = new ArrayList<>();
        double turn = Math.toRadians(45);  // FX.CAM_YAW: set pieces face the camera
        JsonArray props = FloorDef.arr(d, "props");
        if (props != null)
            for (var e : props) {
                JsonArray pr = e.getAsJsonArray();
                double ox = pr.get(1).getAsDouble(), oz = pr.get(2).getAsDouble();
                // Vector2.rotated(-turn)
                double rx = ox * Math.cos(-turn) - oz * Math.sin(-turn), rz = ox * Math.sin(-turn) + oz * Math.cos(-turn);
                JsonObject o = obj("prop", x + rx, z + rz);
                o.addProperty("id", pr.get(0).getAsString());
                o.addProperty("s", pr.size() > 3 ? pr.get(3).getAsDouble() : 1.0);
                o.addProperty("rot", 45);
                out.add(o);
            }
        JsonObject light = obj("light", x, z);
        if (d.has("light")) light.add("color", d.get("light"));
        light.addProperty("range", 7.0);
        light.addProperty("energy", 1.3);
        out.add(light);
        JsonObject text = obj("text", x, z);
        text.addProperty("text", FloorDef.str(d, "text", ""));
        text.addProperty("r", Math.max(2.5, guardRing / 0.6));
        out.add(text);
        out.add(obj("chest", x + 0.6, z + 0.6));
        JsonArray guards = FloorDef.arr(d, "guards");
        if (guards != null && guards.size() >= 2) {
            JsonObject pack = obj("pack", x, z);
            pack.addProperty("mob", guards.get(0).getAsString());
            pack.addProperty("n", guards.get(1).getAsInt());
            pack.addProperty("lvl", level);
            pack.addProperty("lead", true);  // one of them is always a champion
            pack.addProperty("r", guardRing);
            pack.addProperty("ring", true);
            out.add(pack);
        }
        return out;
    }

    /** One mysterious altar, away from the start, key and stairs (main.gd _build_altar). */
    private void placeAltar(Random rng) {
        List<Area> options = new ArrayList<>();
        for (int i = 0; i < areas.size(); i++) {
            if (i == start || i == key || i == door) continue;
            Area a = areas.get(i);
            boolean taken = false;
            for (JsonObject o : objects)
                if (Math.hypot(FloorDef.num(o, "x", 0) - a.x(), FloorDef.num(o, "z", 0) - a.z()) < 3.0) taken = true;
            if (!taken) options.add(a);
        }
        if (options.isEmpty()) return;
        Area a = options.get(rng.nextInt(options.size()));
        double[] p = map.freeSpot(a.x() + 1.2, a.z() + 1.2, 1.2);
        objects.add(obj("altar", p[0], p[1]));
    }

    static JsonObject obj(String type, double x, double z) {
        JsonObject o = new JsonObject();
        o.addProperty("t", type);
        o.addProperty("x", FloorSim.r2(x));
        o.addProperty("z", FloorSim.r2(z));
        return o;
    }

    // ------------------------------------------------------------------ for the client

    /** The map part of the "floor" message (FloorSim.layout adds monsters, loot and the hero). */
    JsonObject toJson() {
        JsonObject o = new JsonObject();
        o.addProperty("kind", kind);
        if (maze != null) {
            o.addProperty("cols", maze.cols);
            o.addProperty("rows", maze.rows);
            JsonArray v = new JsonArray(), hz = new JsonArray();
            maze.wallRows(true).forEach(v::add);
            maze.wallRows(false).forEach(hz::add);
            o.add("v", v);
            o.add("h", hz);
            o.add("start", cell(maze.start));
            o.add("key", cell(maze.key));
            o.add("door", cell(maze.door));
            JsonArray bl = new JsonArray();
            for (Maze.Blob b : maze.blobs) {
                JsonArray a = new JsonArray();
                a.add(FloorSim.r2(b.x()));
                a.add(FloorSim.r2(b.z()));
                a.add(FloorSim.r2(b.r()));
                a.add(b.kind());
                bl.add(a);
            }
            o.add("blobs", bl);
        } else {
            o.addProperty("w", width);
            o.addProperty("h", height);
            o.addProperty("ppm", terrain.ppm);
            o.addProperty("grid", terrain.encode());
            // colliders: flat [x, z, r, kind, ...] in centimetres (they are many)
            JsonArray col = new JsonArray();
            for (Maze.Blob b : blobs) {
                col.add(Math.round(b.x() * 100));
                col.add(Math.round(b.z() * 100));
                col.add(Math.round(b.r() * 100));
                col.add(b.kind());
            }
            o.add("col", col);
            o.add("arrival", spot(arrival));
            o.add("stairs", spot(stairs));
        }
        JsonArray ar = new JsonArray();
        for (Area a : areas) {
            JsonArray e = new JsonArray();
            e.add(FloorSim.r2(a.x()));
            e.add(FloorSim.r2(a.z()));
            e.add(FloorSim.r2(a.r()));
            e.add(a.dist());
            e.add(a.wet() ? 1 : 0);
            ar.add(e);
        }
        o.add("areas", ar);
        o.addProperty("start_area", start);
        o.addProperty("key_area", key);
        o.addProperty("door_area", door);
        JsonArray ob = new JsonArray();
        for (JsonObject x : objects) {
            String t = FloorDef.str(x, "t", "");
            // what the client draws; monsters and chests come as monsters and loot
            if (List.of("prop", "light", "text", "totem", "altar").contains(t)) ob.add(x);
        }
        o.add("objects", ob);
        return o;
    }

    private static JsonArray spot(Spot s) {
        JsonArray a = new JsonArray();
        a.add(FloorSim.r2(s.x()));
        a.add(FloorSim.r2(s.z()));
        a.add(FloorSim.r2(s.fx()));
        a.add(FloorSim.r2(s.fz()));
        return a;
    }

    private static JsonArray cell(Maze.Cell c) {
        JsonArray a = new JsonArray();
        a.add(c.c());
        a.add(c.r());
        return a;
    }
}
