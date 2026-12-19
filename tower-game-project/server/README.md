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
| Java | `./mvnw test` | Starts a real server with in-memory storage and connects raw clients: register and login, hashed passwords, saves, two players seeing each other, a teleport corrected, the gate, duplicate logins, old clients |
| End to end | `godot --headless --path .. -s res://tests/online_test.gd -- 127.0.0.1:7777` | The real game against the running server. Needs `docker compose up` |

`tests/online_shot.gd` saves screenshots of the title screen and of two players in the camp.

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
- `ping {t}`
- `heartbeat`

**Server → client:**
- `welcome {id, name, save, x, z, online}`
- `error {message}`
- `kicked {reason}`
- `state {t, h: [[id, x, z, fx, fz, moving]], new: [{id, name, level, worn}], gone: [id]}`
- `correct {x, z}`
- `zone {zone, x, z}`
- `pong {t}`

## Roadmap to a full MMO

1. ✅ **Phase 1**:
   - Accounts and characters in MySQL.
   - Shared camp where everyone sees each other move, with checked movement.
   - The title screen.
2. **Phase 2: the tower runs on the server.**
   - Port to Java: floor generation (maze and wilds), monsters and their AI, combat, XP and loot.
   - The server sends the floor layout, and the game builds its visuals from it.
   - The phone sends attacks and skills; the server decides hits and drops.
   - Parties can share a climb.
3. **Phase 3: items run on the server.**
   - Bag, vault, shop, repair, jewels and upgrades are checked by the server.
   - The `save` message goes away, and the server owns the character.
   - Items get their own tables (like Vampire Raiders' `inventory` / `equipped_items`) for trading.
4. **Later**: chat, trading between players, the global jewel market, rankings, and the backoffice reading MySQL.
