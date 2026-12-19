package com.towergame.server.game;

import com.google.gson.JsonElement;
import com.google.gson.JsonObject;

/**
 * A hero's combat numbers, worked out from his character (GameState.to_dict) the same way
 * scripts/player.gd and scripts/game_state.gd do: damage, attack speed, crit, life, defense and
 * the affixes that act in a fight (leech, thorns, regen).
 */
public record HeroStats(int level, double damage, double attackCooldown, double crit, double maxHp,
                        double defense, double leech, double thorns, double regen) {

    /** player.gd ATTACK_COOLDOWN: base swing time. */
    public static final double BASE_COOLDOWN = 0.5;
    /** A brand new hero: level 1, 20/20/20, the starter facão (6 damage). */
    public static final HeroStats NEW_HERO = from(null);

    public static HeroStats from(JsonObject save) {
        int level = 1, str = 20, agi = 20, vit = 20;
        JsonObject eq = new JsonObject();
        if (save != null) {
            level = (int) num(save, "level", 1);
            if (save.has("stats") && save.get("stats").isJsonObject()) {
                JsonObject s = save.getAsJsonObject("stats");
                str = (int) num(s, "str", 20);
                agi = (int) num(s, "agi", 20);
                vit = (int) num(s, "vit", 20);
            }
            if (save.has("equipment") && save.get("equipment").isJsonObject()) eq = save.getAsJsonObject("equipment");
        }
        double armor = 0;
        int dmgPct = 0, speed = 0, crit = 0, life = 0, leech = 0, thorns = 0, regen = 0;
        for (String slot : eq.keySet()) {
            if (!eq.get(slot).isJsonObject()) continue;
            JsonObject item = eq.getAsJsonObject(slot);
            armor += armorValue(item);
            dmgPct += affix(item, "dmg_pct");
            speed += affix(item, "speed");
            crit += affix(item, "crit");
            life += affix(item, "life");
            leech += affix(item, "leech");
            thorns += affix(item, "thorns");
            regen += affix(item, "regen");
        }
        double weapon = eq.has("weapon") && eq.get("weapon").isJsonObject() ? weaponDamage(eq.getAsJsonObject("weapon")) : 6.0;
        double damage = weapon * Rules.strengthMult(str) * (1.0 + dmgPct / 100.0);
        double cooldown = Math.max(0.2, BASE_COOLDOWN / (1.0 + Rules.agilitySpeed(agi) + speed / 100.0));
        return new HeroStats(level, damage, cooldown, Rules.BASE_CRIT + crit / 100.0,
                Rules.heroMaxHp(level, vit) + life, Rules.agilityDefense(agi) + armor, leech, thorns, regen);
    }

    /** game_data.gd weapon_damage: +10% per upgrade level, halved when broken. */
    static double weaponDamage(JsonObject w) {
        double d = num(w, "damage", 6.0) * (1.0 + 0.1 * num(w, "plus", 0));
        if (num(w, "durability", 1.0) <= 0) d *= 0.5;
        return d;
    }

    /** game_data.gd armor_value. */
    static double armorValue(JsonObject item) {
        double a = num(item, "armor", 0) * (1.0 + 0.1 * num(item, "plus", 0));
        if (num(item, "durability", 1.0) <= 0) a *= 0.5;
        return a;
    }

    static int affix(JsonObject item, String id) {
        if (!item.has("affixes") || !item.get("affixes").isJsonArray()) return 0;
        int total = 0;
        for (JsonElement e : item.getAsJsonArray("affixes")) {
            if (!e.isJsonObject()) continue;
            JsonObject a = e.getAsJsonObject();
            if (a.has("id") && id.equals(a.get("id").getAsString())) total += (int) num(a, "value", 0);
        }
        return total;
    }

    static double num(JsonObject o, String key, double fallback) {
        JsonElement e = o.get(key);
        if (e == null || !e.isJsonPrimitive() || !e.getAsJsonPrimitive().isNumber()) return fallback;
        double v = e.getAsDouble();
        return Double.isFinite(v) ? v : fallback;
    }
}
