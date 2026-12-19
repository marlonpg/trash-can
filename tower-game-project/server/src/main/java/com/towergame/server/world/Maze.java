package com.towergame.server.world;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.HashSet;
import java.util.List;
import java.util.Map;
import java.util.Random;
import java.util.Set;

/**
 * A maze floor of the tower: port of scripts/floor_generator.gd (recursive backtracker plus
 * "braiding", start / key / stairs cells) and of the collision part of scripts/forest.gd (the
 * forest that grows along the maze walls, bulges into the corridors and islands in the open).
 *
 * The server decides the layout and sends it to the client, which only dresses it with plants:
 * what blocks the hero on the phone is exactly what blocks him (and the monsters) here.
 */
public final class Maze {
    public static final double CELL = 6.0;
    /** Collider blobs per wall segment (forest.gd BLOB_STEP) and how far they wander off the line. */
    static final int BLOB_STEP = 6;
    static final double MAX_OFFSET = 0.6;

    /** Blob kinds, as the client dresses them (forest.gd build_plan). +8 = on the map border. */
    public static final int WALL = 0, WALL_CORNER = 1, BULGE = 2, ISLAND_BIG = 3, ISLAND_SMALL = 4, BORDER = 8;

    public record Cell(int c, int r) {
        double x() { return (c + 0.5) * CELL; }
        double z() { return (r + 0.5) * CELL; }
    }

    public record Blob(double x, double z, double r, int kind) {}

    public final int cols, rows;
    /** v[r][c]: wall on the WEST edge of cell (c, r), c in 0..cols. h[r][c]: NORTH edge, r in 0..rows. */
    public final boolean[][] v, h;
    public Cell start, key, door;
    public final Map<Cell, Integer> distFromStart = new HashMap<>();
    public final List<Blob> blobs = new ArrayList<>();

    private Maze(int cols, int rows) {
        this.cols = cols;
        this.rows = rows;
        v = new boolean[rows][cols + 1];
        h = new boolean[rows + 1][cols];
        for (boolean[] row : v) java.util.Arrays.fill(row, true);
        for (boolean[] row : h) java.util.Arrays.fill(row, true);
    }

    public static Maze generate(int cols, int rows, double braid, Random rng) {
        Maze m = new Maze(cols, rows);
        m.carve(rng);
        m.braid(rng, braid);
        m.start = new Cell(0, 0);
        m.distFromStart.putAll(m.distances(m.start));
        m.key = m.farthest(m.distFromStart);
        m.door = m.pickDoor(m.distFromStart, m.distances(m.key));
        m.growForest(rng);
        return m;
    }

    public double width() { return cols * CELL; }
    public double height() { return rows * CELL; }

    public List<Cell> cells() {
        List<Cell> out = new ArrayList<>();
        for (int r = 0; r < rows; r++) for (int c = 0; c < cols; c++) out.add(new Cell(c, r));
        return out;
    }

    public int maxDist() {
        int best = 0;
        for (int d : distFromStart.values()) best = Math.max(best, d);
        return best;
    }

    /** Maze cell under a position (clamped to the floor). */
    public Cell cellAt(double x, double z) {
        int c = Math.max(0, Math.min(cols - 1, (int) (x / CELL)));
        int r = Math.max(0, Math.min(rows - 1, (int) (z / CELL)));
        return new Cell(c, r);
    }

    // ------------------------------------------------------------------ the maze

    private static final int[][] DIRS = {{-1, 0}, {1, 0}, {0, -1}, {0, 1}};

    private void carve(Random rng) {
        Set<Cell> visited = new HashSet<>();
        ArrayDeque<Cell> stack = new ArrayDeque<>();
        Cell first = new Cell(0, 0);
        stack.push(first);
        visited.add(first);
        while (!stack.isEmpty()) {
            Cell cur = stack.peek();
            List<Cell> options = new ArrayList<>();
            for (int[] d : DIRS) {
                Cell n = new Cell(cur.c + d[0], cur.r + d[1]);
                if (n.c >= 0 && n.c < cols && n.r >= 0 && n.r < rows && !visited.contains(n)) options.add(n);
            }
            if (options.isEmpty()) {
                stack.pop();
                continue;
            }
            Cell next = options.get(rng.nextInt(options.size()));
            if (cur.r == next.r) v[cur.r][Math.max(cur.c, next.c)] = false;
            else h[Math.max(cur.r, next.r)][cur.c] = false;
            visited.add(next);
            stack.push(next);
        }
    }

    private void braid(Random rng, double chance) {
        for (int r = 0; r < rows; r++)
            for (int c = 1; c < cols; c++)
                if (v[r][c] && rng.nextDouble() < chance) v[r][c] = false;
        for (int r = 1; r < rows; r++)
            for (int c = 0; c < cols; c++)
                if (h[r][c] && rng.nextDouble() < chance) h[r][c] = false;
    }

    boolean open(Cell cell, int dc, int dr) {
        int nc = cell.c + dc, nr = cell.r + dr;
        if (nc < 0 || nc >= cols || nr < 0 || nr >= rows) return false;
        if (dc == -1) return !v[cell.r][cell.c];
        if (dc == 1) return !v[cell.r][cell.c + 1];
        if (dr == -1) return !h[cell.r][cell.c];
        return !h[cell.r + 1][cell.c];
    }

    Map<Cell, Integer> distances(Cell from) {
        Map<Cell, Integer> dist = new HashMap<>();
        dist.put(from, 0);
        ArrayDeque<Cell> queue = new ArrayDeque<>();
        queue.add(from);
        while (!queue.isEmpty()) {
            Cell cur = queue.poll();
            for (int[] d : DIRS) {
                if (!open(cur, d[0], d[1])) continue;
                Cell n = new Cell(cur.c + d[0], cur.r + d[1]);
                if (!dist.containsKey(n)) {
                    dist.put(n, dist.get(cur) + 1);
                    queue.add(n);
                }
            }
        }
        return dist;
    }

    private Cell farthest(Map<Cell, Integer> dist) {
        Cell best = start;
        int bestD = -1;
        for (Cell c : cells()) {  // fixed order, like the dictionary order in the game
            Integer d = dist.get(c);
            if (d != null && d > bestD) {
                bestD = d;
                best = c;
            }
        }
        return best;
    }

    /** floor_generator.gd pick_door: deep from the start (walk and straight line), far from the key. */
    private Cell pickDoor(Map<Cell, Integer> distStart, Map<Cell, Integer> distKey) {
        final double depth = 0.6;
        int deepest = 0;
        double farthest = 0;
        for (Cell c : cells()) {
            Integer d = distStart.get(c);
            if (d == null) continue;
            deepest = Math.max(deepest, d);
            farthest = Math.max(farthest, Math.hypot(c.c - start.c, c.r - start.r));
        }
        int need = (int) Math.ceil(deepest * depth);
        Cell best = null;
        int bestScore = -1;
        for (Cell c : cells()) {
            Integer d = distStart.get(c);
            if (d == null || c.equals(start) || c.equals(key) || d < need) continue;
            if (Math.hypot(c.c - start.c, c.r - start.r) < farthest * depth) continue;
            int score = distKey.getOrDefault(c, 0) * 1000 + d;
            if (score > bestScore) {
                bestScore = score;
                best = c;
            }
        }
        if (best == null) {
            for (Cell c : cells()) {
                Integer d = distStart.get(c);
                if (d != null && !c.equals(start) && d > bestScore) {
                    bestScore = d;
                    best = c;
                }
            }
        }
        return best;
    }

    // ------------------------------------------------------------------ the forest (collision)

    /** forest.gd build(): blobs along every wall, bulges inside the cells, islands in the open. */
    private void growForest(Random rng) {
        Set<Long> done = new HashSet<>();
        for (int r = 0; r < rows; r++)
            for (int c = 0; c <= cols; c++)
                if (v[r][c]) barrier(c * CELL, (r + 0.5) * CELL, false, rng, done);
        for (int r = 0; r <= rows; r++)
            for (int c = 0; c < cols; c++)
                if (h[r][c]) barrier((c + 0.5) * CELL, r * CELL, true, rng, done);
        Set<Cell> reserved = Set.of(start, key, door);
        for (int x = 0; x < cols; x++)
            for (int y = 0; y < rows; y++) {
                Cell cell = new Cell(x, y);
                if (!reserved.contains(cell)) shapeCell(cell, rng);
            }
        for (int i = 1; i < cols; i++)
            for (int j = 1; j < rows; j++) {
                // a lattice point no wall touches: an island of forest in an open area
                boolean touching = h[j][i - 1] || h[j][i] || v[j - 1][i] || v[j][i];
                if (!touching && rng.nextDouble() < 0.55) {
                    double[] off = wobble(rng, 0.3);
                    boolean big = rng.nextDouble() < 0.65;
                    blobs.add(new Blob(i * CELL + off[0], j * CELL + off[1], big ? 1.35 : 0.95, big ? ISLAND_BIG : ISLAND_SMALL));
                }
            }
    }

    private void barrier(double cx, double cz, boolean alongX, Random rng, Set<Long> done) {
        double ox = 0, oz = 0;  // map border: blobs only lean outward
        if (!alongX && (cx < 0.1 || cx > width() - 0.1)) ox = cx < 0.1 ? -1 : 1;
        else if (alongX && (cz < 0.1 || cz > height() - 0.1)) oz = cz < 0.1 ? -1 : 1;
        boolean border = ox != 0 || oz != 0;
        for (int i = 0; i <= BLOB_STEP; i++) {
            double t = -CELL * 0.5 + CELL * i / BLOB_STEP;
            double bx = cx + (alongX ? t : 0), bz = cz + (alongX ? 0 : t);
            long k = (Math.round(bx * 4.0) << 32) ^ (Math.round(bz * 4.0) & 0xffffffffL);
            if (!done.add(k)) continue;
            boolean corner = i == 0 || i == BLOB_STEP;
            double[] off = wobble(rng, MAX_OFFSET);
            if (border) {
                double len = Math.hypot(off[0], off[1]);
                off = new double[] {ox * len, oz * len};
            }
            double r = 0.72 + 0.28 * rng.nextDouble();
            blobs.add(new Blob(bx + off[0], bz + off[1], r, (corner ? WALL_CORNER : WALL) + (border ? BORDER : 0)));
        }
    }

    /** forest.gd _shape_cell: round the inside of turns, push undergrowth into the path. */
    private void shapeCell(Cell cell, Random rng) {
        double cx = cell.x(), cz = cell.z();
        // north, east, south, west (the order forest.gd walks them)
        int[][] dirs = {{0, -1}, {1, 0}, {0, 1}, {-1, 0}};
        boolean[] side = {h[cell.r][cell.c], v[cell.r][cell.c + 1], h[cell.r + 1][cell.c], v[cell.r][cell.c]};
        for (int i = 0; i < 4; i++) {
            int[] a = dirs[i], b = dirs[(i + 1) % 4];
            if (side[i] && side[(i + 1) % 4] && rng.nextDouble() < 0.85) {
                double sx = a[0] + b[0], sz = a[1] + b[1];
                double len = Math.hypot(sx, sz);
                double cornerX = cx + sx * CELL * 0.5, cornerZ = cz + sz * CELL * 0.5;
                double back = 1.2 + 0.4 * rng.nextDouble();
                blobs.add(new Blob(cornerX - sx / len * back, cornerZ - sz / len * back, 0.85 + 0.2 * rng.nextDouble(), BULGE));
            }
        }
        for (int i = 0; i < 4; i++) {
            if (!side[i] || rng.nextDouble() >= 0.45) continue;
            int[] d = dirs[i];
            double alongX = d[1], alongZ = d[0];
            double in = CELL * 0.5 - (1.0 + 0.4 * rng.nextDouble());
            double sideways = -1.6 + 3.2 * rng.nextDouble();
            blobs.add(new Blob(cx + d[0] * in + alongX * sideways, cz + d[1] * in + alongZ * sideways,
                    0.75 + 0.2 * rng.nextDouble(), BULGE));
        }
    }

    private static double[] wobble(Random rng, double max) {
        double a = rng.nextDouble() * Math.PI * 2;
        double len = rng.nextDouble() * max;
        return new double[] {Math.cos(a) * len, Math.sin(a) * len};
    }

    // ------------------------------------------------------------------ for the client

    /** Walls as strings of 0/1 per row (compact for the "floor" message). */
    public List<String> wallRows(boolean vertical) {
        List<String> out = new ArrayList<>();
        for (boolean[] row : vertical ? v : h) {
            StringBuilder sb = new StringBuilder();
            for (boolean b : row) sb.append(b ? '1' : '0');
            out.add(sb.toString());
        }
        return out;
    }
}
