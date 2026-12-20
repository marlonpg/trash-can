package com.towergame.server.util;

import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.atomic.LongAdder;
import java.util.function.IntSupplier;

/**
 * What the Tower Studio's Live tab shows: counters (swings, refused swings, step corrections, logins,
 * saves, errors...), a sample a second from the game loop (tick time, players online, counters in that
 * second) for the last ten minutes, and the latest warnings and errors. Cheap: counting is a LongAdder.
 */
public final class Metrics {
    /** The counters, in the order the dashboard shows them. */
    public static final List<String> COUNTERS = List.of(
            "swing", "swing.hit", "swing.near_miss", "swing.refused", "skill", "kill", "hero.death",
            "step.corrected", "climb", "climb.refused", "pickup", "pickup.refused",
            "login", "login.failed", "account.new", "save", "save.failed", "support", "kick", "warn", "error");
    public static final int KEEP_SECONDS = 600, KEEP_LINES = 100;
    public static final long START_MS = System.currentTimeMillis();

    private static final Map<String, LongAdder> counters = new ConcurrentHashMap<>();
    private static final Map<String, IntSupplier> gauges = new ConcurrentHashMap<>();
    private static final ArrayDeque<Sample> samples = new ArrayDeque<>();
    private static final ArrayDeque<Line> lines = new ArrayDeque<>();
    private static Map<String, Long> lastTotals = Map.of();
    private static volatile int tickRate;

    /** One second of the game loop. `counts`: what was counted in that second (only non-zero). */
    public record Sample(long atMs, double tickAvgMs, double tickMaxMs, int ticks, int online, Map<String, Long> counts) {}

    public record Line(long atMs, String level, String tag, String msg) {}

    private Metrics() {}

    public static void count(String name) {
        counters.computeIfAbsent(name, k -> new LongAdder()).increment();
    }

    /** A number read when the dashboard asks (connections, ...). */
    public static void gauge(String name, IntSupplier read) {
        gauges.put(name, read);
    }

    public static Map<String, Integer> gauges() {
        Map<String, Integer> out = new LinkedHashMap<>();
        for (var e : gauges.entrySet()) out.put(e.getKey(), e.getValue().getAsInt());
        return out;
    }

    public static Map<String, Long> totals() {
        Map<String, Long> out = new LinkedHashMap<>();
        for (String k : COUNTERS) out.put(k, 0L);
        for (var e : counters.entrySet()) out.put(e.getKey(), e.getValue().sum());
        return out;
    }

    public static void setTickRate(int rate) {
        tickRate = rate;
    }

    public static int tickRate() {
        return tickRate;
    }

    /** Called by the game loop once a second. */
    public static void sample(double tickAvgMs, double tickMaxMs, int ticks, int online) {
        Map<String, Long> now = totals();
        Map<String, Long> delta = new LinkedHashMap<>();
        synchronized (samples) {
            for (var e : now.entrySet()) {
                long d = e.getValue() - lastTotals.getOrDefault(e.getKey(), 0L);
                if (d != 0) delta.put(e.getKey(), d);
            }
            lastTotals = now;
            samples.addLast(new Sample(System.currentTimeMillis(), tickAvgMs, tickMaxMs, ticks, online, delta));
            while (samples.size() > KEEP_SECONDS) samples.removeFirst();
        }
    }

    public static List<Sample> samples() {
        synchronized (samples) {
            return new ArrayList<>(samples);
        }
    }

    /** Warnings and errors (Log calls it). */
    static void logged(String level, String tag, String msg) {
        count(level.equals("ERROR") ? "error" : "warn");
        synchronized (lines) {
            lines.addLast(new Line(System.currentTimeMillis(), level, tag, msg));
            while (lines.size() > KEEP_LINES) lines.removeFirst();
        }
    }

    public static List<Line> lines() {
        synchronized (lines) {
            return new ArrayList<>(lines);
        }
    }
}
