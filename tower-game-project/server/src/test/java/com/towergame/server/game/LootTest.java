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

/** The loot rules are data (data/loot.json) plus the Tower Studio's version (game_data "loot"). */
class LootTest {
    @AfterEach
    void backToTheBuild() {
        Loot.load(Map.of());
    }

    @Test
    void armorPiecesHaveTheirOwnDefenseAndDropLevel() {
        assertEquals(5.0, Items.itemOfBase("capuz", 6, new Random(1), 0, "common").get("armor").getAsDouble(), 1e-9);
        assertEquals(7.0, Items.itemOfBase("capuz", 40, new Random(1), 0, "rare").get("armor").getAsDouble(), 1e-9,
                "the item level doesn't change it; rare +2");
        assertEquals(List.of("capuz"), Items.basesFor("helmet", 6));
        assertTrue(Items.basesFor("helmet", 5).isEmpty());
        assertTrue(Items.basesFor("helmet", 16).contains("elmo_bronze") && Items.basesFor("helmet", 26).contains("elmo_escamas"));
        assertFalse(Items.basesFor("helmet", 45).contains("elmo"));
        assertFalse(Items.basesFor("helmet", 99).contains("elmo_cornudo"), "retired");
        assertEquals("weapon", Items.randomArmor("helmet", 2, new Random(1), 0).get("slot").getAsString(),
                "below every helmet's drop level a weapon drops instead");
        assertTrue(Items.SETS.containsAll(List.of("bronze", "escamas")));
    }

    @Test
    void upgradesGrowArmorByShareAndFlat() {
        JsonObject boots = new JsonObject();
        boots.addProperty("armor", 6.64);
        double[] want = {6.64, 24.64, 37.98, 105.86};
        int[] plus = {0, 6, 9, 15};
        for (int i = 0; i < plus.length; i++) {
            boots.addProperty("plus", plus[i]);
            assertEquals(want[i], Items.armorValue(boots), 0.05, "boots at +" + plus[i]);
        }
        boots.addProperty("durability", 0);
        assertEquals(105.86 / 2, Items.armorValue(boots), 0.05, "broken: half");
        JsonObject sword = new JsonObject();
        sword.addProperty("plus", 15);
        assertEquals(0, Items.armorValue(sword), "a weapon gets no armor from upgrades");
        sword.addProperty("damage", 20.0);
        double[] dmg = {20, 38, 53.4, 133.3};
        for (int i = 0; i < plus.length; i++) {
            sword.addProperty("plus", plus[i]);
            assertEquals(dmg[i], Items.weaponDamage(sword), 0.05, "a 20-damage weapon at +" + plus[i]);
        }
        assertEquals(0.85, Rules.defenseReduction(1e9, 1), 1e-9, "the block cap is 85%");
    }

    @Test
    void theServerShipsTheGamesRules() throws Exception {
        String game = Files.readString(Path.of("..", "data", "loot.json"));
        String server = Files.readString(Path.of("src", "main", "resources", "loot.json"));
        assertEquals(JsonParser.parseString(game), JsonParser.parseString(server),
                "server/src/main/resources/loot.json must be a copy of data/loot.json (the studio's Export writes both)");
        Loot.check(Loot.shipped());
        assertNull(Loot.studio(), "nothing changed in the studio");
        // the upgrade table as it always was
        for (int p = 0; p < Items.MAX_PLUS; p++) {
            Items.UpgradeRule r = Items.upgradeRule(p);
            String jewel = p < 6 ? "lapis" : p < 9 ? "carnelian" : "obsidian";
            double chance = p < 6 ? 1.0 : p < 9 ? 0.5 : 0.4 - 0.05 * (p - 9);
            assertEquals(jewel, r.jewel());
            assertEquals(chance, r.chance(), 1e-12);
        }
        assertNull(Items.upgradeRule(Items.MAX_PLUS));
    }

    @Test
    void goodJewelsOnlyFromStrongBosses() {
        Loot.Book b = Loot.book();
        assertEquals(13, b.preciousMinLevel());
        Random rng = new Random(5);
        java.util.Map<String, Integer> weak = new java.util.HashMap<>(), strong = new java.util.HashMap<>();
        int n = 20000;
        for (int i = 0; i < n; i++) {
            weak.merge(b.rollJewel(6, rng, true), 1, Integer::sum);
            strong.merge(b.rollJewel(13, rng, true), 1, Integer::sum);
        }
        assertEquals((int) (0.0256 * n), weak.getOrDefault("obsidian", 0), 0.006 * n, "a level 6 boss uses the normal list");
        assertTrue(weak.containsKey("jade"), "and drops craft jewels too");
        assertEquals(0.08 * n, strong.getOrDefault("obsidian", 0), 0.01 * n);
        assertEquals(0.45 * n, strong.getOrDefault("lapis", 0), 0.02 * n);
        assertFalse(strong.containsKey("jade"), "a strong boss uses the good list");
        JsonObject bad = Loot.shipped();
        bad.addProperty("precious_min_level", 0);
        assertNotNull(Loot.load(Map.of(Loot.DOC, bad.toString())), "level 0 is refused");
        assertNull(Loot.load(Map.of())); // back to the build's rules
    }

    @Test
    void studioRulesApplyAtOnceAndBrokenOnesAreRefused() {
        JsonObject d = Loot.shipped();
        d.getAsJsonObject("jewels").getAsJsonObject("carnelian").addProperty("weight", 0.0);
        d.getAsJsonObject("jewels").getAsJsonObject("obsidian").addProperty("weight", 0.0);
        d.getAsJsonArray("upgrades").get(1).getAsJsonObject().addProperty("chance", 0.75);
        assertNull(Loot.load(Map.of(Loot.DOC, d.toString())));
        assertEquals(0.75, Items.upgradeRule(7).chance());
        Random rng = new Random(3);
        for (int i = 0; i < 2000; i++) {
            String j = Items.rollJewel(20, rng, false);
            assertNotEquals("carnelian", j);
            assertNotEquals("obsidian", j);
        }
        assertNotNull(Loot.studio(), "the game gets them");
        JsonObject bad = Loot.shipped();
        bad.getAsJsonObject("precious_jewels").addProperty("obsidian", 0.9);
        assertNotNull(Loot.load(Map.of(Loot.DOC, bad.toString())), "precious odds above 100% are refused");
        assertEquals(0.5, Items.upgradeRule(7).chance(), "and the build's rules apply");
    }

    @Test
    void definitionsTheGameCantUseAreRefused() {
        record Bad(String path, String json) {}
        for (Bad b : List.of(
                new Bad("rarity", "{\"unique\":0.5,\"rare\":0.4,\"magic\":0.3}"),
                new Bad("gold", "{\"base\":3,\"per_level\":2,\"min\":2,\"max\":1}"),
                new Bad("champion", "{\"table\":\"nope\",\"times\":1,\"jewel\":0.1}"),
                new Bad("upgrades", "[{\"from\":0,\"jewel\":\"lapis\",\"chance\":1.0,\"fail\":\"none\"},{\"from\":9,\"jewel\":\"obsidian\",\"chance\":0.4,\"step\":-0.1,\"fail\":\"destroy\"}]"),
                new Bad("upgrades", "[{\"from\":0,\"jewel\":\"jade\",\"chance\":1.0,\"fail\":\"none\"}]"),
                new Bad("upgrades", "[{\"from\":2,\"jewel\":\"lapis\",\"chance\":1.0,\"fail\":\"none\"}]"))) {
            JsonObject d = Loot.shipped();
            d.add(b.path(), JsonParser.parseString(b.json()));
            assertThrows(IllegalArgumentException.class, () -> Loot.check(d), b.toString());
        }
        JsonObject over = Loot.shipped();
        over.getAsJsonObject("tables").getAsJsonObject("normal").addProperty("item", 0.9);
        assertThrows(IllegalArgumentException.class, () -> Loot.check(over), "a roll can't be above 100%");
        JsonObject noChest = Loot.shipped();
        noChest.getAsJsonObject("tables").remove("chest");
        assertThrows(IllegalArgumentException.class, () -> Loot.check(noChest));
    }

    @Test
    void rulesBeingTriedDontReachTheGame() throws Exception {
        JsonObject d = Loot.shipped();
        d.getAsJsonArray("upgrades").get(0).getAsJsonObject().addProperty("chance", 0.2);
        Loot.Book trying = Loot.parse(d);
        double inside = Loot.withBook(trying, () -> Items.upgradeRule(1).chance());
        assertEquals(0.2, inside);
        assertEquals(1.0, Items.upgradeRule(1).chance(), "outside, the live rules");
        double[] other = new double[1];
        Thread t = new Thread(() -> other[0] = Items.upgradeRule(1).chance());
        Loot.withBook(trying, () -> {
            t.start();
            try { t.join(); } catch (InterruptedException e) { throw new RuntimeException(e); }
            return null;
        });
        assertEquals(1.0, other[0], "another thread (the game loop) never sees them");
    }
}
