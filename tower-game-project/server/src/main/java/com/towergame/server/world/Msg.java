package com.towergame.server.world;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;
import com.google.gson.JsonPrimitive;

/** Small helpers to read and build JSON messages. */
public final class Msg {
    private Msg() {}

    public static String str(JsonObject o, String key) {
        JsonElement e = o.get(key);
        return (e != null && e.isJsonPrimitive()) ? e.getAsString() : "";
    }

    /** NaN when missing or not a number. */
    public static double num(JsonObject o, String key) {
        JsonElement e = o.get(key);
        if (e == null || !e.isJsonPrimitive() || !e.getAsJsonPrimitive().isNumber()) return Double.NaN;
        return e.getAsDouble();
    }

    /** Msg.obj("type", "pong", "t", 12) -> {"type":"pong","t":12} */
    public static String obj(Object... kv) {
        JsonObject o = new JsonObject();
        for (int i = 0; i + 1 < kv.length; i += 2) {
            Object v = kv[i + 1];
            String k = (String) kv[i];
            if (v instanceof Number n) o.add(k, new JsonPrimitive(n));
            else if (v instanceof Boolean b) o.addProperty(k, b);
            else if (v instanceof JsonElement j) o.add(k, j);
            else o.addProperty(k, String.valueOf(v));
        }
        return o.toString();
    }
}
