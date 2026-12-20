package com.towergame.server.net;

import com.towergame.server.util.Log;

import java.io.IOException;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.ArrayDeque;

/**
 * One connected client. Messages are newline-terminated JSON (same as Vampire Raiders).
 *
 * Sending never blocks the game loop: each connection has its own virtual sender thread.
 * Events are delivered in order; for world states only the newest is kept, since an older one
 * is useless (a slow phone then just gets fewer, fresher states).
 */
public final class Connection {
    private static final int MAX_PENDING_EVENTS = 2000;

    public final int id;
    public final String address;
    private final Socket socket;
    private final OutputStream out;

    private final Object lock = new Object();
    private final ArrayDeque<String> events = new ArrayDeque<>();
    private String state;
    private boolean closed;
    /** Close once what's queued is sent (a last message: kicked, banned). */
    private boolean closing;

    volatile long lastHeard = System.currentTimeMillis();

    /** When the client last sent anything (epoch ms). */
    public long lastHeardMs() {
        return lastHeard;
    }

    /** Set once logged in (read by the network thread, written by the login thread). */
    volatile long accountId = -1;
    volatile boolean loggingIn;

    // simple token bucket against message floods (see Vampire Raiders' security notes)
    private double tokens = 60;
    private long lastRefill = System.nanoTime();

    Connection(int id, Socket socket) throws IOException {
        this.id = id;
        this.socket = socket;
        this.address = socket.getInetAddress().getHostAddress();
        this.out = socket.getOutputStream();
        Thread.ofVirtual().name("send-" + id).start(this::sendLoop);
    }

    public boolean isLoggedIn() {
        return accountId >= 0;
    }

    public long accountId() {
        return accountId;
    }

    /** Queue a message (delivered in order). */
    public void send(String json) {
        synchronized (lock) {
            if (closed || closing) return;
            if (events.size() >= MAX_PENDING_EVENTS) {
                Log.warn("net", "client " + id + " is not reading; closing");
                closeLocked();
                return;
            }
            events.add(json);
            lock.notify();
        }
    }

    /** Queue a world state, replacing one that was not written yet. */
    public void sendState(String json) {
        synchronized (lock) {
            if (closed || closing) return;
            state = json;
            lock.notify();
        }
    }

    /** False when the client sends more than ~40 messages a second for a while. */
    boolean allowMessage() {
        long now = System.nanoTime();
        tokens = Math.min(60, tokens + (now - lastRefill) / 1e9 * 40);
        lastRefill = now;
        if (tokens < 1) return false;
        tokens -= 1;
        return true;
    }

    public void close() {
        synchronized (lock) {
            closeLocked();
        }
    }

    /** Sends what's queued (e.g. a "kicked" message), then closes. Nothing more is queued meanwhile. */
    public void closeAfterSending() {
        synchronized (lock) {
            if (closed) return;
            closing = true;
            lock.notifyAll();
        }
    }

    public boolean isClosed() {
        synchronized (lock) {
            return closed;
        }
    }

    private void closeLocked() {
        if (closed) return;
        closed = true;
        events.clear();
        state = null;
        lock.notifyAll();
        try {
            socket.close();  // also ends the reader thread
        } catch (IOException ignored) {
        }
    }

    private void sendLoop() {
        StringBuilder batch = new StringBuilder();
        try {
            while (true) {
                synchronized (lock) {
                    while (!closed && !closing && events.isEmpty() && state == null) lock.wait();
                    if (closed) return;
                    if (closing && events.isEmpty()) {
                        closeLocked();
                        return;
                    }
                    for (String e : events) batch.append(e).append('\n');
                    events.clear();
                    if (state != null && !closing) batch.append(state).append('\n');
                    state = null;
                }
                out.write(batch.toString().getBytes(StandardCharsets.UTF_8));
                out.flush();
                batch.setLength(0);
            }
        } catch (IOException e) {
            close();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        }
    }
}
