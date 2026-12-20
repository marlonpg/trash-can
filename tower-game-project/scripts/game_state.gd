extends RefCounted
## Everything the player owns and has achieved, plus all shop/blacksmith rules.
## Saved locally to JSON for now. In stage 3 the server will own this data
## (so the global market can't be cheated), and the same methods become server calls.

const GameData := preload("res://scripts/game_data.gd")

signal changed

## Squares in the bag. Items take one each; every jewel kind you carry is one stack (one square).
const BAG_SIZE := 24
const POTION_PRICE := 25
const MAX_POTIONS := 10
const VAULT_SIZE := 40
const SAVE_VERSION := 3

var gold := 0
var potions := 3
var jewels := GameData.jewel_dict()
## What the hero is wearing: slot -> item ({} or missing = nothing). See GameData.SLOTS.
var equipment: Dictionary = {}
## Shortcut to the equipped weapon (there is always one).
var weapon: Dictionary:
	get: return equipment.get("weapon", {})
	set(value): equipment["weapon"] = value
var bag: Array = []
var level := 1
## XP gathered inside the current level (resets on level up).
var xp := 0
var xp_to_next := 100
## Mu Online style attributes (see GameData.STATS) and unspent points.
var stats: Dictionary = {}
var points := 0
## The vault in the camp: safe from death.
var vault: Array = []
var vault_gold := 0
var vault_jewels := GameData.jewel_dict()
## Hardcore death: everything carried stays where the hero died, until he recovers it.
## {} or {"floor", "dist", "equipment", "bag", "gold", "jewels", "potions"}.
var corpse: Dictionary = {}
## Highest floor reached; the Tower Gate lets you start on any floor up to it (5 = Curupira).
var best_floor := 1
var curupira_defeated := false

var save_path := "user://save.json"
## Online: the server owns the character (online.gd: actions go to it, it sends the character
## back). Nothing is saved on the phone then, and the phone never sends the character.
var online := false
var rng := RandomNumberGenerator.new()


func _init() -> void:
	rng.randomize()
	new_game()


func new_game() -> void:
	gold = 0
	potions = 3
	jewels = GameData.jewel_dict()
	equipment = {"weapon": GameData.starter_weapon()}
	bag = []
	level = 1
	xp = 0
	xp_to_next = GameData.xp_to_next(1)
	stats = GameData.BASE_STATS.duplicate()
	points = 0
	vault = []
	vault_gold = 0
	vault_jewels = GameData.jewel_dict()
	corpse = {}
	best_floor = 1
	curupira_defeated = false


func max_hp() -> float:
	return GameData.hero_max_hp(level, int(stats["vit"]))


## Agility + armor of everything worn.
func defense() -> float:
	return GameData.agility_defense(int(stats["agi"])) + armor()


## Spends attribute points. Returns "" or the reason it failed.
func add_stat(id: String, amount := 1) -> String:
	if not stats.has(id):
		return "Unknown attribute."
	amount = mini(amount, points)
	if amount <= 0:
		return "No points left. You get %d on every level up." % GameData.POINTS_PER_LEVEL
	stats[id] = int(stats[id]) + amount
	points -= amount
	notify()
	return ""


func notify() -> void:
	changed.emit()


# ------------------------------------------------------------------ items

func bag_full() -> bool:
	return bag_used() >= BAG_SIZE


## Squares taken in the bag: items plus one per jewel stack.
func bag_used() -> int:
	return bag.size() + jewel_stacks(jewels)


## How many jewel kinds there are in `d` (each one is a stack, one square).
static func jewel_stacks(d: Dictionary) -> int:
	var n := 0
	for k in d:
		if int(d[k]) > 0:
			n += 1
	return n


func add_to_bag(w: Dictionary) -> bool:
	if bag_full():
		return false
	bag.append(w)
	notify()
	return true


func add_jewel(kind: String, amount := 1) -> void:
	jewels[kind] = jewels.get(kind, 0) + amount
	notify()


## The item at `where` ("bag" index or "worn" slot), or {}.
func item_at(where: String, key) -> Dictionary:
	if where == "bag":
		return bag[key] if key is int and key >= 0 and key < bag.size() else {}
	if where == "worn":
		return equipment.get(key, {})
	return {}


## Uses a crafting jewel (Jade, Amber, Pearl, Emerald, Garnet) on an item in the bag or worn.
## Returns {"ok": bool, "message": String}.
func use_jewel(where: String, key, jewel: String, rng: RandomNumberGenerator) -> Dictionary:
	var item := item_at(where, key)
	if jewels.get(jewel, 0) <= 0:
		return {"ok": false, "message": "You have no %s." % GameData.JEWELS.get(jewel, {}).get("name", "jewel")}
	var problem := GameData.craft_problem(item, jewel)
	if problem != "":
		return {"ok": false, "message": problem}
	jewels[jewel] -= 1
	var msg := GameData.craft(item, jewel, rng)
	notify()
	save()
	return {"ok": true, "message": msg}


func sell(index: int) -> int:
	if index < 0 or index >= bag.size():
		return 0
	var value := GameData.item_value(bag[index])
	gold += value
	bag.remove_at(index)
	notify()
	return value


func buy_price(w: Dictionary) -> int:
	if w.has("price"):
		return int(w["price"])  # online: the server's price
	if w.has("test_price"):
		return int(w["test_price"])  # temporary test stock (main.TEST_SETS_IN_SHOP)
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
	stock[index].erase("test_price")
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


## What upgrading `item` (default: the weapon) needs. {"maxed": true} when it can't go further
## (or is an amulet / ring, which can't be upgraded at all: "jewelry": true).
func upgrade_info(item: Dictionary = {}) -> Dictionary:
	if item.is_empty():
		item = weapon
	if not GameData.can_upgrade(item):
		return {"maxed": true, "jewelry": true}
	var rule := GameData.upgrade_rule(int(item["plus"]))
	if rule.is_empty():
		return {"maxed": true}
	var info := rule.duplicate()
	info["maxed"] = false
	info["have"] = jewels.get(rule["jewel"], 0)
	info["can"] = info["have"] > 0 and gold >= rule["fee"]
	return info


## Tries to upgrade an item: worn (`key` = slot, default the weapon) or in the bag (`key` =
## index). Any weapon or armor piece; never amulets or rings.
## Returns {result: "success"|"fail"|"drop"|"destroyed"|"error", message}.
func upgrade(where := "worn", key = "weapon") -> Dictionary:
	var item := item_at(where, key)
	if item.is_empty():
		return {"result": "error", "message": "Nothing to upgrade."}
	var info := upgrade_info(item)
	if info.get("jewelry", false):
		return {"result": "error", "message": "Amulets and rings can't be upgraded."}
	if info.get("maxed", false):
		return {"result": "error", "message": "This can't be improved any further."}
	var jewel_name: String = GameData.JEWELS[info["jewel"]]["name"]
	if info["have"] <= 0:
		return {"result": "error", "message": "You need a %s." % jewel_name}
	if gold < info["fee"]:
		return {"result": "error", "message": "Not enough gold."}
	jewels[info["jewel"]] -= 1
	gold -= info["fee"]
	var is_weapon := GameData.item_slot(item) == "weapon"
	var result := {}
	if rng.randf() < info["chance"]:
		item["plus"] = int(item["plus"]) + 1
		result = {"result": "success", "message": "Success! %s" % (GameData.weapon_label(item) if is_weapon else GameData.item_label(item))}
	else:
		match info["fail"]:
			"drop":
				item["plus"] = max(0, int(item["plus"]) - 1)
				result = {"result": "drop", "message": "The jewel cracked... it dropped to +%d." % item["plus"]}
			"destroy":
				var lost: String = item["name"]
				if where == "worn" and key == "weapon":
					weapon = GameData.starter_weapon()
					result = {"result": "destroyed", "message": "The Abyss consumed your %s! You're left with a rusty facão." % lost}
				else:
					if where == "worn":
						equipment.erase(key)
					else:
						bag.remove_at(key)
					result = {"result": "destroyed", "message": "The Abyss consumed your %s!" % lost}
			_:
				result = {"result": "fail", "message": "The upgrade failed."}
	notify()
	return result


# ------------------------------------------------------------------ progress

func add_xp(amount: int) -> int:
	var levels := 0
	xp += amount
	while xp >= xp_to_next and level < GameData.MAX_LEVEL:
		xp -= xp_to_next
		level += 1
		levels += 1
		points += GameData.POINTS_PER_LEVEL
		xp_to_next = GameData.xp_to_next(level)
	notify()
	return levels


## Takes an item out of the bag (to drop it on the ground). Returns it, or {}.
## Moves a bag item to another square (the ones after it shift). `to` past the end = last.
func move_in_bag(from: int, to: int) -> void:
	if from < 0 or from >= bag.size():
		return
	var item: Dictionary = bag[from]
	bag.remove_at(from)
	bag.insert(clampi(to, 0, bag.size()), item)
	notify()


func take_from_bag(index: int) -> Dictionary:
	if index < 0 or index >= bag.size():
		return {}
	var item: Dictionary = bag[index]
	bag.remove_at(index)
	notify()
	return item


# ------------------------------------------------------------------ hardcore death

## Everything the hero carries stays on the floor where he died (`dist` = how many cells from
## the floor's start). He wakes up with only a rusty facão. Any older corpse is lost forever.
## Returns {"items", "gold", "lost_old"}.
func die(floor_num: int, dist: int) -> Dictionary:
	var lost_old := has_corpse()
	var worn := {}
	for slot in equipment:
		if not equipment[slot].is_empty() and not GameData.is_starter(equipment[slot]):
			worn[slot] = equipment[slot]
	corpse = {"floor": floor_num, "dist": dist, "equipment": worn, "bag": bag.duplicate(),
		"gold": gold, "jewels": jewels.duplicate(), "potions": potions}
	var count := worn.size() + bag.size()
	equipment = {"weapon": GameData.starter_weapon()}
	bag = []
	gold = 0
	jewels = GameData.jewel_dict()
	potions = 0
	if not has_corpse():
		corpse = {}
	notify()
	return {"items": count, "gold": int(corpse.get("gold", 0)), "lost_old": lost_old}


func has_corpse() -> bool:
	if corpse.is_empty():
		return false
	var jewel_total := 0
	for k in corpse.get("jewels", {}):
		jewel_total += int(corpse["jewels"][k])
	return not corpse.get("equipment", {}).is_empty() or not corpse.get("bag", []).is_empty() \
		or int(corpse.get("gold", 0)) > 0 or jewel_total > 0 or int(corpse.get("potions", 0)) > 0


func corpse_item_count() -> int:
	return corpse.get("equipment", {}).size() + corpse.get("bag", []).size()


## Picks up the remains: gold, jewels and potions, then the gear. Worn gear goes back on when
## the slot is empty or only has the rusty facão; the rest goes to the bag. What doesn't fit
## stays in the corpse. Returns {"items": taken, "gold", "left": items still in the corpse}.
func recover_corpse() -> Dictionary:
	if corpse.is_empty():
		return {"items": 0, "gold": 0, "left": 0}
	var got_gold := int(corpse.get("gold", 0))
	gold += got_gold
	for k in corpse.get("jewels", {}):
		jewels[k] = jewels.get(k, 0) + int(corpse["jewels"][k])
	var spare: int = int(corpse.get("potions", 0)) - (MAX_POTIONS - potions)
	potions = mini(MAX_POTIONS, potions + int(corpse.get("potions", 0)))
	gold += maxi(0, spare) * 10
	var taken := 0
	var leftovers: Array = []
	var worn: Dictionary = corpse.get("equipment", {})
	for slot in worn:
		var current: Dictionary = equipment.get(slot, {})
		if current.is_empty() or GameData.is_starter(current):
			equipment[slot] = worn[slot]
			taken += 1
		else:
			leftovers.append(worn[slot])
	leftovers.append_array(corpse.get("bag", []))
	var left: Array = []
	for item in leftovers:
		if bag_full():
			left.append(item)
		else:
			bag.append(item)
			taken += 1
	if left.is_empty():
		corpse = {}
	else:
		corpse = {"floor": corpse["floor"], "dist": corpse["dist"], "equipment": {}, "bag": left,
			"gold": 0, "jewels": {}, "potions": 0}
	notify()
	return {"items": taken, "gold": got_gold, "left": left.size()}


# ------------------------------------------------------------------ vault

func vault_full() -> bool:
	return vault_used() >= VAULT_SIZE


func vault_used() -> int:
	return vault.size() + jewel_stacks(vault_jewels)


## Bag -> vault. Returns "" or the reason it failed.
func store(index: int) -> String:
	if index < 0 or index >= bag.size():
		return "Not available."
	if vault_full():
		return "The vault is full."
	vault.append(bag[index])
	bag.remove_at(index)
	notify()
	return ""


## Worn item -> vault (not the weapon: you always keep one).
func store_worn(slot: String) -> String:
	if slot == "weapon":
		return "Keep your weapon. Store a weapon from your bag instead."
	if equipment.get(slot, {}).is_empty():
		return "Nothing worn there."
	if vault_full():
		return "The vault is full."
	vault.append(equipment[slot])
	equipment.erase(slot)
	notify()
	return ""


## Vault -> bag.
func take(index: int) -> String:
	if index < 0 or index >= vault.size():
		return "Not available."
	if bag_full():
		return "Your bag is full."
	bag.append(vault[index])
	vault.remove_at(index)
	notify()
	return ""


## Moves gold between the purse and the vault (positive = deposit, negative = withdraw).
func move_gold(amount: int) -> int:
	if amount > 0:
		amount = mini(amount, gold)
	else:
		amount = -mini(-amount, vault_gold)
	gold -= amount
	vault_gold += amount
	notify()
	return amount


## Stores (true) or takes back (false) every jewel.
## Moves one jewel stack between the bag and the vault.
func move_jewel(id: String, deposit: bool) -> void:
	if deposit:
		vault_jewels[id] = vault_jewels.get(id, 0) + jewels.get(id, 0)
		jewels[id] = 0
	else:
		jewels[id] = jewels.get(id, 0) + vault_jewels.get(id, 0)
		vault_jewels[id] = 0
	notify()


func move_jewels(deposit: bool) -> void:
	for k in jewels.keys():
		if deposit:
			vault_jewels[k] = vault_jewels.get(k, 0) + jewels[k]
			jewels[k] = 0
		else:
			jewels[k] += vault_jewels.get(k, 0)
			vault_jewels[k] = 0
	notify()


# ------------------------------------------------------------------ save / load

func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION, "gold": gold, "potions": potions, "jewels": jewels,
		"equipment": equipment, "bag": bag, "level": level, "xp": xp,
		"stats": stats, "points": points, "vault": vault, "vault_gold": vault_gold,
		"vault_jewels": vault_jewels, "corpse": corpse,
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
	level = clampi(int(d.get("level", 1)), 1, GameData.MAX_LEVEL)
	xp_to_next = GameData.xp_to_next(level)
	xp = clampi(int(d.get("xp", 0)), 0, xp_to_next - 1)
	if d.has("stats"):
		for k in stats:
			stats[k] = int(d["stats"].get(k, stats[k]))
		points = int(d.get("points", 0))
	else:  # saves before attributes existed: give the points of every level gained so far
		points = GameData.POINTS_PER_LEVEL * (level - 1)
	vault = []
	for w in d.get("vault", []):
		vault.append(_fix_item(w))
	vault_gold = int(d.get("vault_gold", 0))
	for k in vault_jewels.keys():
		vault_jewels[k] = int(d.get("vault_jewels", {}).get(k, 0))
	corpse = {}
	var c: Dictionary = d.get("corpse", {})
	if not c.is_empty():
		var worn := {}
		for slot in c.get("equipment", {}):
			worn[slot] = _fix_item(c["equipment"][slot])
		var cbag: Array = []
		for w in c.get("bag", []):
			cbag.append(_fix_item(w))
		var cj := {}
		for k in c.get("jewels", {}):
			cj[k] = int(c["jewels"][k])
		corpse = {"floor": int(c.get("floor", 1)), "dist": int(c.get("dist", 0)), "equipment": worn,
			"bag": cbag, "gold": int(c.get("gold", 0)), "jewels": cj, "potions": int(c.get("potions", 0))}
	best_floor = int(d.get("best_floor", 1))
	curupira_defeated = bool(d.get("curupira_defeated", false))


## JSON turns ints into floats and older saves may miss fields (v1 weapons had no base/slot).
func _fix_item(w: Dictionary) -> Dictionary:
	var rarity: String = w.get("rarity", "common")
	var slot: String = w.get("slot", "weapon")
	var base: String = w.get("base", "")
	if not GameData.ITEM_BASES.has(base):
		base = GameData.guess_base({"name": w.get("name", ""), "slot": slot})
	if not GameData.MAX_DURABILITY.has(rarity):
		rarity = "common"
	var max_dur: float = float(w.get("max_durability", GameData.MAX_DURABILITY[rarity]))
	var affixes: Array = []
	for a in w.get("affixes", []):
		if GameData.AFFIXES.has(a.get("id", "")):
			affixes.append({"id": a["id"], "value": int(a.get("value", 0))})
	var item := {
		"base": base, "slot": slot, "name": GameData.ITEM_BASES.get(base, {}).get("name", str(w.get("name", "?"))), "rarity": rarity,
		"plus": int(w.get("plus", 0)), "durability": float(w.get("durability", max_dur)), "max_durability": max_dur,
		"affixes": affixes, "ilvl": int(w.get("ilvl", 1)), "life": int(w.get("life", 0)),
	}
	if w.get("starter", false) or w.get("name", "") == GameData.LEGACY_STARTER_NAME:
		item["starter"] = true
	if slot == "weapon":
		item["damage"] = float(w.get("damage", 8.0))
	else:
		item["armor"] = float(w.get("armor", 3.0))
	return item


func save() -> void:
	if online:
		return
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
