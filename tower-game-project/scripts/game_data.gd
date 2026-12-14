extends RefCounted
## Static game data: monster definitions, loot tables and item generation.
## Everything is data-driven so new monsters/items can be added without new code.

const ENEMIES := {
	"jaguar": {
		"name": "Onça Sombria",
		"hp": 40.0, "speed": 5.0, "damage": 9.0,
		"attack_range": 1.7, "attack_cooldown": 1.1,
		"aggro_range": 11.0, "xp": 12,
		"color": Color(0.14, 0.12, 0.11), "size": 0.9,
		"behavior": "pouncer",
	},
	"boa": {
		"name": "Jiboia Ancestral",
		"hp": 90.0, "speed": 2.3, "damage": 16.0,
		"attack_range": 2.0, "attack_cooldown": 1.6,
		"aggro_range": 9.0, "xp": 20,
		"color": Color(0.24, 0.3, 0.17), "size": 1.2,
		"behavior": "melee",
	},
	"monkey": {
		"name": "Bugio Uivante",
		"hp": 25.0, "speed": 4.0, "damage": 7.0,
		"attack_range": 8.0, "attack_cooldown": 1.8,
		"aggro_range": 12.0, "xp": 10,
		"color": Color(0.32, 0.2, 0.13), "size": 0.75,
		"behavior": "ranged",
	},
}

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


const BOSS_CURUPIRA := {
	"name": "Curupira, Guardião da Selva",
	"hp": 650.0, "speed": 4.2, "damage": 18.0,
	"attack_range": 2.2, "attack_cooldown": 1.2,
	"aggro_range": 40.0, "xp": 250,
	"color": Color(0.2, 0.3, 0.2), "size": 1.4,
	"behavior": "boss",
}

const RARITY_COLORS := {
	"common": Color(0.9, 0.9, 0.9),
	"magic": Color(0.35, 0.55, 1.0),
	"rare": Color(1.0, 0.85, 0.25),
}

## Equipment slots (Mu Online style: everything you wear shows on the character).
##   socket: where the item's model attaches on the character (see art/scripts/rig_hero.py)
##   hides:  body parts hidden while something is worn there (a helmet replaces the hood)
## To add a slot (chest, gloves, boots, shield...): add it here, add a socket in the rig if it
## needs one, and give some ITEM_BASES that slot. Everything else follows automatically.
const SLOTS := {
	"weapon": {"name": "Weapon", "socket": "socket_hand_R", "hides": []},
	"helmet": {"name": "Helmet", "socket": "socket_head", "hides": ["Hood"]},
}

## Item bases: what can drop or be sold.
##   model: res://assets/models/items/<model>.glb (built by art/scripts/build_items.py)
##   damage: weapon damage multiplier; armor: helmet base armor
##   min_floor: only drops from this floor up; hides: overrides the slot's "hides"
## To add an item: model it in build_items.py, export it (make_models.py), add a line here.
const ITEM_BASES := {
	"facao": {"slot": "weapon", "name": "Facão", "model": "facao", "damage": 1.0},
	"adaga": {"slot": "weapon", "name": "Adaga", "model": "adaga", "damage": 0.85},
	"clava": {"slot": "weapon", "name": "Clava", "model": "clava", "damage": 1.05},
	"lanca": {"slot": "weapon", "name": "Lança", "model": "lanca", "damage": 1.1},
	"espada": {"slot": "weapon", "name": "Espada", "model": "espada", "damage": 1.15},
	"machado": {"slot": "weapon", "name": "Machado", "model": "machado", "damage": 1.25, "min_floor": 2},
	"capuz": {"slot": "helmet", "name": "Capuz de Couro", "model": "helm_leather", "armor": 3},
	"elmo": {"slot": "helmet", "name": "Elmo de Ferro", "model": "helm_iron", "armor": 6},
	"elmo_cornudo": {"slot": "helmet", "name": "Elmo Cornudo", "model": "helm_horned", "armor": 9, "min_floor": 2},
}
const HELMET_CHANCE := 0.3
const RARE_NAMES := {
	"weapon": ["Presa de Jaguar", "Raiz Ancestral", "Fúria do Igapó", "Lâmina da Lua"],
	"helmet": ["Coroa de Espinhos", "Elmo do Afogado", "Máscara do Pajé", "Crânio do Caçador"],
}


## Scales a monster definition to the given tower floor.
static func scaled_enemy(def: Dictionary, floor_num: int) -> Dictionary:
	var d := def.duplicate()
	var f := float(floor_num - 1)
	d["hp"] = def["hp"] * (1.0 + 0.25 * f)
	d["damage"] = def["damage"] * (1.0 + 0.15 * f)
	d["xp"] = int(def["xp"] * (1.0 + 0.2 * f))
	return d


## Jewels: the upgrade currency (Mu-style). They only drop from monsters,
## so they keep their value — later they will be the main currency of the global market.
const JEWELS := {
	"lapis": {"name": "Lapis of Dawn", "color": Color(0.25, 0.45, 1.0)},
	"carnelian": {"name": "Carnelian of Fate", "color": Color(1.0, 0.35, 0.1)},
	"obsidian": {"name": "Obsidian of the Abyss", "color": Color(0.6, 0.2, 1.0)},
}
const MAX_PLUS := 15
const MAX_DURABILITY := {"common": 40.0, "magic": 50.0, "rare": 60.0}
const RARITY_VALUE := {"common": 1.0, "magic": 1.6, "rare": 2.8}


## Random item affixes (Diablo-style). Prefixes go after the item name ("Facão Cruel"),
## suffixes at the end ("... da Sanguessuga"). Values grow with the floor number:
## [min, max] at floor 1, plus "per_floor" growth.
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


## Body parts hidden while this item is worn.
static func item_hides(item: Dictionary) -> Array:
	var base: Dictionary = ITEM_BASES.get(item.get("base", ""), {})
	return base.get("hides", SLOTS[item_slot(item)]["hides"])


## Mu-style upgrade glow: 0 none, 1 at +7, 2 at +9, 3 at +12.
static func glow_tier(plus: int) -> int:
	if plus >= 12:
		return 3
	if plus >= 9:
		return 2
	if plus >= 7:
		return 1
	return 0


static func bases_for(slot: String, floor_num: int) -> Array:
	var out: Array = []
	for id in ITEM_BASES:
		var b: Dictionary = ITEM_BASES[id]
		if b["slot"] == slot and floor_num >= b.get("min_floor", 1):
			out.append(id)
	return out


## Old saves have weapons without a base: guess it from the name.
static func guess_base(item: Dictionary) -> String:
	var item_name: String = item.get("name", "")
	for id in ITEM_BASES:
		if ITEM_BASES[id]["slot"] == item_slot(item) and item_name.begins_with(ITEM_BASES[id]["name"]):
			return id
	return "facao" if item_slot(item) == "weapon" else "capuz"


static func roll_affix(id: String, floor_num: int, rng: RandomNumberGenerator) -> Dictionary:
	var a: Dictionary = AFFIXES[id]
	var grow: int = a["per_floor"] * (floor_num - 1)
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
	return armor_value(item) * (1.0 + 0.15 * item.get("affixes", []).size())


static func weapon_power(w: Dictionary) -> float:
	var p := weapon_damage(w)
	p *= 1.0 + affix_value(w, "dmg_pct") / 100.0
	p *= 1.0 + affix_value(w, "speed") / 100.0
	p *= 1.0 + affix_value(w, "crit") / 100.0
	return p


static func starter_weapon() -> Dictionary:
	return make_weapon("Facão Enferrujado", 8.0, "common")


## Any random item: mostly weapons, sometimes helmets.
static func random_item(floor_num: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	if rng.randf() < HELMET_CHANCE:
		return random_armor("helmet", floor_num, rng, magic_find)
	return random_weapon(floor_num, rng, magic_find)


## Rolls rarity, affixes and name. Magic: 1-2 affixes (named after them).
## Rare: 3-4 affixes and a rare name. `magic_find` (percent) raises magic/rare chances.
static func _roll_quality(slot: String, base_name: String, floor_num: int, rng: RandomNumberGenerator, magic_find: float) -> Dictionary:
	var roll := rng.randf()
	var mf := 1.0 + magic_find / 100.0
	var rarity := "common"
	var item_name := base_name
	var ids: Array = []
	if roll < 0.07 * mf:
		rarity = "rare"
		var names: Array = RARE_NAMES[slot]
		item_name = names[rng.randi() % names.size()]
		var n_pre := rng.randi_range(1, 2)
		ids = _pick_affixes("prefix", n_pre, rng)
		ids.append_array(_pick_affixes("suffix", rng.randi_range(3, 4) - n_pre, rng))
	elif roll < 0.07 * mf + 0.3 * mf:
		rarity = "magic"
		var r2 := rng.randf()
		var pre: Array = _pick_affixes("prefix", 1, rng) if r2 < 0.7 else []
		var suf: Array = _pick_affixes("suffix", 1, rng) if (r2 > 0.4 or pre.is_empty()) else []
		ids = pre + suf
		if not pre.is_empty():
			item_name += " " + AFFIXES[pre[0]]["name"]
		if not suf.is_empty():
			item_name += " " + AFFIXES[suf[0]]["name"]
	var affixes: Array = []
	for id in ids:
		affixes.append(roll_affix(id, floor_num, rng))
	return {"rarity": rarity, "name": item_name, "affixes": affixes}


static func random_weapon(floor_num: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	var bases := bases_for("weapon", floor_num)
	var base: String = bases[rng.randi() % bases.size()]
	var q := _roll_quality("weapon", ITEM_BASES[base]["name"], floor_num, rng, magic_find)
	var dmg: float = (6.0 + floor_num * 2.0 + rng.randf_range(0.0, 3.0)) * ITEM_BASES[base]["damage"]
	dmg += {"common": 0.0, "magic": rng.randf_range(2.0, 4.0), "rare": rng.randf_range(4.0, 7.0)}[q["rarity"]]
	return make_weapon(q["name"], dmg, q["rarity"], q["affixes"], base)


static func random_armor(slot: String, floor_num: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	var bases := bases_for(slot, floor_num)
	var base: String = bases[rng.randi() % bases.size()]
	var q := _roll_quality(slot, ITEM_BASES[base]["name"], floor_num, rng, magic_find)
	var armor: float = ITEM_BASES[base]["armor"] + floor_num + rng.randf_range(0.0, 2.0)
	armor += {"common": 0.0, "magic": 1.5, "rare": 3.0}[q["rarity"]]
	return make_armor(base, q["name"], armor, q["rarity"], q["affixes"])


## Armor of one item: +10% per upgrade level, halved when broken.
static func armor_value(item: Dictionary) -> float:
	var a: float = item.get("armor", 0.0) * (1.0 + 0.1 * item.get("plus", 0))
	if item.get("durability", 1.0) <= 0.0:
		a *= 0.5
	return a


## Share of incoming damage blocked by armor (diminishing returns).
static func armor_reduction(armor: float) -> float:
	return armor / (armor + 40.0)


## Effective damage: +10% per upgrade level, halved when the weapon is broken.
static func weapon_damage(w: Dictionary) -> float:
	var d: float = w["damage"] * (1.0 + 0.1 * w["plus"])
	if w.get("durability", 1.0) <= 0.0:
		d *= 0.5
	return d


static func item_label(item: Dictionary) -> String:
	if item_slot(item) == "weapon":
		return weapon_label(item)
	var plus: String = " +%d" % item["plus"] if item["plus"] > 0 else ""
	return "%s%s [armor %d]" % [item["name"], plus, int(armor_value(item))]


static func weapon_label(w: Dictionary) -> String:
	var plus: String = " +%d" % w["plus"] if w["plus"] > 0 else ""
	var broken: String = " [BROKEN]" if w.get("durability", 1.0) <= 0.0 else ""
	return "%s%s (%d)%s" % [w["name"], plus, int(weapon_damage(w)), broken]


## Gold the merchant pays for an item. Buying from him costs 3x this.
static func item_value(w: Dictionary) -> int:
	var affix_bonus: float = 1.0 + 0.2 * w.get("affixes", []).size()
	var power: float = w.get("damage", 0.0) * 2.0 + w.get("armor", 0.0) * 3.0
	return int(power * (1.0 + 0.5 * w["plus"]) * RARITY_VALUE[w["rarity"]] * affix_bonus)


## Upgrade table, Mu Online style:
##   +0..+5  -> +1 with Lapis of Dawn        100% success
##   +6..+8  -> +1 with Carnelian of Fate     50%, failure drops one level
##   +9..+14 -> +1 with Obsidian of the Abyss 40%..15%, failure DESTROYS the weapon
static func upgrade_rule(plus: int) -> Dictionary:
	if plus >= MAX_PLUS:
		return {}
	if plus < 6:
		return {"jewel": "lapis", "chance": 1.0, "fail": "none", "fee": 20 * (plus + 1)}
	if plus < 9:
		return {"jewel": "carnelian", "chance": 0.5, "fail": "drop", "fee": 60 * (plus + 1)}
	return {"jewel": "obsidian", "chance": 0.4 - 0.05 * (plus - 9), "fail": "destroy", "fee": 150 * (plus + 1)}


static func roll_jewel(floor_num: int, rng: RandomNumberGenerator, is_boss := false) -> String:
	var r := rng.randf()
	if is_boss:
		return "obsidian" if r < 0.35 else "carnelian"
	if floor_num >= 2 and r < 0.25:
		return "carnelian"
	if floor_num >= 2 and r < 0.28:
		return "obsidian"
	return "lapis"


## Rolls loot for a killed monster. Returns an array of {type, ...} drops.
static func roll_loot(floor_num: int, rng: RandomNumberGenerator, is_boss := false, magic_find := 0.0) -> Array:
	var drops: Array = []
	var rolls := 6 if is_boss else 1
	for i in rolls:
		var r := rng.randf()
		if r < 0.55:
			drops.append({"type": "gold", "amount": rng.randi_range(3, 8) * floor_num})
		elif r < 0.68:
			drops.append({"type": "potion"})
		elif r < 0.82:
			drops.append({"type": "jewel", "jewel": roll_jewel(floor_num, rng, is_boss)})
		elif r < 0.94 or is_boss:
			drops.append({"type": "item", "item": random_item(floor_num + (2 if is_boss else 0), rng, magic_find + (100.0 if is_boss else 0.0))})
	if is_boss:
		drops.append({"type": "jewel", "jewel": roll_jewel(floor_num, rng, true)})
	return drops
