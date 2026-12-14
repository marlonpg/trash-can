extends SceneTree
## Automated play-through of the game (run headless):
##   godot --headless --path . -s res://tests/smoke_test.gd
## Part 1: camp, NPC panels, and all GameState rules (upgrades, repair, shop, save/load).
## Part 2: gate -> floors 1-2 (secret chest, key, door) -> Curupira -> victory -> camp.
## Part 3: retreat to camp, death -> camp. Exits with code 1 on any failed check.
## Uses its own save file, so your real save is never touched.

const GameState := preload("res://scripts/game_state.gd")
const GameData := preload("res://scripts/game_data.gd")
const Telegraph := preload("res://scripts/telegraph.gd")
const TEST_SAVE := "user://test_save.json"

var main: Node
var step := 0
var wait := 0
var failures: Array[String] = []
var frame := 0


func _initialize() -> void:
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func check(cond: bool, msg: String) -> void:
	if cond:
		print("  ok   ", msg)
	else:
		print("  FAIL ", msg)
		failures.append(msg)


func enemies() -> Array:
	return get_nodes_in_group("enemies")


func pickups(kind: String) -> Array:
	var out := []
	for c in main._level.get_children():
		if c.get("kind") == kind and not c.is_queued_for_deletion():
			out.append(c)
	return out


func tp(pos: Vector3) -> void:
	main.player.global_position = Vector3(pos.x, 0, pos.z)


func _process(_delta: float) -> bool:
	frame += 1
	if frame > 8000:
		check(false, "test timed out at step %d" % step)
		return _finish()
	if wait > 0:
		wait -= 1
		return false
	match step:
		0:
			print("Camp")
			check(main.in_camp and main.floor_num == 0, "game starts in the survivors' camp")
			check(enemies().is_empty(), "no monsters in the camp")
			tp(main.Camp.NPCS["blacksmith"]["pos"] + Vector3(1.5, 0, 1.0))
			step = 1
			wait = 3
		1:
			check(main._interact_id == "blacksmith", "standing near Raimundo offers TALK (got '%s')" % main._interact_id)
			check(main.hud.touch.action_label == "TALK", "attack button becomes TALK")
			main._interact()
			step = 2
			wait = 3
		2:
			check(main.camp_ui.is_open(), "blacksmith panel opens")
			main.camp_ui.close_panel()
			for id in ["merchant", "healer", "gate"]:
				main.camp_ui.open(id)
				check(main.camp_ui.is_open(), "%s panel opens" % id)
				main.camp_ui.close_panel()
			check(main.camp_ui.stock.size() == 4, "river trader has 4 items for sale")
			test_state_rules()
			test_equipment_visuals()
			step = 3
			wait = 3
		3:
			print("Tower")
			main.state.new_game()
			main.state.notify()
			main.camp_ui.enter_tower.emit(1)
			step = 4
			wait = 3
		4:
			check(not main.in_camp and main.floor_num == 1, "Tower Gate leads to floor 1")
			check(enemies().size() == 8, "floor 1 has 8 monsters (got %d)" % enemies().size())
			test_floor_features()
			main.state.weapon = GameData.starter_weapon()
			main.state.notify()
			var e = enemies()[0]
			tp(e.global_position + Vector3(1.2, 0, 0))
			step = 5
			wait = 2
		5:
			var e = enemies()[0]
			var before: float = e.hp
			var dur_before: float = main.state.weapon["durability"]
			main.player.attack()
			check(e.hp < before, "player attack auto-aims and damages a monster")
			check(main.state.weapon["durability"] < dur_before, "hitting wears the weapon's durability")
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			step = 6
			wait = 20
		6:
			check(main._secret_found and pickups("chest").size() == 1, "secret chest revealed after clearing the floor")
			tp(pickups("chest")[0].global_position)
			step = 7
			wait = 5
		7:
			var jewels_before: int = main.state.jewels["lapis"] + main.state.jewels["carnelian"] + main.state.jewels["obsidian"]
			for kind in ["gold", "potion", "jewel", "item"]:
				for p in pickups(kind):
					tp(p.global_position)
					p._process(0.016)
			var jewels_after: int = main.state.jewels["lapis"] + main.state.jewels["carnelian"] + main.state.jewels["obsidian"]
			check(jewels_after > jewels_before, "chest jewel collected into the jewel pouch")
			tp(main._door.global_position)
			step = 8
			wait = 5
		8:
			check(main.floor_num == 1, "locked door does not open without key")
			tp(pickups("key")[0].global_position)
			step = 9
			wait = 5
		9:
			check(main.has_key, "key collected")
			tp(main._door.global_position)
			step = 10
			wait = 5
		10:
			check(main.floor_num == 2, "door with key leads to floor 2")
			var e = enemies()[0]
			tp(e.global_position + Vector3(3, 0, 0))
			main.player.hp = 99999.0
			main.player.max_hp = 99999.0
			step = 11
			wait = 240
		11:
			check(not main.player.dead, "monster AI ran for 4s without errors")
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			tp(pickups("key")[0].global_position)
			step = 12
			wait = 5
		12:
			tp(main._door.global_position)
			step = 13
			wait = 5
		13:
			print("Boss")
			check(main.floor_num == 3 and main._boss != null, "reached Curupira")
			check(main.state.best_floor == 3, "floor 3 checkpoint unlocked")
			main.player.max_hp = 100.0
			main.player.hp = 100.0
			tp(main._boss.global_position + Vector3(0, 0, 6))
			step = 14
			wait = 330
		14:
			check(main.player.hp < 100.0 or main.player.dead, "boss dealt damage")
			main.player.revive()
			main.player.hp = 99999.0
			main.player.max_hp = 99999.0
			var b = main._boss
			b.take_damage(b.max_hp * 0.35, b.global_position + Vector3(1, 0, 0))
			step = 15
			wait = 3
		15:
			check(enemies().size() == 4, "boss summoned 3 animals at 70% HP")
			var b = main._boss
			b.take_damage(b.max_hp * 0.4, b.global_position + Vector3(1, 0, 0))
			step = 16
			wait = 3
		16:
			check(main._boss._enraged and enemies().size() >= 7, "boss enraged + second summon")
			var b = main._boss
			b.take_damage(99999.0, b.global_position + Vector3(1, 0, 0))
			step = 17
			wait = 20
		17:
			check(enemies().is_empty() and main._door_open, "boss dead, door open")
			check(main.state.curupira_defeated, "Curupira defeat saved")
			tp(main._door.global_position)
			step = 18
			wait = 5
		18:
			check(main.hud._overlay.visible and main.hud._overlay_title.text.begins_with("THE JUNGLE"), "victory screen")
			main.hud.overlay_button_pressed.emit()
			step = 19
			wait = 5
		19:
			check(main.in_camp, "victory returns to the camp")
			print("Retreat + death")
			main.camp_ui.enter_tower.emit(3)
			step = 20
			wait = 3
		20:
			check(main.floor_num == 3, "checkpoint lets you start at floor 3")
			main.hud.camp_button_pressed.emit()
			step = 21
			wait = 3
		21:
			check(main.in_camp, "RETURN TO CAMP button works")
			main.camp_ui.enter_tower.emit(1)
			step = 22
			wait = 3
		22:
			main.state.gold = 100
			main.player.max_hp = 100.0
			main.player.hp = 100.0
			main.player.take_damage(99999.0)
			step = 23
			wait = 3
		23:
			check(main.hud._overlay_title.text == "YOU DIED", "death screen shown")
			check(main.state.gold == 90, "death costs 10%% gold (gold %d)" % main.state.gold)
			main.hud.overlay_button_pressed.emit()
			step = 24
			wait = 3
		24:
			check(main.in_camp and not main.player.dead and main.player.hp == main.player.max_hp, "wake up in the camp at full HP")
			var saved := GameState.new()
			saved.save_path = TEST_SAVE
			check(saved.load_save() and saved.best_floor == 3 and saved.curupira_defeated, "progress saved to disk")
			return _finish()
	return false


## Champions, altars, burning ground and affix stats on a live floor.
func test_floor_features() -> void:
	print("Affixes / champions / altars")
	var p = main.player
	var base_pos: Vector3 = p.global_position
	p.max_hp = 99999.0
	p.hp = 50000.0

	# --- affix stats on the player
	var w := GameData.make_weapon("Test", 10.0, "rare", [
		{"id": "dmg_pct", "value": 50}, {"id": "life", "value": 40}, {"id": "speed", "value": 25},
		{"id": "light", "value": 3}, {"id": "thorns", "value": 7}, {"id": "leech", "value": 10}])
	main.state.weapon = GameData.make_weapon("Plain", 10.0, "rare")
	main.state.notify()
	var dmg_plain: float = p.damage()
	var cd_plain: float = p.attack_cooldown()
	var hp_plain: float = p.full_max_hp()
	var light_plain: float = p.light_radius()
	main.state.weapon = w
	main.state.notify()
	check(absf(p.damage() - dmg_plain * 1.5) < 0.01, "+50% damage affix")
	check(p.full_max_hp() == hp_plain + 40.0 and p.max_hp == p.full_max_hp(), "+40 life affix raises max HP")
	check(p.attack_cooldown() < cd_plain, "attack speed affix shortens the cooldown")
	check(p.light_radius() == light_plain + 3.0, "light radius affix makes the torch bigger")

	# --- champions
	var spot := base_pos + Vector3(2, 0, 0)
	main._spawn_enemy("boa", spot, "pedra")
	var stone = enemies().back()
	check(stone.champion == "pedra" and stone.display_name.ends_with("Pele de Pedra"), "champion spawned with a name")
	var normal_hp: float = GameData.scaled_enemy(GameData.ENEMIES["boa"], 1)["hp"]
	check(absf(stone.max_hp - normal_hp * 2.5) < 0.01, "champions have 2.5x life")
	var before: float = stone.hp
	stone.take_damage(20.0, spot)
	check(absf((before - stone.hp) - 10.0) < 0.01, "Pele de Pedra takes half damage")
	var hp_pre_thorns: float = stone.hp
	stone._deal_damage(p, 1.0)
	check(absf((hp_pre_thorns - stone.hp) - 3.5) < 0.01, "thorns affix hurts the attacker (7, halved by stone skin)")
	var hp_before: float = p.hp
	p._hit(stone, 100.0)
	check(p.hp > hp_before, "life steal affix heals on hit")
	stone.take_damage(999999.0, spot)

	main._spawn_enemy("jaguar", spot, "vampirico")
	var vamp = enemies().back()
	vamp.take_damage(50.0, spot)
	var vhp: float = vamp.hp
	vamp._deal_damage(p, 20.0)
	check(vamp.hp > vhp, "Vampírico champion heals by hitting")
	vamp.take_damage(999999.0, spot)

	var drops_before: int = main._level.get_child_count()
	main._spawn_enemy("monkey", spot, "ardente")
	var fiery = enemies().back()
	fiery.take_damage(999999.0, spot)
	check(main._fires.size() == 1, "Ardente champion leaves burning ground")
	check(main._level.get_child_count() > drops_before, "champion drops extra loot")
	tp(spot)
	p.hp = 1000.0
	main._fire_tick = 0.0
	main._update_fires(0.1)
	check(p.hp < 1000.0, "burning ground hurts the player")
	main._update_fires(10.0)
	check(main._fires.is_empty(), "burning ground fades away")

	# --- telegraphed attacks: the marker shows the area, and only that area gets hit
	print("Telegraphs")
	var fwd := Vector3(0, 0, 1)
	check(Telegraph.in_cone(Vector3(0, 0, 2), Vector3.ZERO, fwd, 2.5, 110.0), "cone: target in front is hit")
	check(not Telegraph.in_cone(Vector3(0, 0, -2), Vector3.ZERO, fwd, 2.5, 110.0), "cone: target behind is safe")
	check(not Telegraph.in_cone(Vector3(0, 0, 4), Vector3.ZERO, fwd, 2.5, 110.0), "cone: target out of reach is safe")
	check(Telegraph.in_line(Vector3(0.2, 0, 4), Vector3.ZERO, fwd, 6.0, 1.0), "line: target on the path is hit")
	check(not Telegraph.in_line(Vector3(2, 0, 4), Vector3.ZERO, fwd, 6.0, 1.0), "line: target beside the path is safe")
	main._spawn_enemy("boa", base_pos + Vector3(2, 0, 0), "")
	var biter = enemies().back()
	tp(base_pos + Vector3(0.5, 0, 0))
	var markers_before: int = main._level.get_child_count()
	biter._melee_windup(p)
	check(biter._winding_up and main._level.get_child_count() == markers_before + 1, "melee wind-up draws a cone on the ground")
	var hp_dodge: float = p.hp
	tp(base_pos + Vector3(4.5, 0, 0))  # stepped behind the snake
	biter._finish_windup(p)
	check(p.hp == hp_dodge, "stepping out of the cone dodges the bite")
	tp(base_pos + Vector3(0.5, 0, 0))
	biter._melee_windup(p)
	biter._finish_windup(p)
	check(p.hp < hp_dodge, "staying in the cone gets you bitten")
	biter.take_damage(999999.0, biter.global_position)
	main._spawn_enemy("jaguar", base_pos + Vector3(5, 0, 0), "")
	var cat = enemies().back()
	cat._pounce_windup(p)
	check(cat._winding_up and cat._dash_timer == 0.0, "jaguar shows its leap path before pouncing")
	cat._start_pounce()
	check(cat._dash_timer > 0.0 and cat._dash_dir.is_equal_approx(cat._attack_dir), "the pounce follows the marked path")
	cat.take_damage(999999.0, cat.global_position)
	p.hp = 50000.0
	tp(base_pos)
	var shot = main.player.rig.tree.tree_root.get_node("attack")
	var thigh := NodePath()
	var chest := NodePath()
	var atk: Animation = main.player.rig.anim.get_animation("Attack")
	for i in atk.get_track_count():
		match atk.track_get_path(i).get_concatenated_subnames():
			"thigh.L": thigh = atk.track_get_path(i)
			"chest": chest = atk.track_get_path(i)
	check(shot.filter_enabled and shot.is_path_filtered(chest) and not shot.is_path_filtered(thigh),
		"attack animation drives the upper body only (legs keep running)")

	# --- altars: every one has a fixed, known effect
	check(main._altar != null, "every maze floor has an altar")
	main.state.weapon = GameData.starter_weapon()
	main.state.notify()
	var results := {}
	for id in GameData.ALTARS:
		main._altar_id = id
		main._altar_used = false
		p.reset_floor_buffs()
		main._floor_gold_bonus = 0.0
		p.hp = p.max_hp * 0.5
		main.state.potions = 0
		main.state.weapon["durability"] = 1.0
		var count_before: int = enemies().size()
		var pickups_before: int = pickups("jewel").size()
		main.activate_altar()
		match id:
			"sussurrante": results[id] = p.buff_damage == 1.5
			"lua": results[id] = p.buff_light > 0.0
			"ossos": results[id] = p.hp == p.max_hp and main.state.potions == 2
			"encharcado": results[id] = main.state.weapon["durability"] == main.state.weapon["max_durability"]
			"sangue": results[id] = main._floor_gold_bonus == 100.0 and p.hp < p.max_hp * 0.5 and p.hp >= 1.0
			"esquecido": results[id] = enemies().size() == count_before + 3 or pickups("jewel").size() == pickups_before + 1
		check(results[id], "%s works" % GameData.ALTARS[id]["name"])
		check(main._altar_used, "%s can only be used once" % GameData.ALTARS[id]["name"])
	# clean up ambushers, keep the original 8 monsters
	var all := enemies()
	for i in range(8, all.size()):
		all[i].take_damage(999999.0, all[i].global_position)
	p.reset_floor_buffs()
	p.max_hp = p.full_max_hp()
	p.hp = p.max_hp
	tp(base_pos)


## Pure rules tests on a separate GameState.
func test_state_rules() -> void:
	print("Rules")
	var s := GameState.new()
	s.save_path = "user://test_rules_save.json"
	s.rng.seed = 12345
	s.gold = 100000
	s.jewels = {"lapis": 6, "carnelian": 50, "obsidian": 50}
	var base := GameData.weapon_damage(s.weapon)
	for i in 6:
		var r: Dictionary = s.upgrade()
		if r["result"] != "success":
			check(false, "lapis upgrade %d should always succeed" % i)
	check(s.weapon["plus"] == 6 and s.jewels["lapis"] == 0, "Lapis of Dawn: +0 -> +6 always succeeds")
	check(GameData.weapon_damage(s.weapon) > base * 1.5, "upgrades raise damage")
	check(s.upgrade_info()["jewel"] == "carnelian", "+6 needs Carnelian of Fate")
	var drops := 0
	s.jewels["lapis"] = 50  # a drop from +6 to +5 needs Lapis again
	for i in 200:
		if s.weapon["plus"] >= 9:
			break
		var r: Dictionary = s.upgrade()
		if r["result"] == "drop":
			drops += 1
		elif r["result"] == "error":
			break
	check(s.weapon["plus"] == 9, "Carnelian reaches +9 (with %d level drops on the way)" % drops)
	check(drops > 0, "Carnelian failures drop a level")
	var destroyed := false
	for i in 50:
		if s.jewels["obsidian"] <= 0:
			break
		var r: Dictionary = s.upgrade()
		if r["result"] == "destroyed":
			destroyed = true
			break
	check(destroyed and s.weapon["name"] == "Facão Enferrujado" and s.weapon["plus"] == 0, "Obsidian failure destroys the weapon")
	var none := GameState.new()
	check(none.upgrade()["result"] == "error", "upgrade without jewels is refused")

	# durability & repair
	s.weapon["durability"] = 0.0
	var broken := GameData.weapon_damage(s.weapon)
	s.weapon["durability"] = 10.0
	check(absf(broken * 2.0 - GameData.weapon_damage(s.weapon)) < 0.01, "broken weapon deals half damage")
	var cost: int = s.repair_cost()
	var g: int = s.gold
	check(cost > 0 and s.repair() == "" and s.gold == g - cost and s.weapon["durability"] == s.weapon["max_durability"], "repair restores durability for gold")
	check(s.repair() != "", "repairing a perfect weapon is refused")

	# shop
	var stock := [GameData.random_weapon(2, s.rng)]
	var price: int = s.buy_price(stock[0])
	g = s.gold
	check(s.buy(stock, 0) == "" and s.bag.size() == 1 and stock.is_empty() and s.gold == g - price, "buy a weapon from the trader")
	var equipped_name: String = s.weapon["name"]
	s.equip(0)
	check(s.bag[0]["name"] == equipped_name, "equip swaps the weapon with the bag")
	g = s.gold
	var value: int = s.sell(0)
	check(value > 0 and s.gold == g + value and s.bag.is_empty(), "sell from the bag")
	for i in GameState.BAG_SIZE:
		s.add_to_bag(GameData.starter_weapon())
	check(not s.add_to_bag(GameData.starter_weapon()), "bag holds at most %d items" % GameState.BAG_SIZE)
	s.potions = 0
	g = s.gold
	check(s.buy_potion() == "" and s.potions == 1 and s.gold == g - GameState.POTION_PRICE, "buy a potion from the healer")
	s.gold = 0
	check(s.buy_potion() != "", "can't buy without gold")

	# affixes
	var rare := GameData.random_weapon(3, s.rng, 100000.0)
	check(rare["rarity"] == "rare" and rare["affixes"].size() >= 3 and rare["affixes"].size() <= 4, "rare items get 3-4 affixes (%d)" % rare["affixes"].size())
	var ids := {}
	for a in rare["affixes"]:
		ids[a["id"]] = true
	check(ids.size() == rare["affixes"].size(), "no duplicate affixes on an item")
	var line0: String = GameData.affix_lines(rare)[0]
	check(GameData.affix_lines(rare).size() == rare["affixes"].size() and not "%d" in line0 and line0.length() > 4, "affix text renders (%s)" % line0)
	var found_magic := false
	for i in 50:
		var m := GameData.random_weapon(1, s.rng, 300.0)
		if m["rarity"] == "magic":
			found_magic = true
			check(m["affixes"].size() >= 1 and m["affixes"].size() <= 2, "magic items get 1-2 affixes")
			break
	check(found_magic, "magic find produces magic items")
	s.bag[0] = rare

	# save / load round trip
	s.gold = 777
	s.weapon["plus"] = 4
	s.save()
	var t := GameState.new()
	t.save_path = s.save_path
	check(t.load_save() and t.gold == 777 and t.weapon["plus"] == 4 and typeof(t.weapon["plus"]) == TYPE_INT and t.bag.size() == GameState.BAG_SIZE, "save/load round trip")
	check(t.bag[0]["affixes"].size() == rare["affixes"].size() and typeof(t.bag[0]["affixes"][0]["value"]) == TYPE_INT, "affixes survive save/load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(s.save_path))

	# equipment slots
	print("Equipment")
	var e := GameState.new()
	e.save_path = "user://test_equip.json"
	check(e.equipment.keys() == ["weapon"], "a new game starts with only a weapon equipped")
	var helm := GameData.random_armor("helmet", 2, e.rng)
	check(GameData.item_slot(helm) == "helmet" and helm["armor"] > 0 and GameData.item_model(helm) != "", "helmets drop with armor and a model")
	e.add_to_bag(helm)
	e.equip(0)
	check(e.equipment["helmet"] == helm and e.bag.is_empty(), "equipping a helmet fills the empty slot")
	check(e.armor() > 0.0, "worn helmet gives armor (%.1f)" % e.armor())
	var helm2 := GameData.make_armor("capuz", "Capuz de Couro", 3.0, "common")
	e.add_to_bag(helm2)
	e.equip(0)
	check(e.equipment["helmet"] == helm2 and e.bag[0] == helm, "equipping swaps with the item in the same slot")
	check(e.equipment["weapon"]["name"] == "Facão Enferrujado", "the weapon slot is not touched by a helmet")
	check(e.unequip("weapon") != "", "the weapon can't be taken off")
	check(e.unequip("helmet") == "" and not e.equipment.has("helmet") and e.bag.size() == 2, "helmet can be taken off into the bag")
	e.equip(0)
	e.save()
	var e2 := GameState.new()
	e2.save_path = e.save_path
	check(e2.load_save() and e2.equipment.get("helmet", {}).get("base", "") == helm["base"] and typeof(e2.equipment["helmet"]["plus"]) == TYPE_INT, "equipment survives save/load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(e.save_path))
	# old (v1) saves: a single weapon without base/slot
	var legacy := GameState.new()
	legacy.from_dict({"version": 1, "gold": 5, "weapon": {"name": "Machado Cruel", "damage": 12.0, "rarity": "magic", "plus": 2.0},
		"bag": [{"name": "Presa de Jaguar", "damage": 20.0, "rarity": "rare"}]})
	check(legacy.weapon["base"] == "machado" and legacy.weapon["slot"] == "weapon" and legacy.weapon["plus"] == 2, "v1 saves load: weapon base guessed from its name")
	check(GameData.item_model(legacy.bag[0]) != "", "v1 rare weapons get a model")
	var slots_seen := {}
	for i in 200:
		slots_seen[GameData.item_slot(GameData.random_item(3, e.rng))] = true
	check(slots_seen.has("weapon") and slots_seen.has("helmet"), "drops include weapons and helmets")
	var missing: Array = []
	for id in GameData.ITEM_BASES:
		if not ResourceLoader.exists("res://assets/models/items/%s.glb" % GameData.ITEM_BASES[id]["model"]):
			missing.append(id)
	check(missing.is_empty(), "every item base has a 3D model %s" % str(missing))
	check(GameData.armor_reduction(40.0) == 0.5 and GameData.armor_reduction(0.0) == 0.0, "armor reduction formula")


## What the hero wears is shown on the model (Mu Online style).
func test_equipment_visuals() -> void:
	print("Equipment on the character")
	var p = main.player
	var rig = p.rig
	var st = main.state
	for socket in ["socket_hand_R", "socket_hand_L", "socket_head", "socket_back"]:
		check(rig.has_socket(socket), "hero model has %s" % socket)
	var wn = rig.item_node("weapon")
	check(wn != null and wn.get_parent().name == "socket_hand_R", "the equipped facão is in the right hand")
	check(rig.part_visible("Hood"), "the hood shows when no helmet is worn")
	check(rig.item_node("helmet") == null, "no helmet node without a helmet")

	var sword := GameData.make_weapon("Espada Teste", 12.0, "common", [], "espada")
	st.equip_item(sword)
	st.notify()
	check(rig._equipped["weapon"]["key"].begins_with("espada/"), "equipping a sword swaps the model in the hand")
	check(rig.item_node("weapon") != wn, "the old weapon model is removed")

	var hp_before: float = p.hp
	p.take_damage(20.0)
	var loss_bare: float = hp_before - p.hp
	var helm := GameData.make_armor("elmo_cornudo", "Elmo Cornudo", 9.0, "common")
	st.equip_item(helm)
	st.notify()
	var hn = rig.item_node("helmet")
	check(hn != null and hn.get_parent().name == "socket_head", "a helmet appears on the head")
	check(not rig.part_visible("Hood"), "the helmet hides the hood")
	check(hn.find_children("*", "MeshInstance3D", true, false)[0].layers == 2, "worn items use the hero's render layer")
	hp_before = p.hp
	p.take_damage(20.0)
	check(hp_before - p.hp < loss_bare - 0.5, "armor reduces damage (%.1f -> %.1f)" % [loss_bare, hp_before - p.hp])
	rig.flash(false)  # end the hit flash so the glow checks see the real overlay

	st.weapon["plus"] = 9
	st.notify()
	var mesh = rig.item_node("weapon").find_children("*", "MeshInstance3D", true, false)[0]
	check(mesh.material_overlay != null and mesh.material_overlay.blend_mode == BaseMaterial3D.BLEND_MODE_ADD, "a +9 weapon glows (Mu style)")
	st.weapon["plus"] = 3
	st.notify()
	mesh = rig.item_node("weapon").find_children("*", "MeshInstance3D", true, false)[0]
	check(mesh.material_overlay == null, "a +3 weapon does not glow")

	st.unequip("helmet")
	st.notify()
	check(rig.item_node("helmet") == null and rig.part_visible("Hood"), "taking off the helmet shows the hood again")
	st.bag.clear()
	st.weapon = GameData.starter_weapon()
	p.hp = p.max_hp
	st.notify()


func _finish() -> bool:
	print("")
	if failures.is_empty():
		print("ALL CHECKS PASSED")
	else:
		print("%d CHECK(S) FAILED" % failures.size())
	if FileAccess.file_exists(TEST_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
	quit(1 if not failures.is_empty() else 0)
	return true
