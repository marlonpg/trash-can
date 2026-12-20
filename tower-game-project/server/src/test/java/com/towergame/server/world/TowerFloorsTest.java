package com.towergame.server.world;

import com.google.gson.JsonArray;
import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.towergame.server.game.Character;
import org.junit.jupiter.api.Test;

import java.util.ArrayList;
import java.util.List;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

/** Floors 2-5 run by the server: the open forest, water, the animals, the altar and the Curupira. */
class TowerFloorsTest {

    static final class Rig {
        final Zone zone = new Zone("climb-test", null, false);
        final FloorSim sim;
        final Hero hero = new Hero(1, 1, "tester", null);
        final List<JsonObject> sent = new ArrayList<>();

        Rig(int floor, long seed) {
            this(FloorBook.defaults().get(floor), seed);
        }

        Rig(FloorDef def, long seed) {
            zone.floor = def.n;
            sim = new FloorSim(def, zone, seed);
            zone.sim = sim;
            hero.ch = Character.fromJson(FloorSimTest.save(6));
            hero.stats = hero.ch.heroStats();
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

        List<JsonObject> events(String kind) {
            List<JsonObject> out = new ArrayList<>();
            for (JsonObject m : sent)
                if (m.get("type").getAsString().equals("ev"))
                    m.getAsJsonArray("e").forEach(e -> {
                        if (e.getAsJsonObject().get("k").getAsString().equals(kind)) out.add(e.getAsJsonObject());
                    });
            return out;
        }

        Monster first(String type) {
            return sim.mobs.values().stream().filter(m -> m.type.id.equals(type)).findFirst().orElseThrow(() -> new AssertionError("no " + type));
        }

        /** The hero next to a monster (on free ground), everything else asleep far away. */
        void standBy(Monster m, double d) {
            for (Monster o : new ArrayList<>(sim.mobs.values())) if (o != m) sim.mobs.remove(o.id);
            double[] p = sim.map.freeSpot(m.x + d, m.z, WalkMap.HERO_RADIUS);
            hero.x = p[0];
            hero.z = p[1];
        }
    }

    @Test
    void monsterLevelsFollowTheFloorsAndEachMonstersOwnRange() {
        var f = FloorBook.defaults();
        assertArrayEquals(new int[]{5, 8}, new int[]{f.get(2).lvlMin, f.get(2).lvlMax});
        assertEquals(12, f.get(2).bossLevel);
        assertArrayEquals(new int[]{11, 13}, f.get(3).levelsOf("piranha"));
        assertArrayEquals(new int[]{12, 14}, f.get(3).levelsOf("poraque"));
        assertArrayEquals(new int[]{11, 14}, f.get(3).levelsOf("armadeira"), "a monster without its own range: the floor's");
        assertEquals(16, f.get(3).bossLevel);
        assertEquals(19, f.get(4).eliteLevel);
        assertEquals(22, f.get(4).bossLevel);
        assertEquals(28, f.get(5).bossLevel);
        JsonObject bad = FloorBook.defaultJson(3).deepCopy();
        bad.getAsJsonObject("spawns").add("levels", JsonParser.parseString("{\"nobody\": [1, 2]}"));
        assertThrows(IllegalArgumentException.class, () -> new FloorDef(3, bad), "an unknown monster's range is refused");
    }

    @Test
    void everyDefaultFloorBuildsAndCanBeWalked() {
        for (int n = 1; n <= FloorBook.FLOORS; n++) {
            FloorDef def = FloorBook.defaults().get(n);
            FloorBook.check(n, def.json);
            for (long seed = 1; seed <= 6; seed++) {
                Rig r = new Rig(n, seed);
                assertFalse(r.sim.map.blocked(r.hero.x, r.hero.z, WalkMap.HERO_RADIUS, 0.05), "floor " + n + " seed " + seed + ": he arrives on free ground");
                assertNotNull(r.sim.guardian, "floor " + n + " has its guardian");
                for (Monster m : r.sim.mobs.values()) {
                    if (!m.type.flying()) assertFalse(r.sim.map.blocked(m.x, m.z, m.radius(), 0.1), "floor " + n + ": " + m.type.id + " on free ground");
                    if (m.type.water()) assertTrue(r.sim.map.inWater(m.homeX, m.homeZ) || r.sim.map.inWater(m.x, m.z), "water animals live in the water");
                }
                JsonObject layout = r.sim.layout(r.hero);
                assertEquals(def.name, layout.get("name").getAsString());
                assertTrue(layout.has("theme"));
            }
        }
    }

    @Test
    void openForestFloorsHaveTheirAnimalsWaterAndLandmarks() {
        Rig two = new Rig(2, 5);
        assertEquals("mask", two.sim.plan.kind);
        assertEquals("jararaca", two.sim.guardian.type.id);
        assertTrue(two.sim.mobs.values().stream().anyMatch(m -> m.type.id.equals("coral") && m.hidden), "corals lie hidden");
        assertTrue(two.sim.plan.objects.stream().anyMatch(o -> o.get("t").getAsString().equals("prop")), "landmark set pieces");
        assertNotNull(two.sim.altar, "an altar");
        Rig three = new Rig(3, 5);
        long wet = three.sim.plan.areas.stream().filter(FloorPlan.Area::wet).count();
        assertTrue(wet >= 5, "the flooded forest is flooded");
        assertTrue(three.sim.mobs.values().stream().anyMatch(m -> m.type.id.equals("piranha")));
        Rig four = new Rig(4, 5);
        assertNotNull(four.sim.elite);
        assertEquals("jacare", four.sim.elite.type.id);
        assertTrue(four.sim.mobs.values().stream().filter(m -> m.type.id.equals("abelha")).count() >= 62);
        JsonObject layout = four.sim.layout(four.hero);
        assertTrue(layout.getAsJsonArray("col").size() > 400, "the forest edge is sent as colliders");
        Terrain t = Terrain.decode(layout.get("grid").getAsString(), four.sim.plan.terrain.w, four.sim.plan.terrain.h, 2);
        assertArrayEquals(four.sim.plan.terrain.px, t.px, "the map survives the trip");
    }

    @Test
    void theCoralHidesUntilYouComeCloseAndNumbsYou() {
        Rig r = new Rig(2, 11);
        Monster coral = r.first("coral");
        r.standBy(coral, 6.0);
        r.run(1.0);
        assertTrue(coral.hidden, "still hidden at 6 m");
        r.standBy(coral, 1.2);
        r.run(4.0);
        assertFalse(coral.hidden, "revealed up close");
        assertFalse(r.events("fx").isEmpty(), "the client sees it appear");
        assertTrue(r.events("hurt").size() > 0);
        assertTrue(r.events("you").stream().anyMatch(e -> e.getAsJsonObject("fx").has("slow")), "neurotoxin: numb");
    }

    @Test
    void thePoraqueStunsAndHoldsHimInPlace() {
        Rig r = new Rig(3, 3);
        Monster eel = r.first("poraque");
        r.standBy(eel, 1.5);
        boolean stunned = false;
        for (int i = 0; i < 80 && !stunned; i++) {
            r.run(0.05);
            stunned = r.hero.effects.containsKey("stun");
        }
        assertTrue(stunned, "the discharge stuns");
        assertEquals(0.0, r.sim.moveMult(r.hero), "a stunned hero can't move (World checks his steps)");
        assertTrue(r.events("tele").stream().anyMatch(e -> e.get("s").getAsString().equals("circle")));
    }

    @Test
    void theSucuriGrabsAndLetsGoWhenHitHard() {
        Rig r = new Rig(3, 7);
        Monster s = r.sim.guardian;
        assertEquals("sucuri", s.type.id);
        r.standBy(s, 2.0);
        s.aggro = true;
        for (int i = 0; i < 200 && s.grabbed == null; i++) r.run(0.05);
        assertSame(r.hero, s.grabbed, "she grabs him");
        assertTrue(r.hero.effects.containsKey("grab"));
        r.sim.damageMonster(s, s.maxHp * 0.07, false, r.hero);
        assertNull(s.grabbed, "a hard hit breaks the hold");
        assertFalse(r.hero.effects.containsKey("grab"));
    }

    @Test
    void beesFlyOverTheForestAndTheirVenomAddsUp() {
        Rig r = new Rig(4, 9);
        Monster bee = r.first("abelha");
        assertTrue(bee.type.flying());
        r.standBy(bee, 1.0);
        bee.aggro = true;
        r.hero.hp = 1e6;
        r.run(6.0);
        double[] poison = r.hero.effects.get("poison");
        assertNotNull(poison, "stung");
        assertTrue(poison[1] > bee.damage * 0.25 + 0.01, "the stings stack up");
    }

    @Test
    void theOncaRoarsWhenHurt() {
        Rig r = new Rig(4, 13);
        Monster onca = r.sim.guardian;
        r.standBy(onca, 2.0);
        onca.aggro = true;
        r.sim.damageMonster(onca, onca.maxHp * 0.55, false, r.hero);
        r.run(0.2);
        assertTrue(onca.enraged);
        assertTrue(r.events("fx").stream().anyMatch(e -> e.get("f").getAsString().equals("roar")));
    }

    @Test
    void theCurupiraCallsTheAnimalsRaisesVinesAndFalls() {
        Rig r = new Rig(5, 1);
        Monster c = r.sim.guardian;
        assertEquals("curupira", c.type.id);
        assertTrue(r.sim.def.last);
        r.hero.hp = 1e6;
        r.standBy(c, 7.0);
        c.aggro = true;
        r.run(6.0);
        assertFalse(r.events("vines").isEmpty(), "he whistles: vines");
        int before = r.sim.mobs.size();
        r.sim.damageMonster(c, c.maxHp * 0.31, false, r.hero);
        assertEquals(before + 3, r.sim.mobs.size(), "at 70% he calls 3 animals");
        r.run(0.05);
        assertEquals(3, r.events("spawn").size());
        r.sim.damageMonster(c, c.maxHp * 0.35, false, r.hero);
        assertTrue(c.enraged);
        assertFalse(r.sim.atDoor(r.hero));
        r.sim.damageMonster(c, 1e9, false, r.hero);
        r.run(0.1);
        assertTrue(r.sim.won);
        assertEquals(1, r.events("won").size());
        assertTrue(r.sim.mobs.isEmpty(), "his animals are freed");
        assertTrue(r.hero.ch.curupiraDefeated);
        assertFalse(r.sim.keyOnGround, "no key on the last floor");
        r.hero.x = r.sim.plan.stairs.x();
        r.hero.z = r.sim.plan.stairs.z();
        assertTrue(r.sim.atDoor(r.hero), "the way out is open");
    }

    @Test
    void altarsWakeWhenYouStepOnThem() {
        Rig r = new Rig(2, 21);
        FloorSim.Altar a = r.sim.altar;
        assertNotNull(a);
        r.sim.altar = new FloorSim.Altar("ossos", a.x, a.z);
        r.hero.ch.potions = 0;
        r.hero.hp = 10;
        r.hero.x = a.x + 0.5;
        r.hero.z = a.z;
        r.run(0.1);
        assertTrue(r.sim.altar.used);
        assertEquals(2, r.hero.ch.potions, "Altar de Ossos: potions");
        assertEquals(r.hero.stats.maxHp(), r.hero.hp, 0.01, "and his wounds close");
        assertEquals(1, r.events("altar").size());
        r.run(1.0);
        assertEquals(1, r.events("altar").size(), "once only");
    }

    @Test
    void anArdenteChampionLeavesBurningGround() {
        Rig r = new Rig(1, 5);
        Monster ant = r.sim.mobs.values().stream().filter(m -> m != r.sim.guardian).findFirst().orElseThrow();
        Monster champ = new Monster(9999, ant.type, 2, "ardente", ant.x, ant.z);
        r.sim.mobs.put(champ.id, champ);
        r.standBy(champ, 0.8);
        r.hero.hp = 1e6;
        r.sim.damageMonster(champ, 1e9, false, r.hero);
        r.run(1.2);
        assertEquals(1, r.events("fire").size());
        assertTrue(r.hero.hp < 1e6, "standing in the fire hurts");
    }

    @Test
    void waterSlowsTheHero() {
        Rig r = new Rig(3, 2);
        FloorPlan.Area wet = r.sim.plan.areas.stream().filter(FloorPlan.Area::wet).findFirst().orElseThrow();
        Terrain t = r.sim.plan.terrain;
        double[] spot = null;
        for (int i = 0; i < t.px.length && spot == null; i++)
            if (t.px[i] == Terrain.WATER) spot = new double[] {(i % t.w + 0.5) / t.ppm, (i / t.w + 0.5) / t.ppm};
        assertNotNull(spot, "flooded area at " + wet);
        r.hero.x = spot[0];
        r.hero.z = spot[1];
        assertTrue(r.sim.moveMult(r.hero) < 1.0, "slower in the water");
    }

    /** A hand-made map: what the editor saves. */
    static JsonObject painted(boolean wallOffTheBoss) {
        int w = 40, h = 30;
        Terrain t = new Terrain(w * 2, h * 2, 2);
        t.disc(10, 15, 7, Terrain.GROUND, -1);
        t.disc(30, 15, 7, Terrain.GROUND, -1);
        if (!wallOffTheBoss) for (double x = 10; x <= 30; x += 0.5) t.disc(x, 15, 1.8, Terrain.TRAIL, -1);
        t.disc(30, 18, 2.5, Terrain.WATER, -1);
        JsonObject o = JsonParser.parseString("""
                {"name": "Test glade", "levels": [2, 4], "theme": {}, "altar": true,
                 "spawns": {"count": 6, "groups": [2, 3], "pool": {"armadeira": 1}},
                 "boss": {"type": "jararaca", "level": 6},
                 "objects": [{"t": "start", "x": 6, "z": 15}, {"t": "stairs", "x": 33, "z": 11},
                             {"t": "boss", "x": 30, "z": 14},
                             {"t": "pack", "x": 12, "z": 12, "mob": "coral", "n": 3, "lvl": 3},
                             {"t": "pack", "x": 30, "z": 18, "mob": "piranha", "n": 2},
                             {"t": "chest", "x": 9, "z": 19},
                             {"t": "prop", "x": 11, "z": 18, "id": "kapok", "s": 1.2},
                             {"t": "text", "x": 30, "z": 15, "r": 5, "text": "The snake's glade."}]}""").getAsJsonObject();
        JsonObject map = new JsonObject();
        map.addProperty("kind", "painted");
        map.addProperty("w", w);
        map.addProperty("h", h);
        map.addProperty("ppm", 2);
        map.addProperty("grid", t.encode());
        o.add("map", map);
        return o;
    }

    @Test
    void handMadeMapsAreBuiltAsDrawn() {
        FloorDef def = FloorBook.check(2, painted(false));
        Rig r = new Rig(def, 1);
        assertEquals("jararaca", r.sim.guardian.type.id);
        assertEquals(30, r.sim.guardian.x, 1.5);
        assertEquals(3, r.sim.mobs.values().stream().filter(m -> m.type.id.equals("coral")).count());
        assertTrue(r.sim.mobs.values().stream().filter(m -> m.type.id.equals("coral")).allMatch(m -> m.level == 3));
        assertTrue(r.sim.mobs.values().stream().anyMatch(m -> m.type.id.equals("piranha")));
        assertTrue(r.sim.mobs.values().stream().filter(m -> m.type.id.equals("armadeira")).count() >= 6, "random packs too");
        assertTrue(r.sim.drops.values().stream().anyMatch(d -> d.type().equals("chest")));
        assertEquals(6, r.hero.x, 4.0);
        JsonArray objects = r.sim.layout(r.hero).getAsJsonArray("objects");
        assertTrue(objects.toString().contains("kapok") && objects.toString().contains("snake's glade"));
        // the forest is the same as drawn: the middle of the left glade is open, far outside is not
        assertFalse(r.sim.map.blocked(10, 15, WalkMap.HERO_RADIUS, 0));
        assertTrue(r.sim.map.blocked(20, 4, WalkMap.HERO_RADIUS, 0) || r.sim.map.navBlockedAt(20, 4));
    }

    @Test
    void aMapWhereTheBossCantBeReachedIsRefused() {
        IllegalArgumentException e = assertThrows(IllegalArgumentException.class, () -> FloorBook.check(2, painted(true)));
        assertTrue(e.getMessage().contains("boss"), e.getMessage());
        JsonObject noStairs = painted(false);
        noStairs.getAsJsonArray("objects").remove(1);
        assertThrows(IllegalArgumentException.class, () -> FloorBook.check(2, noStairs));
        JsonObject badMonster = painted(false);
        badMonster.getAsJsonObject("boss").addProperty("type", "dragon");
        assertThrows(IllegalArgumentException.class, () -> FloorBook.check(2, badMonster));
    }

    @Test
    void theDatabaseFloorsReplaceTheDefaultsAndBrokenOnesAreIgnored() {
        java.util.Map<String, String> docs = new java.util.HashMap<>();
        docs.put(FloorBook.docName(2), painted(false).toString());
        docs.put(FloorBook.docName(3), "{ broken");
        FloorBook b = FloorBook.from(docs);
        assertEquals("Test glade", b.get(2).name);
        assertEquals(FloorBook.defaults().get(3).name, b.get(3).name);
        assertEquals(FloorBook.defaults().get(1).name, b.get(1).name);
    }

    @Test
    void theBusiestFloorIsCheapToRun() {
        Rig r = new Rig(4, 21);
        r.hero.hp = 1e9;
        FloorPlan.Area mid = r.sim.plan.areas.get(r.sim.plan.areas.size() / 2);
        r.hero.x = mid.x();
        r.hero.z = mid.z();
        for (Monster m : r.sim.mobs.values()) m.aggro = true;
        r.run(2.0);  // warm up
        long t0 = System.nanoTime();
        r.run(10.0);
        double msPerTick = (System.nanoTime() - t0) / 1e6 / 200;
        assertTrue(msPerTick < 5.0, "a tick took " + msPerTick + " ms");
    }

    /** Every map the generator rolls (with no fixed maps) can be walked: the hero fits to the boss and the stairs. */
    @Test
    void randomRollsAreAlwaysWalkable() {
        for (int n = 2; n <= 4; n++) {
            FloorDef def = FloorBook.defaults().get(n);
            for (long seed = 1; seed <= 40; seed++)
                assertNull(FloorBook.problems(FloorPlan.build(def, new Random(seed * 7919))), "floor " + n + " seed " + seed);
        }
    }

    @Test
    void floorsShipTenCheckedMapsAndClimbsPickOne() {
        for (int n = 1; n <= 4; n++) {
            FloorDef def = FloorBook.defaults().get(n);
            assertEquals(10, def.variants.size(), "floor " + n);
            for (FloorDef v : def.variants) assertNotNull(v.seed);
        }
        FloorDef two = FloorBook.defaults().get(2);
        FloorDef v = two.variants.get(3);
        // a fixed seed is the same map on every climb, whatever the climb's own seed
        FloorSim a = new Rig(v, 1).sim, b = new Rig(v, 99).sim;
        assertEquals(a.plan.terrain.encode(), b.plan.terrain.encode());
        assertEquals(4, a.layout(new Rig(v, 1).hero).get("variant").getAsInt());
        java.util.Set<Integer> picked = new java.util.HashSet<>();
        Random r = new Random(5);
        for (int i = 0; i < 200; i++) picked.add(two.pick(r).variant);
        assertEquals(10, picked.size(), "all ten maps come up");
    }

    @Test
    void aFloorCanMixSeedsAndHandMadeMaps() {
        JsonObject floor = FloorBook.defaultJson(2);
        JsonObject hand = painted(false);
        JsonArray vs = new JsonArray();
        JsonObject s = new JsonObject();
        s.addProperty("seed", floor.getAsJsonArray("variants").get(0).getAsJsonObject().get("seed").getAsLong());
        vs.add(s);
        JsonObject h = new JsonObject();
        h.add("map", hand.get("map"));
        h.add("objects", hand.get("objects"));
        vs.add(h);
        floor.add("variants", vs);
        FloorDef def = FloorBook.check(2, floor);
        assertEquals(2, def.variants.size());
        FloorSim sim = new Rig(def.variants.get(1), 3).sim;
        assertEquals("mask", sim.plan.kind);
        assertEquals(40, sim.plan.width, 0.01, "the hand-made one is the drawn 40 x 30 m map");
        assertEquals("jararaca", sim.guardian.type.id, "with the floor's boss");
        // a broken map is refused by its number
        JsonObject bad = h.deepCopy();
        bad.add("map", painted(true).get("map"));
        vs.add(bad);
        IllegalArgumentException e = assertThrows(IllegalArgumentException.class, () -> FloorBook.check(2, floor));
        assertTrue(e.getMessage().startsWith("map 3"), e.getMessage());
    }

    /** The player's screen shows monsters a little late: a swing at where it was 0.15 s ago counts; 0.5 s ago doesn't. */
    @Test
    void swingsAreLagCompensated() {
        Rig r = new Rig(1, 5);
        Monster ant = r.sim.mobs.values().stream().filter(m -> m != r.sim.guardian).findFirst().orElseThrow();
        r.standBy(ant, 1.6);
        r.sim.mobs.remove(r.sim.guardian.id);
        r.hero.fx = Math.signum(ant.x - r.hero.x);
        r.hero.fz = 0;
        double hx = r.hero.x;
        // it was right in front of him 0.15 s ago (what his screen shows); now it is 6 m behind him
        ant.remember(r.sim.time);
        r.sim.time += 0.15;
        ant.x = hx - r.hero.fx * 6.0;
        ant.remember(r.sim.time);
        double hp = ant.hp;
        r.sim.attack(r.hero, r.hero.fx, 0);
        assertTrue(ant.hp < hp, "the swing meets it where his screen showed it");
        // but not where it was half a second ago
        r.sim.time += 0.5;
        ant.remember(r.sim.time);
        hp = ant.hp;
        r.hero.nextAttack = 0;
        r.sim.attack(r.hero, r.hero.fx, 0);
        assertEquals(hp, ant.hp, 1e-9, "too old: no hit");
    }

    /** Bug: cooldowns in floor time came along from the floor before (whose clock was far ahead): no damage. */
    @Test
    void cooldownsFromTheFloorBeforeDontBlockSwings() {
        Rig r = new Rig(2, 4);
        Monster m = r.sim.mobs.values().stream().filter(x -> x != r.sim.guardian && !x.hidden).findFirst().orElseThrow();
        r.standBy(m, 1.2);
        r.hero.fx = Math.signum(m.x - r.hero.x);
        r.hero.fz = 0;
        r.hero.nextAttack = 300;  // five minutes spent on floor 1
        r.hero.nextSkill = 300;
        r.sim.arrive(r.hero);     // (World does this when he comes up the stairs)
        double hp = m.hp;
        r.sim.attack(r.hero, r.hero.fx, 0);
        assertTrue(m.hp < hp, "his first swing on the new floor hits");
        hp = m.hp;
        r.sim.skill(r.hero);
        assertTrue(m.hp < hp, "and so does his spin");
    }

    @Test
    void terrainRoundTrip() {
        Terrain t = new Terrain(50, 40, 2);
        Random rng = new Random(3);
        for (int i = 0; i < 30; i++) t.disc(rng.nextDouble() * 25, rng.nextDouble() * 20, rng.nextDouble() * 4, (byte) rng.nextInt(4), -1);
        Terrain back = Terrain.decode(t.encode(), 50, 40, 2);
        assertArrayEquals(t.px, back.px);
        assertThrows(IllegalArgumentException.class, () -> Terrain.decode("G10", 50, 40, 2));
        assertThrows(IllegalArgumentException.class, () -> Terrain.decode("X2000", 50, 40, 2));
    }
}
