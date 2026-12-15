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
const ENEMIES := {
	# --- Floor 1: Chão da floresta
	"ant": {
		"blood": Color(0.5, 0.58, 0.16), "insect": true, "name": "Formiga-bala", "hp_mult": 0.35, "dmg_mult": 0.6, "xp_mult": 0.6,
		"speed": 4.3, "attack_range": 1.1, "attack_cooldown": 1.0, "aggro_range": 8.0,
		"color": Color(0.2, 0.06, 0.03), "size": 0.85, "behavior": "melee", "loot": "swarm",
		"model": "ant", "height": 0.9, "windup": {"melee": 0.45}, "alarm": true,
		# poneratoxin: the most painful sting known; a short, burning poison
		"on_hit": {"poison": {"dps": 0.25, "time": 3.0}},
	},
	"tityus": {
		"blood": Color(0.5, 0.58, 0.16), "insect": true, "name": "Escorpião-preto (Tityus obscurus)", "hp_mult": 4.5, "dmg_mult": 1.3, "rank": "boss", "loot": "boss",
		"speed": 3.2, "attack_range": 2.2, "attack_cooldown": 1.2, "aggro_range": 11.0,
		"color": Color(0.05, 0.05, 0.06), "size": 1.3, "behavior": "scorpion",
		"model": "scorpion", "height": 1.4, "counter": true,
		# neurotoxic venom: a strong poison from the sting (also its defensive counter-sting)
		"sting_effects": {"poison": {"dps": 0.3, "time": 5.0}},
	},
	# --- Floor 2: Floresta fechada
	"armadeira": {
		"blood": Color(0.5, 0.58, 0.16), "insect": true, "name": "Aranha-armadeira", "hp_mult": 0.7, "dmg_mult": 0.9, "xp_mult": 0.9,
		"speed": 6.0, "attack_range": 1.3, "attack_cooldown": 1.0, "aggro_range": 10.0,
		"color": Color(0.22, 0.15, 0.09), "size": 0.85, "behavior": "pouncer", "shape": "spider", "model": "armadeira",
		"pounce_range": [2.5, 6.5], "height": 0.8,
		"on_hit": {"poison": {"dps": 0.3, "time": 4.0}},
	},
	"coral": {
		"name": "Coral-verdadeira", "hp_mult": 0.8, "dmg_mult": 1.1, "xp_mult": 1.1,
		"speed": 2.6, "attack_range": 1.3, "attack_cooldown": 1.4, "aggro_range": 7.0,
		"color": Color(0.7, 0.08, 0.05), "size": 0.9, "behavior": "melee", "shape": "snake", "model": "coral",
		"bands": [Color(0.7, 0.08, 0.05), Color(0.03, 0.03, 0.03), Color(0.85, 0.75, 0.3), Color(0.03, 0.03, 0.03)],
		"camouflage": true, "reveal": 3.5, "counter": true, "height": 0.6,
		# neurotoxin: numbness (slow) plus poison
		"on_hit": {"slow": {"mult": 0.55, "time": 2.5}, "poison": {"dps": 0.2, "time": 3.0}},
	},
	"jararaca": {
		"name": "Jararaca-da-Amazônia", "hp_mult": 4.5, "dmg_mult": 1.3, "rank": "boss", "loot": "boss",
		"speed": 3.6, "attack_range": 1.8, "attack_cooldown": 1.3, "aggro_range": 12.0,
		"color": Color(0.32, 0.27, 0.15), "size": 1.6, "behavior": "ambusher", "shape": "snake", "model": "jararaca",
		"camouflage": true, "reveal": 4.5, "height": 0.8,
		# hemotoxic venom: bleeding
		"on_hit": {"bleed": {"dps": 0.35, "time": 5.0}},
	},
	# --- Floor 3: Floresta alagada (they live in the water)
	"piranha": {
		"name": "Piranha-vermelha", "hp_mult": 0.4, "dmg_mult": 0.5, "xp_mult": 0.6,
		"speed": 5.5, "attack_range": 1.0, "attack_cooldown": 0.55, "aggro_range": 7.0,
		"color": Color(0.35, 0.36, 0.38), "size": 0.7, "behavior": "pouncer", "shape": "fish", "model": "piranha",
		"pounce_range": [1.6, 4.0], "windup": {"melee": 0.3, "pounce": 0.4}, "loot": "swarm",
		"water": true, "leash": 3.2, "height": 0.8,
	},
	"poraque": {
		"name": "Poraquê", "hp_mult": 1.3, "dmg_mult": 1.1, "xp_mult": 1.3,
		"speed": 2.5, "attack_range": 2.6, "attack_cooldown": 3.0, "aggro_range": 8.0,
		"color": Color(0.18, 0.2, 0.12), "size": 1.0, "behavior": "eel", "shape": "eel", "model": "poraque",
		"water": true, "leash": 3.2, "height": 0.7,
	},
	"sucuri": {
		"name": "Sucuri-verde", "hp_mult": 5.0, "dmg_mult": 1.2, "rank": "boss", "loot": "boss",
		"speed": 3.0, "attack_range": 2.2, "attack_cooldown": 1.6, "aggro_range": 12.0,
		"color": Color(0.16, 0.24, 0.1), "size": 2.0, "behavior": "constrictor", "shape": "snake", "model": "sucuri",
		"turn": 0.12, "height": 0.9,
	},
	# --- Floor 4: Domínio dos gigantes
	"abelha": {
		"blood": Color(0.5, 0.58, 0.16), "insect": true, "name": "Abelha-africanizada", "hp_mult": 0.22, "dmg_mult": 0.35, "xp_mult": 0.4,
		"speed": 6.5, "attack_range": 1.0, "attack_cooldown": 0.9, "aggro_range": 9.0,
		"color": Color(0.75, 0.55, 0.1), "size": 0.75, "behavior": "melee", "shape": "bee", "model": "abelha",
		"windup": {"melee": 0.3}, "loot": "swarm", "flying": true, "alarm": true, "height": 1.6,
		# melittin: every sting adds to the poison (a swarm is deadly)
		"on_hit": {"poison": {"dps": 0.25, "time": 4.0, "stack": true}},
	},
	"jacare": {
		"name": "Jacaré-açu", "hp_mult": 3.5, "dmg_mult": 1.4, "rank": "elite", "loot": "elite",
		"speed": 3.4, "attack_range": 2.2, "attack_cooldown": 1.5, "aggro_range": 10.0,
		"color": Color(0.08, 0.09, 0.07), "size": 1.6, "behavior": "croc", "shape": "croc", "model": "jacare",
		"turn": 0.06, "pounce_range": [3.5, 8.0], "height": 0.8,
	},
	"onca": {
		"name": "Onça-pintada", "hp_mult": 5.0, "dmg_mult": 1.4, "rank": "boss", "loot": "boss",
		"speed": 5.6, "attack_range": 1.9, "attack_cooldown": 1.1, "aggro_range": 14.0,
		"color": Color(0.62, 0.42, 0.14), "size": 1.3, "behavior": "stalker", "shape": "cat", "model": "onca",
		"windup": {"pounce": 0.7}, "height": 1.3,
	},
	# --- Floor 5
	"curupira": {
		"blood": Color(0.15, 0.45, 0.12), "name": "Curupira, Guardião da Selva", "hp_mult": 6.0, "dmg_mult": 0.8, "rank": "boss", "loot": "boss",
		"speed": 4.2, "attack_range": 2.2, "attack_cooldown": 1.2, "aggro_range": 40.0,
		"color": Color(0.2, 0.3, 0.2), "size": 1.4, "behavior": "boss", "model": "curupira", "height": 1.9,
	},
}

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
const MAX_REDUCTION := 0.75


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


const RARITY_COLORS := {
	"common": Color(0.9, 0.9, 0.9),
	"magic": Color(0.35, 0.55, 1.0),
	"rare": Color(1.0, 0.85, 0.25),
}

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
## To add an item: model it in build_items.py, export it (make_models.py), add a line here.
const ITEM_BASES := {
	"facao": {"slot": "weapon", "name": "Facão", "model": "facao", "damage": 1.0},
	"adaga": {"slot": "weapon", "name": "Adaga", "model": "adaga", "damage": 0.85},
	"clava": {"slot": "weapon", "name": "Clava", "model": "clava", "damage": 1.05},
	"lanca": {"slot": "weapon", "name": "Lança", "model": "lanca", "damage": 1.1},
	"espada": {"slot": "weapon", "name": "Espada", "model": "espada", "damage": 1.15},
	"machado": {"slot": "weapon", "name": "Machado", "model": "machado", "damage": 1.25, "min_level": 4},
	"capuz": {"slot": "helmet", "name": "Capuz de Couro", "model": "helm_leather", "armor": 3, "set": "couro"},
	"elmo": {"slot": "helmet", "name": "Elmo de Ferro", "model": "helm_iron", "armor": 6, "set": "ferro"},
	"elmo_cornudo": {"slot": "helmet", "name": "Elmo Cornudo", "model": "helm_horned", "armor": 9, "min_level": 4},
	# body gear (models: art/scripts/body_gear.py). The leather jerkin keeps the cloth sleeves.
	"gibao": {"slot": "armor", "name": "Gibão de Couro", "model": "gibao", "armor": 4, "hides": [], "set": "couro"},
	"couraca": {"slot": "armor", "name": "Couraça de Ferro", "model": "couraca", "armor": 8, "min_level": 2, "set": "ferro"},
	"peitoral_onca": {"slot": "armor", "name": "Peitoral da Onça", "model": "peitoral_onca", "armor": 12, "min_level": 4},
	"luvas_couro": {"slot": "gloves", "name": "Luvas de Couro", "model": "luvas_couro", "armor": 2, "set": "couro"},
	"manoplas": {"slot": "gloves", "name": "Manoplas de Ferro", "model": "manoplas", "armor": 5, "min_level": 3, "set": "ferro"},
	"calca_couro": {"slot": "pants", "name": "Calça de Couro", "model": "calca_couro", "armor": 3, "set": "couro"},
	"perneiras": {"slot": "pants", "name": "Perneiras de Malha", "model": "perneiras", "armor": 7, "min_level": 3, "set": "ferro"},
	"botas_couro": {"slot": "boots", "name": "Botas de Couro", "model": "botas_couro", "armor": 2, "set": "couro"},
	"grevas": {"slot": "boots", "name": "Grevas de Ferro", "model": "grevas", "armor": 5, "min_level": 3, "set": "ferro"},
	# jewelry: no armor, always magic or better (Diablo rule)
	"dente_onca": {"slot": "amulet", "name": "Dente de Onça", "model": "dente_onca"},
	"muiraquita": {"slot": "amulet", "name": "Muiraquitã", "model": "muiraquita", "min_level": 3},
	"anel_osso": {"slot": "ring", "name": "Anel de Osso", "model": "anel_osso"},
	"anel_ouro": {"slot": "ring", "name": "Anel de Ouro", "model": "anel_ouro", "min_level": 3},
}
const RARE_NAMES := {
	"weapon": ["Presa de Jaguar", "Raiz Ancestral", "Fúria do Igapó", "Lâmina da Lua"],
	"helmet": ["Coroa de Espinhos", "Elmo do Afogado", "Máscara do Pajé", "Crânio do Caçador"],
	"armor": ["Pele do Mapinguari", "Casca de Sumaúma", "Couro do Boitatá", "Manto da Cheia"],
	"gloves": ["Garras do Gavião", "Mãos de Seringueiro", "Punhos da Tempestade", "Toque da Jararaca"],
	"pants": ["Passos do Igarapé", "Perneiras do Caçador", "Raízes Andantes", "Calça do Garimpeiro"],
	"boots": ["Rastro da Anta", "Pés de Curupira", "Botas do Atoleiro", "Pisada do Jacaré"],
	"amulet": ["Olho de Boto", "Canto da Iara", "Coração da Mata", "Lágrima de Jaci"],
	"ring": ["Aliança da Lua", "Elo de Guaraci", "Anel do Rio Negro", "Volta da Sucuri"],
}


static func is_jewelry(item: Dictionary) -> bool:
	return SLOTS.get(item_slot(item), {}).get("jewelry", false)


## Jewels only drop from monsters, so they keep their value: later they will be the main
## currency of the global market. Two families:
##   upgrade (Mu Online Bless/Soul): the blacksmith uses them for +1..+15 (upgrade_rule)
##   craft (Path of Exile orbs + Mu's Jewel of Life): used on an item from the inventory (craft())
## "weight": how often it drops (roll_jewel); "min_level": monster level needed.
const JEWELS := {
	"lapis": {"name": "Lapis of Dawn", "short": "Lapis", "color": Color(0.25, 0.45, 1.0), "kind": "upgrade",
		"desc": "Upgrades an item from +0 to +6 at Arumã (always works).", "weight": 40.0},
	"carnelian": {"name": "Carnelian of Fate", "short": "Carnelian", "color": Color(1.0, 0.35, 0.1), "kind": "upgrade",
		"desc": "Upgrades +6 to +9 at Arumã (50%; a failure drops a level).", "weight": 20.0, "min_level": 5},
	"obsidian": {"name": "Obsidian of the Abyss", "short": "Obsidian", "color": Color(0.6, 0.2, 1.0), "kind": "upgrade",
		"desc": "Upgrades +9 to +15 at Arumã (40%..15%; a failure destroys the item).", "weight": 3.0, "min_level": 5},
	"jade": {"name": "Jade of Awakening", "short": "Jade", "color": Color(0.2, 0.9, 0.45), "kind": "craft",
		"desc": "Adds an affix: plain becomes magic, magic up to 2, rare up to 4.", "weight": 22.0},
	"amber": {"name": "Amber of Change", "short": "Amber", "color": Color(1.0, 0.6, 0.1), "kind": "craft",
		"desc": "Rerolls every affix of a magic or rare item (same number).", "weight": 14.0},
	"pearl": {"name": "Pearl of the River", "short": "Pearl", "color": Color(0.85, 0.9, 1.0), "kind": "craft",
		"desc": "Rerolls the values of an item's affixes.", "weight": 9.0, "min_level": 2},
	"emerald": {"name": "Emerald of Ascension", "short": "Emerald", "color": Color(0.1, 1.0, 0.75), "kind": "craft",
		"desc": "Turns a magic item rare and adds an affix.", "weight": 5.0, "min_level": 3},
	"garnet": {"name": "Garnet of Life", "short": "Garnet", "color": Color(1.0, 0.15, 0.3), "kind": "craft",
		"desc": "Strengthens one affix by a step (3 times per item).", "weight": 4.0, "min_level": 3},
}
const MAX_LIFE_JEWELS := 3
const MAX_AFFIXES := {"magic": 2, "rare": 4}
const MAX_PREFIXES := {"magic": 1, "rare": 2}
const MAX_SUFFIXES := {"magic": 1, "rare": 3}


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
const MAX_DURABILITY := {"common": 40.0, "magic": 50.0, "rare": 60.0}
const RARITY_VALUE := {"common": 1.0, "magic": 1.6, "rare": 2.8}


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
static func item_kind_line(item: Dictionary) -> String:
	var base: Dictionary = ITEM_BASES.get(item.get("base", ""), {})
	if is_jewelry(item):
		return "%s · %s" % [SLOTS[item_slot(item)]["name"], base.get("name", "?")]
	var stat := "%d damage" % int(weapon_damage(item)) if item_slot(item) == "weapon" else "%d armor" % int(armor_value(item))
	return "%s · %s · %s" % [SLOTS[item_slot(item)]["name"], base.get("name", "?"), stat]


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
	"ferro": {"name": "Ferro", "color": Color(0.5, 0.75, 1.0)},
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
		if b["slot"] == slot and ilvl >= b.get("min_level", 1):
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
	return make_weapon(STARTER_NAME, 6.0, "common")


const STARTER_NAME := "Facão Enferrujado"


## The free rusty facão everyone starts with (not worth keeping in a corpse or the vault).
static func is_starter(item: Dictionary) -> bool:
	return item.get("name", "") == STARTER_NAME and int(item.get("plus", 0)) == 0 and item.get("affixes", []).is_empty()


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
static func _roll_quality(slot: String, base_name: String, ilvl: int, rng: RandomNumberGenerator, magic_find: float) -> Dictionary:
	var roll := rng.randf()
	var mf := 1.0 + magic_find / 100.0
	if SLOTS[slot].get("jewelry", false) and roll >= 0.07 * mf:
		roll = 0.07 * mf + 0.001  # jewelry is never plain: at least magic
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
		affixes.append(roll_affix(id, ilvl, rng))
	return {"rarity": rarity, "name": item_name, "affixes": affixes}


## Weapon damage = (5 + 1.6 x item level + 0..2) x base multiplier x rarity (magic +10%, rare +20%).
static func random_weapon(ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	var bases := bases_for("weapon", ilvl)
	var base: String = bases[rng.randi() % bases.size()]
	var q := _roll_quality("weapon", ITEM_BASES[base]["name"], ilvl, rng, magic_find)
	var dmg: float = (5.0 + 1.6 * ilvl + rng.randf_range(0.0, 2.0)) * ITEM_BASES[base]["damage"]
	dmg *= {"common": 1.0, "magic": 1.1, "rare": 1.2}[q["rarity"]]
	var w := make_weapon(q["name"], dmg, q["rarity"], q["affixes"], base)
	w["ilvl"] = ilvl
	return w


## Armor = (base armor + 1.2 x item level + 0..1.5 (+1 magic, +2 rare)) x the slot's multiplier
## (body armor 1.2, helmet 1, pants 0.6, boots 0.45, gloves 0.4). Jewelry has none.
static func random_armor(slot: String, ilvl: int, rng: RandomNumberGenerator, magic_find := 0.0) -> Dictionary:
	var bases := bases_for(slot, ilvl)
	var base: String = bases[rng.randi() % bases.size()]
	var q := _roll_quality(slot, ITEM_BASES[base]["name"], ilvl, rng, magic_find)
	var armor := 0.0
	if not SLOTS[slot].get("jewelry", false):
		armor = ITEM_BASES[base]["armor"] + 1.2 * ilvl + rng.randf_range(0.0, 1.5)
		armor += {"common": 0.0, "magic": 1.0, "rare": 2.0}[q["rarity"]]
		armor *= SLOTS[slot].get("armor", 1.0)
	var item := make_armor(base, q["name"], armor, q["rarity"], q["affixes"])
	item["ilvl"] = ilvl
	return item


## Armor of one item: +10% per upgrade level, halved when broken.
static func armor_value(item: Dictionary) -> float:
	var a: float = item.get("armor", 0.0) * (1.0 + 0.1 * item.get("plus", 0))
	if item.get("durability", 1.0) <= 0.0:
		a *= 0.5
	return a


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


## Jewels by monster level, weighted by JEWELS "weight" among those whose "min_level" is met.
## Bosses (is_boss) drop the precious ones: Obsidian 35%, else Carnelian, Emerald or Garnet.
static func roll_jewel(level: int, rng: RandomNumberGenerator, is_boss := false) -> String:
	if is_boss:
		var r := rng.randf()
		if r < 0.35:
			return "obsidian"
		return "carnelian" if r < 0.65 else ("emerald" if r < 0.85 else "garnet")
	var total := 0.0
	for id in JEWELS:
		if level >= JEWELS[id].get("min_level", 1):
			total += JEWELS[id]["weight"]
	var pick := rng.randf() * total
	for id in JEWELS:
		if level >= JEWELS[id].get("min_level", 1):
			pick -= JEWELS[id]["weight"]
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


## Magic items are named after their affixes ("Facão Cruel da Sanguessuga"); rares get a rare name.
static func _rename(item: Dictionary, rng: RandomNumberGenerator, new_rare_name := false) -> void:
	var slot := item_slot(item)
	if item["rarity"] == "rare":
		if new_rare_name or not item["name"] in RARE_NAMES.get(slot, []):
			var names: Array = RARE_NAMES[slot]
			item["name"] = names[rng.randi() % names.size()]
		return
	var n: String = ITEM_BASES.get(item.get("base", ""), {}).get("name", item["name"])
	var pre := _affix_ids(item, "prefix")
	var suf := _affix_ids(item, "suffix")
	if not pre.is_empty():
		n += " " + AFFIXES[pre[0]]["name"]
	if not suf.is_empty():
		n += " " + AFFIXES[suf[0]]["name"]
	item["name"] = n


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


## What a dead monster drops. Each roll picks ONE of gold/potion/jewel/item (or nothing),
## with these chances. ilvl_bonus raises the item level, mf adds magic find.
const LOOT_TABLES := {
	"swarm": {"rolls": 1, "gold": 0.25, "potion": 0.04, "jewel": 0.03, "item": 0.05},
	"normal": {"rolls": 1, "gold": 0.5, "potion": 0.1, "jewel": 0.1, "item": 0.12},
	"elite": {"rolls": 4, "gold": 0.45, "potion": 0.15, "jewel": 0.15, "item": 0.2,
		"sure_item": true, "sure_jewel": true, "ilvl_bonus": 1, "mf": 100.0},
	"boss": {"rolls": 6, "gold": 0.45, "potion": 0.1, "jewel": 0.15, "item": 0.3,
		"sure_item": true, "sure_jewel": true, "ilvl_bonus": 2, "mf": 100.0},
}


## Gold per pile: 0.6..1.4 x (3 + 2 x monster level).
static func gold_amount(level: int, rng: RandomNumberGenerator) -> int:
	return maxi(1, roundi(rng.randf_range(0.6, 1.4) * (3.0 + 2.0 * level)))


## Rolls loot for a killed monster of `level`. Returns an array of {type, ...} drops.
static func roll_loot(level: int, rng: RandomNumberGenerator, table := "normal", magic_find := 0.0) -> Array:
	var t: Dictionary = LOOT_TABLES[table]
	var big: bool = t.get("sure_jewel", false)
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
	if big:
		drops.append({"type": "jewel", "jewel": roll_jewel(level, rng, true)})
	return drops
