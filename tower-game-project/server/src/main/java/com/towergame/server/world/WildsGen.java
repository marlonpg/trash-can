package com.towergame.server.world;

import com.google.gson.JsonObject;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.Random;

/**
 * Open-forest floors (Path of Exile / Diablo 2 outdoor style): port of scripts/wilds_generator.gd.
 * CLEARINGS of different sizes scattered over the map, joined by WANDERING PATHS (a spanning tree
 * plus a few loops); long paths get a small clearing half-way so packs have somewhere to wait.
 * Start near a corner, key (boss) at the far end, stairs deep in and away from the key.
 */
final class WildsGen {
    static final double PPM = 2.0, MARGIN = 7.0;

    /** A clearing: centre, radius. */
    record Glade(double x, double z, double r) {}

    final List<Glade> glades = new ArrayList<>();
    /** wilds_generator.gd MIN_PATH: the narrowest a path gets (half width, m). */
    static final double MIN_PATH = 1.1;

    /** Path centre lines (x, z pairs) and their half widths. */
    final List<double[]> paths = new ArrayList<>();
    final List<Double> widths = new ArrayList<>();
    final Map<Integer, List<Integer>> adj = new HashMap<>();
    int start, key, door;
    Map<Integer, Integer> dist;
    Terrain terrain;

    static WildsGen generate(JsonObject params, Random rng) {
        WildsGen g = new WildsGen();
        g.run(params, rng);
        return g;
    }

    private void run(JsonObject p, Random rng) {
        double[] size = FloorDef.pair(p, "size", 64, 64);
        size[0] = Math.max(30, Math.min(160, size[0]));
        size[1] = Math.max(30, Math.min(160, size[1]));
        int want = FloorDef.clamp((int) FloorDef.num(p, "glades", 12), 3, 60);
        double[] rr = FloorDef.pair(p, "glade_radius", 3.5, 6.0);
        double[] pw = FloorDef.pair(p, "path_width", 1.3, 1.9);
        double loops = FloorDef.num(p, "loops", 0.2);

        // 1. clearings, spread out (rejection sampling)
        List<double[]> pos = new ArrayList<>();
        List<Double> rad = new ArrayList<>();
        int tries = 0;
        while (pos.size() < want && tries < 4000) {
            tries++;
            double r = range(rng, rr[0], rr[1]);
            double x = range(rng, MARGIN + r, size[0] - MARGIN - r), z = range(rng, MARGIN + r, size[1] - MARGIN - r);
            boolean ok = true;
            for (int i = 0; i < pos.size(); i++)
                if (Math.hypot(x - pos.get(i)[0], z - pos.get(i)[1]) < r + rad.get(i) + 3.5) {
                    ok = false;
                    break;
                }
            if (ok) {
                pos.add(new double[] {x, z});
                rad.add(r);
            }
        }

        // 2. links: minimum spanning tree over the nearby pairs, then a few loops
        List<double[]> pairs = new ArrayList<>();
        for (int i = 0; i < pos.size(); i++)
            for (int j = i + 1; j < pos.size(); j++) {
                double d = dist(pos.get(i), pos.get(j));
                if (d < 30.0 && clearLine(pos, rad, i, j)) pairs.add(new double[] {d, i, j});
            }
        pairs.sort((a, b) -> Double.compare(a[0], b[0]));
        int[] parent = new int[pos.size()];
        for (int i = 0; i < parent.length; i++) parent[i] = i;
        List<int[]> links = new ArrayList<>();
        List<double[]> spare = new ArrayList<>();
        for (double[] pr : pairs) {
            int a = root(parent, (int) pr[1]), b = root(parent, (int) pr[2]);
            if (a != b) {
                parent[a] = b;
                links.add(new int[] {(int) pr[1], (int) pr[2]});
            } else {
                spare.add(pr);
            }
        }
        for (double[] pr : spare)
            if (pr[0] < 22.0 && rng.nextDouble() < loops) links.add(new int[] {(int) pr[1], (int) pr[2]});
        for (int i = 0; i < pos.size(); i++) {  // a group too far from the rest: join it anyway
            int best = -1;
            double bestD = Double.MAX_VALUE;
            for (int j = 0; j < pos.size(); j++)
                if (i != j && root(parent, i) != root(parent, j) && dist(pos.get(i), pos.get(j)) < bestD) {
                    bestD = dist(pos.get(i), pos.get(j));
                    best = j;
                }
            if (best >= 0) {
                parent[root(parent, i)] = root(parent, best);
                links.add(new int[] {i, best});
            }
        }

        // 3. paths: curved, wobbly; long ones get a small clearing in the middle
        for (int i = 0; i < pos.size(); i++) adj.put(i, new ArrayList<>());
        for (int[] l : links) {
            double[] a = pos.get(l[0]), b = pos.get(l[1]);
            double segLen = dist(a, b);
            double sx = -(b[1] - a[1]), sz = b[0] - a[0];
            double sl = Math.hypot(sx, sz);
            sx /= sl;
            sz /= sl;
            double bend = range(rng, -0.3, 0.3);
            double cx = (a[0] + b[0]) * 0.5 + sx * segLen * bend, cz = (a[1] + b[1]) * 0.5 + sz * segLen * bend;
            int n = Math.max(4, (int) (segLen / 1.0));
            double phase = range(rng, 0, Math.PI * 2);
            double[] pts = new double[(n + 1) * 2];
            for (int k = 0; k <= n; k++) {
                double t = k / (double) n;
                double px = lerp(lerp(a[0], cx, t), lerp(cx, b[0], t), t), pz = lerp(lerp(a[1], cz, t), lerp(cz, b[1], t), t);
                double m = Math.sin(t * Math.PI * 3.0 + phase) * 0.9 * Math.sin(t * Math.PI);  // meander
                pts[k * 2] = px + sx * m;
                pts[k * 2 + 1] = pz + sz * m;
            }
            paths.add(pts);
            widths.add(range(rng, pw[0], pw[1]));
            if (segLen > 15.0) {
                pos.add(new double[] {pts[(n / 2) * 2], pts[(n / 2) * 2 + 1]});
                rad.add(range(rng, 2.4, 3.0));
                int m = pos.size() - 1;
                adj.put(m, new ArrayList<>(List.of(l[0], l[1])));
                adj.get(l[0]).add(m);
                adj.get(l[1]).add(m);
            } else {
                adj.get(l[0]).add(l[1]);
                adj.get(l[1]).add(l[0]);
            }
        }
        for (int i = 0; i < pos.size(); i++) glades.add(new Glade(pos.get(i)[0], pos.get(i)[1], rad.get(i)));

        // 4. start near a corner of the map, key at the far end, stairs deep in and away from the key
        start = 0;
        for (int i = 0; i < glades.size(); i++)
            if (glades.get(i).r() >= 3.2 && glades.get(i).x() + glades.get(i).z() < glades.get(start).x() + glades.get(start).z()) start = i;
        dist = hops(start);
        key = farthest(dist, start);
        door = pickDoor(dist, hops(key));

        // 5. walkable mask: lumpy clearings and the paths
        terrain = new Terrain((int) (size[0] * PPM), (int) (size[1] * PPM), PPM);
        for (Glade g : glades) {
            terrain.disc(g.x(), g.z(), g.r(), Terrain.GROUND, -1);
            for (int k = 0; k < 4; k++) {  // lumpy, never round
                double a = range(rng, 0, Math.PI * 2);
                double off = g.r() * range(rng, 0.3, 0.6);
                terrain.disc(g.x() + Math.cos(a) * off, g.z() + Math.sin(a) * off, g.r() * range(rng, 0.45, 0.75), Terrain.GROUND, -1);
            }
        }
        for (int i = 0; i < paths.size(); i++) {
            double[] pts = paths.get(i);
            for (int k = 0; k < pts.length / 2; k++) {
                // never narrower than MIN_PATH: the forest edge pokes ~0.45 m in from each side, the hero is 0.9 m wide
                double w = Math.max(MIN_PATH, widths.get(i) * (0.85 + 0.3 * Math.sin(k * 0.7 + i)));
                terrain.disc(pts[k * 2], pts[k * 2 + 1], w, Terrain.GROUND, -1);
            }
        }
        terrain.closeBorder(2);
    }

    /** floor_generator.gd pick_door, over clearings: deep from the start (walk and straight line), far from the key. */
    private int pickDoor(Map<Integer, Integer> distStart, Map<Integer, Integer> distKey) {
        double depth = 0.6;
        int deepest = 0;
        double farthest = 0;
        Glade s = glades.get(start);
        for (var e : distStart.entrySet()) {
            deepest = Math.max(deepest, e.getValue());
            farthest = Math.max(farthest, Math.hypot(glades.get(e.getKey()).x() - s.x(), glades.get(e.getKey()).z() - s.z()));
        }
        int need = (int) Math.ceil(deepest * depth);
        int best = -1, bestScore = -1;
        for (int i = 0; i < glades.size(); i++) {
            Integer d = distStart.get(i);
            if (d == null || i == start || i == key || d < need) continue;
            if (Math.hypot(glades.get(i).x() - s.x(), glades.get(i).z() - s.z()) < farthest * depth) continue;
            int score = distKey.getOrDefault(i, 0) * 1000 + d;
            if (score > bestScore) {
                bestScore = score;
                best = i;
            }
        }
        if (best < 0) {
            for (int i = 0; i < glades.size(); i++) {
                Integer d = distStart.get(i);
                if (d != null && i != start && i != key && d > bestScore) {
                    bestScore = d;
                    best = i;
                }
            }
        }
        return best < 0 ? key : best;
    }

    private Map<Integer, Integer> hops(int from) {
        Map<Integer, Integer> d = new HashMap<>();
        d.put(from, 0);
        ArrayDeque<Integer> q = new ArrayDeque<>();
        q.add(from);
        while (!q.isEmpty()) {
            int cur = q.poll();
            for (int n : adj.getOrDefault(cur, List.of()))
                if (!d.containsKey(n)) {
                    d.put(n, d.get(cur) + 1);
                    q.add(n);
                }
        }
        return d;
    }

    private int farthest(Map<Integer, Integer> dist, int exclude) {
        int best = exclude, bestD = -1;
        for (int i = 0; i < glades.size(); i++) {
            if (!dist.containsKey(i) || i == exclude) continue;
            if (dist.get(i) > bestD) {
                bestD = dist.get(i);
                best = i;
            }
        }
        return best;
    }

    /** A link must not cut through another clearing. */
    private static boolean clearLine(List<double[]> pos, List<Double> rad, int i, int j) {
        double[] a = pos.get(i), b = pos.get(j);
        for (int k = 0; k < pos.size(); k++) {
            if (k == i || k == j) continue;
            double[] c = pos.get(k);
            double dx = b[0] - a[0], dz = b[1] - a[1];
            double len2 = dx * dx + dz * dz;
            double t = len2 > 0 ? Math.max(0, Math.min(1, ((c[0] - a[0]) * dx + (c[1] - a[1]) * dz) / len2)) : 0;
            if (Math.hypot(a[0] + dx * t - c[0], a[1] + dz * t - c[1]) < rad.get(k) + 2.5) return false;
        }
        return true;
    }

    private static int root(int[] parent, int i) {
        while (parent[i] != i) {
            parent[i] = parent[parent[i]];
            i = parent[i];
        }
        return i;
    }

    static double range(Random rng, double a, double b) {
        return a + rng.nextDouble() * (b - a);
    }

    private static double lerp(double a, double b, double t) {
        return a + (b - a) * t;
    }

    private static double dist(double[] a, double[] b) {
        return Math.hypot(a[0] - b[0], a[1] - b[1]);
    }
}
