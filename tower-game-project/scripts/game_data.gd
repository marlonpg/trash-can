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

const WEAPON_BASES := ["Facão", "Lança", "Machado", "Espada", "Clava"]
const MAGIC_PREFIXES := ["Afiado", "Veloz", "do Rio", "da Mata"]
const RARE_NAMES := ["Presa de Jaguar", "Raiz Ancestral", "Fúria do Igapó", "Lâmina da Lua"]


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


static func make_weapon(wname: String, dmg: float, rarity: String) -> Dictionary:
	var dur: float = MAX_DURABILITY[rarity]
	return {"name": wname, "damage": snappedf(dmg, 0.1), "rarity": rarity, "plus": 0,
		"durability": dur, "max_durability": dur}


static func starter_weapon() -> Dictionary:
	return make_weapon("Facão Enferrujado", 8.0, "common")


static func random_weapon(floor_num: int, rng: RandomNumberGenerator) -> Dictionary:
	var base: String = WEAPON_BASES[rng.randi() % WEAPON_BASES.size()]
	var dmg := 6.0 + floor_num * 2.0 + rng.randf_range(0.0, 3.0)
	var roll := rng.randf()
	var rarity := "common"
	var wname := base
	if roll < 0.07:
		rarity = "rare"
		dmg += rng.randf_range(6.0, 10.0)
		wname = RARE_NAMES[rng.randi() % RARE_NAMES.size()]
	elif roll < 0.35:
		rarity = "magic"
		dmg += rng.randf_range(3.0, 5.0)
		wname = "%s %s" % [base, MAGIC_PREFIXES[rng.randi() % MAGIC_PREFIXES.size()]]
	return make_weapon(wname, dmg, rarity)


## Effective damage: +10% per upgrade level, halved when the weapon is broken.
static func weapon_damage(w: Dictionary) -> float:
	var d: float = w["damage"] * (1.0 + 0.1 * w["plus"])
	if w.get("durability", 1.0) <= 0.0:
		d *= 0.5
	return d


static func weapon_label(w: Dictionary) -> String:
	var plus: String = " +%d" % w["plus"] if w["plus"] > 0 else ""
	var broken: String = " [BROKEN]" if w.get("durability", 1.0) <= 0.0 else ""
	return "%s%s (%d)%s" % [w["name"], plus, int(weapon_damage(w)), broken]


## Gold the merchant pays for an item. Buying from him costs 3x this.
static func item_value(w: Dictionary) -> int:
	return int(w["damage"] * 2.0 * (1.0 + 0.5 * w["plus"]) * RARITY_VALUE[w["rarity"]])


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
static func roll_loot(floor_num: int, rng: RandomNumberGenerator, is_boss := false) -> Array:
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
			drops.append({"type": "weapon", "weapon": random_weapon(floor_num + (2 if is_boss else 0), rng)})
	if is_boss:
		drops.append({"type": "jewel", "jewel": roll_jewel(floor_num, rng, true)})
	return drops
