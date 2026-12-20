package com.towergame.server.world;

import com.towergame.server.game.MonsterType;
import com.towergame.server.game.MonsterType.Effect;
import com.towergame.server.game.Rules;

import java.util.ArrayList;
import java.util.List;

/**
 * A monster on a floor the server runs. Port of scripts/enemy.gd and scripts/curupira.gd:
 * melee (chase and bite), pouncer (leaps), scorpion (pincers, long sting, counter-sting),
 * ambusher (jararaca: hides, strikes from hiding, backs off and hides again), eel (poraquê:
 * a stunning discharge and two pulses), constrictor (sucuri: grabs and squeezes), croc
 * (jacaré: bite in front, tail sweep behind, short charges), stalker (onça: circles, leaps,
 * enrages), boss (Curupira: claws, the backwards-tracks charge, vines, calls the animals).
 * Traits: camouflage, counter, alarm, flying (over the forest), leash (stays in its water).
 *
 * Every attack is telegraphed: the client draws the marker and plays the wind-up; the hit only
 * lands if the hero is still inside the marked shape when the wind-up ends.
 */
final class Monster {
    /** enemy.gd constants. */
    static final double MELEE_ARC = 110.0;
    static final double STING_LENGTH = 5.5, STING_WIDTH = 1.5, STING_COOLDOWN = 4.5, STING_DAMAGE = 1.7, STING_WINDUP = 0.9;
    static final double POUNCE_TIME = 0.35, POUNCE_SPEED = 3.2;
    static final double GIVE_UP = 8.0;
    /** curupira.gd */
    static final double VINE_RADIUS = 2.0, VINE_DELAY = 1.1, BOSS_DASH_SPEED = 3.5;

    enum Shape { CONE, LINE, CIRCLE, TAIL }

    /**
     * One telegraphed attack. size: the cone's arc (degrees) or the line's width.
     * pounce: no hit at the end, the monster leaps along the line instead (it bites if it lands
     * next to the hero). grab: the sucuri holds the hero. dash: lunges along the line after it.
     */
    record Attack(Shape shape, double reach, double size, double mult, List<Effect> effects, String anim, double windup,
                  boolean pounce, boolean grab, boolean dash, double dashSpeed, double dx, double dz, Runnable then) {
        Attack aimed(double ndx, double ndz, double w) {
            return new Attack(shape, reach, size, mult, effects, anim, w, pounce, grab, dash, dashSpeed, ndx, ndz, then);
        }
    }

    static Attack cone(double reach, double arc, double windup, double mult, List<Effect> fx, String anim) {
        return new Attack(Shape.CONE, reach, arc, mult, fx, anim, windup, false, false, false, POUNCE_SPEED, 0, 0, null);
    }

    final int id;
    final MonsterType type;
    final int level;
    final String champion;   // "" = a normal monster
    final double maxHp, damage, attackCooldown, xp;
    double speed;
    final double armor;      // damage taken multiplier (stone skin: half)
    final double windupMult; // fast champions wind up quicker

    double x, z, fx = 0, fz = 1;
    double homeX, homeZ;
    double hp;
    boolean dead, aggro, sees = true, moving, hidden, enraged;
    double sightT, lostT, attackTimer = 0.5, stingCd = 2.0, counterCd, stun, kbx, kbz;
    double dashCd = 2.0, dashTimer, dashX, dashZ, dashSpeed = POUNCE_SPEED;
    double specialCd = 2.5, retreat, retreatIn = -1, stalk, whistleT = 4.0;
    int attackCount;
    final List<Double> summonAt = new ArrayList<>(List.of(0.7, 0.35));
    /** Poraquê: seconds until each of its after-pulses. */
    final List<double[]> pulses = new ArrayList<>();
    /** Sucuri: the hero it is squeezing. */
    Hero grabbed;
    double grabTime, grabTick, grabTaken;
    /** Last time it moved or turned (sim seconds): it is sent to the client for a while after. */
    double changedAt = -1;
    /** Where it was lately (FloorSim.LAG_WINDOW): the player's screen shows monsters a little late. */
    static final int HISTORY = 8;
    final double[] histX = new double[HISTORY], histZ = new double[HISTORY], histT = new double[HISTORY];
    int histN, histI;

    void remember(double time) {
        histX[histI] = x;
        histZ[histI] = z;
        histT[histI] = time;
        histI = (histI + 1) % HISTORY;
        histN = Math.min(HISTORY, histN + 1);
    }

    /** The attack being wound up (null = none). */
    Attack pending;
    double pendingLeft;

    Monster(int id, MonsterType type, int level, String champion, double x, double z) {
        this.id = id;
        this.type = type;
        this.level = level;
        this.champion = champion;
        this.x = x;
        this.z = z;
        this.homeX = x;
        this.homeZ = z;
        boolean champ = !champion.isEmpty();
        double hp0 = Rules.monsterHp(level) * type.hpMult * (champ ? 2.5 : 1.0);
        double dmg0 = Rules.monsterDamage(level) * type.dmgMult;
        long xp0 = Math.max(1, Math.round(Rules.monsterXp(level) * type.xpMult * Rules.rankXp(type.rank)));
        maxHp = hp0;
        hp = hp0;
        damage = champion.equals("forte") ? dmg0 * 1.6 : dmg0;
        speed = champion.equals("veloz") ? type.speed * 1.6 : type.speed;
        attackCooldown = champion.equals("veloz") ? type.attackCooldown * 0.7 : type.attackCooldown;
        xp = champ ? (int) (xp0 * 3) : xp0;
        armor = champion.equals("pedra") ? 0.5 : 1.0;
        windupMult = champion.equals("veloz") ? 0.75 : 1.0;
        hidden = type.camouflage();
    }

    double radius() {
        return type.radius() * (champion.isEmpty() ? 1.0 : 1.15);
    }

    double meleeReach() {
        return type.attackRange + 0.6;
    }

    boolean normalRank() {
        return type.rank.equals("normal");
    }

    boolean is(String behavior) {
        return type.behavior.equals(behavior);
    }

    /** One tick of thinking and moving. `target` is the hero it hunts (null = nobody to hunt). */
    void tick(FloorSim sim, double dt, Hero target) {
        attackTimer = Math.max(0, attackTimer - dt);
        counterCd = Math.max(0, counterCd - dt);
        stingCd = Math.max(0, stingCd - dt);
        dashCd = Math.max(0, dashCd - dt);
        if (aggro && is("boss")) whistleT -= dt;  // (curupira.gd: counts even while he winds up)
        double ox = x, oz = z, ofx = fx, ofz = fz;
        moving = false;
        tickPulses(sim, dt);
        if (retreatIn >= 0) {  // jararaca: backs off into the leaves after a strike
            retreatIn -= dt;
            if (retreatIn < 0 && !dead && retreat <= 0 && hp > maxHp * 0.25) retreat = 1.4;
        }
        if (grabbed != null) {
            squeeze(sim, dt);
        } else if (pending != null) {
            pendingLeft -= dt;
            face(pending.dx(), pending.dz(), dt);
            if (pendingLeft <= 0) {
                Attack a = pending;
                pending = null;
                sim.resolveAttack(this, a);
            }
        } else if (stun > 0) {
            stun -= dt;
            move(sim, kbx * dt, kbz * dt);
            double decay = Math.max(0, 1 - 30 * dt / Math.max(0.01, Math.hypot(kbx, kbz)));
            kbx *= decay;
            kbz *= decay;
        } else if (target != null) {
            think(sim, dt, target);
        }
        if (type.leash() > 0) {  // water animals never leave their pool
            double lx = x - homeX, lz = z - homeZ, l = Math.hypot(lx, lz);
            if (l > type.leash()) {
                x = homeX + lx / l * type.leash();
                z = homeZ + lz / l * type.leash();
            }
        }
        if (Math.abs(x - ox) > 0.005 || Math.abs(z - oz) > 0.005 || Math.abs(fx - ofx) > 0.02 || Math.abs(fz - ofz) > 0.02)
            changedAt = sim.time;
    }

    private void think(FloorSim sim, double dt, Hero p) {
        double tx = p.x - x, tz = p.z - z;
        double dist = Math.hypot(tx, tz);
        double dx = dist > 0.01 ? tx / dist : 0, dz = dist > 0.01 ? tz / dist : 1;
        sightT -= dt;
        if (sightT <= 0) {
            sightT = 0.2 + sim.rng.nextDouble() * 0.1;
            sees = dist < 1.0 || ((aggro || dist <= type.aggroRange * 1.5) && sim.map.los(x, z, p.x, p.z));
        }
        if (hidden) {  // camouflaged: perfectly still until you step too close
            if (dist <= type.reveal() && sees) reveal(sim, p);
            return;
        }
        if (!aggro) {
            if (dist <= type.aggroRange && sees) aggro = true;
            else return;
        } else if (dist > type.aggroRange * 2.0) {
            aggro = false;
            return;
        }
        if (sees) {
            lostT = 0;
        } else {
            lostT += dt;
            if (lostT > GIVE_UP) {
                aggro = false;
                return;
            }
            // hunting: go around the thicket instead of pushing into it, and no attacks through it
            if (!type.flying()) {
                double[] fd = sim.map.flowDir(x, z);
                if (fd == null) return;  // no known way round: wait
                dx = fd[0];
                dz = fd[1];
                dist = Math.max(dist, sim.map.flowMeters(x, z));
            }
            dist = Math.max(dist, type.attackRange + 3.0);
        }
        if (dashTimer > 0) {  // leaping / charging: bites whatever it reaches
            dashTimer -= dt;
            walk(sim, dashX * speed * dashSpeed * dt, dashZ * speed * dashSpeed * dt);
            double reach = type.attackRange + (is("boss") ? 0.4 : 0.3);
            if (Math.hypot(p.x - x, p.z - z) <= reach && attackTimer <= 0) {
                attackTimer = attackCooldown;
                dashTimer = 0;
                sim.hurtHero(p, damage, this, type.onHit());
            }
            return;
        }
        face(dx, dz, dt);
        specialCd = Math.max(0, specialCd - dt);
        switch (type.behavior) {
            case "scorpion" -> {
                if (stingCd <= 0 && dist < STING_LENGTH - 0.5 && attackTimer <= 0) {
                    stingCd = STING_COOLDOWN;
                    windUp(sim, p, new Attack(Shape.LINE, STING_LENGTH, STING_WIDTH, STING_DAMAGE, type.stingHit(), "sting", STING_WINDUP,
                            false, false, false, 0, 0, 0, null));
                } else chase(sim, p, dist, dx, dz, dt, "pinch");
            }
            case "pouncer" -> {
                if (dashCd <= 0 && dist > type.pounceMin() && dist < type.pounceMax()) pounce(sim, p);
                else chase(sim, p, dist, dx, dz, dt, "melee");
            }
            case "ambusher" -> ambusher(sim, p, dist, dx, dz, dt);
            case "eel" -> {
                if (dist > 2.6) walk(sim, dx * speed * dt, dz * speed * dt);
                if (dist <= 3.4 && attackTimer <= 0) discharge(sim, p);
            }
            case "constrictor" -> {
                if (specialCd <= 0 && dist > 3.0 && dist < 7.0) {
                    specialCd = 6.0;
                    windUp(sim, p, new Attack(Shape.LINE, 7.0, 1.6, 1.0, type.onHit(), "melee", 0.8, false, true, true, POUNCE_SPEED, 0, 0, null));
                } else if (dist > type.attackRange) {
                    walk(sim, dx * speed * dt, dz * speed * dt);
                } else if (attackTimer <= 0) {
                    windUp(sim, p, new Attack(Shape.CONE, meleeReach(), 80.0, 1.0, type.onHit(), "melee", 0.7, false, true, false, 0, 0, 0, null));
                }
            }
            case "croc" -> croc(sim, p, dist, dx, dz, dt);
            case "stalker" -> stalker(sim, p, dist, dx, dz, dt);
            case "boss" -> curupira(sim, p, dist, dx, dz, dt);
            default -> chase(sim, p, dist, dx, dz, dt, "melee");
        }
    }

    /** Walk up and bite (cone in front). */
    private void chase(FloorSim sim, Hero p, double dist, double dx, double dz, double dt, String anim) {
        if (dist > type.attackRange) walk(sim, dx * speed * dt, dz * speed * dt);
        else if (attackTimer <= 0) windUp(sim, p, cone(meleeReach(), MELEE_ARC, type.windupMelee(), 1.0, type.onHit(), anim));
    }

    /** A strip shows the leap path, then the monster dashes along it (enemy.gd _pounce_windup). */
    private void pounce(FloorSim sim, Hero p) {
        dashCd = 3.5;
        double length = speed * POUNCE_SPEED * POUNCE_TIME + type.attackRange;
        windUp(sim, p, new Attack(Shape.LINE, length, radius() * 2.0 + 0.6, 1.0, List.of(), "melee", type.windupPounce(),
                true, false, false, POUNCE_SPEED, 0, 0, null), false);
    }

    /** Jararaca: from hiding, a lightning strike along a line; then it backs off and hides again. */
    private void ambusher(FloorSim sim, Hero p, double dist, double dx, double dz, double dt) {
        if (retreat > 0) {
            retreat -= dt;
            walk(sim, -dx * speed * dt, -dz * speed * dt);
            if (retreat <= 0) {
                hidden = true;
                sim.fx(this, "hide");
            }
            return;
        }
        if (specialCd <= 0 && dist < 6.0) bote(sim, p, enraged ? 0.45 : 0.6);
        else if (dist > type.attackRange) walk(sim, dx * speed * dt, dz * speed * dt);
        else if (attackTimer <= 0) windUp(sim, p, cone(meleeReach(), 70.0, 0.5, 1.0, type.onHit(), "melee"));
    }

    /** Bote: a fast venomous strike along a line, then a retreat into the leaves. */
    private void bote(FloorSim sim, Hero p, double windup) {
        specialCd = 5.0;
        windUp(sim, p, new Attack(Shape.LINE, 6.0, 1.3, 1.5, type.onHit(), "melee", windup, false, false, true, POUNCE_SPEED, 0, 0, null));
        retreatIn = pendingLeft + 0.35;
    }

    /** Poraquê: a strong discharge around it (stuns), followed by two weaker pulses. */
    private void discharge(FloorSim sim, Hero p) {
        windUp(sim, p, new Attack(Shape.CIRCLE, 3.2, 0, 1.0, List.of(new Effect("stun", 0, 0.9, false)), "melee", 0.8,
                false, false, false, 0, 0, 0, () -> sim.fx(this, "zap")));
        pulses.add(new double[] {1.0});
        pulses.add(new double[] {1.45});
    }

    private void tickPulses(FloorSim sim, double dt) {
        if (pulses.isEmpty()) return;
        for (var it = pulses.iterator(); it.hasNext(); ) {
            double[] t = it.next();
            t[0] -= dt;
            if (t[0] > 0) continue;
            it.remove();
            if (dead) continue;
            sim.fx(this, "pulse");
            for (Hero h : sim.heroes())
                if (!h.dead && Math.hypot(h.x - x, h.z - z) <= 3.2) sim.hurtHero(h, damage * 0.35, this, List.of());
        }
    }

    /** Jacaré: heavy bite in front, tail sweep if you get behind or beside it, short charges. */
    private void croc(FloorSim sim, Hero p, double dist, double dx, double dz, double dt) {
        boolean behind = fx * dx + fz * dz < -0.1;
        if (behind && dist < 3.4 && attackTimer <= 0) {
            windUp(sim, p, new Attack(Shape.TAIL, 3.4, 150.0, 1.1, type.onHit(), "tail", 0.55, false, false, false, 0, 0, 0, null));
        } else if (dashCd <= 0 && dist > type.pounceMin() && dist < type.pounceMax()) {
            pounce(sim, p);
        } else if (dist > type.attackRange) {
            walk(sim, dx * speed * dt, dz * speed * dt);
        } else if (attackTimer <= 0) {
            windUp(sim, p, cone(meleeReach() + 0.4, 70.0, 0.65, 1.4, type.onHit(), "melee"));
        }
    }

    /** Onça: circles you in the dark, then leaps; up close, claw swipes and a crushing bite. */
    private void stalker(FloorSim sim, Hero p, double dist, double dx, double dz, double dt) {
        if (!enraged && hp < maxHp * 0.5) {
            enraged = true;
            speed *= 1.25;
            sim.fx(this, "roar");
        }
        if (dist > 3.5 && dist < 9.0 && dashCd <= 0) {
            if (stalk <= 0) stalk = enraged ? 1.2 : 2.2;
            stalk -= dt;
            double sx = -dz * 0.9 + dx * 0.15, sz = dx * 0.9 + dz * 0.15, sl = Math.hypot(sx, sz);
            walk(sim, sx / sl * speed * 0.7 * dt, sz / sl * speed * 0.7 * dt);
            if (stalk <= 0) {
                pounce(sim, p);
                if (enraged) dashCd = 1.6;
            }
            return;
        }
        if (dist > type.attackRange) {
            walk(sim, dx * speed * dt, dz * speed * dt);
        } else if (attackTimer <= 0) {
            attackCount++;
            if (attackCount % 3 == 0) windUp(sim, p, cone(meleeReach(), 60.0, 0.7, 1.6, type.onHit(), "melee"));
            else windUp(sim, p, cone(meleeReach(), 140.0, 0.45, 0.8, type.onHit(), "melee"));
        }
    }

    /** Curupira: claws, the backwards-tracks charge ("Rastro Invertido") and the whistle that raises vines. */
    private void curupira(FloorSim sim, Hero p, double dist, double dx, double dz, double dt) {
        if (whistleT <= 0) {
            whistleT = enraged ? 4.5 : 7.0;
            int extra = enraged ? 4 : 2;
            List<double[]> spots = new ArrayList<>();
            spots.add(new double[] {p.x, p.z});
            for (int i = 0; i < extra; i++)
                spots.add(new double[] {p.x + (sim.rng.nextDouble() * 10 - 5), p.z + (sim.rng.nextDouble() * 10 - 5)});
            sim.vines(this, spots, VINE_RADIUS, VINE_DELAY, damage * 1.4);
            return;
        }
        if (dashCd <= 0 && dist > 5.0) {
            dashCd = enraged ? 3.0 : 4.5;
            double length = speed * BOSS_DASH_SPEED * 0.5 + type.attackRange;
            windUp(sim, p, new Attack(Shape.LINE, length, 1.8, 1.0, List.of(), "dash", enraged ? 0.5 : 0.7,
                    true, false, false, BOSS_DASH_SPEED, 0, 0, null), false);
            return;
        }
        chase(sim, p, dist, dx, dz, dt, "melee");
    }

    /** Starts the wind-up of an attack, aimed where the hero stands now (he can step out). */
    void windUp(FloorSim sim, Hero p, Attack a) {
        windUp(sim, p, a, true);
    }

    private void windUp(FloorSim sim, Hero p, Attack a, boolean resetsAttack) {
        if (resetsAttack) attackTimer = attackCooldown;
        double tx = p.x - x, tz = p.z - z;
        double len = Math.hypot(tx, tz);
        double dx = len > 0.01 ? tx / len : fx, dz = len > 0.01 ? tz / len : fz;
        if (a.shape() == Shape.TAIL) {  // the tail sweeps behind it
            dx = -fx;
            dz = -fz;
        }
        // fast champions and enraged beasts wind up quicker (leaps keep their own timing)
        double speedUp = champion.equals("veloz") || (enraged && !a.pounce()) ? 0.75 : 1.0;
        pending = a.aimed(dx, dz, a.windup() * speedUp);
        pendingLeft = pending.windup();
        sim.telegraph(this);
    }

    /** The wind-up ended (FloorSim.resolveAttack hit or missed): leaps and lunges start now. */
    void afterAttack(Attack a) {
        if (a.pounce()) {
            dashX = a.dx();
            dashZ = a.dz();
            dashSpeed = a.dashSpeed();
            dashTimer = is("boss") ? 0.5 : POUNCE_TIME;
        } else if (a.dash()) {
            dashX = a.dx();
            dashZ = a.dz();
            dashSpeed = POUNCE_SPEED;
            dashTimer = Math.min(0.3, a.reach() / (speed * POUNCE_SPEED));
        }
        if (a.then() != null) a.then().run();
    }

    /** Comes out of hiding; the jararaca strikes at once. */
    void reveal(FloorSim sim, Hero p) {
        hidden = false;
        aggro = true;
        sim.fx(this, "reveal");
        if (is("ambusher") && p != null && pending == null) bote(sim, p, 0.45);
    }

    // ------------------------------------------------------------------ the sucuri's hold

    void grab(FloorSim sim, Hero h) {
        grabbed = h;
        grabTime = 3.5;
        grabTick = 0.5;
        grabTaken = 0;
        h.effects.put("grab", new double[] {grabTime, id});
        sim.status(h);
    }

    private void squeeze(FloorSim sim, double dt) {
        grabTime -= dt;
        grabTick -= dt;
        if (grabbed.dead || grabTime <= 0 || grabbed.zone == null || grabbed.zone.sim != sim) {
            release(sim);
            return;
        }
        if (grabTick <= 0) {
            grabTick = 0.5;
            sim.hurtHero(grabbed, damage * 0.3, this, List.of());
        }
    }

    void release(FloorSim sim) {
        if (grabbed != null) {
            grabbed.effects.remove("grab");
            sim.status(grabbed);
        }
        grabbed = null;
        attackTimer = attackCooldown * 1.5;
    }

    // ------------------------------------------------------------------ moving

    private void walk(FloorSim sim, double mx, double mz) {
        double ox = x, oz = z;
        move(sim, mx, mz);
        moving = Math.abs(x - ox) + Math.abs(z - oz) > 1e-4;
    }

    private void move(FloorSim sim, double mx, double mz) {
        double[] p = type.flying() ? sim.map.fly(x, z, mx, mz) : sim.map.slide(x, z, mx, mz, radius());
        x = p[0];
        z = p[1];
    }

    /** Turns toward a direction (enemy.gd _face: lerp `turn` per 60 Hz frame). */
    private void face(double dx, double dz, double dt) {
        if (dx * dx + dz * dz < 0.01) return;
        double cur = Math.atan2(fx, fz), want = Math.atan2(dx, dz);
        double diff = Math.atan2(Math.sin(want - cur), Math.cos(want - cur));
        double k = 1 - Math.pow(1 - type.turn(), dt * 60);
        double a = cur + diff * k;
        fx = Math.sin(a);
        fz = Math.cos(a);
    }

    /** Is the hero inside the shape of this attack (telegraph.gd in_cone / in_line, 0.4 m slack)? */
    boolean inShape(Attack a, double px, double pz) {
        double tx = px - x, tz = pz - z;
        double slack = 0.4;
        double len = Math.hypot(tx, tz);
        switch (a.shape()) {
            case LINE -> {
                double along = tx * a.dx() + tz * a.dz();
                double side = Math.abs(-tx * a.dz() + tz * a.dx());
                return along >= -slack && along <= a.reach() + slack && side <= a.size() / 2.0 + slack;
            }
            case CIRCLE -> {
                return len <= a.reach() + 0.3;
            }
            default -> {
                if (len > a.reach() + slack) return false;
                if (len < 0.6) return true;
                double cos = (tx * a.dx() + tz * a.dz()) / len;
                double angle = Math.toDegrees(Math.acos(Math.max(-1, Math.min(1, cos))));
                return angle <= a.size() / 2.0 + 8.0;
            }
        }
    }
}
