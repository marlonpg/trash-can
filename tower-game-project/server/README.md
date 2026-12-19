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
| Java | `./mvnw test` | `ServerTest` starts a real server with in-memory storage and connects raw clients: register and login, hashed passwords, saves, two players seeing each other, a teleport corrected, the gate, duplicate logins, old clients. `FloorSimTest` runs floor 1 without a network: the maze is connected and its stairs far away, 54 ants and Tityus, telegraphed bites and venom, kills and XP, attack range and cooldown, the key and the stairs, death, and the cost of a tick with the whole floor hunting |
| End to end | `godot --headless --path .. -s res://tests/online_test.gd -- 127.0.0.1:7777` | The real game against the running server. Needs `docker compose up`. Includes floor 1: the server's layout and monsters, walking through its forest with no corrections, killing ants, being bitten, a potion, the locked stairs |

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
 save {character} ───────────────────▶  saver thread ─────────────────────────▶ characters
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
- **Floors the server runs** (phase 2; floor 1 so far, `FloorSim.SPECS`):
  - `Maze` ports `floor_generator.gd` and the collision part of `forest.gd`: the walls, the bulges in the corridors, the islands. The game gets the layout and the list of trees and bushes (`forest.gd build_plan`) and only dresses them, so the phone and the server block exactly the same spots.
  - `Monster` ports `enemy.gd` (chase around the forest by a flow field, telegraphed bites, the scorpion's sting and counter, alarm pheromones, champions). The phone shows them as puppets (`enemy.gd net_*`).
  - The phone sends `attack` with its aim, `skill`, `potion` and `key`. The server checks cooldowns and reach, rolls crits, and owns the hero's life on the floor: monster hits with defense, venom, leech, thorns, regen, death.
  - The numbers come from the character save (`HeroStats`, `Rules`: the formulas of `game_data.gd`, keep them in sync). XP is added on both sides.
  - Loot is still rolled by the phone when a monster dies (phase 3).
- **Interest management**:
  - Each player is sent only the heroes in their own zone and within 45 m.
  - Name, level and gear are sent only when a hero comes into view or changes them.
- **Security**:
  - Passwords are salted PBKDF2-HMAC-SHA256 hashes (Vampire Raiders kept them in plain text).
  - Each client may send at most about 40 messages per second, and messages over 260 KB are refused.
  - A second login to the same account kicks the first session.
  - Clients that don't match `ServerConfig.PROTOCOL` are told to update.

## Messages

**Client → server:**
- `login` / `register` `{protocol, username, password}`
- `move {x, z, fx, fz, m}`
- `save {data}`
- `zone {zone: "camp" | "tower", floor}`
- `attack {fx, fz}`, `skill`, `potion`, `key` (on a floor the server runs)
- `ping {t}`
- `heartbeat`

**Server → client:**
- `welcome {id, name, save, x, z, online}`
- `error {message}`
- `kicked {reason}`
- `state {t, h: [[id, x, z, fx, fz, moving]], new: [{id, name, level, worn}], gone: [id]}`
- `correct {x, z}`
- `zone {zone, x, z, floor?}`, or `zone {zone, refused}` (no key, not at the stairs, floor not reached)
  - `floor {n, seed, cols, rows, v, h, start, key, door, blobs: [[x, z, r, kind]], mobs: [[id, type, level, champion, x, z, hp, max]], guardian, hp, max}`
- `mobs {t, m: [[id, x, z, fx, fz, moving]]}`
- `ev {e: [...]}` with `tele {id, s, r, w, dx, dz, t, anim}`, `hit {id, a, c?, hp}`, `die {id, xp}`, `hurt {a, hp, src}`, `heal {a, hp}`, `you {hp, max, fx}`, `dead`, `keydrop {x, z}`, `key`
- `pong {t}`

## Roadmap to a full MMO

1. ✅ **Phase 1**:
   - Accounts and characters in MySQL.
   - Shared camp where everyone sees each other move, with checked movement.
   - The title screen.
2. **Phase 2: the tower runs on the server.**
   - ✅ Floor 1: the maze and its forest, bullet ants and Tityus, combat, venom, XP, the key and the stairs.
   - Next: floors 2-4 (the wilds generator; armadeira, coral, jararaca, piranha, poraquê, sucuri, bees, jacaré, onça; water, landmarks, the altar), then the Curupira on floor 5.
   - Loot rolled by the server.
   - Parties can share a climb.
3. **Phase 3: items run on the server.**
   - Bag, vault, shop, repair, jewels and upgrades are checked by the server.
   - The `save` message goes away, and the server owns the character.
   - Items get their own tables (like Vampire Raiders' `inventory` / `equipped_items`) for trading.
4. **Later**: chat, trading between players, the global jewel market, rankings, and the backoffice reading MySQL.
