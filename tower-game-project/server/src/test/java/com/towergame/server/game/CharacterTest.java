package com.towergame.server.game;

import com.google.gson.JsonObject;
import com.google.gson.JsonParser;
import com.google.gson.JsonPrimitive;
import org.junit.jupiter.api.Test;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.Random;

import static org.junit.jupiter.api.Assertions.*;

/** The character rules the server owns (port of game_state.gd / game_data.gd). */
class CharacterTest {

    @Test
    void itemBasesAreTheSameFileTheGameLoads() throws Exception {
        Path game = Path.of("..", "data", "items.json");
        if (!Files.exists(game)) return;  // built alone (Docker): nothing to compare with
        Path server = Path.of("src", "main", "resources", "items.json");
        assertEquals(JsonParser.parseString(Files.readString(game)), JsonParser.parseString(Files.readString(server)),
                "server/src/main/resources/items.json must be a copy of data/items.json (the backoffice writes both)");
    }

    @Test
    void randomItemsFollowTheGameRules() {
        Random rng = new Random(5);
        for (int i = 0; i < 2000; i++) {
            int ilvl = 1 + rng.nextInt(19);
            JsonObject item = Items.randomItem(ilvl, rng, 0);
            String rarity = Items.str(item, "rarity", "");
            assertTrue(Items.RARITIES.contains(rarity));
            int affixes = Items.affixes(item).size();
            switch (rarity) {
                case "common" -> assertEquals(0, affixes);
                case "magic" -> assertTrue(affixes >= 1 && affixes <= 2);
                case "rare" -> assertTrue(affixes >= 3 && affixes <= 4);
                default -> assertEquals(5, affixes);
            }
            if (Items.isJewelry(item)) assertNotEquals("common", rarity, "jewelry is never plain");
            if (Items.slotOf(item).equals("weapon")) {
                double base = Items.BASES.get(Items.str(item, "base", "")).damage();
                double dmg = Items.num(item, "damage", 0);
                assertTrue(dmg >= (5 + 1.6 * ilvl) * base - 0.1 && dmg <= (7 + 1.6 * ilvl) * base * 1.35 + 0.1, "damage " + dmg);
            }
            JsonObject clean = Items.fixItem(item);
            for (String k : item.keySet()) assertEquals(item.get(k), clean.get(k), "cleaning keeps " + k);
        }
    }

    @Test
    void shopAndBag() {
        Character c = new Character();
        List<JsonObject> stock = new ArrayList<>(List.of(Items.randomItem(3, new Random(1), 0)));
        assertEquals("Not enough gold.", c.buy(stock, 0));
        c.gold = Character.buyPrice(stock.get(0));
        assertEquals("", c.buy(stock, 0));
        assertEquals(0, c.gold);
        assertTrue(stock.isEmpty());
        assertEquals("Not available.", c.buy(stock, 0));
        int value = c.sell(0);
        assertEquals(value, c.gold, "sold for a third of the price");
        assertEquals(0, c.sell(0), "nothing left to sell");
        for (int i = 0; i < Character.BAG_SIZE; i++) assertTrue(c.addToBag(Items.randomItem(1, new Random(i), 0)));
        assertFalse(c.addToBag(Items.randomItem(1, new Random(99), 0)), "24 squares");
        assertEquals("You can't fight with bare hands in the tower.", c.unequip("weapon"));
    }

    @Test
    void upgradesNeedTheRightJewelAndNoGold() {
        Character c = new Character();
        JsonPrimitive weapon = new JsonPrimitive("weapon");
        assertEquals("error", c.upgrade("worn", weapon, "lapis", new Random(1)).result());
        c.jewels.put("lapis", 1);
        c.gold = 0;  // the jewel is the whole price
        assertEquals("error", c.upgrade("worn", weapon, "obsidian", new Random(1)).result(), "wrong jewel for +0");
        assertEquals("success", c.upgrade("worn", weapon, "lapis", new Random(1)).result());
        assertEquals(1, (int) Items.num(c.weapon(), "plus", 0));
        assertEquals(0, c.gold, "no gold spent");
        assertEquals(0, (int) c.jewels.get("lapis"));
    }

    @Test
    void craftingJewels() {
        Character c = new Character();
        c.bag.add(Items.makeWeapon("Facão", 10, "common", new com.google.gson.JsonArray(), "facao"));
        JsonPrimitive first = new JsonPrimitive(0);
        assertFalse(c.useJewel("bag", first, "jade", new Random(1)).ok(), "no jade");
        c.jewels.put("jade", 1);
        assertTrue(c.useJewel("bag", first, "jade", new Random(1)).ok());
        assertEquals("magic", Items.str(c.bag.get(0), "rarity", ""));
        assertEquals(1, Items.affixes(c.bag.get(0)).size());
        c.jewels.put("pearl", 1);
        assertTrue(c.useJewel("bag", new JsonPrimitive(5), "pearl", new Random(1)).result().equals("error"), "no such square");
        assertEquals(1, (int) c.jewels.get("pearl"), "a refused jewel is not used up");
    }

    @Test
    void xpAndLevels() {
        Character c = new Character();
        assertEquals(1, c.addXp(Rules.xpToNext(1)));
        assertEquals(2, c.level);
        assertEquals(5, c.points);
        assertEquals("", c.addStat("vit", 3));
        assertEquals(23, (int) c.stats.get("vit"));
        assertEquals(2, c.points);
    }

    @Test
    void theVaultIsCampStorage() {
        Character c = new Character();
        c.gold = 100;
        assertEquals(100, c.moveGold(1_000_000));
        assertEquals(0, c.gold);
        assertEquals(100, c.vaultGold);
        assertEquals(-100, c.moveGold(-1_000_000));
        c.jewels.put("jade", 4);
        c.moveJewels(true);
        assertEquals(4, (int) c.vaultJewels.get("jade"));
        assertEquals(0, (int) c.jewels.get("jade"));
    }

    @Test
    void saveRoundTrip() {
        Character c = new Character();
        c.gold = 42;
        c.addXp(500);
        c.bag.add(Items.randomItem(5, new Random(3), 50));
        c.vault.add(Items.randomItem(5, new Random(4), 50));
        Character back = Character.fromJson(c.toJson());
        assertEquals(42, back.gold);
        assertEquals(c.level, back.level);
        assertEquals(c.xp, back.xp);
        assertEquals(1, back.bag.size());
        assertEquals(Items.affixes(c.bag.get(0)), Items.affixes(back.bag.get(0)));
        assertEquals(back.toJson(), Character.fromJson(back.toJson()).toJson(), "stable once cleaned");
    }
}
