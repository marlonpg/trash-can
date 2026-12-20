package com.towergame.server.game;

/**
 * The balance formulas of scripts/game_data.gd (see BALANCE.md). Keep the two in sync.
 */
public final class Rules {
    private Rules() {}

    public static final int MAX_LEVEL = 100;
    public static final double BASE_CRIT = 0.05;
    public static final double MAX_REDUCTION = 0.85;
    public static final double CHAMPION_CHANCE = 0.15;
    public static final String[] CHAMPIONS = {"veloz", "forte", "pedra", "vampirico", "ardente"};

    public static long xpTotal(int level) {
        return 10L * (level + 8) * (level - 1) * (level - 1);
    }

    public static long xpToNext(int level) {
        return xpTotal(level + 1) - xpTotal(level);
    }

    public static double monsterHp(int level) {
        return 25.0 + 12.0 * level + 1.2 * level * level;
    }

    public static double monsterDamage(int level) {
        return 4.0 + 2.2 * level;
    }

    public static double monsterXp(int level) {
        return (level + 25.0) * level / 3.0;
    }

    /** Diablo 2 style: monsters far below your level give less XP (-19% per level past 5, min 5%). */
    public static double xpLevelFactor(int playerLevel, int monsterLevel) {
        int diff = playerLevel - monsterLevel;
        if (diff <= 5) return 1.0;
        return Math.max(0.05, 1.0 - 0.19 * (diff - 5));
    }

    public static double rankXp(String rank) {
        return switch (rank) {
            case "elite" -> 6.0;
            case "boss" -> 12.0;
            default -> 1.0;
        };
    }

    public static double heroMaxHp(int level, int vit) {
        return 40.0 + 3.0 * vit + 3.0 * (level - 1);
    }

    public static double strengthMult(int strength) {
        return 1.0 + 0.02 * strength;
    }

    public static double agilitySpeed(int agility) {
        return 0.005 * agility;
    }

    public static double agilityDefense(int agility) {
        return agility / 5.0;
    }

    /** Share of a hit blocked by defense. Higher level attackers pierce more of it. */
    public static double defenseReduction(double defense, int attackerLevel) {
        if (defense <= 0) return 0;
        return Math.min(MAX_REDUCTION, defense / (defense + 20.0 + 4.0 * attackerLevel));
    }
}
