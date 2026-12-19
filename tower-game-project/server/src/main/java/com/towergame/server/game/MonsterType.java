package com.towergame.server.game;

import java.util.Map;

/**
 * A monster of scripts/game_data.gd ENEMIES (only what the server needs to run it).
 * Only the floors the server runs are here; the rest follow as their floors move over.
 *
 * @param onHit   venom of a normal hit: effect id -> {dps (x damage), time}
 * @param stingHit venom of the scorpion's sting (and its counter)
 */
public record MonsterType(String id, String name, double hpMult, double dmgMult, double xpMult, String rank,
                          String loot, double speed, double attackRange, double attackCooldown, double aggroRange,
                          double size, String behavior, double windupMelee, boolean alarm, boolean counter,
                          Map<String, double[]> onHit, Map<String, double[]> stingHit) {

    public static final Map<String, MonsterType> ALL = Map.of(
            // floor 1: Chão da floresta
            "ant", new MonsterType("ant", "Formiga-bala", 0.35, 0.6, 0.6, "normal", "swarm",
                    4.3, 1.1, 1.0, 8.0, 0.85, "melee", 0.45, true, false,
                    Map.of("poison", new double[] {0.25, 3.0}), Map.of()),
            "tityus", new MonsterType("tityus", "Escorpião-preto (Tityus obscurus)", 4.5, 1.3, 1.0, "boss", "boss",
                    3.2, 2.2, 1.2, 11.0, 1.3, "scorpion", 0.5, false, true,
                    Map.of(), Map.of("poison", new double[] {0.3, 5.0})));

    public double radius() {
        return 0.5 * size;
    }
}
