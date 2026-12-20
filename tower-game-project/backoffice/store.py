"""The item database (SQLite) and the game's item file.

* backoffice/data/backoffice.db  the working database (not in git)
* backoffice/data/catalog.json   a text mirror of every item, drafts included (in git); the
                                 database is rebuilt from it when missing
* data/items.json                what the GAME loads: only the published items (in git)
"""

import json
import re
import sqlite3
import threading
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent                      # tower-game-project/
DATA = HERE / "data"
DB_PATH = DATA / "backoffice.db"
CATALOG = DATA / "catalog.json"
GAME_ITEMS = PROJECT / "data" / "items.json"
# the online server rolls loot too: it keeps the same file (server/src/main/resources)
SERVER_ITEMS = PROJECT / "server" / "src" / "main" / "resources" / "items.json"
GAME_DATA_GD = PROJECT / "scripts" / "game_data.gd"
MODELS = PROJECT / "assets" / "models" / "items"
ICONS = PROJECT / "assets" / "icons" / "items"
MEDIA = HERE / "media"

# what goes into data/items.json, in this key order
GAME_FIELDS = ["id", "slot", "name", "model", "damage", "armor", "set", "min_level", "hides", "desc"]
FIELDS = ["id", "name", "slot", "model", "damage", "armor", "set_id", "min_level", "hides", "desc",
          "art_brief", "notes", "status", "sort", "created", "updated"]
STATUSES = ["idea", "concept", "modeled", "published"]
ID_RE = re.compile(r"^[a-z][a-z0-9_]{1,40}$")

_lock = threading.RLock()


def _conn() -> sqlite3.Connection:
    DATA.mkdir(exist_ok=True)
    c = sqlite3.connect(DB_PATH, check_same_thread=False)
    c.row_factory = sqlite3.Row
    return c


def game_meta() -> dict:
    """Slots and sets as the game defines them (read from scripts/game_data.gd)."""
    src = GAME_DATA_GD.read_text(encoding="utf-8")
    slots = {}
    block = src[src.index("const SLOTS := {"):]
    block = block[:block.index("\n}\n")]
    for m in re.finditer(r'^\t"(\w+)": \{"name": "([^"]+)"(.*)\},?$', block, re.M):
        slots[m.group(1)] = {"name": m.group(2), "jewelry": '"jewelry": true' in m.group(3),
                             "body_gear": '"socket": ""' in m.group(3)}
    sets = {}
    block = src[src.index("const SETS := {"):]
    block = block[:block.index("\n}\n")]
    for m in re.finditer(r'^\t"(\w+)": \{"name": "([^"]+)", "color": Color\(([^)]*)\)', block, re.M):
        rgb = [float(x) for x in m.group(3).split(",")[:3]]
        sets[m.group(1)] = {"name": m.group(2), "color": "#%02x%02x%02x" % tuple(round(v * 255) for v in rgb)}
    return {"slots": slots, "sets": sets, "statuses": STATUSES}


def init() -> None:
    with _lock, _conn() as c:
        c.execute("""CREATE TABLE IF NOT EXISTS items (
            id TEXT PRIMARY KEY, name TEXT NOT NULL, slot TEXT NOT NULL, model TEXT NOT NULL,
            damage REAL, armor REAL, set_id TEXT, min_level INTEGER, hides TEXT, desc TEXT DEFAULT '',
            art_brief TEXT DEFAULT '', notes TEXT DEFAULT '', status TEXT NOT NULL DEFAULT 'idea',
            sort INTEGER NOT NULL DEFAULT 0, created REAL, updated REAL)""")
        c.execute("""CREATE TABLE IF NOT EXISTS jobs (
            id INTEGER PRIMARY KEY AUTOINCREMENT, item_id TEXT, kind TEXT NOT NULL, notes TEXT DEFAULT '',
            status TEXT NOT NULL, summary TEXT DEFAULT '', cost REAL DEFAULT 0,
            created REAL, started REAL, ended REAL)""")
        # jobs still "running" when the server stopped never finished
        c.execute("UPDATE jobs SET status='failed', summary='server stopped' WHERE status IN ('queued','running')")
        if c.execute("SELECT COUNT(*) FROM items").fetchone()[0] == 0:
            _seed(c)


def _seed(c: sqlite3.Connection) -> None:
    """Empty database: take the catalog mirror, else the game's published items."""
    now = time.time()
    if CATALOG.exists():
        rows = json.loads(CATALOG.read_text(encoding="utf-8"))["items"]
    else:
        rows = []
        for i, it in enumerate(json.loads(GAME_ITEMS.read_text(encoding="utf-8"))["items"]):
            rows.append({**it, "set_id": it.get("set"), "status": "published", "sort": i * 10})
    for r in rows:
        r.setdefault("created", now)
        r.setdefault("updated", now)
        _write(c, r, insert=True)


def _write(c, item: dict, insert: bool) -> None:
    row = {k: item.get(k) for k in FIELDS}
    row["hides"] = json.dumps(row["hides"]) if row["hides"] is not None else None
    for k in ("desc", "art_brief", "notes"):
        row[k] = row[k] or ""
    if insert:
        c.execute(f"INSERT INTO items ({','.join(FIELDS)}) VALUES ({','.join('?' * len(FIELDS))})",
                  [row[k] for k in FIELDS])
    else:
        sets = ",".join(f"{k}=?" for k in FIELDS if k != "id")
        c.execute(f"UPDATE items SET {sets} WHERE id=?", [row[k] for k in FIELDS if k != "id"] + [row["id"]])


def _row(r: sqlite3.Row) -> dict:
    d = dict(r)
    d["hides"] = json.loads(d["hides"]) if d["hides"] else None
    return d


def _mirror(c) -> None:
    items = [_row(r) for r in c.execute("SELECT * FROM items ORDER BY sort, id")]
    for it in items:
        it.pop("created", None)
        it.pop("updated", None)
    CATALOG.write_text(json.dumps({"items": items}, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")


def _published_game_entries() -> dict:
    if not GAME_ITEMS.exists():
        return {}
    return {it["id"]: it for it in json.loads(GAME_ITEMS.read_text(encoding="utf-8"))["items"]}


def game_entry(item: dict) -> dict:
    """The item as data/items.json stores it."""
    src = {**item, "set": item.get("set_id")}
    out = {}
    for k in GAME_FIELDS:
        v = src.get(k)
        if v is None or v == "" or (k == "min_level" and int(v) <= 1):
            continue
        if k in ("damage", "armor"):
            v = float(v) if k == "damage" else (int(v) if float(v).is_integer() else float(v))
        out[k] = v
    return out


def files_of(item: dict) -> dict:
    m = item["model"]
    media = MEDIA / item["id"]

    def stamp(p: Path):
        return int(p.stat().st_mtime) if p.exists() else None
    return {
        "glb": stamp(MODELS / f"{m}.glb"), "icon": stamp(ICONS / f"{m}.png"),
        "concept": stamp(media / "concept.png"), "preview_game": stamp(media / "preview_game.png"),
        "preview_front": stamp(media / "preview_front.png"),
    }


def list_items() -> list:
    pub = _published_game_entries()
    with _lock, _conn() as c:
        items = [_row(r) for r in c.execute("SELECT * FROM items ORDER BY sort, id")]
    for it in items:
        it["files"] = files_of(it)
        it["in_game"] = it["id"] in pub
        it["out_of_date"] = it["in_game"] and pub[it["id"]] != game_entry(it)
    return items


def get(item_id: str) -> dict | None:
    for it in list_items():
        if it["id"] == item_id:
            return it
    return None


def _clean(data: dict, meta: dict) -> dict:
    out = {}
    if "name" in data:
        out["name"] = str(data["name"]).strip()
        if not out["name"]:
            raise ValueError("name is required")
    if "slot" in data:
        if data["slot"] not in meta["slots"]:
            raise ValueError(f"unknown slot {data['slot']}")
        out["slot"] = data["slot"]
    if "model" in data:
        if not ID_RE.match(str(data["model"])):
            raise ValueError("model id: lowercase letters, digits and _")
        out["model"] = data["model"]
    for k in ("damage", "armor"):
        if k in data:
            out[k] = None if data[k] in (None, "") else float(data[k])
    if "min_level" in data:
        out["min_level"] = None if data["min_level"] in (None, "") else int(data["min_level"])
    if "set_id" in data:
        if data["set_id"] and data["set_id"] not in meta["sets"]:
            raise ValueError(f"unknown set {data['set_id']} (sets live in game_data.gd SETS)")
        out["set_id"] = data["set_id"] or None
    if "hides" in data:
        h = data["hides"]
        out["hides"] = None if h is None else [str(x) for x in h]
    for k in ("desc", "art_brief", "notes"):
        if k in data:
            out[k] = str(data[k])
    if "status" in data:
        if data["status"] not in STATUSES:
            raise ValueError("bad status")
        out["status"] = data["status"]
    if "sort" in data:
        out["sort"] = int(data["sort"])
    return out


def create(data: dict) -> dict:
    meta = game_meta()
    item_id = str(data.get("id", "")).strip()
    if not ID_RE.match(item_id):
        raise ValueError("id: lowercase letters, digits and _ (e.g. arco_curto)")
    fields = _clean({"model": item_id, **data}, meta)
    for k in ("name", "slot"):
        if k not in fields:
            raise ValueError(f"{k} is required")
    with _lock, _conn() as c:
        if c.execute("SELECT 1 FROM items WHERE id=?", (item_id,)).fetchone():
            raise ValueError(f"{item_id} already exists")
        top = c.execute("SELECT COALESCE(MAX(sort), 0) FROM items").fetchone()[0]
        now = time.time()
        item = {"id": item_id, "status": "idea", "sort": top + 10, "created": now, "updated": now, **fields}
        _write(c, item, insert=True)
        _mirror(c)
    return get(item_id)


def update(item_id: str, data: dict) -> dict:
    meta = game_meta()
    fields = _clean(data, meta)
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM items WHERE id=?", (item_id,)).fetchone()
        if not r:
            raise KeyError(item_id)
        item = {**_row(r), **fields, "updated": time.time()}
        _write(c, item, insert=False)
        _mirror(c)
    return get(item_id)


def delete(item_id: str) -> None:
    if item_id in _published_game_entries():
        raise ValueError("it is in the game: unpublish it first")
    with _lock, _conn() as c:
        c.execute("DELETE FROM items WHERE id=?", (item_id,))
        _mirror(c)


def problems(item: dict) -> list:
    """What stops an item from going into the game."""
    meta = game_meta()
    out = []
    slot = meta["slots"].get(item["slot"])
    if not slot:
        out.append("unknown slot")
    elif item["slot"] == "weapon" and not item.get("damage"):
        out.append("a weapon needs a damage multiplier (e.g. 1.1)")
    elif not slot["jewelry"] and item["slot"] != "weapon" and not item.get("armor"):
        out.append("armor pieces need base armor")
    if not item.get("desc"):
        out.append("write a description (shown on the item card)")
    if not (MODELS / f"{item['model']}.glb").exists():
        out.append(f"no 3D model yet (assets/models/items/{item['model']}.glb)")
    if not (ICONS / f"{item['model']}.png").exists():
        out.append(f"no inventory icon yet (assets/icons/items/{item['model']}.png)")
    return out


def _write_game_items(ids: set) -> None:
    items = [it for it in list_items() if it["id"] in ids]
    entries = [game_entry(it) for it in items]
    text = json.dumps({"version": 1, "items": entries}, ensure_ascii=False, indent=1) + "\n"
    GAME_ITEMS.write_text(text, encoding="utf-8", newline="\n")
    if SERVER_ITEMS.parent.exists():
        SERVER_ITEMS.write_text(text, encoding="utf-8", newline="\n")


def publish(item_id: str) -> dict:
    item = get(item_id)
    if not item:
        raise KeyError(item_id)
    bad = problems(item)
    if bad:
        raise ValueError("; ".join(bad))
    with _lock:
        ids = set(_published_game_entries()) | {item_id}
        update(item_id, {"status": "published"})
        _write_game_items(ids)
    return get(item_id)


def unpublish(item_id: str) -> dict:
    with _lock:
        ids = set(_published_game_entries()) - {item_id}
        _write_game_items(ids)
        update(item_id, {"status": "modeled"})
    return get(item_id)


# ------------------------------------------------------------------ jobs

def job_add(item_id, kind: str, notes: str = "") -> int:
    with _lock, _conn() as c:
        cur = c.execute("INSERT INTO jobs (item_id, kind, notes, status, created) VALUES (?,?,?,?,?)",
                        (item_id, kind, notes, "queued", time.time()))
        return cur.lastrowid


def job_set(job_id: int, **fields) -> None:
    with _lock, _conn() as c:
        sets = ",".join(f"{k}=?" for k in fields)
        c.execute(f"UPDATE jobs SET {sets} WHERE id=?", list(fields.values()) + [job_id])


def job_get(job_id: int) -> dict | None:
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM jobs WHERE id=?", (job_id,)).fetchone()
    return dict(r) if r else None


def jobs(item_id=None, limit: int = 30) -> list:
    with _lock, _conn() as c:
        if item_id:
            rows = c.execute("SELECT * FROM jobs WHERE item_id=? ORDER BY id DESC LIMIT ?", (item_id, limit))
        else:
            rows = c.execute("SELECT * FROM jobs ORDER BY id DESC LIMIT ?", (limit,))
        return [dict(r) for r in rows]


def next_queued() -> dict | None:
    with _lock, _conn() as c:
        r = c.execute("SELECT * FROM jobs WHERE status='queued' ORDER BY id LIMIT 1").fetchone()
    return dict(r) if r else None
