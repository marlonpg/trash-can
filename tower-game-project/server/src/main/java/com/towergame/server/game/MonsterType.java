package com.towergame.server.game;

import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * A monster of scripts/game_data.gd ENEMIES: what the server needs to run it (keep in sync).
 * Behaviors (enemy.gd / curupira.gd): melee, pouncer, scorpion, ambusher (jararaca), eel
 * (poraquê), constrictor (sucuri), croc (jacaré), stalker (onça), boss (Curupira).
 */
public final class MonsterType {
    /**
     * Venom and the like a hit leaves on the hero (enemy.gd _deal_damage):
     * poison / bleed: power = damage per second as a share of the monster's damage;
     * slow: power = speed multiplier; stun: no power. stack: poison from many adds up (bees).
     */
    public record Effect(String id, double power, double time, boolean stack) {}

    public final String id, name, rank, loot, behavior;
    public final double hpMult, dmgMult, xpMult, speed, attackRange, attackCooldown, aggroRange, size;
    double windupMelee = 0.5, windupPounce = 0.6, reveal = 4.0, leash = 0, turn = 0.25;
    double pounceMin = 3.0, pounceMax = 7.5;
    boolean alarm, counter, camouflage, water, flying;
    List<Effect> onHit = List.of(), stingHit = List.of();

    private MonsterType(String id, String name, double hpMult, double dmgMult, double xpMult, String rank, String loot,
                        double speed, double attackRange, double attackCooldown, double aggroRange, double size, String behavior) {
        this.id = id;
        this.name = name;
        this.hpMult = hpMult;
        this.dmgMult = dmgMult;
        this.xpMult = xpMult;
        this.rank = rank;
        this.loot = loot;
        this.speed = speed;
        this.attackRange = attackRange;
        this.attackCooldown = attackCooldown;
        this.aggroRange = aggroRange;
        this.size = size;
        this.behavior = behavior;
    }

    private static Effect poison(double dps, double time) { return new Effect("poison", dps, time, false); }

    public static final Map<String, MonsterType> ALL = new LinkedHashMap<>();

    private static MonsterType add(MonsterType t) {
        ALL.put(t.id, t);
        return t;
    }

    static {
        // floor 1: Chão da floresta
        MonsterType t = add(new MonsterType("ant", "Formiga-bala", 0.35, 0.6, 0.6, "normal", "swarm",
                4.3, 1.1, 1.0, 8.0, 0.85, "melee"));
        t.windupMelee = 0.45;
        t.alarm = true;
        t.onHit = List.of(poison(0.25, 3.0));
        t = add(new MonsterType("tityus", "Escorpião-preto (Tityus obscurus)", 4.5, 1.3, 1.0, "boss", "boss",
                3.2, 2.2, 1.2, 11.0, 1.3, "scorpion"));
        t.counter = true;
        t.stingHit = List.of(poison(0.3, 5.0));
        // floor 2: Floresta fechada
        t = add(new MonsterType("armadeira", "Aranha-armadeira", 0.7, 0.9, 0.9, "normal", "normal",
                6.0, 1.3, 1.0, 10.0, 0.85, "pouncer"));
        t.pounceMin = 2.5;
        t.pounceMax = 6.5;
        t.onHit = List.of(poison(0.3, 4.0));
        t = add(new MonsterType("coral", "Coral-verdadeira", 0.8, 1.1, 1.1, "normal", "normal",
                2.6, 1.3, 1.4, 7.0, 0.9, "melee"));
        t.camouflage = true;
        t.reveal = 3.5;
        t.counter = true;
        t.onHit = List.of(new Effect("slow", 0.55, 2.5, false), poison(0.2, 3.0));
        t = add(new MonsterType("jararaca", "Jararaca-da-Amazônia", 4.5, 1.3, 1.0, "boss", "boss",
                3.6, 1.8, 1.3, 12.0, 1.6, "ambusher"));
        t.camouflage = true;
        t.reveal = 4.5;
        t.onHit = List.of(new Effect("bleed", 0.35, 5.0, false));
        // floor 3: Floresta alagada (they live in the water)
        t = add(new MonsterType("piranha", "Piranha-vermelha", 0.4, 0.5, 0.6, "normal", "swarm",
                5.5, 1.0, 0.55, 7.0, 0.7, "pouncer"));
        t.pounceMin = 1.6;
        t.pounceMax = 4.0;
        t.windupMelee = 0.3;
        t.windupPounce = 0.4;
        t.water = true;
        t.leash = 3.2;
        t = add(new MonsterType("poraque", "Poraquê", 1.3, 1.1, 1.3, "normal", "normal",
                2.5, 2.6, 3.0, 8.0, 1.0, "eel"));
        t.water = true;
        t.leash = 3.2;
        t = add(new MonsterType("sucuri", "Sucuri-verde", 5.0, 1.2, 1.0, "boss", "boss",
                3.0, 2.2, 1.6, 12.0, 2.0, "constrictor"));
        t.turn = 0.12;
        // floor 4: Domínio dos gigantes
        t = add(new MonsterType("abelha", "Abelha-africanizada", 0.22, 0.35, 0.4, "normal", "swarm",
                6.5, 1.0, 0.9, 9.0, 0.75, "melee"));
        t.windupMelee = 0.3;
        t.flying = true;
        t.alarm = true;
        t.onHit = List.of(new Effect("poison", 0.25, 4.0, true));
        t = add(new MonsterType("jacare", "Jacaré-açu", 3.5, 1.4, 1.0, "elite", "elite",
                3.4, 2.2, 1.5, 10.0, 1.6, "croc"));
        t.turn = 0.06;
        t.pounceMin = 3.5;
        t.pounceMax = 8.0;
        t = add(new MonsterType("onca", "Onça-pintada", 5.0, 1.4, 1.0, "boss", "boss",
                5.6, 1.9, 1.1, 14.0, 1.3, "stalker"));
        t.windupPounce = 0.7;
        // floor 5
        add(new MonsterType("curupira", "Curupira, Guardião da Selva", 6.0, 0.8, 1.0, "boss", "boss",
                4.2, 2.2, 1.2, 40.0, 1.4, "boss"));
    }

    public double radius() {
        return 0.5 * size;
    }

    public boolean water() { return water; }
    public boolean flying() { return flying; }
    public boolean alarm() { return alarm; }
    public boolean counter() { return counter; }
    public boolean camouflage() { return camouflage; }
    public double leash() { return leash; }
    public double reveal() { return reveal; }
    public double turn() { return turn; }
    public double windupMelee() { return windupMelee; }
    public double windupPounce() { return windupPounce; }
    public double pounceMin() { return pounceMin; }
    public double pounceMax() { return pounceMax; }
    public List<Effect> onHit() { return onHit; }
    public List<Effect> stingHit() { return stingHit; }
}
