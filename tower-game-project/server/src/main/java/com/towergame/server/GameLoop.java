package com.towergame.server;

import com.towergame.server.util.Log;
import com.towergame.server.world.World;

/** Fixed-rate tick (from Vampire Raiders' GameLoop): schedule from when a tick was due, not when it ran. */
public final class GameLoop implements Runnable {
    private final World world;
    private final int tickRate;
    private volatile boolean running;
    private double maxTickMs;
    private double sumTickMs;
    private int ticks;
    private double secMax, secSum;
    private int secTicks;

    public GameLoop(World world, int tickRate) {
        this.world = world;
        this.tickRate = tickRate;
    }

    @Override
    public void run() {
        running = true;
        com.towergame.server.util.Metrics.setTickRate(tickRate);
        long nanosPerTick = 1_000_000_000L / tickRate;
        long next = System.nanoTime();
        Log.info("loop", "game loop at " + tickRate + " ticks/second");
        while (running) {
            long now = System.nanoTime();
            if (now < next) {
                try {
                    Thread.sleep(Math.max(1, (next - now) / 1_000_000));
                } catch (InterruptedException e) {
                    break;
                }
                continue;
            }
            world.tick(1.0 / tickRate);
            double ms = (System.nanoTime() - now) / 1e6;
            maxTickMs = Math.max(maxTickMs, ms);
            sumTickMs += ms;
            secMax = Math.max(secMax, ms);
            secSum += ms;
            if (++secTicks == tickRate) {  // the Live tab's sample
                com.towergame.server.util.Metrics.sample(secSum / secTicks, secMax, secTicks, world.heroCount());
                secTicks = 0;
                secSum = 0;
                secMax = 0;
            }
            if (++ticks == tickRate * 60) {  // a line a minute
                Log.info("loop", String.format("%d online, tick avg %.2f ms, max %.2f ms",
                        world.heroCount(), sumTickMs / ticks, maxTickMs));
                ticks = 0;
                sumTickMs = 0;
                maxTickMs = 0;
            }
            next += nanosPerTick;
            if (now - next > nanosPerTick * 5) next = now;  // after a stall, skip ahead
        }
    }

    public void stop() {
        running = false;
    }
}
