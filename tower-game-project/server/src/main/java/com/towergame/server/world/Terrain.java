package com.towergame.server.world;

/**
 * The ground of an open floor (wilds and hand-made maps), PPM pixels per metre:
 * FOREST (thicket: blocks), GROUND, WATER (walkable, slows the hero; water animals live there),
 * TRAIL (beaten earth, only looks different). Outside the map counts as forest.
 * Sent to the client run-length encoded ("F12G40W3...", row by row), which the editor also edits.
 */
public final class Terrain {
    public static final byte FOREST = 0, GROUND = 1, WATER = 2, TRAIL = 3;
    private static final char[] CODES = {'F', 'G', 'W', 'T'};

    public final int w, h;
    public final double ppm;
    public final byte[] px;

    public Terrain(int w, int h, double ppm) {
        this.w = w;
        this.h = h;
        this.ppm = ppm;
        this.px = new byte[w * h];
    }

    public double width() { return w / ppm; }
    public double height() { return h / ppm; }

    public int at(int x, int y) {
        return x < 0 || y < 0 || x >= w || y >= h ? FOREST : px[y * w + x];
    }

    /** Terrain at a world position. */
    public int atWorld(double x, double z) {
        return at((int) Math.floor(x * ppm), (int) Math.floor(z * ppm));
    }

    public static boolean walkable(int code) {
        return code != FOREST;
    }

    /** Paints a disc: `only` = the code it may replace (-1 = any). */
    public void disc(double cx, double cz, double r, byte code, int only) {
        double x0 = cx * ppm, y0 = cz * ppm, rp = r * ppm;
        for (int y = Math.max(0, (int) (y0 - rp)); y < Math.min(h, (int) (y0 + rp) + 1); y++)
            for (int x = Math.max(0, (int) (x0 - rp)); x < Math.min(w, (int) (x0 + rp) + 1); x++)
                if (Math.hypot(x - x0, y - y0) <= rp && (only < 0 || px[y * w + x] == only)) px[y * w + x] = code;
    }

    /** No walkable ground on the outer `n` pixels (the forest always closes the map). */
    public void closeBorder(int n) {
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++)
                if (x < n || y < n || x >= w - n || y >= h - n) px[y * w + x] = FOREST;
    }

    /**
     * Two-pass chamfer distance (m) per pixel: from walkable ground (`toWalkable`, 0 on it) or from
     * the forest (0 in it; outside the map is forest). Same as forest.gd _distance_field.
     */
    public float[] distance(boolean toWalkable) {
        float[] f = new float[w * h];
        float big = 1e6f;
        for (int i = 0; i < f.length; i++) f[i] = walkable(px[i]) == toWalkable ? 0f : big;
        if (!toWalkable) {  // the map edge is forest too
            for (int y = 0; y < h; y++)
                for (int x = 0; x < w; x++)
                    if (x == 0 || y == 0 || x == w - 1 || y == h - 1) f[y * w + x] = Math.min(f[y * w + x], (float) (0.5 / ppm));
        }
        float a = (float) (1.0 / ppm), b = a * 1.4142f;
        for (int y = 0; y < h; y++)
            for (int x = 0; x < w; x++) {
                int i = y * w + x;
                float v = f[i];
                if (x > 0) v = Math.min(v, f[i - 1] + a);
                if (y > 0) {
                    v = Math.min(v, f[i - w] + a);
                    if (x > 0) v = Math.min(v, f[i - w - 1] + b);
                    if (x < w - 1) v = Math.min(v, f[i - w + 1] + b);
                }
                f[i] = v;
            }
        for (int y = h - 1; y >= 0; y--)
            for (int x = w - 1; x >= 0; x--) {
                int i = y * w + x;
                float v = f[i];
                if (x < w - 1) v = Math.min(v, f[i + 1] + a);
                if (y < h - 1) {
                    v = Math.min(v, f[i + w] + a);
                    if (x < w - 1) v = Math.min(v, f[i + w + 1] + b);
                    if (x > 0) v = Math.min(v, f[i + w - 1] + b);
                }
                f[i] = v;
            }
        return f;
    }

    // ------------------------------------------------------------------ text form

    public String encode() {
        StringBuilder sb = new StringBuilder();
        int i = 0;
        while (i < px.length) {
            int j = i;
            while (j < px.length && px[j] == px[i]) j++;
            sb.append(CODES[px[i]]).append(j - i);
            i = j;
        }
        return sb.toString();
    }

    public static Terrain decode(String rle, int w, int h, double ppm) {
        if (w <= 0 || h <= 0 || (long) w * h > 4_000_000) throw new IllegalArgumentException("bad map size");
        Terrain t = new Terrain(w, h, ppm);
        int pos = 0, i = 0;
        while (i < rle.length()) {
            char c = rle.charAt(i++);
            byte code = switch (c) {
                case 'F' -> FOREST;
                case 'G' -> GROUND;
                case 'W' -> WATER;
                case 'T' -> TRAIL;
                default -> throw new IllegalArgumentException("bad terrain code: " + c);
            };
            int n = 0, digits = 0;
            while (i < rle.length() && Character.isDigit(rle.charAt(i))) {
                n = n * 10 + (rle.charAt(i++) - '0');
                if (++digits > 9) throw new IllegalArgumentException("bad terrain run");
            }
            if (pos + n > t.px.length) throw new IllegalArgumentException("terrain is longer than the map");
            java.util.Arrays.fill(t.px, pos, pos + n, code);
            pos += n;
        }
        if (pos != t.px.length) throw new IllegalArgumentException("terrain is shorter than the map (" + pos + " of " + t.px.length + ")");
        return t;
    }
}
