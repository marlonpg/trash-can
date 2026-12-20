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

Without Docker (Java 25 only, accounts kept in memory):

```bash
./mvnw package                     # builds target/tower-server.jar and runs the tests
STORAGE=memory java -jar target/tower-server.jar
```

## Tests

| Test | Command | What it covers |
|---|---|---|
| Java | `./mvnw test` | `ServerTest` starts a real server with in-memory storage and connects raw clients: register and login, hashed passwords, two players seeing each other, a teleport corrected, the gate, duplicate logins, old clients, and the cheats: a client `save` with level 99 and a fortune is ignored, actions are checked and kept, impossible stored characters are cleaned. `FloorSimTest` runs floor 1 without a network: the maze is connected and its stairs far away, 54 ants and Tityus, telegraphed bites and venom, kills and XP, attack range and cooldown, the key and the stairs, death and the corpse, loot rolled by the server and picked up only next to it, the secret chest, potions from the belt, weapon wear, and the cost of a tick with the whole floor hunting. `CharacterTest`: the item and character rules (random items, shop, bag, upgrades, crafting, XP, vault) and that `items.json` matches the game's |
| End to end | `godot --headless --path .. -s res://tests/online_test.gd -- 127.0.0.1:7777` | The real game against the running server. Needs `docker compose up`. Includes floor 1: the server's layout and monsters, walking through its forest with no corrections, killing ants, being bitten, a potion taken from the belt by the server, loot rolled by the server and picked up through it, the locked stairs, the trader's goods from the server, and gold edited on the phone (plus a forged `save`) not surviving |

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
  - **Item rules** (`game/Items.java`, a port of `game_data.gd`): random items, rarities and affixes, crafting jewels, upgrades with their chances, prices, loot tables. The item bases are the game's own `data/items.json` (a copy in `src/main/resources`; the backoffice writes both and `CharacterTest` fails if they differ).
  - **Loot** is rolled by the server when a monster dies and lies on the server's floor; the phone asks to `pick` it and the server checks the hero stands next to it. The secret chest and the hero's remains after a death are the server's too.
  - Characters loaded from the database are cleaned (`Character.fromJson`): numbers clamped, unknown affixes dropped, more attribute points than the levels give reset. So saves written when the phone still sent them can't keep impossible values.
  - **Floors the server doesn't run yet (2-5) are closed online**: the server couldn't vouch for what happens there. They open as they are ported.
- **Floors the server runs** (phase 2; floor 1 so far, `FloorSim.SPECS`):
  - `Maze` ports `floor_generator.gd` and the collision part of `forest.gd`: the walls, the bulges in the corridors, the islands. The game gets the layout and the list of trees and bushes (`forest.gd build_plan`) and only dresses them, so the phone and the server block exactly the same spots.
  - `Monster` ports `enemy.gd` (chase around the forest by a flow field, telegraphed bites, the scorpion's sting and counter, alarm pheromones, champions). The phone shows them as puppets (`enemy.gd net_*`).
  - The phone sends `attack` with its aim, `skill`, `potion` and `key`. The server checks cooldowns and reach, rolls crits, and owns the hero's life on the floor: monster hits with defense, venom, leech, thorns, regen, death.
  - The numbers come from the server's character (`HeroStats`, `Rules`: the formulas of `game_data.gd`, keep them in sync). XP, gold, potions and the weapon's wear change only on the server; in a fight it sends them as small `inv` updates.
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
- `welcome {id, name, save, x, z, online}`
- `char {save, stock: [item + price], res?: {op, ok, msg, result?}}`: the character (GameState.to_dict), the trader's goods, and the answer to an `act` / `pick`
- `inv {gold, potions, xp, level, points, dur}`: what changes in a fight
- `error {message}`
- `kicked {reason}`
- `state {t, h: [[id, x, z, fx, fz, moving]], new: [{id, name, level, worn}], gone: [id]}`
- `correct {x, z}`
- `zone {zone, x, z, floor?}`, or `zone {zone, refused}` (no key, not at the stairs, floor not reached)
  - `floor {n, seed, cols, rows, v, h, start, key, door, blobs: [[x, z, r, kind]], mobs: [[id, type, level, champion, x, z, hp, max]], drops, guardian, hp, max}`
- `mobs {t, m: [[id, x, z, fx, fz, moving]]}`
- `ev {e: [...]}` with `tele {id, s, r, w, dx, dz, t, anim}`, `hit {id, a, c?, hp}`, `die {id, xp}`, `hurt {a, hp, src}`, `heal {a, hp}`, `you {hp, max, fx}`, `dead {items, gold, lost_old, corpse}`, `keydrop {x, z}`, `key`, `drop {d: [id, type, x, z, data]}`, `gone {id}`
- `pong {t}`

## Roadmap to a full MMO

1. ✅ **Phase 1**:
   - Accounts and characters in MySQL.
   - Shared camp where everyone sees each other move, with checked movement.
   - The title screen.
2. **Phase 2: the tower runs on the server.**
   - ✅ Floor 1: the maze and its forest, bullet ants and Tityus, combat, venom, XP, the key and the stairs.
   - Next: floors 2-4 (the wilds generator; armadeira, coral, jararaca, piranha, poraquê, sucuri, bees, jacaré, onça; water, landmarks, the altar), then the Curupira on floor 5.
   - ✅ Loot rolled by the server.
   - Parties can share a climb.
3. **Phase 3: items run on the server.**
   - ✅ Bag, vault, shop, repair, jewels and upgrades are checked by the server.
   - ✅ The `save` message is gone (protocol 2): the server owns the character.
   - Items get their own tables (like Vampire Raiders' `inventory` / `equipped_items`) for trading.
4. **Later**: chat, trading between players, the global jewel market, rankings, and the backoffice reading MySQL.
