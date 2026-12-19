package com.towergame.server.world;

import java.util.ArrayList;
import java.util.List;

/**
 * Collision, line of sight and chase paths on a tower floor: the forest blobs of a Maze
 * (circles) inside the floor's rectangle. Same as the client's physics (forest.gd _collider)
 * and its monster navigation (forest.gd _build_nav / update_flow / flow_dir).
 */
public final class FloorMap {
    /** Nav grid cells per metre and how far (in cells) a chase path is searched. */
    static final double NAV_PPM = 1.0;
    static final int FLOW_MAX_STEPS = 60;
    /** Bucket size of the blob lookup grid (metres). */
    private static final double BUCKET = 3.0;

    final double width, height;
    private final List<Maze.Blob> blobs;
    private final List<List<Maze.Blob>> buckets = new ArrayList<>();
    private final int bw, bh;
    private final int navW, navH;
    private final boolean[] navBlocked;
    private final int[] flow;
    private int flowCell = -1;
    private double maxBlobR;

    public FloorMap(Maze maze) {
        this.width = maze.width();
        this.height = maze.height();
        this.blobs = maze.blobs;
        bw = (int) Math.ceil(width / BUCKET) + 2;
        bh = (int) Math.ceil(height / BUCKET) + 2;
        for (int i = 0; i < bw * bh; i++) buckets.add(new ArrayList<>());
        for (Maze.Blob b : blobs) {
            maxBlobR = Math.max(maxBlobR, b.r());
            buckets.get(bucket(b.x(), b.z())).add(b);
        }
        navW = (int) Math.ceil(width * NAV_PPM);
        navH = (int) Math.ceil(height * NAV_PPM);
        navBlocked = new boolean[navW * navH];
        for (Maze.Blob b : blobs) {
            double r = b.r() + 0.25;
            for (int y = Math.max(0, (int) ((b.z() - r) * NAV_PPM)); y < Math.min(navH, (int) ((b.z() + r) * NAV_PPM) + 1); y++)
                for (int x = Math.max(0, (int) ((b.x() - r) * NAV_PPM)); x < Math.min(navW, (int) ((b.x() + r) * NAV_PPM) + 1); x++)
                    if (Math.hypot((x + 0.5) / NAV_PPM - b.x(), (y + 0.5) / NAV_PPM - b.z()) < r) navBlocked[y * navW + x] = true;
        }
        flow = new int[navW * navH];
        java.util.Arrays.fill(flow, -1);
    }

    private int bucket(double x, double z) {
        int bx = Math.max(0, Math.min(bw - 1, (int) Math.floor(x / BUCKET) + 1));
        int bz = Math.max(0, Math.min(bh - 1, (int) Math.floor(z / BUCKET) + 1));
        return bz * bw + bx;
    }

    /** Blobs that may touch a circle at (x, z) of radius r. */
    private void near(double x, double z, double r, List<Maze.Blob> out) {
        out.clear();
        double reach = r + maxBlobR;
        int x0 = Math.max(0, (int) Math.floor((x - reach) / BUCKET) + 1), x1 = Math.min(bw - 1, (int) Math.floor((x + reach) / BUCKET) + 1);
        int z0 = Math.max(0, (int) Math.floor((z - reach) / BUCKET) + 1), z1 = Math.min(bh - 1, (int) Math.floor((z + reach) / BUCKET) + 1);
        for (int bz = z0; bz <= z1; bz++)
            for (int bx = x0; bx <= x1; bx++) out.addAll(buckets.get(bz * bw + bx));
    }

    private final List<Maze.Blob> scratch = new ArrayList<>();

    /** A body of `radius` at (x, z) overlaps the forest (by more than `tolerance`) or leaves the floor. */
    public boolean blocked(double x, double z, double radius, double tolerance) {
        double r = radius - tolerance;
        if (x < -tolerance || z < -tolerance || x > width + tolerance || z > height + tolerance) return true;
        near(x, z, r, scratch);
        for (Maze.Blob b : scratch)
            if (Math.hypot(x - b.x(), z - b.z()) < b.r() + r) return true;
        return false;
    }

    /** Nothing of the forest between the two points (thin ray, like FX.los on the client). */
    public boolean los(double ax, double az, double bx, double bz) {
        double dx = bx - ax, dz = bz - az;
        double len2 = dx * dx + dz * dz;
        double mx = (ax + bx) / 2, mz = (az + bz) / 2;
        near(mx, mz, Math.sqrt(len2) / 2, scratch);
        for (Maze.Blob b : scratch) {
            double t = len2 > 0 ? ((b.x() - ax) * dx + (b.z() - az) * dz) / len2 : 0;
            t = Math.max(0, Math.min(1, t));
            double px = ax + dx * t - b.x(), pz = az + dz * t - b.z();
            if (px * px + pz * pz < b.r() * b.r() * 0.81) return false;  // the canopy edge is see-through
        }
        return true;
    }

    /** Moves a body as far as it can toward (x + dx, z + dz), sliding along the forest. */
    public double[] slide(double x, double z, double dx, double dz, double radius) {
        if (!blocked(x + dx, z + dz, radius, 0)) return new double[] {x + dx, z + dz};
        if (Math.abs(dx) > 1e-4 && !blocked(x + dx, z, radius, 0)) return new double[] {x + dx, z};
        if (Math.abs(dz) > 1e-4 && !blocked(x, z + dz, radius, 0)) return new double[] {x, z + dz};
        if (blocked(x, z, radius, 0)) return new double[] {x + dx, z + dz};  // stuck inside: let it walk out
        return new double[] {x, z};
    }

    /** A free spot for a body near (x, z), searching rings around it. */
    public double[] freeSpot(double x, double z, double radius) {
        for (int ring = 0; ring < 10; ring++)
            for (int k = 0; k < 8; k++) {
                double a = k * Math.PI / 4 + ring * 0.4;
                double px = x + Math.cos(a) * ring * 0.4, pz = z + Math.sin(a) * ring * 0.4;
                if (!blocked(px, pz, radius, 0)) return new double[] {px, pz};
                if (ring == 0) break;
            }
        return new double[] {x, z};
    }

    // ------------------------------------------------------------------ chasing around the forest

    private int navCell(double x, double z) {
        int cx = Math.max(0, Math.min(navW - 1, (int) (x * NAV_PPM)));
        int cz = Math.max(0, Math.min(navH - 1, (int) (z * NAV_PPM)));
        return cz * navW + cx;
    }

    /** Breadth-first distance to the target over the nav grid (only when it changes cell). */
    public void updateFlow(double tx, double tz) {
        int start = navCell(tx, tz);
        if (start == flowCell) return;
        flowCell = start;
        java.util.Arrays.fill(flow, -1);
        int[] queue = new int[navW * navH];
        int head = 0, tail = 0;
        queue[tail++] = start;
        flow[start] = 0;
        while (head < tail) {
            int i = queue[head++];
            int d = flow[i];
            if (d >= FLOW_MAX_STEPS) continue;
            int x = i % navW, y = i / navW;
            int[][] steps = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}};
            for (int[] o : steps) {
                int nx = x + o[0], ny = y + o[1];
                if (nx < 0 || ny < 0 || nx >= navW || ny >= navH) continue;
                int j = ny * navW + nx;
                if (flow[j] == -1 && !navBlocked[j]) {
                    flow[j] = d + 1;
                    queue[tail++] = j;
                }
            }
        }
    }

    /** Unit direction that brings a body at (x, z) closer to the flow target; null if unknown. */
    public double[] flowDir(double x, double z) {
        int c = navCell(x, z);
        int cx = c % navW, cz = c / navW;
        int here = flow[c];
        int best = here >= 0 ? here : Integer.MAX_VALUE;
        int bx = cx, bz = cz;
        int[][] steps = {{1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, 1}, {-1, 1}, {1, -1}, {-1, -1}};
        for (int[] o : steps) {
            int nx = cx + o[0], nz = cz + o[1];
            if (nx < 0 || nz < 0 || nx >= navW || nz >= navH) continue;
            int f = flow[nz * navW + nx];
            if (f >= 0 && f < best) {
                if (o[0] != 0 && o[1] != 0 && (navBlocked[cz * navW + nx] || navBlocked[nz * navW + cx])) continue;  // no corner cutting
                best = f;
                bx = nx;
                bz = nz;
            }
        }
        if (bx == cx && bz == cz) return null;
        double dx = (bx + 0.5) / NAV_PPM - x, dz = (bz + 0.5) / NAV_PPM - z;
        double len = Math.hypot(dx, dz);
        return len < 1e-6 ? null : new double[] {dx / len, dz / len};
    }

    /** Path length in metres from (x, z) to the flow target (big if unknown). */
    public double flowMeters(double x, double z) {
        int f = flow[navCell(x, z)];
        return f < 0 ? 999 : f / NAV_PPM;
    }
}
