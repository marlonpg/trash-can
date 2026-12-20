claude --dangerously-skip-permissions --resume 2de60530-58e1-4dd9-ac54-753c095103b5

# Tower Game Project

A mobile action RPG prototype: **Diablo-style combat**, a **tower you climb floor by floor**
(each floor has a key, a door and a hidden secret), and a **boss from Brazilian folklore**.

**Story:** lost in the Amazon, you stumble into a cave and find other hunters and lost
people trapped there. The only way out is to climb the tower.

**Current content:** the survivors' cave camp, plus 5 floors of the jungle zone (the Amazon fauna, then the Curupira).

### The cave camp (hub)
| Who | What |
|---|---|
| **Arumã**, o ferreiro (the blacksmith) | Repairs your weapon (upgrades are done in the inventory, see below) |
| **Ubirajara**, o comerciante (the trader) | Sells items (restocks after each climb), shown next to your inventory: drag or double-tap to buy, right-click or drag to his panel to sell |
| **Potira**, a curandeira (the healer) | Heals for free; sells potions (25 gold) |
| **The Tower Gate** | Start on any floor you have already reached |
| Survivors by the fire | Mutter rumors when you walk by |

Walk up to someone and the ATTACK button becomes **TALK** (or **CLIMB** at the gate).

Floor 1 is a random maze (the ants' nest); floors 2-4 are open jungle: clearings of different
sizes joined by winding trails, Path of Exile style. There are no walls: the edges are thickets,
trees and boulders. You arrive on the steps of the stairs you came up by. Each floor's **boss**
guards the key in the farthest clearing, and the **stairs up** are always deep in the floor
(at least 60% of the longest walk from the start) and as far from the key as possible. Numbers and
formulas are in [`BALANCE.md`](BALANCE.md).

| Floor | Monsters | Boss |
|---|---|---|
| 1 — Chão da Floresta (leaf litter, roots, logs) | Formiga-bala swarms | Escorpião-preto (*Tityus obscurus*) |
| 2 — Floresta Fechada (dense, dark) | Aranha-armadeira, Coral-verdadeira | Jararaca-da-Amazônia |
| 3 — Floresta Alagada (flooded, slows you) | Piranha-vermelha, Poraquê (in the water) | Sucuri-verde |
| 4 — Domínio dos Gigantes (riverbanks, clearings) | Abelha-africanizada swarms; Jacaré-açu (elite) | Onça-pintada |
| 5 — Trono do Curupira | his summoned animals | **Curupira** |

### Monsters (real Amazon animals, each with its own mechanic)
- **Ants and bees**: swarms; hit one and the alarm brings the rest. Bee stings stack poison.
- **Armadeira**: fast, leaps at you. **Coral**: hidden in the leaves, numbing bite.
- **Jararaca**: invisible until you're close, then a lightning strike, and it hides again.
- **Piranhas** and **poraquê** never leave their pool; the poraquê's discharge stuns.
- **Sucuri**: grabs and constricts you; hit her hard to break free.
- **Jacaré**: bite in front, tail sweep behind. **Onça**: stalks, leaps, enrages at half life.
- Venom only where the real animal has it (no poison from sucuri, piranha, jacaré or onça).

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
- Procedural sound (wind, low drone, thunder, heartbeat), baked to `assets/audio/` by
  `tools/bake_ambience.gd` and played by `scripts/ambience.gd`. It's a placeholder until real audio.
- Tuning: torch size and brightness are `TORCH_RANGE`/`TORCH_ENERGY` in `player.gd`. Darkness and fog are in `_setup_environment()` in `main.gd`.

### Jewel upgrades (Mu Online style)
Drag an upgrade jewel from the bag onto a weapon or armor piece (worn or in the bag): **one jewel
per drop**, anywhere, no blacksmith needed. The item card says which jewel its next + needs.
The wrong jewel is refused with what it needs. Crafting jewels work the same way. Each result has
its own sound: a jewel ringing as it drops, a magical bloom when it works, a dull fall when it
fails, a shatter when the item is destroyed (`tools/bake_sfx.gd`). +7 shines, +11 gleams,
+15 blazes; a full Couro or Ferro set at +11 / +15 gives an aura.

| Level | Jewel | Chance | If it fails |
|---|---|---|---|
| +0 → +6 | Lapis of Dawn (blue) | 100% | nothing |
| +6 → +9 | Carnelian of Fate (orange) | 50% | the weapon **drops one level** |
| +9 → +15 | Obsidian of the Abyss (purple) | 40% down to 15% | the weapon is **DESTROYED** |

Each level adds +10% damage. The jewel is the whole price: upgrades cost no gold. Jewels only drop in the
tower (Carnelian from floor 2, Obsidian mainly from Curupira), so they hold their value
for the future global market.

### Diablo-style loot and danger
- **Rarity by colour:** common (white), magic (blue), rare (yellow), unique (orange). Items keep
  their plain name ("Foice"); the colour and the card ("Unique Weapon") tell them apart.
- **Random affixes:** magic items get 1–2, rare 3–4 and unique 5, from: +% damage, critical
  chance, +life, **+light radius**, life steal, attack speed, gold find, magic find, thorns and
  life regeneration.
- **Champion monsters** (15% of spawns) have a glowing aura and a name, 2.5× life, 3× XP and
  extra loot. Modifiers: *Veloz* (fast), *Forte* (strong), *Pele de Pedra* (half damage),
  *Vampírico* (heals by hitting you), *Ardente* (leaves burning ground when it dies).
- **Altars** (Diablo 1 shrines): one per floor. Each name always gives the same effect, so
  players learn them:

| Altar | Effect |
|---|---|
| Altar Sussurrante | +50% damage on this floor |
| Altar da Lua | Bigger light radius on this floor |
| Altar de Ossos | Full heal + 2 potions |
| Altar Encharcado | Repairs your weapon |
| Altar de Sangue | Costs 30% of your life, but doubles gold found on this floor |
| Altar Esquecido | A hidden jewel... or an ambush |

### Systems
- Floating joystick (left half of the screen) plus ATTACK (hold), SPIN skill and POTION buttons. Multi-touch works.
- Attacks auto-aim at the nearest monster
- Loot: gold, potions, jewels, and gear in common, magic and rare. Gold and potions fly to you.
  Items and jewels stay on the ground with their names in rarity colors (Path of Exile / Mu
  Online). **Tap or click the one you want** (its name or the item) and the hero walks over and
  puts it in your **bag** (24 squares; each jewel kind is one stack in one square). PICK UP / **E**
  takes whatever is next to you. With a full bag the item stays on the ground. Only rare items
  get a short light beam.
- **Durability:** every hit wears your weapon. A broken weapon does half damage until it's repaired.
- XP and levels
- **Druaga-style secret:** kill every monster on a floor to reveal a hidden treasure chest
- **RETURN TO CAMP** button to flee the tower at any time
- **Death:** you lose 10% of your gold and wake up in the camp
- **Auto-save** (gold, items, jewels, level, checkpoint) to `user://save.json`

## How to run

1. Open **Godot 4.8** (installed via `winget install GodotEngine.GodotEngine`).
2. Choose **Import** and select `tower-game-project/project.godot`.
3. Press **F5** to play.

Desktop controls: **WASD** to move, **J/Space** to attack, **K** for the skill, **Q** for a potion, **E** to talk.

**Inventory** (**I** or the bag button): docked on the right like Path of Exile, so the world
stays visible, and the game does **not** pause: monsters keep coming and you can still walk. Diablo 3 style stats sit next to the paper doll and show
what a selected item would change (green/red). Below is the bag, where jewels are stacks (one square per kind) like in the vault. Tap an item
to see its card. Double-tap equips it (or takes it off, takes it from the vault, or buys it).
Drag and drop moves items, equips them, stores or takes them at the vault, buys and sells at the
trader, and drops them on the ground (drag out of the panel, in the tower only). Drag a crafting
jewel onto an item to use it. Right-click only moves things to the other side: it sells at the
trader and moves items between the bag and the vault. It never changes your gear.

**Map** (**M** or tap the minimap): a see-through overlay with bright wall outlines (Path of
Exile style). You keep playing with it open.
The mouse also works as a finger: drag on the left side to move, and click the buttons.

## Online (MMO server)
The game is becoming an MMORPG. A **Java server** (`server/`, built like the Vampire Raiders
backend: MySQL in Docker, a fixed-tick game loop, JSON over TCP) keeps accounts and characters
and runs the shared camp, where every player sees the others. Each climb of the tower is private.

- Start it with `cd server && docker compose up --build -d`.
- In the game, the title screen asks for the server, a name and a password, or **PLAY OFFLINE**.
- Phase 1: accounts, characters stored in MySQL, the shared camp, and movement checked by the server.
- Phase 2: the whole tower runs on the server: the maze of floor 1, the open forests of floors 2-4
  (water, landmarks, altars, every animal and its mechanic) and the Curupira on floor 5; every hit
  (yours too), venom, XP, the keys and the stairs. The game only draws it.
- **Floors are data**: a **map editor** (http://localhost:7780/admin/, user `admin`, password
  `towermaps` unless `ADMIN_PASSWORD` is set) shows each floor as the server builds it and edits it:
  size, generator settings, monsters and where they live, the boss, chests, props, lights, story
  spots, colours; or paint a hand-made map. Each floor has up to 20 fixed maps (10 checked seeds ship
  with the game; each climb picks one), each viewable and editable on its own tab. **Save** writes it to the database and new climbs use it
  at once (no build, no restart). New monster kinds or models still need a build.
- **The server has the authority** (against hacks and cheats): it owns the character, so the phone
  can't edit gold, levels or items. The phone asks for actions (equip, buy, sell, upgrade, use a
  jewel, the vault) and the server checks them with the game's own rules. It rolls the loot and
  checks every pickup.

Details, protocol and roadmap: [server/README.md](server/README.md).

## Tower Studio (items, monsters, maps)

Items are made in the **Tower Studio**'s Items tab (the game server's admin page, http://localhost:7780/admin/#items):
name, slot, stats, set, description, art brief; Claude draws a pixel-art concept (LibreSprite MCP) and builds the
3D model and icon (Blender MCP) through the local helper (`backoffice/start.cmd`); see it in a 3D viewer and on the
hero; put it in the game (online at once) and **Export for the build** into `data/items.json`, which the game loads.
See [`server/README.md`](server/README.md) and [`backoffice/README.md`](backoffice/README.md).

## Automated tests

```bash
# 220+ checks: camp and NPCs; upgrade, repair, shop and save rules; affixes and their stats;
# champions; every altar; floors 1-5 and every animal mechanic; boss phases; victory, gate, death.
# Uses its own save file.
godot --headless --path . -s res://tests/smoke_test.gd

# Saves screenshots of the camp, panels, floors 1-4 and the boss (opens a window)
godot --path . -s res://tests/screenshot.gd -- <output_folder>

# Online, against a running server (cd server && docker compose up -d); the server's own tests: cd server && ./mvnw test
godot --headless --path . -s res://tests/online_test.gd -- 127.0.0.1:7777
```

## Performance

In the game, the label under the minimap shows **FPS, the average frame time and the worst frame**
of the last half second (green = smooth, yellow = some frames over 33 ms, red = under 30 FPS).
**F3** hides it.

On the PC, `tests/stress_test.gd` plays scripted fights and reports where the time goes
(it opens a window and turns VSync off, so the numbers are the real cost):

```bash
# all scenarios on floor 2 with 25 monsters around the hero
godot --path . -s res://tests/stress_test.gd
# options: floor=N crowd=N only=crowd,kills enemy_shadows=0
godot --path . -s res://tests/stress_test.gd -- floor=1 crowd=40 only=crowd,attack
```

Each scenario prints a `STRESS` line: frame time (avg / p95 / max), spikes over 33 ms (with what
happened just before), GPU time, draw calls, triangles, plus the cost of single game calls
(one attack, one loot drop, one skill). `crowd-noai` and `crowd-frozen` split a crowd's cost into
AI + physics, animation and drawing; `parts` times each effect alone; `firsts` shows the hitch of
each effect's first use (delete the `shader_cache` and `vulkan` folders in the game's user data
folder first to see what a fresh phone install sees). `tests/perf_probe.gd` prints the static
cost (draws, triangles, lights) of the camp and floors 1-5.

What it found, and the rules that came out of it (the smoke test guards them):

- **First use of an effect compiled its shader on the spot** (first glowing burst 79 ms, first
  blood stain 77 ms on an RTX 3070 PC, far worse on a phone). `main._warmup_shaders()` draws every
  effect, telegraph, damage-number size and loot kind once behind the black fade-in of each floor.
- **Monsters' cost is mostly `move_and_slide`.** Physics runs on **Jolt** and monsters use
  **capsule** colliders: about half the cost per monster.
- **Common monsters cast no shadows** (they doubled the triangles of a fight); champions, elites
  and bosses keep theirs. Effects, damage numbers, telegraphs and HP bars never cast shadows.
- **Blood stains are capped** (`Juice.MAX_SPLATS`): each is a see-through draw call.
- **Nothing is redrawn or synthesized every frame for nothing** (a phone CPU is ~6-8x slower
  than the PC): the minimap scrolls by moving its drawn layer and redraws its markers 10 times a
  second; the touch buttons and the level emblem redraw only when they change or animate; the
  ambience is baked WAV files, not samples made in GDScript. Together this took ~2 ms off a
  desktop frame (5 ms -> 3 ms with 25 monsters around the hero).
- **Monsters far out in the fog** (over `Enemy.ANIM_CULL` m, not hunting you) freeze their
  animation and skip line-of-sight raycasts.
- **Phones** (and `TOWER_MOBILE=1` on a PC, to try it): the 3D world renders at 50-80% of the
  screen and is upscaled (FSR needs Forward+, so bilinear); the scale adapts once a second to the GPU time
  (`main._adapt_resolution`), and the FPS label shows it ("3D 70%  gpu 9.1 ms"). The torch
  shadow uses dual paraboloid (2 passes instead of 6).
- **On the phone itself**, `tests/device_bench.gd` times each system (scripts, physics, render
  CPU, GPU) by switching them off one at a time. Start it by pushing a file with adb, then read
  the log: `adb shell run-as com.example.towergameproject sh -c "echo {} > files/bench.json"`,
  launch the game, `adb logcat -s godot | grep BENCH`. On a Samsung M62 (Mali-G76) the CPU had
  room to spare and the GPU was the limit (frames snap to 30 or 20 FPS on a 60 Hz screen).

## Code map

| File | What it does |
|---|---|
| `scripts/main.gd` | Game manager: camp and tower flow, floors, spawning, loot, events |
| `scripts/game_state.gd` | **Everything the player owns** plus all shop, blacksmith and upgrade rules, and saving |
| `scripts/camp.gd` | Builds the cave camp (campfire, NPCs, Tower Gate) |
| `scripts/net/` | Online play: `net_client.gd` (TCP + JSON lines), `online.gd` (the session: login, our position, the other players), `remote_hero.gd` (another player, interpolated), `login_screen.gd` (title screen) |
| `server/` | The Java game server and its MySQL schema ([server/README.md](server/README.md)) |
| `scripts/camp_ui.gd` | Touch-friendly panels for the inventory (jewels by drag and drop), blacksmith, trader, healer and gate |
| `scripts/floor_generator.gd` | Procedural maze generator (floor 1) |
| `scripts/wilds_generator.gd` | Organic layouts for floors 2-4: clearings and wandering paths |
| `scripts/forest.gd` | Dresses a layout as jungle: thicket colliders, trees, trails, ponds, camera fade |
| `scripts/player.gd` | Hero: movement, auto-aim attack, spin skill, XP |
| `scripts/enemy.gd` | Data-driven monster AI (melee, pouncer, ranged) |
| `scripts/curupira.gd` | Boss AI |
| `scripts/game_data.gd` | **Balance data**: monster stats, loot tables, jewels and the upgrade table |
| `data/items.json` | **Item bases** (weapons, armor, jewelry): exported by the Tower Studio, loaded into `GameData.ITEM_BASES` |
| `backoffice/` | The Tower Studio's local helper: AI concept + 3D model jobs, smoke test, writes the build's data files (not part of the game) |
| `scripts/hud.gd`, `scripts/touch_controls.gd` | Interface and touch controls |
| `scripts/pickup.gd`, `scripts/projectile.gd` | Loot on the ground, thrown projectiles |
| `scripts/atmosphere.gd` | Screen shader: vignette, grain, low-HP pulse, fades |
| `scripts/ambience.gd` | Horror ambience, thunder and heartbeat (baked by `tools/bake_ambience.gd`) |

All visuals are placeholder shapes built in code. They will be replaced by AI-generated
3D models (ChatGPT → Hunyuan3D/TRELLIS → Mixamo).

## Roadmap
1. ✅ **Prototype:** combat, floors, boss, loot
2. ✅ **Amazon fauna floors 1-4** (see the table above); 3D models for each animal are next
3. ✅ **Cave camp:** blacksmith (repair, jewel upgrades +1…+15), trader (buy, sell, equip), healer, Tower Gate with checkpoint, durability, bag, save
4. ⬜ **More depth:** see [`DESIGN_IDEAS.md`](DESIGN_IDEAS.md), with ideas taken from Diablo 1 and 2
5. ⬜ **Online:** accounts, server-authoritative loot and inventory (Supabase), global market
6. ⬜ **Content:** classes, more zones and bosses, real 3D models and animations, Android build
