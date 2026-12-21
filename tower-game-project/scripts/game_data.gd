extends RefCounted
## Static game data: monster definitions, loot tables and item generation.
## Everything is data-driven so new monsters/items can be added without new code.

## Monsters. Their numbers come from their LEVEL (see BALANCE.md), these are only multipliers:
##   hp_mult / dmg_mult / xp_mult: x the level formulas below
##   rank: normal | elite (floor guardian) | boss  -> XP multiplier and loot table
##   loot: which LOOT_TABLES entry they roll ("swarm" monsters come in big groups and drop less)
##   model: res://assets/models/monsters/<model>.glb (art/scripts/creatures.py); none = placeholder shapes
##   height: where the health bar floats (x size)
##   blood: color of the blood / hemolymph on hits (default dark red); insect: crunchy hit sound
## Fauna of the Brazilian Amazon, one map per floor (see BALANCE.md and the design doc).
## Venom only where the real animal has it: never on the sucuri, piranha, jacaré or onça.
##
## Monsters are data: data/monsters.json, edited in the Tower Studio (Monsters tab of the admin,
## http://localhost:7780/admin/) and exported into the build. The server ships a copy
## (server/src/main/resources/monsters.json) and keeps the studio's edits in MySQL. Fields besides the
## ones above: behavior (the AI preset: melee, pouncer, scorpion, ambusher, eel, constrictor, croc,
## stalker, boss), speed, attack_range, attack_cooldown, aggro_range, size, windup {melee, pounce},
## pounce_range [min, max], turn, leash, reveal, camouflage, counter, alarm, water, flying, shape,
## bands, on_hit / sting_effects {poison|bleed: {dps, time, stack}, slow: {mult, time}, stun: {time}},
## drops: [{item: <ITEM_BASES id>, chance: 0..1, rarity: ""|common|magic|rare|unique}] (named drops,
## on top of the loot table).
const MONSTERS_JSON := "res://data/monsters.json"
static var ENEMIES: Dictionary = _load_monsters()


static func _load_monsters() -> Dictionary:
	var out := {}
	var res: JSON = load(MONSTERS_JSON)
	for entry in res.data["monsters"]:
		var d: Dictionary = entry.duplicate(true)
		var id: String = d["id"]
		d.erase("id")
		out[id] = monster_def_from_json(d)
	return out


## A monster definition as JSON (data/monsters.json, or sent by the server) -> the game's form (Colors).
static func monster_def_from_json(d: Dictionary) -> Dictionary:
	for k in ["color", "blood"]:
		if d.get(k) is String:
			d[k] = Color.html(d[k])
	if d.get("bands") is Array:
		var bands: Array = []
		for c in d["bands"]:
			bands.append(Color.html(c) if c is String else c)
		d["bands"] = bands
	return d


## Online: a monster made or changed in the studio after this build. The server sends its definition
## with the floor (it uses one of the models the build already has), and it wins over the build's.
static func learn_monster(id: String, d: Dictionary) -> void:
	ENEMIES[id] = monster_def_from_json(d.duplicate(true))


# ------------------------------------------------------------------ balance (see BALANCE.md)

## XP multiplier per rank (champions get x3 in enemy.gd).
const RANK_XP := {"normal": 1.0, "elite": 6.0, "boss": 12.0}
const MAX_LEVEL := 100
## Mu Online style attributes: points to spend on every level up.
const STATS := {
	"str": {"name": "Força", "desc": "+2% damage per point"},
	"agi": {"name": "Agilidade", "desc": "+0.5% attack speed and +0.2 defense per point"},
	"vit": {"name": "Vitalidade", "desc": "+3 life per point"},
}
const BASE_STATS := {"str": 20, "agi": 20, "vit": 20}
const POINTS_PER_LEVEL := 5
const BASE_CRIT := 0.05
const MAX_REDUCTION := 0.85


## Total XP needed to reach `level` (Mu-like cubic curve: early levels fast, then slower).
static func xp_total(level: int) -> int:
	return 10 * (level + 8) * (level - 1) * (level - 1)


## XP needed to go from `level` to the next one.
static func xp_to_next(level: int) -> int:
	return xp_total(level + 1) - xp_total(level)


static func monster_hp(level: int) -> float:
	return 25.0 + 12.0 * level + 1.2 * level * level


static func monster_damage(level: int) -> float:
	return 4.0 + 2.2 * level


static func monster_xp(level: int) -> float:
	return (level + 25.0) * level / 3.0


## Diablo 2 style: monsters far below your level give less XP (-19% per level past 5, min 5%).
static func xp_level_factor(player_level: int, monster_level: int) -> float:
	var diff := player_level - monster_level
	if diff <= 5:
		return 1.0
	return maxf(0.05, 1.0 - 0.19 * (diff - 5))


## A monster definition at the given level (hp, damage and xp filled in).
static func monster(type: String, level: int) -> Dictionary:
	var d: Dictionary = ENEMIES[type].duplicate()
	d["type"] = type
	d["level"] = level
	d["hp"] = monster_hp(level) * d.get("hp_mult", 1.0)
	d["damage"] = monster_damage(level) * d.get("dmg_mult", 1.0)
	d["xp"] = maxi(1, roundi(monster_xp(level) * d.get("xp_mult", 1.0) * RANK_XP[d.get("rank", "normal")]))
	return d


static func hero_max_hp(level: int, vit: int) -> float:
	return 40.0 + 3.0 * vit + 3.0 * (level - 1)


static func strength_mult(strength: int) -> float:
	return 1.0 + 0.02 * strength


static func agility_speed(agility: int) -> float:
	return 0.005 * agility


static func agility_defense(agility: int) -> float:
	return agility / 5.0


## Share of a hit blocked by defense. Higher level attackers pierce more of it.
static func defense_reduction(defense: float, attacker_level: int) -> float:
	if defense <= 0.0:
		return 0.0
	return minf(MAX_REDUCTION, defense / (defense + 20.0 + 4.0 * attacker_level))


## Champion monsters (like Diablo's blue/gold elites): 2.5x life, 3x XP, extra loot,
## a glowing aura and one modifier.
const CHAMPION_CHANCE := 0.15
const CHAMPIONS := {
	"veloz": {"name": "Veloz", "desc": "fast", "color": Color(0.3, 0.8, 1.0)},
	"forte": {"name": "Forte", "desc": "hits harder", "color": Color(1.0, 0.25, 0.15)},
	"pedra": {"name": "Pele de Pedra", "desc": "takes half damage", "color": Color(0.75, 0.7, 0.6)},
	"vampirico": {"name": "Vampírico", "desc": "heals by hitting you", "color": Color(0.7, 0.1, 0.4)},
	"ardente": {"name": "Ardente", "desc": "burns the ground when it dies", "color": Color(1.0, 0.55, 0.1)},
}


## Altars (Diablo 1 shrines): one per maze floor. Each NAME always has the same
## effect, so players learn them over time and share the knowledge (like Druaga secrets).
const ALTARS := {
	"sussurrante": {"name": "Altar Sussurrante", "color": Color(0.6, 0.3, 1.0),
		"msg": "Whispers fill your head... +50% damage on this floor."},
	"lua": {"name": "Altar da Lua", "color": Color(0.6, 0.8, 1.0),
		"msg": "Pale moonlight follows you. Your light reaches further on this floor."},
	"ossos": {"name": "Altar de Ossos", "color": Color(0.9, 0.88, 0.8),
		"msg": "The bones rattle... your wounds close, and you find potions among them."},
	"encharcado": {"name": "Altar Encharcado", "color": Color(0.2, 0.75, 0.7),
		"msg": "Black river water washes over your blade. It is whole again."},
	"sangue": {"name": "Altar de Sangue", "color": Color(0.85, 0.05, 0.05),
		"msg": "The altar drinks your blood... gold glitters twice as bright on this floor."},
	"esquecido": {"name": "Altar Esquecido", "color": Color(0.5, 0.5, 0.45),
		"msg": "Something was sleeping under the altar..."},
}


## Items keep their plain base name ("Foice"); the rarity is told by colour alone (Diablo style):
## common white, magic blue, rare yellow, unique orange-brown.
const RARITY_COLORS := {
	"common": Color(0.9, 0.9, 0.9),
	"magic": Color(0.35, 0.55, 1.0),
	"rare": Color(1.0, 0.85, 0.25),
	"unique": Color(0.92, 0.5, 0.18),
}
const RARITY_NAMES := {"common": "Common", "magic": "Magic", "rare": "Rare", "unique": "Unique"}
## Loot is data: data/loot.json (= server/src/main/resources/loot.json), edited in the Tower Studio's
## Loot tab; online the server sends its version (learn_loot). Holds the rarity chances per item drop
## (before magic find, which multiplies all three), the gold per pile, the loot tables, the champion
## extras, the jewel weights and the precious-jewel odds, and the upgrade table. See BALANCE.md.
const LOOT_JSON := "res://data/loot.json"
static var LOOT: Dictionary = _load_loot()
static var LOOT_TABLES: Dictionary = LOOT["tables"]


static func _load_loot() -> Dictionary:
	var res: JSON = load(LOOT_JSON)
	return _int_fields(res.data.duplicate(true))


## JSON numbers are floats: the counts become ints again.
static func _int_fields(d: Dictionary) -> Dictionary:
	for t in d.get("tables", {}).values():
		t["rolls"] = int(t.get("rolls", 1))
		if t.has("ilvl_bonus"):
			t["ilvl_bonus"] = int(t["ilvl_bonus"])
	for j in d.get("jewels", {}).values():
		if j.has("min_level"):
			j["min_level"] = int(j["min_level"])
	for u in d.get("upgrades", []):
		u["from"] = int(u["from"])
	var c: Dictionary = d.get("champion", {})
	for k in ["times", "level_bonus"]:
		if c.has(k):
			c[k] = int(c[k])
	return d


## Online: the server's loot rules (changed in the studio since this build), so the upgrade chances
## the game shows are the ones the server uses. (The server rolls the loot.)
static func learn_loot(d) -> void:
	if d is Dictionary and d.has("tables"):
		LOOT = _int_fields(d.duplicate(true))
		LOOT_TABLES = LOOT["tables"]
## Weapon damage and armor bonus per rarity.
const RARITY_DAMAGE := {"common": 1.0, "magic": 1.1, "rare": 1.2, "unique": 1.35}
const RARITY_ARMOR := {"common": 0.0, "magic": 1.0, "rare": 2.0, "unique": 3.5}

## Equipment slots (Mu Online style: everything you wear shows on the character).
##   socket: where the item's model attaches on the character (see art/scripts/rig_hero.py)
##   hides:  body parts hidden while something is worn there (a helmet replaces the hood)
##   socket ""  = body gear: the model's pieces are named gear_<bone> and each hangs on that bone
##                (art/scripts/body_gear.py, scripts/character_rig.gd)
##   ui:     where the slot sits around the hero in the inventory (fraction of the doll box);
##           free spot for a future offhand/shield: (0.2, 0.0)
##   armor:  multiplier of the armor formula for this slot (body armor protects most)
##   chance: share of random item drops of this slot
## To add a slot (shield, belt...): add it here, add a socket in the rig if it
## needs one, and give some ITEM_BASES that slot. Everything else follows automatically.
const SLOTS := {
	"weapon": {"name": "Weapon", "socket": "socket_hand_R", "hides": [], "ui": Vector2(0.0, 0.3), "chance": 0.34},
	"helmet": {"name": "Helmet", "socket": "socket_head", "hides": ["Hood"], "ui": Vector2(0.5, 0.0), "armor": 1.0, "chance": 0.12},
	"armor": {"name": "Armor", "socket": "", "hides": ["Sleeves"], "ui": Vector2(1.0, 0.3), "armor": 1.2, "chance": 0.12},
	"gloves": {"name": "Gloves", "socket": "", "hides": ["Hands"], "ui": Vector2(0.0, 0.62), "armor": 0.4, "chance": 0.1},
	"pants": {"name": "Pants", "socket": "", "hides": [], "ui": Vector2(1.0, 0.62), "armor": 0.6, "chance": 0.1},
	"boots": {"name": "Boots", "socket": "", "hides": ["Feet"], "ui": Vector2(1.0, 0.94), "armor": 0.45, "chance": 0.1},
	"amulet": {"name": "Amulet", "socket": "", "hides": [], "ui": Vector2(0.8, 0.0), "jewelry": true, "chance": 0.06},
	"ring": {"name": "Ring", "socket": "", "hides": [], "ui": Vector2(0.0, 0.94), "jewelry": true, "chance": 0.06},
}

## Item bases: what can drop or be sold.
##   model: res://assets/models/items/<model>.glb (built by art/scripts/build_items.py)
##   damage: weapon damage multiplier; armor: helmet base armor
##   min_level: only drops from monsters of this level up; hides: overrides the slot's "hides"
## To add an item: use the Tower Studio's Items tab (or model it in build_items.py, export it with
## make_models.py and add an entry to data/items.json).
const ITEMS_JSON := "res://data/items.json"
## Item bases are data: data/items.json (made in the Tower Studio's Items tab, see server/README.md).
## Each entry: id, slot, name, model, damage (weapons) or armor, optional set, min_level, hides, desc,
## retired (still known, players may hold one, but no longer dropped or sold).
static var ITEM_BASES: Dictionary = _load_item_bases()


static func _load_item_bases() -> Dictionary:
	var out := {}
	var res: JSON = load(ITEMS_JSON)
	for entry in res.data["items"]:
		var b: Dictionary = entry.duplicate()
		var id: String = b["id"]
		b.erase("id")
		if b.has("min_level"):
			b["min_level"] = int(b["min_level"])
		out[id] = b
	return out


## Online: an item made or changed in the studio after this build (sent at login, with the character
## and with every floor). Its model may be newer than the build: then it shows without one.
static func learn_items(items) -> void:
	if not items is Dictionary:
		return
	for id in items:
		var b: Dictionary = items[id].duplicate(true)
		if b.has("min_level"):
			b["min_level"] = int(b["min_level"])
		ITEM_BASES[id] = b


static func is_jewelry(item: Dictionary) -> bool:
	return SLOTS.get(item_slot(item), {}).get("jewelry", false)


## Jewels only drop from monsters, so they keep their value: later they will be the main
## currency of the global market. Two families:
##   upgrade (Mu Online Bless/Soul): the blacksmith uses them for +1..+15 (upgrade_rule)
##   craft (Path of Exile orbs + Mu's Jewel of Life): used on an item from the inventory (craft())
## How often each drops ("weight") and the monster level needed ("min_level"): LOOT["jewels"].
const JEWELS := {
	"lapis": {"name": "Lapis of Dawn", "short": "Lapis", "color": Color(0.25, 0.45, 1.0), "kind": "upgrade",
		"desc": "Upgrades an item from +0 to +6 at Arumã (always works)."},
	"carnelian": {"name": "Carnelian of Fate", "short": "Carnelian", "color": Color(1.0, 0.35, 0.1), "kind": "upgrade",
		"desc": "Upgrades +6 to +9 at Arumã (50%; a failure drops a level)."},
	"obsidian": {"name": "Obsidian of the Abyss", "short": "Obsidian", "color": Color(0.6, 0.2, 1.0), "kind": "upgrade",
		"desc": "Upgrades +9 to +15 at Arumã (40%..15%; a failure destroys the item)."},
	"jade": {"name": "Jade of Awakening", "short": "Jade", "color": Color(0.2, 0.9, 0.45), "kind": "craft",
		"desc": "Adds an affix: plain becomes magic, magic up to 2, rare up to 4."},
	"amber": {"name": "Amber of Change", "short": "Amber", "color": Color(1.0, 0.6, 0.1), "kind": "craft",
		"desc": "Rerolls every affix of a magic or rare item (same number)."},
	"pearl": {"name": "Pearl of the River", "short": "Pearl", "color": Color(0.85, 0.9, 1.0), "kind": "craft",
		"desc": "Rerolls the values of an item's affixes."},
	"emerald": {"name": "Emerald of Ascension", "short": "Emerald", "color": Color(0.1, 1.0, 0.75), "kind": "craft",
		"desc": "Turns a magic item rare and adds an affix."},
	"garnet": {"name": "Garnet of Life", "short": "Garnet", "color": Color(1.0, 0.15, 0.3), "kind": "craft",
		"desc": "Strengthens one affix by a step (3 times per item)."},
}
const MAX_LIFE_JEWELS := 3
const MAX_AFFIXES := {"magic": 2, "rare": 4, "unique": 5}
const MAX_PREFIXES := {"magic": 1, "rare": 2, "unique": 2}
const MAX_SUFFIXES := {"magic": 1, "rare": 3, "unique": 3}


## {jewel id: 0} for every jewel (empty purse).
static func jewel_dict() -> Dictionary:
	var d := {}
	for id in JEWELS:
		d[id] = 0
	return d


## "Lapis 3 · Jade 2" (only the jewels you have; `kind` "upgrade"/"craft" filters; "none" if empty).
static func jewel_summary(d: Dictionary, kind := "") -> String:
	var parts: Array = []
	for id in JEWELS:
		if int(d.get(id, 0)) > 0 and (kind == "" or JEWELS[id]["kind"] == kind):
			parts.append("%s %d" % [JEWELS[id]["short"], int(d[id])])
	return "none" if parts.is_empty() else "  ·  ".join(parts)


static func jewels_of(kind: String) -> Array:
	return JEWELS.keys().filter(func(id): return JEWELS[id]["kind"] == kind)
const MAX_PLUS := 15
const MAX_DURABILITY := {"common": 40.0, "magic": 50.0, "rare": 60.0, "unique": 80.0}
const RARITY_VALUE := {"common": 1.0, "magic": 1.6, "rare": 2.8, "unique": 4.5}


## Random item affixes (Diablo-style). Prefixes go after the item name ("Facão Cruel"),
## suffixes at the end ("... da Sanguessuga"). Values grow with the item level:
## [min, max] at item level 1, plus "per_floor" for every 2 item levels.
const AFFIXES := {
	# prefixes
	"dmg_pct": {"kind": "prefix", "name": "Cruel", "text": "+%d%% damage", "min": 10, "max": 25, "per_floor": 4},
	"crit": {"kind": "prefix", "name": "Certeiro", "text": "+%d%% critical chance", "min": 3, "max": 7, "per_floor": 1},
	"life": {"kind": "prefix", "name": "Robusto", "text": "+%d life", "min": 10, "max": 20, "per_floor": 5},
	"light": {"kind": "prefix", "name": "Luminoso", "text": "+%d light radius", "min": 1, "max": 3, "per_floor": 0},
	# suffixes
	"leech": {"kind": "suffix", "name": "da Sanguessuga", "text": "%d%% of damage heals you", "min": 2, "max": 5, "per_floor": 1},
	"speed": {"kind": "suffix", "name": "do Beija-flor", "text": "+%d%% attack speed", "min": 8, "max": 18, "per_floor": 2},
	"gold": {"kind": "suffix", "name": "do Garimpeiro", "text": "+%d%% gold found", "min": 20, "max": 50, "per_floor": 10},
	"mf": {"kind": "suffix", "name": "da Fortuna", "text": "+%d%% better items found", "min": 10, "max": 25, "per_floor": 5},
	"thorns": {"kind": "suffix", "name": "do Ouriço", "text": "attackers take %d damage", "min": 3, "max": 7, "per_floor": 2},
	"regen": {"kind": "suffix", "name": "da Mata Viva", "text": "+%d life per second", "min": 1, "max": 2, "per_floor": 1},
}


static func make_weapon(wname: String, dmg: float, rarity: String, affixes: Array = [], base := "facao") -> Dictionary:
	var dur: float = MAX_DURABILITY[rarity]
	return {"base": base, "slot": "weapon", "name": wname, "damage": snappedf(dmg, 0.1), "rarity": rarity,
		"plus": 0, "durability": dur, "max_durability": dur, "affixes": affixes}


static func make_armor(base: String, aname: String, armor: float, rarity: String, affixes: Array = []) -> Dictionary:
	var dur: float = MAX_DURABILITY[rarity]
	return {"base": base, "slot": ITEM_BASES[base]["slot"], "name": aname, "armor": snappedf(armor, 0.1),
		"rarity": rarity, "plus": 0, "durability": dur, "max_durability": dur, "affixes": affixes}


static func item_slot(item: Dictionary) -> String:
	return item.get("slot", "weapon")


## Model id of an item ("" when it has none): res://assets/models/items/<id>.glb
static func item_model(item: Dictionary) -> String:
	return ITEM_BASES.get(item.get("base", ""), {}).get("model", "")


## Inventory icon (rendered in Blender next to the model, see art/scripts/icons.py).
static func item_icon(item: Dictionary) -> Texture2D:
	var path := "res://assets/icons/items/%s.png" % item_model(item)
	return load(path) if ResourceLoader.exists(path) else null


## One line describing the item kind: "Weapon · Espada · 14 damage".
## "Rare Weapon · 44 damage", "Magic Ring": rarity, slot and the main stat.
static func item_kind_line(item: Dictionary) -> String:
	var kind := "%s %s" % [RARITY_NAMES.get(item.get("rarity", "common"), ""), SLOTS[item_slot(item)]["name"]]
	if is_jewelry(item):
		return kind
	var stat := "%d damage" % int(weapon_damage(item)) if item_slot(item) == "weapon" else "%d armor" % int(armor_value(item))
	return "%s · %s" % [kind, stat]


## Body parts hidden while this item is worn.
static func item_hides(item: Dictionary) -> Array:
	var base: Dictionary = ITEM_BASES.get(item.get("base", ""), {})
	return base.get("hides", SLOTS[item_slot(item)]["hides"])


## Mu Online style look of upgraded gear (weapon and armor pieces, character_rig.gd):
## 0 plain, 1 at +7 brighter, 2 at +11 shiny and reflective with a soft rim of light,
## 3 at +15 very bright, strong rim and sparkles.
static func glow_tier(plus: int) -> int:
	if plus >= 15:
		return 3
	if plus >= 11:
		return 2
	if plus >= 7:
		return 1
	return 0


## Armor sets: the same family on all five pieces. With every piece at +11 the hero gets a
## small aura, at +15 a huge one (the weapon doesn't count). Mu Online's set glow.
const SETS := {
	"couro": {"name": "Couro", "color": Color(1.0, 0.62, 0.25)},
	"bronze": {"name": "Bronze", "color": Color(0.85, 0.5, 0.2)},
	"escamas": {"name": "Escamas", "color": Color(0.35, 0.9, 0.4)},
	"ferro": {"name": "Ferro", "color": Color(0.78, 0.8, 0.84)},  # the Metal set: gray
}
const SET_SLOTS := ["helmet", "armor", "gloves", "pants", "boots"]
const AURA_SMALL_PLUS := 11
const AURA_BIG_PLUS := 15


static func item_set(item: Dictionary) -> String:
	return ITEM_BASES.get(item.get("base", ""), {}).get("set", "")


## {"set": id or "", "tier": 0 none / 1 small / 2 huge, "pieces": worn pieces of the most-worn set}
static func set_aura(equipment: Dictionary) -> Dictionary:
	var counts := {}
	for slot in SET_SLOTS:
		var id := item_set(equipment.get(slot, {}))
		if id != "":
			counts[id] = counts.get(id, 0) + 1
	var best := ""
	for id in counts:
		if best == "" or counts[id] > counts[best]:
			best = id
	var out := {"set": best, "tier": 0, "pieces": counts.get(best, 0)}
	if out["pieces"] < SET_SLOTS.size():
		return out
	var low := 999
	for slot in SET_SLOTS:
		low = mini(low, int(equipment[slot].get("plus", 0)))
	out["tier"] = 2 if low >= AURA_BIG_PLUS else (1 if low >= AURA_SMALL_PLUS else 0)
	return out


## Weapons and armor pieces can be upgraded with jewels; amulets and rings can't.
static func can_upgrade(item: Dictionary) -> bool:
	return not item.is_empty() and not is_jewelry(item)


static func bases_for(slot: String, ilvl: int) -> Array:
	var out: Array = []
	for id in ITEM_BASES:
		var b: Dictionary = ITEM_BASES[id]
		if b["slot"] == slot and ilvl >= b.get("min_level", 1) and not b.get("retired", false):
			out.append(id)
	return out


## Old saves have weapons without a base: guess it from the name.
static func guess_base(item: Dictionary) -> String:
	var item_name: String = item.get("name", "")
	for id in ITEM_BASES:
		if ITEM_BASES[id]["slot"] == item_slot(item) and item_name.begins_with(ITEM_BASES[id]["name"]):
			return id
	return "facao" if item_slot(item) == "weapon" else "capuz"


static func roll_affix(id: String, ilvl: int, rng: RandomNumberGenerator) -> Dictionary:
	var a: Dictionary = AFFIXES[id]
	var grow: int = a["per_floor"] * maxi(0, ilvl - 1) / 2
	return {"id": id, "value": rng.randi_range(a["min"] + grow, a["max"] + grow)}


static func _pick_affixes(kind: String, count: int, rng: RandomNumberGenerator) -> Array:
	var pool: Array = []
	for id in AFFIXES:
		if AFFIXES[id]["kind"] == kind:
			pool.append(id)
	var out: Array = []
	for i in mini(count, pool.size()):
		out.append(pool.pop_at(rng.randi() % pool.size()))
	return out


## Sum of one affix stat on an item (0 if absent).
static func affix_value(w: Dictionary, id: String) -> int:
	var total := 0
	for a in w.get("affixes", []):
		if a["id"] == id:
			total += int(a["value"])
	return total


## Human-readable affix lines, e.g. ["+18% damage", "3% of damage heals you"].
static func affix_lines(w: Dictionary) -> Array:
	var out: Array = []
	for a in w.get("affixes", []):
		out.append(AFFIXES[a["id"]]["text"] % int(a["value"]))
	return out


## Rough "how good is it" number used to decide auto-equip (compare items of the same slot).
static func item_power(item: Dictionary) -> float:
	if item.is_empty():
		return 0.0
	if item_slot(item) == "weapon":
		return weapon_power(item)
	if is_jewelry(item):
		var total := 0.0
		for a in item.get("affixes", []):
			total += 3.0 + float(a["value"]) * 0.2
		return total
	return armor_value(item) * (1.0 + 0.15 * item.get("affixes", []).size())


static func weapon_power(w: Dictionary) -> float:
	var p := weapon_damage(w)
	p *= 1.0 + affix_value(w, "dmg_pct") / 100.0
	p *= 1.0 + affix_value(w, "speed") / 100.0
	p *= 1.0 + affix_value(w, "crit") / 100.0
	return p


static func starter_weapon() -> Dictionary:
	var w := make_weapon(ITEM_BASES["facao"]["name"], 6.0, "common")
	w["starter"] = true
	return w


## What the starter was called before items kept plain names (old saves).
const LEGACY_STARTER_NAME := "Facão Enferrujado"


## The free rusty facão everyone starts with (not worth keeping in a corpse or the vault).
## Marked with "starter": every common Facão has the same plain name.
static func is_starter(item: Dictionary) -> bool:
	return item.get("starter", false) and int(item.get("plus", 0)) == 0 and item.get("affixes", []).is_empty()


## Any random item of item level `ilvl` (= the level of the monster that dropped it).
static func random_item(ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	var r := rng.randf()
	var slot := "weapon"
	for s in SLOTS:
		r -= SLOTS[s].get("chance", 0.0)
		if r < 0.0:
			slot = s
			break
	if slot == "weapon" or bases_for(slot, ilvl).is_empty():
		return random_weapon(ilvl, rng, magic_find)
	return random_armor(slot, ilvl, rng, magic_find)


## Rolls rarity, affixes and name. Magic: 1-2 affixes (named after them).
## Rare: 3-4 affixes and a rare name. `magic_find` (percent) raises magic/rare chances.
static func _roll_quality(slot: String, base_name: String, ilvl: int, rng: RandomNumberGenerator, magic_find: float, forced := "") -> Dictionary:
	var roll := rng.randf()
	var mf := 1.0 + magic_find / 100.0
	var rar: Dictionary = LOOT["rarity"]
	var u: float = rar["unique"] * mf
	var r: float = u + rar["rare"] * mf
	match forced:  # a named drop with a set rarity (monster "drops")
		"unique": roll = 0.0
		"rare": roll = u
		"magic": roll = r
		"common": roll = 2.0
	if SLOTS[slot].get("jewelry", false) and roll >= r:
		roll = r + 0.001  # jewelry is never plain: at least magic
	var rarity := "common"
	var ids: Array = []
	if roll < u:
		rarity = "unique"
		ids = _pick_affixes("prefix", 2, rng)
		ids.append_array(_pick_affixes("suffix", 3, rng))
	elif roll < r:
		rarity = "rare"
		var n_pre := rng.randi_range(1, 2)
		ids = _pick_affixes("prefix", n_pre, rng)
		ids.append_array(_pick_affixes("suffix", rng.randi_range(3, 4) - n_pre, rng))
	elif roll < r + rar["magic"] * mf:
		rarity = "magic"
		var r2 := rng.randf()
		var pre: Array = _pick_affixes("prefix", 1, rng) if r2 < 0.7 else []
		var suf: Array = _pick_affixes("suffix", 1, rng) if (r2 > 0.4 or pre.is_empty()) else []
		ids = pre + suf
	var affixes: Array = []
	for id in ids:
		affixes.append(roll_affix(id, ilvl, rng))
	return {"rarity": rarity, "name": base_name, "affixes": affixes}


## Weapon damage = (5 + 1.6 x item level + 0..2) x base multiplier x rarity (magic +10%, rare +20%).
static func random_weapon(ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0, base := "", rarity := "") -> Dictionary:
	if base == "":
		var bases := bases_for("weapon", ilvl)
		base = bases[rng.randi() % bases.size()]
	var q := _roll_quality("weapon", ITEM_BASES[base]["name"], ilvl, rng, magic_find, rarity)
	var dmg: float = (5.0 + 1.6 * ilvl + rng.randf_range(0.0, 2.0)) * ITEM_BASES[base]["damage"]
	dmg *= RARITY_DAMAGE[q["rarity"]]
	var w := make_weapon(q["name"], dmg, q["rarity"], q["affixes"], base)
	w["ilvl"] = ilvl
	return w


## Armor = (base armor + 1.2 x item level + 0..1.5 (+1 magic, +2 rare)) x the slot's multiplier
## (body armor 1.2, helmet 1, pants 0.6, boots 0.45, gloves 0.4). Jewelry has none.
static func random_armor(slot: String, ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0, base := "", rarity := "") -> Dictionary:
	if base == "":
		var bases := bases_for(slot, ilvl)
		if bases.is_empty():  # nothing of this slot drops this low (the sets' drop levels): a weapon
			return random_weapon(ilvl, rng, magic_find)
		base = bases[rng.randi() % bases.size()]
	var q := _roll_quality(slot, ITEM_BASES[base]["name"], ilvl, rng, magic_find, rarity)
	var armor := 0.0
	if not SLOTS[slot].get("jewelry", false):
		# MU style: each piece has its own defense (the sets' tables in BALANCE.md), + the rarity bonus;
		# it doesn't grow with the item level (upgrades and better sets do that)
		armor = float(ITEM_BASES[base]["armor"]) + RARITY_ARMOR[q["rarity"]]
	var item := make_armor(base, q["name"], armor, q["rarity"], q["affixes"])
	item["ilvl"] = ilvl
	return item


## Armor of one item, halved when broken. Each upgrade level adds its step's share of the armor it has
## so far plus a flat amount (LOOT["upgrades"] "armor_pct" / "armor_flat": Lapis +3, Carnelian +5% +3,
## Obsidian +10% +5), so the % grows on what earlier levels gave. Pieces without armor get nothing.
static func armor_value(item: Dictionary) -> float:
	var a: float = upgraded_armor(float(item.get("armor", 0.0)), int(item.get("plus", 0)))
	if item.get("durability", 1.0) <= 0.0:
		a *= 0.5
	return a


## Effective damage, halved when the weapon is broken. Upgrades work like armor's, with the steps'
## "damage_pct" / "damage_flat" (Lapis +3, Carnelian +5% +3, Obsidian +10% +5).
static func weapon_damage(w: Dictionary) -> float:
	var d: float = upgraded_damage(float(w["damage"]), int(w.get("plus", 0)))
	if w.get("durability", 1.0) <= 0.0:
		d *= 0.5
	return d


static func item_label(item: Dictionary) -> String:
	if item_slot(item) == "weapon":
		return weapon_label(item)
	var plus: String = " +%d" % item["plus"] if item["plus"] > 0 else ""
	if is_jewelry(item):
		return "%s%s" % [item["name"], plus]
	return "%s%s [armor %d]" % [item["name"], plus, int(armor_value(item))]


static func weapon_label(w: Dictionary) -> String:
	var plus: String = " +%d" % w["plus"] if w["plus"] > 0 else ""
	var broken: String = " [BROKEN]" if w.get("durability", 1.0) <= 0.0 else ""
	return "%s%s (%d)%s" % [w["name"], plus, int(weapon_damage(w)), broken]


## Gold the merchant pays for an item. Buying from him costs 3x this.
static func item_value(w: Dictionary) -> int:
	var affix_bonus: float = 1.0 + 0.2 * w.get("affixes", []).size()
	var power: float = w.get("damage", 0.0) * 2.0 + w.get("armor", 0.0) * 3.0
	if is_jewelry(w):
		power = 12.0  # paid for its affixes
	return int(power * (1.0 + 0.5 * w["plus"]) * RARITY_VALUE[w["rarity"]] * affix_bonus)


## Upgrade table (LOOT["upgrades"]), Mu Online style; as shipped:
##   +0..+5  -> +1 with Lapis of Dawn        100% success
##   +6..+8  -> +1 with Carnelian of Fate     50%, failure drops one level
##   +9..+14 -> +1 with Obsidian of the Abyss 40%..15%, failure DESTROYS the weapon
## Each rule covers its "from" up to the next one; chance + step x (plus - from).
static func upgraded_armor(base: float, plus: int) -> float:
	return _upgraded(base, plus, "armor")


static func upgraded_damage(base: float, plus: int) -> float:
	return _upgraded(base, plus, "damage")


## Each level: + its step's "<kind>_pct" of what the item has so far, then + "<kind>_flat".
static func _upgraded(base: float, plus: int, kind: String) -> float:
	if base <= 0.0:
		return 0.0
	var a := base
	for level in range(plus):
		var rule: Dictionary = {}
		for u in LOOT["upgrades"]:
			if level >= int(u["from"]):
				rule = u
		a = a * (1.0 + float(rule.get(kind + "_pct", 0.0))) + float(rule.get(kind + "_flat", 0.0))
	return a


static func upgrade_rule(plus: int) -> Dictionary:
	if plus >= MAX_PLUS:
		return {}
	var rule: Dictionary = {}
	for u in LOOT["upgrades"]:
		if plus >= int(u["from"]):
			rule = u
	if rule.is_empty():
		return {}
	return {"jewel": rule["jewel"], "chance": float(rule["chance"]) + float(rule.get("step", 0.0)) * (plus - int(rule["from"])),
		"fail": rule["fail"]}


## Jewels by monster level, weighted by LOOT["jewels"] "weight" among those whose "min_level" is met.
## Bosses and elites (precious) of level LOOT["precious_min_level"]+ drop the precious ones:
## LOOT["precious_jewels"] (Lapis 45%...). Below that level they use the normal list too.
static func roll_jewel(level: int, rng: RandomNumberGenerator, is_boss := false) -> String:
	if is_boss and level >= int(LOOT.get("precious_min_level", 1)):
		var r := rng.randf()
		var edge := 0.0
		var last := ""
		for id in LOOT["precious_jewels"]:
			edge += float(LOOT["precious_jewels"][id])
			last = id
			if r < edge:
				return id
		return last
	var jw: Dictionary = LOOT["jewels"]
	var total := 0.0
	for id in jw:
		if level >= jw[id].get("min_level", 1):
			total += jw[id]["weight"]
	var pick := rng.randf() * total
	for id in jw:
		if level >= jw[id].get("min_level", 1):
			pick -= jw[id]["weight"]
			if pick < 0.0:
				return id
	return "lapis"


# ------------------------------------------------------------------ crafting jewels

static func _affix_ids(item: Dictionary, kind: String) -> Array:
	return item.get("affixes", []).filter(func(a): return AFFIXES[a["id"]]["kind"] == kind).map(func(a): return a["id"])


## A random affix id of `kind` the item doesn't have yet ("" if none).
static func _new_affix(item: Dictionary, kind: String, rng: RandomNumberGenerator) -> String:
	var have := _affix_ids(item, "prefix") + _affix_ids(item, "suffix")
	var pool: Array = AFFIXES.keys().filter(func(id): return AFFIXES[id]["kind"] == kind and not id in have)
	return "" if pool.is_empty() else pool[rng.randi() % pool.size()]


## Which kind (prefix/suffix) can still be added at `rarity` ("" = the item is full).
static func _open_kind(item: Dictionary, rarity: String, rng: RandomNumberGenerator) -> String:
	if item.get("affixes", []).size() >= MAX_AFFIXES[rarity]:
		return ""
	var kinds: Array = []
	if _affix_ids(item, "prefix").size() < MAX_PREFIXES[rarity]:
		kinds.append("prefix")
	if _affix_ids(item, "suffix").size() < MAX_SUFFIXES[rarity]:
		kinds.append("suffix")
	return "" if kinds.is_empty() else kinds[rng.randi() % kinds.size()]


## Items always carry the plain name of their base ("Foice"): the colour tells the rarity.
static func _rename(item: Dictionary, _rng: RandomNumberGenerator = null, _unused := false) -> void:
	item["name"] = plain_name(item)


## The display name of an item: its base's name (falls back to what it was called).
static func plain_name(item: Dictionary) -> String:
	return ITEM_BASES.get(item.get("base", ""), {}).get("name", item.get("name", "?"))


## Why `jewel` can't be used on `item` ("" = it can).
static func craft_problem(item: Dictionary, jewel: String) -> String:
	if item.is_empty() or JEWELS.get(jewel, {}).get("kind", "") != "craft":
		return "That jewel is not for crafting."
	var rarity: String = item.get("rarity", "common")
	var n: int = item.get("affixes", []).size()
	match jewel:
		"jade":
			if rarity != "common" and n >= MAX_AFFIXES[rarity]:
				return "No room for another affix%s." % (" (an Emerald makes it rare)" if rarity == "magic" else "")
		"emerald":
			if rarity != "magic":
				return "Only a magic (blue) item can ascend."
		"amber":
			if rarity == "common":
				return "A plain item has no affixes to change."
		"pearl":
			if n == 0:
				return "It has no affixes."
		"garnet":
			if n == 0:
				return "It has no affixes."
			if int(item.get("life", 0)) >= MAX_LIFE_JEWELS:
				return "It already holds %d Garnets." % MAX_LIFE_JEWELS
	return ""


## Uses a crafting jewel on `item` (changes it in place). Returns what happened, for the player.
static func craft(item: Dictionary, jewel: String, rng: RandomNumberGenerator) -> String:
	var ilvl: int = int(item.get("ilvl", 1))
	match jewel:
		"jade":
			if item["rarity"] == "common":
				item["rarity"] = "magic"
			var kind := _open_kind(item, item["rarity"], rng)
			var id := _new_affix(item, kind, rng) if kind != "" else ""
			if id != "":
				item["affixes"].append(roll_affix(id, ilvl, rng))
			_rename(item, rng)
			return "The jade wakes the item: %s." % (AFFIXES[id]["text"] % int(item["affixes"][-1]["value"]) if id != "" else "nothing")
		"emerald":
			item["rarity"] = "rare"
			var kind := _open_kind(item, "rare", rng)
			var id := _new_affix(item, kind, rng) if kind != "" else ""
			if id != "":
				item["affixes"].append(roll_affix(id, ilvl, rng))
			_rename(item, rng, true)
			item["max_durability"] = MAX_DURABILITY["rare"]
			return "It ascends: %s is now rare!" % item["name"]
		"amber":
			var n: int = item["affixes"].size()
			item["affixes"] = []
			item["life"] = 0
			for i in n:
				var kind := _open_kind(item, item["rarity"], rng)
				var id := _new_affix(item, kind, rng) if kind != "" else ""
				if id != "":
					item["affixes"].append(roll_affix(id, ilvl, rng))
			_rename(item, rng, item["rarity"] == "rare")
			return "The amber melts the old powers away: new affixes."
		"pearl":
			for i in item["affixes"].size():
				item["affixes"][i] = roll_affix(item["affixes"][i]["id"], ilvl, rng)
			item["life"] = 0
			return "The river reshapes it: new values."
		"garnet":
			var a: Dictionary = item["affixes"][rng.randi() % item["affixes"].size()]
			var d: Dictionary = AFFIXES[a["id"]]
			var step: int = maxi(1, ceili((d["max"] - d["min"]) / 2.0)) + int(d["per_floor"])
			a["value"] = int(a["value"]) + step
			item["life"] = int(item.get("life", 0)) + 1
			return "Life flows into it: %s (%d/%d)." % [d["text"] % int(a["value"]), item["life"], MAX_LIFE_JEWELS]
	return ""


## What a dead monster drops: LOOT_TABLES (data/loot.json). Each roll picks ONE of gold/potion/jewel/item
## (or nothing) with the table's chances. sure_item / sure_jewel: always one; precious: its jewels use the
## precious odds; ilvl_bonus raises the item level, mf adds magic find; extra_jewel: one more (chests).


## A monster's named drops ("drops" in data/monsters.json), on top of its loot table: each entry
## drops an item of that base with its chance, of its rarity if set (else rolled as usual).
## The item level is the monster's (a base's min_level doesn't stop a named drop).
static func named_drops(def: Dictionary, level: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Array:
	var out: Array = []
	for d in def.get("drops", []):
		if not ITEM_BASES.has(d.get("item", "")) or ITEM_BASES[d["item"]].get("retired", false) \
				or rng.randf() >= float(d.get("chance", 0.0)):
			continue
		out.append({"type": "item", "item": item_of_base(d["item"], level, rng, magic_find, d.get("rarity", ""))})
	return out


## An item of one base (rarity "" = rolled with magic find).
static func item_of_base(base: String, ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0, rarity := "") -> Dictionary:
	var slot: String = ITEM_BASES[base]["slot"]
	if slot == "weapon":
		return random_weapon(ilvl, rng, magic_find, base, rarity)
	return random_armor(slot, ilvl, rng, magic_find, base, rarity)


## Gold per pile: min..max x (base + per_level x monster level); as shipped 0.6..1.4 x (3 + 2 x level).
static func gold_amount(level: int, rng: RandomNumberGenerator) -> int:
	var g: Dictionary = LOOT["gold"]
	return maxi(1, roundi(rng.randf_range(g["min"], g["max"]) * (g["base"] + g["per_level"] * level)))


## A champion's extras on top of its loot: more rolls of a table, a level up, more magic find, maybe a jewel.
static func champion_loot(level: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Array:
	var c: Dictionary = LOOT["champion"]
	var out: Array = []
	for i in int(c.get("times", 0)):
		out.append_array(roll_loot(level + int(c.get("level_bonus", 0)), rng, c.get("table", "normal"), magic_find + float(c.get("mf", 0.0))))
	if rng.randf() < float(c.get("jewel", 0.0)):
		out.append({"type": "jewel", "jewel": roll_jewel(level, rng)})
	return out


## Rolls loot for a killed monster of `level`. Returns an array of {type, ...} drops.
static func roll_loot(level: int, rng: RandomNumberGenerator, table := "normal", magic_find := 0.0) -> Array:
	var t: Dictionary = LOOT_TABLES.get(table, LOOT_TABLES["normal"])
	var big: bool = t.get("precious", false)
	var ilvl: int = level + int(t.get("ilvl_bonus", 0))
	var mf: float = magic_find + float(t.get("mf", 0.0))
	var drops: Array = []
	var got_item := false
	for i in t["rolls"]:
		var r := rng.randf()
		var edge: float = t["gold"]
		if r < edge:
			drops.append({"type": "gold", "amount": gold_amount(level, rng)})
			continue
		edge += t["potion"]
		if r < edge:
			drops.append({"type": "potion"})
			continue
		edge += t["jewel"]
		if r < edge:
			drops.append({"type": "jewel", "jewel": roll_jewel(level, rng, big)})
			continue
		edge += t["item"]
		if r < edge:
			drops.append({"type": "item", "item": random_item(ilvl, rng, mf)})
			got_item = true
	if t.get("sure_item", false) and not got_item:
		drops.append({"type": "item", "item": random_item(ilvl, rng, mf)})
	if t.get("sure_jewel", false):
		drops.append({"type": "jewel", "jewel": roll_jewel(level, rng, big)})
	if t.get("extra_jewel", false):
		drops.append({"type": "jewel", "jewel": roll_jewel(level, rng, big)})
	return drops
