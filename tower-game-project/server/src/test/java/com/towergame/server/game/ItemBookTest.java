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
import java.util.regex.Matcher;
import java.util.regex.Pattern;

import static org.junit.jupiter.api.Assertions.*;

/** Items are data (data/items.json) plus the Tower Studio's edits (game_data "item/<id>"): drafts, live, retired. */
class ItemBookTest {
    @AfterEach
    void backToTheBuild() {
        Items.load(Map.of());
    }

    static JsonObject def(String json) {
        return JsonParser.parseString(json).getAsJsonObject();
    }

    @Test
    void everyItemOfTheBuildPassesTheStudiosCheck() {
        assertEquals(Items.BUILT_IN, Items.BASES.keySet());
        for (var e : Items.defaults().entrySet()) {
            Items.check(e.getKey(), e.getValue());
            JsonObject entry = Items.gameEntry(e.getKey(), e.getValue());
            entry.remove("id");
            assertEquals(e.getValue(), entry, "the studio writes " + e.getKey() + " back exactly as data/items.json has it");
        }
        assertEquals(0, Items.STUDIO.size());
    }

    @Test
    void theSetsAreTheGamesSets() throws Exception {
        String gd = Files.readString(Path.of("..", "scripts", "game_data.gd")).replace("\r\n", "\n");
        String block = gd.substring(gd.indexOf("const SETS := {"), gd.indexOf("\n}\n", gd.indexOf("const SETS := {")));
        Matcher m = Pattern.compile("^\\t\"(\\w+)\":", Pattern.MULTILINE).matcher(block);
        List<String> sets = m.results().map(r -> r.group(1)).toList();
        assertEquals(sets, Items.SETS, "Items.SETS must list game_data.gd SETS");
    }

    @Test
    void draftsAreOnlyInTheStudioPublishedItemsDropAndRetiredOnesStop() {
        String bow = "{\"slot\":\"weapon\",\"name\":\"Arco Curto\",\"model\":\"arco_curto\",\"damage\":0.95,\"desc\":\"A short bow.\"";
        Items.load(Map.of("item/arco_curto", bow + ",\"draft\":true,\"art_brief\":\"curved wood\"}"));
        assertTrue(Items.DEFS.containsKey("arco_curto"));
        assertFalse(Items.BASES.containsKey("arco_curto"), "a draft doesn't drop");
        assertEquals(0, Items.STUDIO.size(), "nor does the game hear of it");

        Items.load(Map.of("item/arco_curto", bow + ",\"min_level\":3}"));
        assertTrue(Items.BASES.containsKey("arco_curto"));
        assertEquals(def(bow + ",\"min_level\":3}"), Items.STUDIO.getAsJsonObject("arco_curto"), "the game learns it");
        assertTrue(Items.basesFor("weapon", 3).contains("arco_curto"));
        assertFalse(Items.basesFor("weapon", 2).contains("arco_curto"), "min level");
        boolean dropped = false;
        Random rng = new Random(5);
        for (int i = 0; i < 400 && !dropped; i++) dropped = "arco_curto".equals(Items.str(Items.randomWeapon(5, rng, 0), "base", ""));
        assertTrue(dropped, "it drops as random loot");
        var named = Items.namedDrops(List.of(new MonsterType.Drop("arco_curto", 1.0, "magic")), 4, new Random(1), 0);
        assertEquals("Arco Curto", Items.str(named.get(0).getAsJsonObject("item"), "name", ""));

        JsonObject held = Items.itemOfBase("arco_curto", 4, new Random(2), 0, "");
        Items.load(Map.of("item/arco_curto", bow + ",\"retired\":true}"));
        assertFalse(Items.basesFor("weapon", 50).contains("arco_curto"), "retired: no longer rolled");
        assertTrue(Items.namedDrops(List.of(new MonsterType.Drop("arco_curto", 1.0, "")), 4, new Random(1), 0).isEmpty());
        assertEquals("arco_curto", Items.str(Items.fixItem(held), "base", ""), "the ones players hold stay what they are");
        assertTrue(Items.STUDIO.getAsJsonObject("arco_curto").get("retired").getAsBoolean(), "the game hears it's retired");
    }

    @Test
    void editsOfBuiltInItemsApplyAndBrokenOnesAreSkipped() {
        JsonObject facao = Items.defaults().get("facao");
        facao.addProperty("damage", 1.2);
        facao.addProperty("notes", "studio note");
        List<String> problems = Items.load(Map.of("item/facao", facao.toString(),
                "item/oops", "{\"slot\":\"tail\",\"name\":\"x\",\"model\":\"x_x\"}",
                "item/espada", "{\"slot\":\"weapon\",\"name\":\"Espada\",\"model\":\"espada\",\"damage\":1.15,\"desc\":\"x\",\"draft\":true}"));
        assertEquals(1.2, Items.BASES.get("facao").damage());
        assertFalse(Items.STUDIO.getAsJsonObject("facao").has("notes"), "studio notes stay in the studio");
        assertEquals(2, problems.size(), problems.toString());
        assertTrue(Items.BASES.containsKey("espada"), "a built-in item can't become a draft");
        assertFalse(Items.DEFS.containsKey("oops"));
    }

    @Test
    void definitionsTheGameCantUseAreRefused() {
        for (String bad : List.of(
                "{\"slot\":\"weapon\",\"name\":\"x\",\"model\":\"x_x\",\"desc\":\"d\"}",                       // no damage
                "{\"slot\":\"weapon\",\"name\":\"x\",\"model\":\"x_x\",\"damage\":9,\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"damage\":1,\"armor\":2,\"desc\":\"d\"}",
                "{\"slot\":\"ring\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2,\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2,\"set\":\"ouro\",\"desc\":\"d\"}",
                "{\"slot\":\"weapon\",\"name\":\"x\",\"model\":\"x_x\",\"damage\":1,\"set\":\"couro\",\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2,\"hides\":[\"Tail\"],\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2,\"min_level\":0,\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"Bad Model\",\"armor\":2,\"desc\":\"d\"}",
                "{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2}",                            // live without a description
                "{\"slot\":\"helmet\",\"name\":\"\",\"model\":\"x_x\",\"armor\":2,\"desc\":\"d\"}"))
            assertThrows(IllegalArgumentException.class, () -> Items.check("x_x", def(bad)), bad);
        Items.check("x_x", def("{\"slot\":\"helmet\",\"name\":\"x\",\"model\":\"x_x\",\"armor\":2,\"draft\":true}"));
        Items.check("x_x", def("{\"slot\":\"ring\",\"name\":\"x\",\"model\":\"x_x\",\"desc\":\"d\"}"));
    }
}
