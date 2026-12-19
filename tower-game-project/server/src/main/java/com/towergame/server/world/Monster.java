package com.towergame.server.world;

import com.towergame.server.game.MonsterType;
import com.towergame.server.game.Rules;

import java.util.Map;

/**
 * A monster on a floor the server runs. Port of scripts/enemy.gd: the generic chase-and-bite
 * ("melee") and the scorpion (pincers, long sting, counter-sting). Every attack is telegraphed:
 * the client draws the marker and plays the wind-up; the hit only lands if the hero is still
 * inside the marked shape when the wind-up ends.
 */
final class Monster {
    /** enemy.gd constants. */
    static final double MELEE_ARC = 110.0;
    static final double STING_LENGTH = 5.5, STING_WIDTH = 1.5, STING_COOLDOWN = 4.5, STING_DAMAGE = 1.7, STING_WINDUP = 0.9;
    static final double GIVE_UP = 8.0;

    final int id;
    final MonsterType type;
    final int level;
    final String champion;   // "" = a normal monster
    final double maxHp, damage, speed, attackCooldown, xp;
    final double armor;      // damage taken multiplier (stone skin: half)
    final double windupMult; // fast champions wind up quicker

    double x, z, fx = 0, fz = 1;
    double hp;
    boolean dead, aggro, sees = true, moving;
    double sightT, lostT, attackTimer = 0.5, stingCd = 2.0, counterCd, stun, kbx, kbz;
    /** Last time it moved or turned (sim seconds): it is sent to the client for a while after. */
    double changedAt = -1;

    /** The attack being wound up (null = none). */
    Attack pending;
    double pendingLeft;

    record Attack(boolean line, double reach, double size, double mult, Map<String, double[]> effects,
                  double dx, double dz, String anim, double windup) {}

    Monster(int id, MonsterType type, int level, String champion, double x, double z) {
        this.id = id;
        this.type = type;
        this.level = level;
        this.champion = champion;
        this.x = x;
        this.z = z;
        boolean champ = !champion.isEmpty();
        double hp0 = Rules.monsterHp(level) * type.hpMult() * (champ ? 2.5 : 1.0);
        double dmg0 = Rules.monsterDamage(level) * type.dmgMult();
        long xp0 = Math.max(1, Math.round(Rules.monsterXp(level) * type.xpMult() * Rules.rankXp(type.rank())));
        maxHp = hp0;
        hp = hp0;
        damage = champion.equals("forte") ? dmg0 * 1.6 : dmg0;
        speed = champion.equals("veloz") ? type.speed() * 1.6 : type.speed();
        attackCooldown = champion.equals("veloz") ? type.attackCooldown() * 0.7 : type.attackCooldown();
        xp = champ ? (int) (xp0 * 3) : xp0;
        armor = champion.equals("pedra") ? 0.5 : 1.0;
        windupMult = champion.equals("veloz") ? 0.75 : 1.0;
    }

    double radius() {
        return type.radius() * (champion.isEmpty() ? 1.0 : 1.15);
    }

    double meleeReach() {
        return type.attackRange() + 0.6;
    }

    boolean normalRank() {
        return type.rank().equals("normal");
    }

    /** One tick of thinking and moving. `target` is the hero it hunts (null = nobody to hunt). */
    void tick(FloorSim sim, double dt, Hero target) {
        attackTimer = Math.max(0, attackTimer - dt);
        counterCd = Math.max(0, counterCd - dt);
        stingCd = Math.max(0, stingCd - dt);
        double ox = x, oz = z, ofx = fx, ofz = fz;
        moving = false;
        if (pending != null) {
            pendingLeft -= dt;
            face(pending.dx, pending.dz, dt);
            if (pendingLeft <= 0) {
                Attack a = pending;
                pending = null;
                sim.resolveAttack(this, a);
            }
        } else if (stun > 0) {
            stun -= dt;
            double[] p = sim.map.slide(x, z, kbx * dt, kbz * dt, radius());
            x = p[0];
            z = p[1];
            double decay = Math.max(0, 1 - 30 * dt / Math.max(0.01, Math.hypot(kbx, kbz)));
            kbx *= decay;
            kbz *= decay;
        } else if (target != null) {
            think(sim, dt, target);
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
            sees = dist < 1.0 || ((aggro || dist <= type.aggroRange() * 1.5) && sim.map.los(x, z, p.x, p.z));
        }
        if (!aggro) {
            if (dist <= type.aggroRange() && sees) aggro = true;
            else return;
        } else if (dist > type.aggroRange() * 2.0) {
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
            double[] fd = sim.map.flowDir(x, z);
            if (fd == null) return;  // no known way round: wait
            dx = fd[0];
            dz = fd[1];
            dist = Math.max(dist, sim.map.flowMeters(x, z));
            dist = Math.max(dist, type.attackRange() + 3.0);
        }
        face(dx, dz, dt);
        if (type.behavior().equals("scorpion") && stingCd <= 0 && dist < STING_LENGTH - 0.5 && attackTimer <= 0) {
            stingCd = STING_COOLDOWN;
            windUp(sim, p, new Attack(true, STING_LENGTH, STING_WIDTH, STING_DAMAGE, type.stingHit(), 0, 0, "sting", STING_WINDUP));
        } else if (dist > type.attackRange()) {
            walk(sim, dx * speed * dt, dz * speed * dt);
        } else if (attackTimer <= 0) {
            String anim = type.behavior().equals("scorpion") ? "pinch" : "melee";
            windUp(sim, p, new Attack(false, meleeReach(), MELEE_ARC, 1.0, type.onHit(), 0, 0, anim, type.windupMelee()));
        }
    }

    /** Starts the wind-up of an attack, aimed where the hero stands now (he can step out). */
    void windUp(FloorSim sim, Hero p, Attack a) {
        attackTimer = attackCooldown;
        double tx = p.x - x, tz = p.z - z;
        double len = Math.hypot(tx, tz);
        double dx = len > 0.01 ? tx / len : fx, dz = len > 0.01 ? tz / len : fz;
        pending = new Attack(a.line, a.reach, a.size, a.mult, a.effects, dx, dz, a.anim, a.windup * windupMult);
        pendingLeft = pending.windup;
        sim.telegraph(this);
    }

    private void walk(FloorSim sim, double mx, double mz) {
        double[] p = sim.map.slide(x, z, mx, mz, radius());
        moving = Math.abs(p[0] - x) + Math.abs(p[1] - z) > 1e-4;
        x = p[0];
        z = p[1];
    }

    /** Turns toward a direction (enemy.gd _face: lerp 0.25 per 60 Hz frame). */
    private void face(double dx, double dz, double dt) {
        if (dx * dx + dz * dz < 0.01) return;
        double cur = Math.atan2(fx, fz), want = Math.atan2(dx, dz);
        double diff = Math.atan2(Math.sin(want - cur), Math.cos(want - cur));
        double k = 1 - Math.pow(0.75, dt * 60);
        double a = cur + diff * k;
        fx = Math.sin(a);
        fz = Math.cos(a);
    }

    /** Is the hero inside the shape of this attack (telegraph.gd in_cone / in_line, 0.4 m slack)? */
    boolean inShape(Attack a, double px, double pz) {
        double tx = px - x, tz = pz - z;
        double slack = 0.4;
        if (a.line) {
            double along = tx * a.dx + tz * a.dz;
            double side = Math.abs(-tx * a.dz + tz * a.dx);
            return along >= -slack && along <= a.reach + slack && side <= a.size / 2.0 + slack;
        }
        double len = Math.hypot(tx, tz);
        if (len > a.reach + slack) return false;
        if (len < 0.6) return true;
        double cos = (tx * a.dx + tz * a.dz) / len;
        double angle = Math.toDegrees(Math.acos(Math.max(-1, Math.min(1, cos))));
        return angle <= a.size / 2.0 + 8.0;
    }
}
