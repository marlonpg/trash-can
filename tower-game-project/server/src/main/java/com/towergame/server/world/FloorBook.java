package com.towergame.server.world;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.util.Log;

import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.Random;
import java.util.TreeMap;

/**
 * Every floor of the tower as data (FloorDef), as the server runs them now. Loaded from the
 * database ("floor/N" documents) at start and again whenever the map editor saves: new climbs
 * use the new version, climbs already going on keep the one they started with.
 * A floor missing from the database (or broken) uses its default from resources/floors.
 */
public final class FloorBook {
    /** The tower's height (Character.MAX_FLOOR, the client's gate). */
    public static final int FLOORS = 5;

    private final Map<Integer, FloorDef> defs;
    private static FloorBook defaults;

    private FloorBook(Map<Integer, FloorDef> defs) {
        this.defs = defs;
    }

    public boolean has(int n) {
        return defs.containsKey(n);
    }

    public FloorDef get(int n) {
        return defs.get(n);
    }

    public Map<Integer, FloorDef> all() {
        return defs;
    }

    /** The floors as shipped (resources/floors/floor-N.json). */
    public static synchronized FloorBook defaults() {
        if (defaults == null) {
            Map<Integer, FloorDef> m = new TreeMap<>();
            for (int n = 1; n <= FLOORS; n++) m.put(n, new FloorDef(n, defaultJson(n)));
            defaults = new FloorBook(m);
        }
        return defaults;
    }

    public static JsonObject defaultJson(int n) {
        try (InputStream in = FloorBook.class.getResourceAsStream("/floors/floor-" + n + ".json")) {
            if (in == null) throw new IllegalStateException("no default for floor " + n);
            return JsonParser.parseString(new String(in.readAllBytes(), StandardCharsets.UTF_8)).getAsJsonObject();
        } catch (IOException e) {
            throw new IllegalStateException(e);
        }
    }

    /** From the database documents (name "floor/N" -> JSON); the defaults fill the gaps. */
    public static FloorBook from(Map<String, String> docs) {
        Map<Integer, FloorDef> m = new TreeMap<>();
        for (int n = 1; n <= FLOORS; n++) {
            String body = docs.get(docName(n));
            FloorDef def = null;
            if (body != null) {
                try {
                    def = check(n, JsonParser.parseString(body).getAsJsonObject());
                } catch (RuntimeException e) {
                    Log.error("floors", "floor " + n + " in the database is broken, using the default: " + e.getMessage());
                }
            }
            m.put(n, def != null ? def : defaults().get(n));
        }
        return new FloorBook(m);
    }

    public static String docName(int n) {
        return "floor/" + n;
    }

    /**
     * Parses a floor and builds its map a few times (procedural maps: different seeds), so a
     * broken floor is refused before players ever climb it. Throws with the reason.
     */
    public static FloorDef check(int n, JsonObject json) {
        if (n < 1 || n > FLOORS) throw new IllegalArgumentException("floors are 1.." + FLOORS);
        FloorDef def = new FloorDef(n, json);
        int tries = def.kind.equals("painted") ? 1 : 3;
        for (int i = 0; i < tries; i++) {
            FloorPlan p = FloorPlan.build(def, new Random(1000 + i));
            String problem = problems(p);
            if (problem != null) throw new IllegalArgumentException(problem);
        }
        return def;
    }

    /** Can the hero walk from where he arrives to the boss and to the stairs? (null = fine) */
    static String problems(FloorPlan p) {
        if (p.terrain == null) return null;
        double[] a = p.arrivalPoint();
        int[] walk = p.walkDistance(a[0], a[1]);
        JsonObject boss = p.def.find("boss");
        double[] keyAt = boss != null ? new double[] {FloorDef.num(boss, "x", 0), FloorDef.num(boss, "z", 0)}
                : new double[] {p.areas.get(p.key).x(), p.areas.get(p.key).z()};
        if (!reach(p, walk, keyAt[0], keyAt[1])) return "the boss can't be reached from the start (forest in the way?)";
        if (!reach(p, walk, p.stairs.x() + p.stairs.fx() * 1.5, p.stairs.z() + p.stairs.fz() * 1.5))
            return "the stairs can't be reached from the start";
        if (p.map.blocked(a[0], a[1], WalkMap.HERO_RADIUS, 0.05)) return "the start is inside the forest";
        return null;
    }

    private static boolean reach(FloorPlan p, int[] walk, double x, double z) {
        // any walkable pixel within 2 m that the start reaches
        Terrain t = p.terrain;
        int cx = (int) (x * t.ppm), cy = (int) (z * t.ppm), r = (int) (2 * t.ppm);
        for (int y = cy - r; y <= cy + r; y++)
            for (int xx = cx - r; xx <= cx + r; xx++)
                if (xx >= 0 && y >= 0 && xx < t.w && y < t.h && walk[y * t.w + xx] >= 0) return true;
        return false;
    }

    /** For the log at start. */
    public String summary() {
        StringBuilder sb = new StringBuilder();
        for (var e : defs.entrySet())
            sb.append(sb.isEmpty() ? "" : ", ").append(e.getKey()).append(" ").append(e.getValue().name).append(" (").append(e.getValue().kind).append(")");
        return sb.toString();
    }

    public static JsonObject copy(JsonObject o) {
        return o.deepCopy();
    }
}
