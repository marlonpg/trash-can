package com.towergame.server.game;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.List;
import java.util.Map;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

/** Monsters are data (data/monsters.json) plus the Tower Studio's edits (game_data "monster/<id>"). */
class MonsterTypeTest {
    @AfterEach
    void backToTheBuild() {
        MonsterType.load(Map.of());
    }

    @Test
    void theServerShipsTheGamesMonsters() throws Exception {
        String game = Files.readString(Path.of("..", "data", "monsters.json"));
        String server = Files.readString(Path.of("src", "main", "resources", "monsters.json"));
        assertEquals(JsonParser.parseString(game), JsonParser.parseString(server),
                "server/src/main/resources/monsters.json must be a copy of data/monsters.json (the studio's Export writes both)");
        assertEquals(12, MonsterType.ALL.size());
        assertEquals(MonsterType.ALL.keySet(), MonsterType.BUILT_IN);
        MonsterType ant = MonsterType.ALL.get("ant");
        assertEquals(0.35, ant.hpMult);
        assertEquals("poison", ant.onHit().get(0).id());
        MonsterType coral = MonsterType.ALL.get("coral");
        assertEquals(List.of("slow", "poison"), coral.onHit().stream().map(MonsterType.Effect::id).toList(), "effects keep their order");
        assertEquals(0, MonsterType.STUDIO.size(), "nothing changed in the studio");
    }

    @Test
    void studioEditsApplyAndNewMonstersJoin() {
        JsonObject ant = MonsterType.ALL.get("ant").json.deepCopy();
        ant.addProperty("hp_mult", 0.5);
        JsonObject queen = ant.deepCopy();
        queen.addProperty("name", "Rainha-bala");
        queen.addProperty("rank", "elite");
        queen.addProperty("size", 1.4);
        JsonObject broken = ant.deepCopy();
        broken.addProperty("behavior", "teleporter");
        List<String> problems = MonsterType.load(Map.of(
                "monster/ant", ant.toString(),
                "monster/ant_queen", queen.toString(),
                "monster/oops", broken.toString(),
                "floor/1", "{}"));
        assertEquals(0.5, MonsterType.ALL.get("ant").hpMult, "the edit wins over the build");
        assertEquals("Rainha-bala", MonsterType.ALL.get("ant_queen").name, "a studio-made monster joins");
        assertFalse(MonsterType.BUILT_IN.contains("ant_queen"));
        assertFalse(MonsterType.ALL.containsKey("oops"), "a broken one is skipped");
        assertEquals(1, problems.size());
        assertTrue(problems.get(0).contains("behavior"), problems.toString());
        assertEquals(List.of("ant", "ant_queen").stream().sorted().toList(),
                MonsterType.STUDIO.keySet().stream().sorted().toList(), "the game gets the changed and new ones with the floor");
        MonsterType.load(Map.of());
        assertEquals(0.35, MonsterType.ALL.get("ant").hpMult, "removing the edit brings the build's back");
        assertFalse(MonsterType.ALL.containsKey("ant_queen"));
    }

    @Test
    void definitionsTheGameCantRunAreRefused() {
        JsonObject ok = MonsterType.ALL.get("armadeira").json.deepCopy();
        MonsterType.check("armadeira_2", ok);
        assertThrows(IllegalArgumentException.class, () -> MonsterType.check("Bad Id", ok));
        for (String bad : List.of(
                "{\"name\":\"x\",\"behavior\":\"teleporter\"}",
                "{\"name\":\"\"}",
                "{\"name\":\"x\",\"hp_mult\":0}",
                "{\"name\":\"x\",\"pounce_range\":[5,2]}",
                "{\"name\":\"x\",\"on_hit\":{\"poison\":{\"dps\":0.2,\"time\":0}}}",
                "{\"name\":\"x\",\"on_hit\":{\"fire\":{\"time\":2}}}",
                "{\"name\":\"x\",\"drops\":[{\"item\":\"no_such_item\",\"chance\":0.1}]}",
                "{\"name\":\"x\",\"drops\":[{\"item\":\"facao\",\"chance\":1.5}]}",
                "{\"name\":\"x\",\"drops\":[{\"item\":\"facao\",\"chance\":0.5,\"rarity\":\"legendary\"}]}"))
            assertThrows(IllegalArgumentException.class, () -> MonsterType.check("x_x", JsonParser.parseString(bad).getAsJsonObject()), bad);
    }

    @Test
    void namedDropsRollTheirItem() {
        String base = Items.BASES.keySet().stream().filter(b -> !b.equals("facao")).findFirst().orElseThrow();
        var drops = List.of(new MonsterType.Drop(base, 1.0, "rare"), new MonsterType.Drop("facao", 0.0001, ""));
        Random rng = new Random(7);
        int facoes = 0;
        for (int i = 0; i < 200; i++) {
            List<JsonObject> got = Items.namedDrops(drops, 12, rng, 0);
            JsonObject first = got.get(0).getAsJsonObject("item");
            assertEquals(base, Items.str(first, "base", ""), "always the named item");
            assertEquals("rare", Items.str(first, "rarity", ""), "of the set rarity");
            assertEquals(12, (int) Items.num(first, "ilvl", 0), "at the monster's level");
            facoes += got.size() - 1;
        }
        assertTrue(facoes < 3, "a 0.01% drop is rare");
        for (String r : List.of("common", "magic", "unique")) {
            JsonObject it = Items.itemOfBase("facao", 5, new Random(1), 0, r);
            assertEquals(r, Items.str(it, "rarity", ""));
        }
    }
}
