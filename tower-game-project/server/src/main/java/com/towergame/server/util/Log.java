package com.towergame.server.util;

import java.time.LocalTime;
import java.time.format.DateTimeFormatter;

/** Tiny console logger: "12:01:33 INFO  [net] message". */
public final class Log {
    private static final DateTimeFormatter TIME = DateTimeFormatter.ofPattern("HH:mm:ss");
    private static volatile boolean debug = "1".equals(System.getenv("TOWER_DEBUG"));

    private Log() {}

    public static void info(String tag, String msg) { print("INFO ", tag, msg); }
    public static void warn(String tag, String msg) { print("WARN ", tag, msg); }
    public static void error(String tag, String msg) { print("ERROR", tag, msg); }

    public static void error(String tag, String msg, Throwable t) {
        print("ERROR", tag, msg + ": " + t);
        if (debug) t.printStackTrace();
    }

    public static boolean debugOn() {
        return debug;
    }

    public static void debug(String tag, String msg) {
        if (debug) print("DEBUG", tag, msg);
    }

    private static void print(String level, String tag, String msg) {
        if (!level.startsWith("INFO") && !level.startsWith("DEBUG")) Metrics.logged(level.trim(), tag, msg);
        System.out.println(LocalTime.now().format(TIME) + " " + level + " [" + tag + "] " + msg);
    }
}
