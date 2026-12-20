package com.towergame.server.admin;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.towergame.server.util.Metrics;
import com.towergame.server.world.World;

import java.lang.management.ManagementFactory;
import java.util.Map;
import java.util.concurrent.TimeUnit;

/**
 * The Tower Studio's Live tab: who is online and where, the zones (climbs) running, the game loop's tick
 * time, what happens each second (swings, refused swings, near misses, step corrections, logins, saves,
 * errors), and the latest warnings and errors. Read-only.
 */
final class LiveTools {
    private final World world;

    LiveTools(World world) {
        this.world = world;
    }

    /** `since` (epoch ms): only the samples after it (the page asks every few seconds). */
    JsonObject live(long since) throws Exception {
        JsonObject o = new JsonObject();
        long now = System.currentTimeMillis();
        o.addProperty("now", now);
        o.addProperty("start", Metrics.START_MS);
        int rate = Metrics.tickRate();
        o.addProperty("tickRate", rate);
        o.addProperty("budgetMs", rate > 0 ? 1000.0 / rate : 0);
        JsonObject g = new JsonObject();
        for (var e : Metrics.gauges().entrySet()) g.addProperty(e.getKey(), e.getValue());
        Runtime rt = Runtime.getRuntime();
        g.addProperty("memoryMb", (rt.totalMemory() - rt.freeMemory()) >> 20);
        g.addProperty("memoryMaxMb", rt.maxMemory() >> 20);
        g.addProperty("threads", ManagementFactory.getThreadMXBean().getThreadCount());
        g.addProperty("cpus", rt.availableProcessors());
        o.add("gauges", g);
        JsonObject totals = new JsonObject();
        for (var e : Metrics.totals().entrySet()) totals.addProperty(e.getKey(), e.getValue());
        o.add("totals", totals);
        JsonArray samples = new JsonArray();
        for (Metrics.Sample s : Metrics.samples()) {
            if (s.atMs() <= since) continue;
            JsonObject x = new JsonObject();
            x.addProperty("t", s.atMs());
            x.addProperty("avg", Math.round(s.tickAvgMs() * 1000) / 1000.0);
            x.addProperty("max", Math.round(s.tickMaxMs() * 1000) / 1000.0);
            x.addProperty("ticks", s.ticks());
            x.addProperty("online", s.online());
            JsonObject c = new JsonObject();
            for (var e : s.counts().entrySet()) c.addProperty(e.getKey(), e.getValue());
            x.add("c", c);
            samples.add(x);
        }
        o.add("samples", samples);
        JsonArray lines = new JsonArray();
        for (Metrics.Line l : Metrics.lines()) {
            JsonObject x = new JsonObject();
            x.addProperty("t", l.atMs());
            x.addProperty("level", l.level());
            x.addProperty("tag", l.tag());
            x.addProperty("msg", l.msg());
            lines.add(x);
        }
        o.add("lines", lines);
        JsonObject[] state = world.ask(() -> {
            JsonObject s = new JsonObject();
            JsonArray players = new JsonArray();
            for (Map.Entry<Long, JsonObject> e : world.onlineNow().entrySet()) {
                JsonObject p = e.getValue();
                p.addProperty("id", e.getKey());
                players.add(p);
            }
            s.add("players", players);
            s.add("zones", world.zonesNow());
            return new JsonObject[]{s};
        }).get(5, TimeUnit.SECONDS);
        o.add("players", state[0].getAsJsonArray("players"));
        o.add("zones", state[0].getAsJsonArray("zones"));
        return o;
    }
}
