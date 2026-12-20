# Tower Game Server (Java)

The online server for the tower game, built like the Vampire Raiders backend: Java 25,
TCP with one JSON message per line, a fixed-rate game loop, MySQL through HikariCP, all in Docker.

## Run it

```bash
cd tower-game-project/server
docker compose up --build -d      # MySQL + the server, port 7777
docker logs -f tower-server        # "Tower server ready on port 7777"
docker compose down                # stop (accounts stay in the tower_mysql volume)
```

In the game, the title screen asks for **Server**, **Name** and **Password**:
- On this PC, use `127.0.0.1`.
- On a phone on the same Wi-Fi, use the PC's IPv4 address from `ipconfig`, e.g. `192.168.1.23`.
  Windows Firewall must allow port 7777.
- **NEW HERO** creates the account and **ENTER** logs in. **PLAY OFFLINE** keeps the save on the device.
- The Android export needs **Internet** permission. `export_presets.cfg` is local and gitignored, so check
  Project → Export → Android → Permissions.

## The Tower Studio (floors, monsters, items and loot are data)

**http://localhost:7780/admin/** is the Tower Studio, one page with tabs: **Maps** (the map editor below),
**Monsters**, **Items**, **Loot**, **Players** (support) and **Live** (dashboard). Everything saved there goes to MySQL `game_data` and
the server uses it at once: no restart, no new build. The **local helper** (`backoffice/start.cmd`, on the dev PC)
shows the 3D models, runs the AI art jobs and the smoke test, and writes the data files of the next build.

### Monsters tab

Monsters are data: `data/monsters.json` (what the game loads, `GameData.ENEMIES`) and the server's copy
`src/main/resources/monsters.json` (they must be equal: `MonsterTypeTest`). The studio's edits are documents
`monster/<id>` (the whole definition) applied over them by `MonsterType.load`.

- Pick a monster, or **+ New monster** / **Duplicate** (a copy you then change). Fields: name, rank, loot table, model
  (one the build has), size, colors; strength (HP, damage and XP multipliers, speed, aggro); the attack (behaviour preset:
  melee, pouncer, scorpion, ambusher, eel, constrictor, croc, stalker, boss; reach, cooldown, wind-ups, pounce
  distances, turn); traits (camouflage, counter, alarm, water, flying); venom and effects of its hits (poison, bleed,
  slow, stun) and of a scorpion's sting; **named drops** (any item of `data/items.json`, a chance per kill, a set
  rarity or rolled), on top of the loot table.
- The preview: its 3D model (served by the local helper, `backoffice/start.cmd`), its reach seen from above (bite cone,
  pounce band, reveal and aggro rings, a hero for scale) and its numbers at a level against an average hero of that level.
- **Save to game**: checked (`MonsterType.check`), stored, used by new spawns. New monsters appear in the Maps tab
  (packs, spawn pools, guardian, elite). A studio-made monster on a floor can't be removed. **Reset / remove**: a
  built-in monster goes back to the build's version, a new one is removed.
- The game learns studio-made or changed monsters from the floor (`defs`), so they show on the phone before the next
  build (on a model the build has). **Export for the build** writes `data/monsters.json` and the server's copy through
  the local helper; then smoke test, commit, build. A new 3D model or a new behaviour still needs code and a build.

### Items tab (the item workshop)

Items are data: `data/items.json` (what the game loads, `GameData.ITEM_BASES`) and the server's copy
`src/main/resources/items.json` (they must be equal: `CharacterTest`). The studio's edits are documents `item/<id>`
(the whole definition, with the studio-only `art_brief`, `notes`, `draft`) applied over them by `Items.load`.

- An item's life: **draft** (only the studio sees it) → **in the game** (it drops as random loot from its min. level,
  sells at the trader, and monsters can name it as a drop) → **retired** (it stops dropping and selling; the ones
  players hold stay what they are). A published item is never removed and its slot never changes, since the server
  would turn the ones in bags into another item (`Items.fixItem`); a draft can be deleted.
- Fields: name, slot, model, set (armor pieces), min. level, damage multiplier (weapons) or base armor, the body
  parts it hides, the description of the item card; the art brief and notes for the art.
- **New item**: a dialog (slot, name, id, how it looks) that can start the AI forge right away.
- **AI Forge** (through the local helper, on this PC): a conversation with Claude Code + the Blender MCP. The first
  message builds the model from the art brief (the builder in `art/scripts`, the `.glb`, the icon, the renders on the
  hero); every next one ("blade longer, darker wood", or a quick chip) **continues the same Claude session**
  (`--resume`), so it changes what it built instead of starting over. While it works the thread shows what it is
  doing (live); each result is a **version** (its renders, icon and model, kept in `backoffice/data/versions/`):
  view any version in 3D on the stage, **go back** to one (its builder script comes back too; refused when another
  item's job changed `art/scripts` since), or **start over** in a new session. Claude also suggests the item card's
  text ("Use it"). Also: concept art (AI, LibreSprite), upload a concept, re-render previews. Each run shows its
  time and cost (a first build was about 1 min and $0.50; a change about 1 min and $0.90). The prompts are
  `backoffice/prompts/{model,refine,concept}.md`.
- **Put in the game** shows a checklist first (card text, model, icon, whether the model ships in the build).
- The preview: its 3D model, icon, concept and previews; its numbers at a level (damage or armor per rarity,
  durability, sell / buy price), its share of the random drops, the floors where it drops, and the other items of
  its slot side by side.
- The game learns studio-made or changed items at login, with the character and with every floor (`items`), so the
  phone shows them before the next build (an item whose model is newer than the build shows without one).
  **Export for the build** writes `data/items.json`, the server's copy and `backoffice/data/catalog.json` (every
  item, drafts and art briefs included); then smoke test, commit, build. **Import drafts** brings in the drafts of
  that catalog that the database doesn't have (a fresh database, or the old workshop).
- A new slot or set still needs code (`game_data.gd` `SLOTS` / `SETS`, `Items.java`).

### Loot tab (loot rules and a drop simulator)

The loot rules are data: `data/loot.json` (what the game loads, `GameData.LOOT`) and the server's copy
`src/main/resources/loot.json` (equal: `LootTest`). The studio's version is the document `loot` in `game_data`
(the whole rules), applied by `Loot.load`; a broken one is refused (`Loot.check`) and the build's apply.

- **Item rarity** (unique / rare / magic chance per item, before magic find), **gold per pile** (min..max ×
  (base + per level × level)), the **loot tables** (rolls; gold / potion / jewel / item chances per roll; sure item,
  sure jewel, precious jewels, extra jewel, item level bonus, magic find) for `swarm`, `normal`, `elite`, `boss`
  and `chest` (chests: 3 rolls and a jewel), the **champion** extras, the **jewel weights** and the level each needs
  (with the share at a level), the **precious jewels** (bosses and elites; must add up to 100%), and the
  **upgrade table** (steps: from +N, jewel, chance, step per +, what a failure does), with what an upgrade costs on
  average in jewels and how many items survive the Obsidian steps.
- **Drop simulator**: kills of a monster at a level (champions or not), whole climbs of a floor (every monster of
  real map rolls, champions, chests and the secret chest), or rolls of a table, with a hero's magic find. It uses
  the rules on the page, saved or not (`Loot.withBook`: only the simulator's thread sees them, never the game), and
  shows gold, potions, items by rarity and kind (named drops too), and every jewel as "1 every N kills (~minutes)".
- **Save to game**: every kill, chest and upgrade uses it at once; the game gets the server's rules at login
  (`loot` in welcome / char, `GameData.learn_loot`), so the upgrade chances it shows match. **Export for the build**
  writes `data/loot.json` and the server's copy through the local helper.

### Players tab (support)

Find a player (by name; online ones show where they are: camp or floor, HP), see their character (level, stats,
gold, potions, jewels, what they wear, bag, vault, the corpse they left in the tower) and fix what went wrong:

- give or take gold and jewels (carried or vault), set potions; give an item (a new roll of a base, rarity,
  item level, +N); take an item away (duplicated, bugged); give them their corpse (as if they recovered it);
- kick; ban for a while or for good (the player sees the reason; logins are refused); lift a ban; set a new
  password (for a player who lost theirs; the password is never logged).

Server authority stays: each change is an action the server makes on the character (`World.supportEdit`): on
the live hero at the next tick if they're online (their game shows it at once), else in the database on the saver
thread (after any save still pending), while a login of that account waits (`World.beginJoin`), so a login can
never load the old character over it. Every change needs your name and a reason, and goes to the **support log**
(MySQL `support_log`: who, when, what, why; items taken away are kept whole, and **Give back** returns that exact
item). Bans are in `bans`. Code: `admin/PlayerTools.java`, `resources/admin/players.js`.

### Live tab (dashboard)

The running server, refreshed every 2 seconds (read-only): who is online and where (camp or floor, HP, how long
since their phone was heard), the zones (each climb: heroes, monsters left, loot on the ground), the game loop's
tick time each second against its budget (50 ms at 20 ticks/s), players online, swings and **near misses** (a
swing that hit nothing while a monster was within reach + 1.5 m: lag or aim), **refused swings** (faster than the
weapon allows), **step corrections** (moves too far or into walls), kills, deaths, logins and wrong passwords,
saves (and failed ones), the latest warnings and errors, connections, memory, threads. The last ten minutes are
kept (a sample a second); a table view and the totals since start are under the charts. Code: `util/Metrics.java`
(counters, `GameLoop` samples, `Log` keeps warnings/errors), `admin/LiveTools.java`, `resources/admin/live.js`.

## The map editor (floors are data)

The tower's floors are **data**, not code: each one is a JSON document (`FloorDef`) in the MySQL table
`game_data` (`floor/1` ... `floor/5`). The defaults that ship with the game are
`src/main/resources/floors/floor-N.json`; a floor that isn't in the database (or is broken) uses its default.

Open **http://localhost:7780/admin/** (user `admin`, password `ADMIN_PASSWORD`, default `towermaps`;
set your own in a `.env` next to `docker-compose.yml`). The port is published on 127.0.0.1 only.

- **See the floor** exactly as the server builds it: the ground (forest, ground, trail, water), the monsters
  of a seed (boss, elite, champions), chests, the altar, the landmarks, start and stairs. **New seed** shows
  another roll of a generated floor.
- **Settings** (left): name, intro text, monster levels, the map generator's numbers (maze: cols / rows /
  braid; wilds: size, glades, glade radius, path width, loops, water), the guardian and its level, an elite,
  "last floor" (its boss wins the tower) and the animals it calls, the altar, the random monsters (how
  many, pack size, which ones and how often), and the look (colours, fog, particles, plants...).
- **Hand-made maps**: **Make hand-made** freezes the current seed into a painted map; **New blank map**
  starts one of any size (16-200 m). Paint the ground with the brushes (2 pixels a metre). Place and drag
  things: start (stairs down), stairs up, boss spot, monster packs (which animal, how many, level, spread,
  champion chance, a champion leader, a ring of guards), chests, the altar, props (any model of
  `assets/models/props`), lights, story spots (a message the first time you walk in), totems.
- **Fixed maps** (tabs "Maps: 1 … 10"): each floor ships with 10 checked seeds and every climb picks one of
  them. A seed map is rebuilt the same every time from the floor's settings; **Make hand-made** on a tab
  turns just that map into a painted one. **Generate 10** rolls 10 new checked seeds, **+ Seed** adds one,
  **New seed** on a tab swaps its seed, **Duplicate** / **Remove** manage the list (up to 20). With no fixed
  maps, every climb rolls a new random map (checked, and rolled again if broken).
- **Save to game** checks the floor (it must build; the boss and the stairs must be walkable from the
  start, with the hero's body against the real colliders) and writes it to the database. **New climbs use it at once**: no build, no restart. **Reset to
  default** deletes the edit. **Export / Import** move a floor as a JSON file; the raw JSON is editable too.
- New monster types, behaviours, props or object types still need a new build of the game and the server.

API (JSON, the same password): `GET meta`, `GET floors`, `GET|PUT|DELETE floors/{n}`, `POST preview {n, def, seed}`,
`POST bake {n, def, seed}`, `POST seeds {n, def, count}` under `/admin/api/`. Writes from another site are refused (Origin check).

Without Docker (Java 25 only, accounts kept in memory):

```bash
./mvnw package                     # builds target/tower-server.jar and runs the tests
STORAGE=memory java -jar target/tower-server.jar
```

## Tests

| Test | Command | What it covers |
|---|---|---|
| Java | `./mvnw test` | `ServerTest` starts a real server with in-memory storage and connects raw clients: register and login, hashed passwords, two players seeing each other, a teleport corrected, the gate, duplicate logins, old clients, and the cheats: a client `save` with level 99 and a fortune is ignored, actions are checked and kept, impossible stored characters are cleaned. `FloorSimTest` runs floor 1 without a network: the maze is connected and its stairs far away, 54 ants and Tityus, telegraphed bites and venom, kills and XP, attack range and cooldown, the key and the stairs, death and the corpse, loot rolled by the server and picked up only next to it, the secret chest, potions from the belt, weapon wear, and the cost of a tick with the whole floor hunting. `CharacterTest`: the item and character rules (random items, shop, bag, upgrades, crafting, XP, vault) and that `items.json` matches the game's. `TowerFloorsTest`: every default floor builds and is walkable on many seeds; the open forest floors have their animals, water and landmarks; the coral hides and numbs, the poraquê stuns, the sucuri grabs and lets go, bees stack venom, the onça roars, the Curupira whistles vines, calls animals and falls (the tower is won); altars, Ardente fire, water slows; a hand-made map is built as drawn and a broken one is refused; database floors replace the defaults. `AdminServerTest`: the map editor's API (password, other sites refused, preview, bake, save, live reload, reset) and the Monsters tab (a new monster with a named drop, offered to the maps, placed on floor 1 and protected while used, preview numbers, broken ones refused, a built-in one edited and reset). `PlayerSupportTest`: the Live tab sees the server (tick samples, players and zones, counters); support changes a character online (the game is told at once) and offline (saved, seen at login), takes an item away and gives the same item back from the log, bans (kicked, login refused) and lifts it, sets a new password (never logged). `LootTest`: `loot.json` matches the game's, the upgrade table as before, studio rules apply live and broken ones are refused, rules being tried in the simulator never reach the game; `AdminServerTest` also covers the Loot tab (simulating a boss, a floor's climbs and unsaved rules, saving, reset). `MonsterTypeTest`: `monsters.json` matches the game's, studio edits apply and roll back, bad definitions are refused, named drops roll their item |
| End to end | `godot --headless --path .. -s res://tests/online_test.gd -- 127.0.0.1:7777` | The real game against the running server. Needs `docker compose up`. Includes floor 1: the server's layout and monsters, walking through its forest with no corrections, killing ants, being bitten, a potion taken from the belt by the server, loot rolled by the server and picked up through it, the locked stairs, the trader's goods from the server, and gold edited on the phone (plus a forged `save`) not surviving. Then, through the map editor's API, floor 1 becomes a hand-made clearing: the hero climbs it, kills its guardian, takes the key up the painted stairs to floor 2 (the open forest, its hidden corals), and floor 1 is reset |

`tests/online_shot.gd` saves screenshots of the title screen, two players in the camp, and floor 1 online.

## How it works

```
 phone (Godot)                          server (Java)                          MySQL
 ─────────────                          ─────────────                          ─────
 login / register ───────────────────▶  reader thread: PBKDF2, accounts ─────▶ accounts
                  ◀───────── welcome ── (character save, spawn point)  ◀────── characters
 move {x,z,facing} 15/s ─────────────▶  World (game loop, 20 ticks/s)
                  ◀─────── correct ───  checks every step: speed, rocks, walls
                  ◀───────── state ───  StateSync: the others in view, 20/s
 act {op, ...} / pick {id} ──────────▶  Character: the rules of game_state.gd
                  ◀──── char / inv ───  the character as the server has it
                                        saver thread (every 10 s, on leaving) ─▶ characters
 zone camp | tower n ────────────────▶  shared camp / private climbs
                  ◀── zone + floor ───  FloorSim: maze, forest, monsters (floor 1)
 attack {aim} / skill / potion / key ▶  decides every hit, the venom, XP, the key
                  ◀──────────── mobs ─  monsters that moved, 20/s
                  ◀────────────── ev ─  telegraphs, hits, deaths, our life
```

- **Threads**:
  - Each connection gets a virtual reader thread and a virtual sender thread.
  - The reader handles login and register itself, since they are slow (hashing, database).
  - Everything else is posted to the `World`, which runs only on the game loop thread, so game state needs no locks.
  - Sending never blocks the loop. For world states only the newest one is kept, so a slow phone gets fewer but fresher states.
- **Zones**:
  - The camp is shared by everyone, like a Diablo 2 town.
  - Each climb of the tower is a private zone (later, one per party), so the procedural floors, keys, bosses and hardcore deaths work as designed.
- **Movement**:
  - The phone moves its own hero, so there is no input lag on mobile data.
  - The server checks every step against a speed budget and the camp's colliders. A bad step is answered with `correct`, which puts the hero back. Mu Online does the same.
  - The colliders come from the game itself: `tools/export_walk_map.gd` builds the camp (fixed seed, `Camp.SEED`) and writes `src/main/resources/maps/camp.json`. **Re-run it whenever `camp.gd` changes.**
- **Server authority** (like Vampire Raiders: the server decides everything that matters):
  - **The server owns the character** (`game/Character.java`, a port of `game_state.gd`). The phone never sends it: it asks for actions (`act`: equip, sell, buy, upgrade, use a jewel, vault, attribute points...) and the server checks them with the same rules and answers with the character (`char`). Merchant, healer, blacksmith and vault actions only work in the camp.
  - **Item rules** (`game/Items.java`, a port of `game_data.gd`): random items, rarities and affixes, crafting jewels, upgrades with their chances, prices, loot tables. The item bases are the game's own `data/items.json` (a copy in `src/main/resources`; the studio's Export writes both and `CharacterTest` fails if they differ) plus the studio's edits.
  - **Loot** is rolled by the server when a monster dies and lies on the server's floor; the phone asks to `pick` it and the server checks the hero stands next to it. The secret chest and the hero's remains after a death are the server's too.
  - Characters loaded from the database are cleaned (`Character.fromJson`): numbers clamped, unknown affixes dropped, more attribute points than the levels give reset. So saves written when the phone still sent them can't keep impossible values.
- **All five floors run on the server** (`FloorSim`), built from their `FloorDef` (`FloorBook`: the database, else the defaults):
  - `FloorPlan` builds the map: `maze` (floor 1, `Maze` ports `floor_generator.gd` and the collision part of `forest.gd`), `wilds` (floors 2-4, `WildsGen` ports `wilds_generator.gd`: glades, meandering paths, flooded glades, ponds, islands, landmarks, the altar) or `painted` (hand-made in the map editor; floor 5 ships as one). Open maps travel as a `Terrain` grid (run-length encoded) plus the colliders of the forest edge; the phone dresses them with plants (`forest.gd build_mask`), so the phone and the server block exactly the same spots.
  - `Monster` ports `enemy.gd` and `curupira.gd`: chase by a flow field, telegraphed bites, the scorpion's sting and counter, the hidden coral, the poraquê's discharge, the sucuri's grab, the jacaré's tail and pounce, the onça's stalk and roar, flying bees, the Curupira's vines, dash and summons, champions (Ardente leaves fire). The phone shows them as puppets (`enemy.gd net_*`).
  - Monster types and their numbers: `game/MonsterType.java` (mirror of `game_data.gd MONSTERS`).
  - The phone sends `attack` with its aim, `skill`, `potion` and `key`. The server checks cooldowns and reach, rolls crits, and owns the hero's life on the floor: monster hits with defense, venom, leech, thorns, regen, death.
  - The numbers come from the server's character (`HeroStats`, `Rules`: the formulas of `game_data.gd`, keep them in sync). XP, gold, potions and the weapon's wear change only on the server; in a fight it sends them as small `inv` updates.
- **Lag** (the phone is ~50-150 ms from the server): the phone moves its own hero at once (the server checks
  every step), and draws monsters slightly in the past, gliding between updates. So the server judges each
  swing as the phone saw it: the swing carries where the hero stands (checked like any step), and it meets a
  monster where it was in the last 0.3 s (`FloorSim.LAG_WINDOW`), never older. Floor cooldowns are reset
  when the hero arrives on a floor (every floor's clock starts at 0). Steps still in flight from before a
  zone change are dropped without a correction.
  Testing: `TOWER_FAKE_LAG_MS=60` on the game adds a fake delay each way; `TOWER_DEBUG=1 docker compose up -d`
  logs bad steps and every swing the server refused or missed (`docker logs tower-server`).
- **Interest management**:
  - Each player is sent only the heroes in their own zone and within 45 m.
  - Name, level and gear are sent only when a hero comes into view or changes them.
- **Security**:
  - Passwords are salted PBKDF2-HMAC-SHA256 hashes (Vampire Raiders kept them in plain text).
  - Each client may send at most about 40 messages per second, and messages over 16 KB are refused (the client never sends anything big).
  - A second login to the same account kicks the first session.
  - Clients that don't match `ServerConfig.PROTOCOL` are told to update.

## Messages

**Client → server:**
- `login` / `register` `{protocol, username, password}`
- `move {x, z, fx, fz, m}`
- `act {op, ...}`: `stat {id, n}`, `equip {i}`, `unequip {slot}`, `bagmove {from, to}`, `drop {i}`, `dropworn {slot}`, `craft` / `upgrade {where: "bag"|"worn", key, jewel}`; in the camp: `sell {i}`, `buy {i}`, `potion`, `repair`, `store {i}`, `storeworn {slot}`, `take {i}`, `gold {dir}`, `jewel {id, deposit}`, `jewels {deposit}`
- `pick {id}` (loot on the ground)
- `zone {zone: "camp" | "tower", floor}`
- `attack {fx, fz}`, `skill`, `potion`, `key` (on a floor the server runs)
- `ping {t}`
- `heartbeat`

**Server → client:**
- `welcome {id, name, save, x, z, online, floors: [names]}`
- `char {save, stock: [item + price], res?: {op, ok, msg, result?}}`: the character (GameState.to_dict), the trader's goods, and the answer to an `act` / `pick`
- `inv {gold, potions, xp, level, points, dur}`: what changes in a fight
- `error {message}`
- `kicked {reason}`
- `state {t, h: [[id, x, z, fx, fz, moving]], new: [{id, name, level, worn}], gone: [id]}`
- `correct {x, z}`
- `zone {zone, x, z, floor?}`, or `zone {zone, refused}` (no key, not at the stairs, floor not reached)
  - `floor {n, name, intro, theme, levels, last, kind, ...map, areas, objects, mobs: [[id, type, level, champion, x, z, hp, max, hidden]], drops, guardian, elite, altar, hp, max}`; the map is `kind: "maze"` (`cols, rows, v, h, start, key, door, blobs`) or `kind: "mask"` (`w, h, ppm, grid` RLE of F/G/W/T, `col` [x, z, r, kind] in cm, `arrival` and `stairs` [x, z, fx, fz])
- `mobs {t, m: [[id, x, z, fx, fz, moving]]}`
- `ev {e: [...]}` with `tele {id, s, r, w, dx, dz, t, anim}`, `hit {id, a, c?, hp}`, `die {id, xp}`, `hurt {a, hp, src}`, `heal {a, hp}`, `you {hp, max, fx}`, `dead {items, gold, lost_old, corpse}`, `keydrop {x, z}`, `key`, `drop {d: [id, type, x, z, data]}`, `gone {id}`, `fx {id, f}` (reveal, hide, roar, zap, pulse, summon, enrage, free), `spawn {m}`, `vines {id, r, t, p}`, `fire {x, z, t}`, `altar {id, msg?}`, `won`
- `pong {t}`

## Roadmap to a full MMO

1. ✅ **Phase 1**:
   - Accounts and characters in MySQL.
   - Shared camp where everyone sees each other move, with checked movement.
   - The title screen.
2. **Phase 2: the tower runs on the server.**
   - ✅ Floor 1: the maze and its forest, bullet ants and Tityus, combat, venom, XP, the key and the stairs.
   - ✅ Floors 2-4 (the wilds; armadeira, coral, jararaca, piranha, poraquê, sucuri, bees, jacaré, onça; water, landmarks, the altar) and the Curupira on floor 5.
   - ✅ Floors are data, edited in the map editor (`/admin/`).
   - ✅ Loot rolled by the server.
   - Parties can share a climb.
3. **Phase 3: items run on the server.**
   - ✅ Bag, vault, shop, repair, jewels and upgrades are checked by the server.
   - ✅ The `save` message is gone (protocol 2): the server owns the character.
   - Items get their own tables (like Vampire Raiders' `inventory` / `equipped_items`) for trading.
4. **Later**: chat, trading between players, the global jewel market, rankings, and the backoffice reading MySQL.
