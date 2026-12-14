extends RefCounted
## Everything the player owns and has achieved, plus all shop/blacksmith rules.
## Saved locally to JSON for now. In stage 3 the server will own this data
## (so the global market can't be cheated), and the same methods become server calls.

const GameData := preload("res://scripts/game_data.gd")

signal changed

const BAG_SIZE := 16
const POTION_PRICE := 25
const MAX_POTIONS := 10
const SAVE_VERSION := 2

var gold := 0
var potions := 3
var jewels := {"lapis": 0, "carnelian": 0, "obsidian": 0}
## What the hero is wearing: slot -> item ({} or missing = nothing). See GameData.SLOTS.
var equipment: Dictionary = {}
## Shortcut to the equipped weapon (there is always one).
var weapon: Dictionary:
	get: return equipment.get("weapon", {})
	set(value): equipment["weapon"] = value
var bag: Array = []
var level := 1
var xp := 0
var xp_to_next := 50
## Highest checkpoint unlocked at the Tower Gate (1 = entrance, 3 = Curupira).
var best_floor := 1
var curupira_defeated := false

var save_path := "user://save.json"
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.randomize()
	new_game()


func new_game() -> void:
	gold = 0
	potions = 3
	jewels = {"lapis": 0, "carnelian": 0, "obsidian": 0}
	equipment = {"weapon": GameData.starter_weapon()}
	bag = []
	level = 1
	xp = 0
	xp_to_next = 50
	best_floor = 1
	curupira_defeated = false


func max_hp() -> float:
	return 100.0 + 15.0 * (level - 1)


func notify() -> void:
	changed.emit()


# ------------------------------------------------------------------ items

func bag_full() -> bool:
	return bag.size() >= BAG_SIZE


func add_to_bag(w: Dictionary) -> bool:
	if bag_full():
		return false
	bag.append(w)
	notify()
	return true


func add_jewel(kind: String, amount := 1) -> void:
	jewels[kind] = jewels.get(kind, 0) + amount
	notify()


func sell(index: int) -> int:
	if index < 0 or index >= bag.size():
		return 0
	var value := GameData.item_value(bag[index])
	gold += value
	bag.remove_at(index)
	notify()
	return value


func buy_price(w: Dictionary) -> int:
	return GameData.item_value(w) * 3


## Returns "" on success or the reason it failed.
func buy(stock: Array, index: int) -> String:
	if index < 0 or index >= stock.size():
		return "Not available."
	var price := buy_price(stock[index])
	if gold < price:
		return "Not enough gold."
	if bag_full():
		return "Your bag is full."
	gold -= price
	bag.append(stock[index])
	stock.remove_at(index)
	notify()
	return ""


## Equips an item from the bag in its slot; whatever was there goes back to the bag.
func equip(index: int) -> void:
	if index < 0 or index >= bag.size():
		return
	var item: Dictionary = bag[index]
	var old := equip_item(item)
	if old.is_empty():
		bag.remove_at(index)
	else:
		bag[index] = old
	notify()


## Puts an item in its slot and returns what was there before ({} if nothing).
func equip_item(item: Dictionary) -> Dictionary:
	var slot := GameData.item_slot(item)
	var old: Dictionary = equipment.get(slot, {})
	equipment[slot] = item
	notify()
	return old


## Takes an item off into the bag. The weapon can't be removed. Returns "" or the reason.
func unequip(slot: String) -> String:
	if slot == "weapon":
		return "You can't fight with bare hands in the tower."
	if equipment.get(slot, {}).is_empty():
		return "Nothing to take off."
	if bag_full():
		return "Your bag is full."
	bag.append(equipment[slot])
	equipment.erase(slot)
	notify()
	return ""


## Total armor of everything worn.
func armor() -> float:
	var total := 0.0
	for slot in equipment:
		total += GameData.armor_value(equipment[slot])
	return total


func buy_potion() -> String:
	if potions >= MAX_POTIONS:
		return "You can't carry more potions."
	if gold < POTION_PRICE:
		return "Not enough gold."
	gold -= POTION_PRICE
	potions += 1
	notify()
	return ""


# ------------------------------------------------------------------ blacksmith

func repair_cost() -> int:
	var missing: float = weapon["max_durability"] - weapon["durability"]
	if missing <= 0.0:
		return 0
	return int(ceil(missing * 0.6 * (1.0 + 0.3 * weapon["plus"]) * GameData.RARITY_VALUE[weapon["rarity"]]))


func repair() -> String:
	var cost := repair_cost()
	if cost == 0:
		return "Your weapon is already in perfect shape."
	if gold < cost:
		return "Not enough gold."
	gold -= cost
	weapon["durability"] = weapon["max_durability"]
	notify()
	return ""


## Wears the equipped weapon. Returns true the moment it breaks.
func wear_weapon(amount: float) -> bool:
	var before: float = weapon["durability"]
	weapon["durability"] = max(0.0, before - amount)
	return before > 0.0 and weapon["durability"] <= 0.0


func upgrade_info() -> Dictionary:
	var rule := GameData.upgrade_rule(int(weapon["plus"]))
	if rule.is_empty():
		return {"maxed": true}
	var info := rule.duplicate()
	info["maxed"] = false
	info["have"] = jewels.get(rule["jewel"], 0)
	info["can"] = info["have"] > 0 and gold >= rule["fee"]
	return info


## Tries to upgrade the equipped weapon.
## Returns {result: "success"|"fail"|"drop"|"destroyed"|"error", message}.
func upgrade() -> Dictionary:
	var info := upgrade_info()
	if info.get("maxed", false):
		return {"result": "error", "message": "This weapon can't be improved any further."}
	var jewel_name: String = GameData.JEWELS[info["jewel"]]["name"]
	if info["have"] <= 0:
		return {"result": "error", "message": "You need a %s." % jewel_name}
	if gold < info["fee"]:
		return {"result": "error", "message": "Not enough gold."}
	jewels[info["jewel"]] -= 1
	gold -= info["fee"]
	var result := {}
	if rng.randf() < info["chance"]:
		weapon["plus"] = int(weapon["plus"]) + 1
		result = {"result": "success", "message": "Success! %s" % GameData.weapon_label(weapon)}
	else:
		match info["fail"]:
			"drop":
				weapon["plus"] = max(0, int(weapon["plus"]) - 1)
				result = {"result": "drop", "message": "The jewel cracked... the weapon dropped to +%d." % weapon["plus"]}
			"destroy":
				var lost: String = weapon["name"]
				weapon = GameData.starter_weapon()
				result = {"result": "destroyed", "message": "The Abyss consumed your %s! You're left with a rusty facão." % lost}
			_:
				result = {"result": "fail", "message": "The upgrade failed."}
	notify()
	return result


# ------------------------------------------------------------------ progress

func add_xp(amount: int) -> int:
	var levels := 0
	xp += amount
	while xp >= xp_to_next:
		xp -= xp_to_next
		level += 1
		levels += 1
		xp_to_next = int(xp_to_next * 1.5)
	notify()
	return levels


## Diablo-style death penalty: lose 10% gold.
func death_penalty() -> int:
	var lost := int(gold * 0.1)
	gold -= lost
	notify()
	return lost


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION, "gold": gold, "potions": potions, "jewels": jewels,
		"equipment": equipment, "bag": bag, "level": level, "xp": xp, "xp_to_next": xp_to_next,
		"best_floor": best_floor, "curupira_defeated": curupira_defeated,
	}


func from_dict(d: Dictionary) -> void:
	new_game()
	gold = int(d.get("gold", 0))
	potions = int(d.get("potions", 3))
	for k in jewels.keys():
		jewels[k] = int(d.get("jewels", {}).get(k, 0))
	equipment = {}
	var saved: Dictionary = d.get("equipment", {"weapon": d.get("weapon", GameData.starter_weapon())})
	for slot in saved:
		if GameData.SLOTS.has(slot) and not saved[slot].is_empty():
			equipment[slot] = _fix_item(saved[slot])
	if weapon.is_empty():
		weapon = GameData.starter_weapon()
	bag = []
	for w in d.get("bag", []):
		bag.append(_fix_item(w))
	level = int(d.get("level", 1))
	xp = int(d.get("xp", 0))
	xp_to_next = int(d.get("xp_to_next", 50))
	best_floor = int(d.get("best_floor", 1))
	curupira_defeated = bool(d.get("curupira_defeated", false))


## JSON turns ints into floats and older saves may miss fields (v1 weapons had no base/slot).
func _fix_item(w: Dictionary) -> Dictionary:
	var rarity: String = w.get("rarity", "common")
	var slot: String = w.get("slot", "weapon")
	var base: String = w.get("base", "")
	if not GameData.ITEM_BASES.has(base):
		base = GameData.guess_base({"name": w.get("name", ""), "slot": slot})
	var max_dur: float = float(w.get("max_durability", GameData.MAX_DURABILITY[rarity]))
	var affixes: Array = []
	for a in w.get("affixes", []):
		if GameData.AFFIXES.has(a.get("id", "")):
			affixes.append({"id": a["id"], "value": int(a.get("value", 0))})
	var item := {
		"base": base, "slot": slot, "name": str(w.get("name", "?")), "rarity": rarity,
		"plus": int(w.get("plus", 0)), "durability": float(w.get("durability", max_dur)), "max_durability": max_dur,
		"affixes": affixes,
	}
	if slot == "weapon":
		item["damage"] = float(w.get("damage", 8.0))
	else:
		item["armor"] = float(w.get("armor", 3.0))
	return item


func save() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict(), "\t"))


func load_save() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var f := FileAccess.open(save_path, FileAccess.READ)
	if f == null:
		return false
	var data = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		return false
	from_dict(data)
	return true
