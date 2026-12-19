package com.towergame.server.world;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.HeroStats;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

/** Floor 1 run by the server: the maze, the ants, Tityus, the key and the stairs. */
class FloorSimTest {

    /** A floor with one hero in it (no network: what he is sent goes to `sent`). */
    static final class Rig {
        final Zone zone = new Zone("climb-test-1", null, false);
        final FloorSim sim;
        final Hero hero = new Hero(1, 1, "tester", null);
        final List<JsonObject> sent = new ArrayList<>();

        Rig(long seed, JsonObject save) {
            zone.floor = 1;
            sim = new FloorSim(1, zone, seed);
            zone.sim = sim;
            hero.save = save;
            hero.stats = HeroStats.from(save);
            hero.hp = hero.stats.maxHp();
            hero.zone = zone;
            zone.heroes.put(hero.id, hero);
            double[] p = sim.arrival();
            hero.x = p[0];
            hero.z = p[1];
            sim.tap = (h, json) -> sent.add(JsonParser.parseString(json).getAsJsonObject());
        }

        void run(double seconds) {
            for (int i = 0; i < seconds * 20; i++) sim.tick(0.05, i);
        }

        /** Every event of one kind sent so far. */
        List<JsonObject> events(String kind) {
            List<JsonObject> out = new ArrayList<>();
            for (JsonObject m : sent)
                if (m.get("type").getAsString().equals("ev"))
                    m.getAsJsonArray("e").forEach(e -> {
                        if (e.getAsJsonObject().get("k").getAsString().equals(kind)) out.add(e.getAsJsonObject());
                    });
            return out;
        }

        Monster nearestAnt() {
            Monster best = null;
            for (Monster m : sim.mobs.values())
                if (m != sim.guardian && (best == null || dist(m) < dist(best))) best = m;
            return best;
        }

        double dist(Monster m) {
            return Math.hypot(m.x - hero.x, m.z - hero.z);
        }

        /** Puts the hero right next to a monster, on free ground. */
        void standBy(Monster m) {
            double[] p = sim.map.freeSpot(m.x + 1.0, m.z, WalkMap.HERO_RADIUS);
            hero.x = p[0];
            hero.z = p[1];
        }
    }

    static JsonObject save(double weaponDamage) {
        return JsonParser.parseString("{\"level\":1,\"xp\":0,\"points\":0,\"stats\":{\"str\":20,\"agi\":20,\"vit\":20},"
                + "\"equipment\":{\"weapon\":{\"base\":\"facao\",\"slot\":\"weapon\",\"damage\":" + weaponDamage
                + ",\"plus\":0,\"durability\":40,\"rarity\":\"common\",\"affixes\":[]}}}").getAsJsonObject();
    }

    @Test
    void mazeIsConnectedAndTheStairsAreFarFromTheStart() {
        for (long seed = 1; seed <= 25; seed++) {
            Maze m = Maze.generate(7, 7, 0.06, new Random(seed));
            FloorMap map = new FloorMap(m);
            assertEquals(49, m.distFromStart.size(), "every cell is reachable");
            assertNotEquals(m.start, m.door);
            assertNotEquals(m.key, m.door);
            assertTrue(m.distFromStart.get(m.door) >= Math.ceil(m.maxDist() * 0.6), "stairs deep in the maze");
            for (Maze.Cell c : List.of(m.start, m.key, m.door))
                assertFalse(map.blocked(c.x(), c.z(), WalkMap.HERO_RADIUS, 0), "cell " + c + " centre is clear (seed " + seed + ")");
            map.updateFlow(m.key.x(), m.key.z());
            assertNotNull(map.flowDir(m.key.x() + 1.5, m.key.z()) , "a chase path leads to the key cell");
            assertTrue(m.blobs.size() > 150, "a forest grew along the walls");
        }
    }

    @Test
    void floorOneHasItsAntsAndTityusGuardsTheKey() {
        Rig r = new Rig(7, save(6));
        long ants = r.sim.mobs.values().stream().filter(m -> m.type.id().equals("ant")).count();
        assertEquals(54, ants);
        assertEquals("tityus", r.sim.guardian.type.id());
        assertEquals(5, r.sim.guardian.level);
        for (Monster m : r.sim.mobs.values()) {
            assertTrue(m.level >= 1 && (m.level <= 3 || m == r.sim.guardian));
            assertFalse(r.sim.map.blocked(m.x, m.z, m.radius(), 0.05), "monsters spawn on free ground");
        }
        JsonObject layout = r.sim.layout(r.hero);
        assertEquals(7, layout.getAsJsonArray("v").size());
        assertEquals(8, layout.getAsJsonArray("h").size());
        assertEquals(55, layout.getAsJsonArray("mobs").size());
    }

    @Test
    void antsTelegraphBiteAndPoisonAHeroWhoStandsStill() {
        Rig r = new Rig(11, save(6));
        r.standBy(r.nearestAnt());
        r.run(4.0);
        assertFalse(r.events("tele").isEmpty(), "attacks are telegraphed first");
        assertFalse(r.events("hurt").isEmpty(), "and then they land");
        assertTrue(r.hero.hp < r.hero.stats.maxHp());
        boolean poisoned = r.events("you").stream().anyMatch(e -> e.getAsJsonObject("fx").has("poison"));
        assertTrue(poisoned, "bullet ant venom");
        assertTrue(r.sent.stream().anyMatch(m -> m.get("type").getAsString().equals("mobs")), "monster moves are sent");
    }

    @Test
    void theHeroKillsAntsAndEarnsXp() {
        Rig r = new Rig(3, save(500));  // one swing kills
        Monster ant = r.nearestAnt();
        r.standBy(ant);
        r.sim.attack(r.hero, ant.x - r.hero.x, ant.z - r.hero.z);
        r.run(0.1);
        assertTrue(ant.dead);
        assertFalse(r.sim.mobs.containsKey(ant.id));
        List<JsonObject> deaths = r.events("die");
        assertFalse(deaths.isEmpty());
        assertTrue(deaths.get(0).get("xp").getAsLong() >= 1);
        assertTrue(r.hero.save.get("xp").getAsLong() >= 1 || r.hero.save.get("level").getAsInt() > 1, "the server keeps his XP too");
        // the swing has a cooldown: a second one right away does nothing
        Monster next = r.nearestAnt();
        r.standBy(next);
        double before = next.hp;
        r.sim.attack(r.hero, next.x - r.hero.x, next.z - r.hero.z);
        assertEquals(before, next.hp);
    }

    @Test
    void attacksDontReachFarMonsters() {
        Rig r = new Rig(5, save(500));
        Monster ant = r.nearestAnt();
        r.hero.x = ant.x + 8;
        r.hero.z = ant.z;
        r.sim.attack(r.hero, -1, 0);
        assertFalse(ant.dead);
    }

    @Test
    void tityusDropsTheKeyAndTheStairsOpenWithIt() {
        Rig r = new Rig(9, save(6));
        Monster t = r.sim.guardian;
        r.hero.x = r.sim.maze.door.x();
        r.hero.z = r.sim.maze.door.z();
        assertFalse(r.sim.atDoor(r.hero), "locked without the key");
        r.sim.damageMonster(t, 1e6, false, null);
        r.run(0.1);
        assertTrue(r.sim.keyOnGround);
        assertEquals(1, r.events("keydrop").size());
        r.sim.takeKey(r.hero);  // far away: nothing
        assertFalse(r.hero.hasKey);
        r.hero.x = r.sim.keyX + 1;
        r.hero.z = r.sim.keyZ;
        r.sim.takeKey(r.hero);
        assertTrue(r.hero.hasKey);
        assertFalse(r.sim.atDoor(r.hero), "not at the stairs yet");
        r.hero.x = r.sim.maze.door.x();
        r.hero.z = r.sim.maze.door.z();
        assertTrue(r.sim.atDoor(r.hero));
    }

    @Test
    void aHeroCanDieAndThenNothingHitsHim() {
        Rig r = new Rig(13, save(6));
        r.hero.hp = 1;
        r.standBy(r.nearestAnt());
        r.run(5.0);
        assertTrue(r.hero.dead);
        assertEquals(1, r.events("dead").size());
        int hurts = r.events("hurt").size();
        r.run(2.0);
        assertEquals(hurts, r.events("hurt").size());
    }

    @Test
    void stepsThroughTheForestAreBlocked() {
        Rig r = new Rig(17, save(6));
        Maze.Blob b = r.sim.maze.blobs.get(10);
        assertTrue(r.sim.map.blocked(b.x(), b.z(), WalkMap.HERO_RADIUS, 0.2));
        Maze.Cell s = r.sim.maze.start;
        assertFalse(r.sim.map.blocked(s.x(), s.z(), WalkMap.HERO_RADIUS, 0.2));
    }

    @Test
    void aFloorOfMonstersIsCheapToRun() {
        Rig r = new Rig(21, save(6));
        r.hero.hp = 1e9;  // stays alive in the middle of everything
        Maze.Cell mid = new Maze.Cell(3, 3);
        double[] p = r.sim.map.freeSpot(mid.x(), mid.z(), WalkMap.HERO_RADIUS);
        r.hero.x = p[0];
        r.hero.z = p[1];
        for (Monster m : r.sim.mobs.values()) m.aggro = true;  // the whole floor hunts him
        long t0 = System.nanoTime();
        r.run(10.0);
        double msPerTick = (System.nanoTime() - t0) / 1e6 / 200;
        assertTrue(msPerTick < 5.0, "a tick took " + msPerTick + " ms");
    }
}
