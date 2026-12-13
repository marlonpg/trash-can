# Tower Game Project

A mobile action RPG prototype: **Diablo-style combat**, a **tower you climb floor by floor**
(each floor has a key, a door and a hidden secret), and a **boss from Brazilian folklore**.

**Stage 1 (this prototype):** 3 floors of the jungle zone.

| Floor | Content |
|---|---|
| 1 — Selva Corrompida | Random maze, 8 monsters |
| 2 — Igapó Sombrio | Bigger maze, 12 stronger monsters |
| 3 — Trono do Curupira | Boss arena: **Curupira** |

### Monsters (Amazon animals transformed by the tower)
- **Onça Sombria** (shadow jaguar): fast, pounces at you
- **Jiboia Ancestral** (ancient boa): slow, tanky, hits hard
- **Bugio Uivante** (howler monkey): keeps distance and throws fruit

### Boss: Curupira, Guardião da Selva
- Claw swipe with a wind-up (step back to dodge)
- **Rastro Invertido**: dashes at you, leaving **backwards footprints**
- **Assobio da Mata**: whistles, marks red circles, and thorny vines erupt from them (get out!)
- **Chamado da Floresta**: summons animals at 70% and 35% HP
- **Enraged** under 35% HP: faster, whistles more often

### Atmosphere (dark, Diablo 1-style forest)
- **Light radius:** the hero's flickering torch is the only real light. Everything else sinks into black fog.
- Monster **eyes glow red** in the dark before you can see their bodies.
- Dead twisted trees, bones and skulls, eerie bioluminescent mushrooms, and blood stains where monsters fall.
- Vignette, film grain, a fade from black on every floor, and a **red pulse plus a heartbeat** at low HP.
- Random **lightning** briefly reveals the whole floor, followed by thunder (more often on the boss floor).
- Procedurally generated sound (wind, low drone, thunder, heartbeat) in `scripts/ambience.gd`. It's a placeholder until real audio.
- Tuning: torch size and brightness are `TORCH_RANGE`/`TORCH_ENERGY` in `player.gd`. Darkness and fog are in `_setup_environment()` in `main.gd`.

### Systems in the prototype
- Floating joystick (left half of the screen) plus ATTACK (hold), SPIN skill and POTION buttons. Multi-touch works.
- Attacks auto-aim at the nearest monster
- Loot: gold, potions, **Lapis of Dawn** jewels (for future upgrades), and weapons in common, magic and rare. A better weapon is equipped automatically; a worse one is auto-sold.
- XP and levels
- **Druaga-style secret:** kill every monster on a floor to reveal a hidden treasure chest
- Dying costs 10% of your gold, and you retry the floor

## How to run

1. Open **Godot 4.8** (installed via `winget install GodotEngine.GodotEngine`).
2. Choose **Import** and select `tower-game-project/project.godot`.
3. Press **F5** to play.

Desktop controls: **WASD** to move, **J/Space** to attack, **K** for the skill, **Q** for a potion.
The mouse also works as a finger: drag on the left side to move, and click the buttons.

## Automated tests

```bash
# Full play-through: floors 1-3, boss phases, victory, death and retry
godot --headless --path . -s res://tests/smoke_test.gd

# Saves screenshots of floor 1 and the boss (opens a window)
godot --path . -s res://tests/screenshot.gd -- <output_folder>
```

## Code map

| File | What it does |
|---|---|
| `scripts/main.gd` | Game manager: floors, spawning, loot, key and door, events |
| `scripts/floor_generator.gd` | Procedural maze generator |
| `scripts/player.gd` | Hero: movement, auto-aim attack, spin skill, XP |
| `scripts/enemy.gd` | Data-driven monster AI (melee, pouncer, ranged) |
| `scripts/curupira.gd` | Boss AI |
| `scripts/game_data.gd` | **Balance data**: monster stats, loot tables, weapons |
| `scripts/hud.gd`, `scripts/touch_controls.gd` | Interface and touch controls |
| `scripts/pickup.gd`, `scripts/projectile.gd` | Loot on the ground, thrown projectiles |
| `scripts/atmosphere.gd` | Screen shader: vignette, grain, low-HP pulse, fades |
| `scripts/ambience.gd` | Procedural horror ambience and heartbeat |

All visuals are placeholder shapes built in code. They will be replaced by AI-generated
3D models (ChatGPT → Hunyuan3D/TRELLIS → Mixamo).

## Roadmap
1. ✅ **Prototype:** combat, 3 floors, boss, loot
2. ⬜ **Vertical slice:** the cave camp hub where trapped survivors trade (blacksmith repair, buy/sell, **jewel upgrades +1…+15**), item durability, inventory screen, 10 floors
3. ⬜ **Online:** accounts, server-authoritative loot and inventory (Supabase), global market
4. ⬜ **Content:** classes, more zones and bosses, real 3D models and animations, Android build
