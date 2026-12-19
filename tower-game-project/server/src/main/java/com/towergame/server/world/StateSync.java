package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;

import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;

/**
 * Sends each hero the other heroes he can see (interest management, as in Vampire Raiders):
 * only his own zone, only within VIEW_RADIUS.
 *
 * Each state lists positions ("h": [id, x, z, fx, fz, moving]) of everyone in view; a hero's
 * name, level and gear go out only when he comes into view or changes them ("new"), and "gone"
 * lists who left the view. Nothing is sent to a hero alone with nothing to report.
 */
final class StateSync {
    static final double VIEW_RADIUS = 45.0;  // metres; the whole camp is ~32 m across

    /** What each hero's client was last told: hero id -> (seen hero id -> look version). */
    private final Map<Integer, Map<Integer, Integer>> views = new HashMap<>();

    void send(Zone zone, long tick) {
        for (Hero me : zone.heroes.values()) {
            Map<Integer, Integer> seen = views.computeIfAbsent(me.id, k -> new HashMap<>());
            if (seen.containsKey(-1) && seen.get(-1) != zone.id.hashCode()) seen.clear();  // changed zone
            seen.put(-1, zone.id.hashCode());
            JsonArray pos = new JsonArray();
            JsonArray fresh = new JsonArray();
            Set<Integer> inView = new HashSet<>();
            for (Hero other : zone.heroes.values()) {
                if (other == me) continue;
                if (Math.hypot(other.x - me.x, other.z - me.z) > VIEW_RADIUS) continue;
                inView.add(other.id);
                JsonArray p = new JsonArray();
                p.add(other.id);
                p.add(round(other.x));
                p.add(round(other.z));
                p.add(round(other.fx));
                p.add(round(other.fz));
                p.add(other.moving ? 1 : 0);
                pos.add(p);
                Integer version = seen.get(other.id);
                if (version == null || version != other.lookVersion) {
                    JsonObject look = new JsonObject();
                    look.addProperty("id", other.id);
                    look.addProperty("name", other.name);
                    look.addProperty("level", other.level);
                    look.add("worn", other.worn);
                    fresh.add(look);
                    seen.put(other.id, other.lookVersion);
                }
            }
            JsonArray gone = new JsonArray();
            seen.keySet().removeIf(id -> {
                if (id == -1 || inView.contains(id)) return false;
                gone.add(id);
                return true;
            });
            if (pos.isEmpty() && gone.isEmpty()) continue;
            JsonObject msg = new JsonObject();
            msg.addProperty("type", "state");
            msg.addProperty("t", tick);
            msg.add("h", pos);
            if (!fresh.isEmpty()) msg.add("new", fresh);
            if (!gone.isEmpty()) msg.add("gone", gone);
            String json = msg.toString();
            if (fresh.isEmpty() && gone.isEmpty()) me.conn.sendState(json);  // replaceable
            else me.conn.send(json);  // carries looks or departures: must arrive
        }
    }

    void forget(int heroId) {
        views.remove(heroId);
    }

    private static double round(double v) {
        return Math.round(v * 100.0) / 100.0;
    }
}
