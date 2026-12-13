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


static func starter_weapon() -> Dictionary:
	return {"name": "Facão Enferrujado", "damage": 8.0, "rarity": "common", "plus": 0}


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
	return {"name": wname, "damage": snappedf(dmg, 0.1), "rarity": rarity, "plus": 0}


## Effective damage of a weapon including its jewel upgrade level (+10% per level).
static func weapon_damage(w: Dictionary) -> float:
	return w["damage"] * (1.0 + 0.1 * w["plus"])


static func weapon_label(w: Dictionary) -> String:
	var plus: String = " +%d" % w["plus"] if w["plus"] > 0 else ""
	return "%s%s (%d)" % [w["name"], plus, int(weapon_damage(w))]


## Rolls loot for a killed monster. Returns an array of {type, ...} drops.
static func roll_loot(floor_num: int, rng: RandomNumberGenerator, is_boss := false) -> Array:
	var drops: Array = []
	var rolls := 6 if is_boss else 1
	for i in rolls:
		var r := rng.randf()
		if r < 0.55:
			drops.append({"type": "gold", "amount": rng.randi_range(3, 8) * floor_num})
		elif r < 0.70:
			drops.append({"type": "potion"})
		elif r < 0.82:
			drops.append({"type": "jewel"})
		elif r < 0.94 or is_boss:
			drops.append({"type": "weapon", "weapon": random_weapon(floor_num + (2 if is_boss else 0), rng)})
	return drops
