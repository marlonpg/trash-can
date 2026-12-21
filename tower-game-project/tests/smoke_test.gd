extends SceneTree
## Automated play-through of the game (run headless):
##   godot --headless --path . -s res://tests/smoke_test.gd
## Part 1: camp, NPC panels, and all GameState rules (upgrades, repair, shop, save/load).
## Part 2: gate -> floors 1-4 (secret chest, key from the floor boss, door) -> Curupira (floor 5) -> victory -> camp.
## Part 3: retreat to camp, hardcore death -> camp -> recover the remains.
## Exits with code 1 on any failed check.
## Uses its own save file, so your real save is never touched.

const GameState := preload("res://scripts/game_state.gd")
const CharacterRig := preload("res://scripts/character_rig.gd")
const GameData := preload("res://scripts/game_data.gd")
const Telegraph := preload("res://scripts/telegraph.gd")
const FloorGenerator := preload("res://scripts/floor_generator.gd")
const FX := preload("res://scripts/fx.gd")
const Enemy := preload("res://scripts/enemy.gd")
const TEST_SAVE := "user://test_save.json"

var main: Node
var step := 0
var ui_checks: Array = []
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
			var particles: int = main._level.find_children("*", "CPUParticles3D", true, false).size()
			var lit: int = main._level.find_children("*", "OmniLight3D", true, false).size()
			var ground_mat = null
			for mi in main._level.find_children("*", "MeshInstance3D", true, false):
				if mi.mesh is CylinderMesh and mi.mesh.top_radius > main.Camp.RADIUS:
					ground_mat = mi.material_override
			check(ground_mat is ShaderMaterial and ground_mat.get_shader_parameter("use_masks") == 1.0 and particles >= 3 and lit >= 8,
				"the cave is dressed: worn-path floor, embers and dust, braziers and glowing corners (%d lights)" % lit)
			tp(main.Camp.NPCS["blacksmith"]["pos"] + Vector3(1.5, 0, 1.0))
			step = 1
			wait = 3
		1:
			check(main._interact_id == "blacksmith", "standing near Arumã offers TALK (got '%s')" % main._interact_id)
			check(main.hud.touch.action_label == "TALK", "attack button becomes TALK")
			main._interact()
			step = 2
			wait = 3
		2:
			check(main.camp_ui.is_open(), "blacksmith panel opens")
			main.camp_ui.close_panel()
			for id in ["merchant", "healer", "gate", "vault", "inventory"]:
				main.camp_ui.open(id)
				check(main.camp_ui.is_open(), "%s panel opens" % id)
				main.camp_ui.close_panel()
			var test_n: int = 15 if main.TEST_SETS_IN_SHOP else 0
			check(main.camp_ui.stock.size() == 4 + test_n, "river trader has 4 items for sale (+%d test set pieces)" % test_n)
			if main.TEST_SETS_IN_SHOP:
				var last: Dictionary = main.camp_ui.stock[main.camp_ui.stock.size() - 1]
				check(main.state.buy_price(last) == 1 and last["plus"] == 15 and GameData.item_set(last) == "ferro", "test sets cost 1 gold (+7 / +11 Couro, +15 Ferro)")
			test_inventory_ui()
			test_state_rules()
			test_balance()
			test_hardcore_and_vault()
			test_equipment_visuals()
			test_gear_upgrades_and_sets()
			print("UI fits the screen")
			# worst case: full bag and vault, a selected item
			while main.state.bag.size() < GameState.BAG_SIZE:
				main.state.bag.append(GameData.random_item(3, main.rng))
			while main.state.vault.size() < GameState.VAULT_SIZE:
				main.state.vault.append(GameData.random_item(3, main.rng))
			ui_checks = [["inventory", ""], ["inventory", "vault"], ["vault", ""], ["blacksmith", ""],
				["merchant", ""], ["merchant", "stock"], ["inventory", "compare"], ["healer", ""], ["gate", ""]]
			step = 50
			wait = 1
		50:
			if ui_checks.is_empty():
				main.camp_ui.close_panel()
				# the HUD corner never runs off the screen, even with a long weapon name
				var hud = main.hud
				hud.set_weapon("Lança Certeiro da Fortuna do Curupira Ancestral +15 (99)", Color.WHITE, "Durability 73/100   ·   Armor 120")
				hud.set_inventory(9999999, {"lapis": 999, "carnelian": 999, "obsidian": 999}, 9, 24, 24)
				var vp: Rect2 = hud._safe.get_global_rect()
				var off := []
				for l in [hud._inv_label, hud._jewel_label, hud._weapon_label, hud._weapon_detail, hud._bag_btn]:
					var r: Rect2 = l.get_global_rect()
					if r.end.x > vp.end.x + 1 or r.position.x < vp.size.x * 0.5:
						off.append(l.name)
				var tc_r: Rect2 = hud._floor_label.get_global_rect()
				check(off.is_empty() and tc_r.end.x < hud._inv_label.get_global_rect().position.x, "HUD top-right stays on screen and clear of the title %s" % [off])
				main._refresh_inventory()
				main.state.bag.clear()
				main.state.vault.clear()
				step = 3
				wait = 3
			else:
				var c: Array = ui_checks[0]
				main.camp_ui.open(c[0])
				if c[1] == "vault":
					main.camp_ui._toggle_vault_view()
				if c[1] == "compare":  # a bag helmet next to the worn one: two cards side by side
					main.state.bag[0] = GameData.make_armor("elmo", "Elmo", 5.0, "magic", [{"id": "life", "value": 20}])
					main.state.equipment["helmet"] = GameData.make_armor("capuz", "Capuz", 2.0, "common")
				main.camp_ui._sel = {"where": "stock" if c[1] == "stock" else "bag", "key": 0}
				main.camp_ui.refresh()
				step = 51
				wait = 12
		51:
			var c: Array = ui_checks.pop_front()
			var ui = main.camp_ui
			if c[1] == "compare":
				var tr: Rect2 = ui._tip.get_global_rect()
				check(ui._tip_worn.visible and not tr.intersects(ui._tip_worn.get_global_rect()) and ui._tip_worn.modulate.a > 0.9,
					"the EQUIPPED card sits next to the selected item's card")
				check(not ui.clicks_away(tr.get_center()) and not ui.clicks_away(ui._tip_worn.get_global_rect().get_center())
					and ui.clicks_away(Vector2(ui._root.size.x * 0.25, ui._root.size.y * 0.9)), "clicks on the cards keep them, a click on the world does not")
				main.state.equipment.erase("helmet")
			check(ui.fits() and (not ui._panel.visible or ui._panel.modulate.a > 0.9) and (not ui._inv.visible or ui._inv.modulate.a > 0.9), "the %s%s panel fits the screen (scale %.2f)" % [c[0], (" / " + c[1]) if c[1] != "" else "", ui.fit_scale])
			step = 50
			wait = 1
		3:
			print("Tower")
			main.state.new_game()
			main.state.notify()
			main.camp_ui.enter_tower.emit(1)
			step = 4
			wait = 3
		4:
			check(not main.in_camp and main.floor_num == 1, "Tower Gate leads to floor 1")
			var arr: Node3D = main._arrival
			check(arr != null and is_instance_valid(arr), "floor 1 has the stairs you arrive by")
			if arr:
				var out: Vector3 = main.player.global_position - arr.global_position
				out.y = 0
				check(out.length() < main.ARRIVAL_STEP + 0.5 and out.normalized().dot(arr.global_transform.basis.z) > 0.9, "the hero steps out right in front of the arrival stairs")
				check(main.player.facing().dot(arr.global_transform.basis.z) > 0.9, "the hero faces away from the arrival stairs, into the floor")
				check(arr.global_position.distance_to(main._door.global_position) > 15.0, "the stairs up are far from the arrival (%.0f m)" % arr.global_position.distance_to(main._door.global_position))
			var ants := 0
			var tityus = null
			for x in enemies():
				if x.def["type"] == "ant":
					ants += 1
				elif x.def["type"] == "tityus":
					tityus = x
			check(ants >= 30, "floor 1 swarms with bullet ants (%d)" % ants)
			var missing_props := []
			for id in ["kapok", "dead_tree", "stump", "log", "rock", "roots", "fern", "mushrooms", "reeds", "skeleton", "bush", "thicket", "boulders"]:
				if not ResourceLoader.exists("res://assets/models/props/%s.glb" % id):
					missing_props.append(id)
			check(missing_props.is_empty() and main._motes != null, "the floor is dressed with Blender props and floating motes (missing: %s)" % [missing_props])
			check(tityus != null and tityus.rank == "boss" and tityus.level == 5, "Tityus obscurus is the floor 1 boss (level 5)")
			var forest = main._forest
			var boxes := 0
			for n in main._level.get_children():
				if n is StaticBody3D:
					for sh in n.get_children():
						if sh is CollisionShape3D and sh.shape is BoxShape3D:
							boxes += 1
			check(forest != null and forest.blobs.size() > 100 and boxes <= 1, "no walls: the maze is lined with thickets and trees (%d blobs)" % (forest.blobs.size() if forest else 0))
			check(forest.mask_at(forest.trail_img, main.player.global_position) > 0.4, "winding trails are painted on the ground")
			check(forest.occluders.size() > 20, "tall trees can fade out of the camera's way")
			var start_clear: bool = forest.is_clear(main.player.global_position, 0.5)
			check(start_clear, "the start clearing is free of undergrowth")
			check(pickups("key").is_empty() and main._guardian == tityus, "the key is carried by the floor boss")
			check(enemies()[0]._anim != null and tityus._anim != null, "ants and the scorpion use their rigged models")
			var lv_min := 99
			var lv_max := 0
			for x in enemies():
				if x.def["type"] == "ant":
					lv_min = mini(lv_min, x.level)
					lv_max = maxi(lv_max, x.level)
			check(lv_min >= 1 and lv_max <= 3 and main._level_at(2, 12) == 1 and main._level_at(7, 12) == 2 and main._level_at(12, 12) == 3,
				"ants get stronger deeper in the maze (levels 1-3, here %d-%d)" % [lv_min, lv_max])
			main.open_inventory()
			check(main.camp_ui.is_open() and not paused, "the inventory opens in the tower and the game goes on")
			main.player.move_input = Vector2.ZERO
			Input.action_press("move_right")
			main._physics_process(0.016)
			Input.action_release("move_right")
			check(main.player.move_input.length() > 0.5, "you can still walk with the inventory open")
			check(main.hud.touch.blockers.has(main.camp_ui._inv), "touches on the inventory don't reach the game buttons")
			main.state.add_to_bag(GameData.random_item(2, main.rng))
			var n_drop: int = pickups("item").size()
			var drag := {"kind": "item", "where": "bag", "key": main.state.bag.size() - 1}
			check(main.camp_ui._can_drop_world(Vector2.ZERO, drag), "in the tower an item can be dragged out of the inventory")
			main.camp_ui._drag_data = drag
			main.camp_ui._notification(Control.NOTIFICATION_DRAG_END)  # released on the world (top-left)
			check(pickups("item").size() == n_drop + 1, "dragged out of the panel = dropped on the ground")
			for x in pickups("item"):
				if x.dropped:
					x.queue_free()
			main.camp_ui.close_panel()
			check(not main.camp_ui.is_open() and not paused, "closing it: still running")
			test_floor_features()
			main.state.weapon = GameData.starter_weapon()
			main.state.notify()
			var e = enemies()[0]
			var spot: Vector3 = e.global_position + Vector3(1.2, 0, 0)
			for k in 8:  # stand on its open side, not behind a thicket
				var o: Vector3 = e.global_position + Vector3(cos(k * PI / 4.0), 0, sin(k * PI / 4.0)) * 1.2
				if main._forest.is_clear(o, 0.4) and FX.los(main.player, o, e.global_position):
					spot = o
					break
			tp(spot)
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
			var jewels_before: int = main.state.jewels.values().reduce(func(x, y): return x + int(y), 0)
			var key_at: Vector3 = pickups("key")[0].global_position if not pickups("key").is_empty() else Vector3(-999, 0, -999)
			var left_alone := true
			for kind in ["gold", "potion", "jewel", "item"]:
				for p in pickups(kind):
					if p.global_position.distance_to(key_at) < 3.0:
						continue  # don't scoop up the key by accident: the next step needs it on the ground
					tp(p.global_position)
					p._process(0.016)
					if kind == "jewel" or kind == "item":
						# items and jewels wait on the ground until the player picks them
						left_alone = left_alone and not p.is_queued_for_deletion()
						main._pick_up_loot(p)
			check(left_alone, "walking over items and jewels doesn't pick them up")
			var jewels_after: int = main.state.jewels.values().reduce(func(x, y): return x + int(y), 0)
			check(jewels_after > jewels_before, "chest jewel picked up into the bag")
			test_click_to_pick()
			tp(main._door.global_position)
			step = 8
			wait = 5
		8:
			check(main.floor_num == 1, "locked door does not open without key")
			check(pickups("key").size() == 1, "the dead guardian dropped the key")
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
			var types := {}
			for x in enemies():
				types[x.def["type"]] = true
			check(types.has("armadeira") and types.has("coral") and main._guardian.def["type"] == "jararaca" and main._guardian.level == 12,
				"floor 2: armadeiras, corais and the jararaca (level 12)")
			var e = enemies()[0]
			tp(e.global_position + Vector3(3, 0, 0))
			main.player.hp = 99999.0
			main.player.max_hp = 99999.0
			step = 11
			wait = 240
		11:
			check(not main.player.dead, "monster AI ran for 4s on floor %d without errors" % main.floor_num)
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			check(pickups("key").size() == 1, "floor %d boss dropped the key" % main.floor_num)
			tp(pickups("key")[0].global_position)
			step = 12
			wait = 5
		12:
			tp(main._door.global_position)
			step = 13
			wait = 5
		13:
			if main.floor_num in [2, 3, 4]:
				var f = main._forest
				check(not main._centers.is_empty() and f.walk_img != null, "floor %d is open forest (clearings and paths, not a maze)" % main.floor_num)
				var start_c: Vector2i = main._dist_from_start.keys()[0]
				for c in main._dist_from_start:
					if main._dist_from_start[c] == 0:
						start_c = c
				var reach: Dictionary = f.reachable(main._center(start_c))
				var cut := 0
				for c in main._centers:
					if not reach.has(f.pixel(main._center(c))):
						cut += 1
				check(cut == 0, "every clearing can be walked to from the start (%d clearings)" % main._centers.size())
				var stuck := 0
				for x in enemies():
					if not x.def.get("water", false) and f._dist_at(x.home) > 1.2:
						stuck += 1
				check(stuck == 0, "monsters spawn on walkable ground (%d inside the forest)" % stuck)
				var hidden := 0
				for bl in f.blobs:
					var seen := false
					for q in f.props_at:
						if Vector2(q.x - bl[0].x, q.z - bl[0].z).length() < 1.05:
							seen = true
							break
					if not seen:
						hidden += 1
				check(hidden == 0, "every blocker is a visible plant or rock (%d invisible of %d)" % [hidden, f.blobs.size()])
				var intrude := 0
				for bl in f.blobs:
					if bl[1] <= f.COLLIDER_R and f._dist_at(bl[0]) < f.EDGE_IN - 0.3:  # landmarks in glades are on purpose
						intrude += 1
				check(intrude == 0, "blockers stay outside the painted path (%d inside)" % intrude)
				# landmark clearings: set piece + guarded chest + a story when you step in
				var lm_ok := 0
				for l in main.landmarks:
					var chest := false
					for q in pickups("chest"):
						if q.global_position.distance_to(l["pos"]) < 1.5:
							chest = true
					var champ := false
					for x in enemies():
						if x.champion != "" and x.home.distance_to(l["pos"]) < 4.0:
							champ = true
					if chest and champ and l["def"]["wet"] == main._water.has(l["cell"]):
						lm_ok += 1
				check(main.landmarks.size() == 2 and lm_ok == 2, "floor %d has 2 landmark clearings with a guarded chest (%s)" % [main.floor_num, main.landmarks.map(func(l): return l["def"]["id"])])
				if not main.landmarks.is_empty():
					var l0: Dictionary = main.landmarks[0]
					tp(l0["pos"])
					main._check_landmarks()
					check(l0["found"] and main.hud._toast.text == l0["def"]["text"], "stepping into a landmark tells its story")
			if main.floor_num == 3:
				var wet := 0
				var dry_fish := 0
				for x in enemies():
					if x.def.get("water", false):
						wet += 1
						if not main.in_water(x.home):
							dry_fish += 1
				check(enemies()[0].home.distance_to(enemies()[0].global_position) < 4.0, "monsters remember where they spawned (home)")
				check(main._water.size() >= 5 and wet > 5 and dry_fish == 0, "floor 3 is flooded and the fish live in the water (%d cells)" % main._water.size())
				check(main._guardian.def["type"] == "sucuri" and main._guardian.level == 16, "the sucuri guards floor 3 (level 16)")
				tp(main._center(main._water.keys()[0]))
				main._process(0.016)
				check(main.player.terrain_mult < 1.0 and main.player.move_mult() < 1.0, "water slows the hero")
			if main.floor_num == 4:
				var bees := 0
				for x in enemies():
					if x.def["type"] == "abelha":
						bees += 1
				var no_model := []
				for t in ["armadeira", "coral", "jararaca", "piranha", "poraque", "sucuri", "abelha", "jacare", "onca"]:
					if Enemy.model_scene(t) == null:
						no_model.append(t)
				check(no_model.is_empty() and main._guardian._anim != null and main._elite._anim.has_animation("Tail"),
					"every Amazon animal has its rigged Blender model (missing: %s)" % [no_model])
				check(bees >= 30 and main._guardian.def["type"] == "onca" and main._guardian.level == 22, "floor 4: bee swarms and the onça (level 22)")
				check(main._elite != null and main._elite.def["type"] == "jacare" and main._elite.rank == "elite", "the jacaré-açu lurks in the middle of floor 4")
			if main.floor_num < 5:
				var e = enemies()[0]
				tp(e.global_position + Vector3(3, 0, 0))
				step = 11
				wait = 120
				return false
			step = 30
			wait = 1
		30:
			print("Boss")
			check(main.floor_num == 5 and main._boss != null and main._boss.level == 19, "reached Curupira on floor 5")
			check(main.state.best_floor == 5, "floor 5 unlocked at the gate")
			var cb = main._boss
			check(cb._anim != null and cb._fire_light != null and cb._anim.has_animation("Whistle") and cb._anim.has_animation("Summon") and cb._anim.has_animation("Dash"),
				"Curupira uses his Blender model with burning hair and an action per attack")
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
			check(main.floor_num == 3, "the gate lets you start at any floor you reached")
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
			main.state.equip_item(GameData.make_weapon("Espada Perdida", 20.0, "rare", [], "espada"))
			main.state.notify()
			main.player.max_hp = 100.0
			main.player.hp = 100.0
			main.player.take_damage(99999.0)
			step = 23
			wait = 3
		23:
			check(main.hud._overlay_title.text == "YOU DIED", "death screen shown")
			check(main.state.gold == 0 and GameData.is_starter(main.state.weapon), "hardcore: you lose everything you carry")
			check(main.state.has_corpse() and main.state.corpse["floor"] == 1 and main.state.corpse["gold"] == 100, "your remains stay on floor 1")
			main.hud.overlay_button_pressed.emit()
			step = 24
			wait = 3
		24:
			check(main.in_camp and not main.player.dead and main.player.hp == main.player.max_hp, "wake up in the camp at full HP")
			var saved := GameState.new()
			saved.save_path = TEST_SAVE
			check(saved.load_save() and saved.best_floor == 5 and saved.curupira_defeated, "progress saved to disk")
			check(saved.has_corpse() and saved.corpse["equipment"]["weapon"]["base"] == "espada" and saved.corpse["equipment"]["weapon"]["rarity"] == "rare", "the remains are saved to disk")
			main.camp_ui.enter_tower.emit(1)
			step = 25
			wait = 3
		25:
			var remains := pickups("corpse")
			check(remains.size() == 1, "your remains wait on floor 1")
			if remains.is_empty():
				return _finish()
			for x in enemies():
				x.take_damage(99999.0, x.global_position)
			tp(remains[0].global_position)
			step = 26
			wait = 5
		26:
			check(main.state.gold >= 100 and main.state.weapon["name"] == "Espada Perdida" and not main.state.has_corpse(),
				"walking over the remains gives everything back (gold %d)" % main.state.gold)
			return _finish()
	return false


## Champions, altars, burning ground and affix stats on a live floor.
func test_floor_features() -> void:
	print("Affixes / champions / altars")
	var start_count: int = enemies().size()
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
	main._spawn_enemy("armadeira", spot, "pedra")
	var stone = enemies().back()
	check(stone.champion == "pedra" and stone.display_name.ends_with("Pele de Pedra"), "champion spawned with a name")
	var normal_hp: float = GameData.monster("armadeira", stone.level)["hp"]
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

	main._spawn_enemy("armadeira", spot, "vampirico")
	var vamp = enemies().back()
	vamp.take_damage(50.0, spot)
	var vhp: float = vamp.hp
	vamp._deal_damage(p, 20.0)
	check(vamp.hp > vhp, "Vampírico champion heals by hitting")
	vamp.take_damage(999999.0, spot)

	var drops_before: int = main._level.get_child_count()
	main._spawn_enemy("armadeira", spot, "ardente")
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
	main._spawn_enemy("armadeira", base_pos + Vector3(2, 0, 0), "")
	var biter = enemies().back()
	tp(base_pos + Vector3(0.5, 0, 0))
	var markers_before: int = main._level.get_child_count()
	biter._melee_windup(p)
	check(biter._winding_up and main._level.get_child_count() == markers_before + 1, "melee wind-up draws a cone on the ground")
	var hp_dodge: float = p.hp
	tp(base_pos + Vector3(4.5, 0, 0))  # stepped behind the spider
	biter._finish_windup(p)
	check(p.hp == hp_dodge, "stepping out of the cone dodges the bite")
	tp(base_pos + Vector3(0.5, 0, 0))
	biter._melee_windup(p)
	biter._finish_windup(p)
	check(p.hp < hp_dodge, "staying in the cone gets you bitten")
	biter.take_damage(999999.0, biter.global_position)
	main._spawn_enemy("armadeira", base_pos + Vector3(5, 0, 0), "")
	var cat = enemies().back()
	cat._pounce_windup(p)
	check(cat._winding_up and cat._dash_timer == 0.0, "the spider shows its leap path before pouncing")
	cat._start_pounce()
	check(cat._dash_timer > 0.0 and cat._dash_dir.is_equal_approx(cat._attack_dir), "the pounce follows the marked path")
	cat.take_damage(999999.0, cat.global_position)
	test_animals()
	test_cover()
	test_minimap()
	test_performance()
	test_jewels_and_loot_names()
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
	# the animation really plays (regression: a Transition with no state froze the hero)
	var rig = main.player.rig
	var sk: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var thigh_i := sk.find_bone("thigh.L")
	var arm_i := sk.find_bone("upper_arm.R")
	rig.tree.set("parameters/loco/blend_amount", 1.0)
	var leg_poses := {}
	for i in 4:
		rig.tree.advance(0.09)
		leg_poses[str(sk.get_bone_pose_rotation(thigh_i))] = true
	check(leg_poses.size() >= 3, "the legs move while running (%d poses)" % leg_poses.size())
	var arm_before := sk.get_bone_pose_rotation(arm_i)
	rig.play_attack(1.0)
	rig.tree.advance(0.2)
	check(rig.is_attacking() and not sk.get_bone_pose_rotation(arm_i).is_equal_approx(arm_before), "the attack swing moves the arm")
	rig.tree.set("parameters/loco/blend_amount", 0.0)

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
	# the scorpion: its sting is a long telegraphed line
	main._spawn_enemy("tityus", base_pos + Vector3(3, 0, 0), "", 5)
	var sc = enemies().back()
	tp(base_pos + Vector3(0.5, 0, 0))
	sc._sting_windup(p)
	check(sc._winding_up and sc._anim.current_animation == "Sting", "scorpion raises its tail (Sting) before stabbing")
	var hp_sting: float = p.hp
	sc._finish_sting(p)
	check(p.hp < hp_sting, "standing in the sting's line gets you stung")
	tp(base_pos + Vector3(3, 0, 5))
	hp_sting = p.hp
	sc._sting_windup(p)
	tp(base_pos + Vector3(-4, 0, 0))
	sc._finish_sting(p)
	check(p.hp == hp_sting, "stepping out of the line dodges the sting")
	sc.take_damage(999999.0, sc.global_position)
	check(sc._anim.current_animation == "Die", "the scorpion plays its death")
	tp(base_pos)
	# clean up ambushers, keep the original monsters
	var all := enemies()
	for i in range(start_count, all.size()):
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
	check(s.gold == 100000, "upgrades cost only the jewel, no gold")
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
	check(destroyed and GameData.is_starter(s.weapon) and s.weapon["plus"] == 0, "Obsidian failure destroys the weapon")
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

	# affixes and rarities: every item keeps its plain base name, the colour tells the rarity
	var rare := {}
	var unique := {}
	var plain_names := true
	for i in 3000:
		var x := GameData.random_weapon(3, s.rng, 200.0)
		plain_names = plain_names and x["name"] == GameData.ITEM_BASES[x["base"]]["name"]
		if x["rarity"] == "rare" and rare.is_empty():
			rare = x
		if x["rarity"] == "unique" and unique.is_empty():
			unique = x
	check(plain_names, "dropped items are named after their base only (\"Foice\", not \"Foice Robusto da Fortuna\")")
	check(rare.get("affixes", []).size() >= 3 and rare["affixes"].size() <= 4, "rare items get 3-4 affixes (%d)" % rare.get("affixes", []).size())
	check(unique.get("affixes", []).size() == 5 and GameData.RARITY_COLORS.has("unique") and unique["max_durability"] == GameData.MAX_DURABILITY["unique"], "unique items (orange) drop, with 5 affixes")
	check(GameData.item_kind_line(unique).begins_with("Unique Weapon"), "the card names the rarity (%s)" % GameData.item_kind_line(unique))
	var old := GameState.new()
	old.from_dict({"version": 3, "bag": [{"base": "espada", "slot": "weapon", "name": "Presa de Jaguar", "damage": 20.0, "rarity": "rare"}]})
	check(old.bag[0]["name"] == "Espada", "old saves: rare names become the plain base name (%s)" % old.bag[0]["name"])
	var old_start := GameState.new()
	old_start.from_dict({"version": 3, "equipment": {"weapon": {"base": "facao", "slot": "weapon", "name": "Facão Enferrujado", "damage": 6.0, "rarity": "common"}}})
	check(GameData.is_starter(old_start.weapon) and old_start.weapon["name"] == "Facão" and not GameData.is_starter(GameData.make_weapon("Facão", 6.0, "common")), "old saves keep their starter; a dropped Facão is not the starter")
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
	check(t.load_save() and t.gold == 777 and t.weapon["plus"] == 4 and typeof(t.weapon["plus"]) == TYPE_INT and t.bag.size() == s.bag.size() and t.bag_used() == GameState.BAG_SIZE, "save/load round trip")
	check(t.bag[0]["affixes"].size() == rare["affixes"].size() and typeof(t.bag[0]["affixes"][0]["value"]) == TYPE_INT, "affixes survive save/load")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(s.save_path))

	# equipment slots
	print("Equipment")
	var e := GameState.new()
	e.save_path = "user://test_equip.json"
	check(e.equipment.keys() == ["weapon"], "a new game starts with only a weapon equipped")
	var helm := GameData.random_armor("helmet", 6, e.rng)
	check(GameData.item_slot(helm) == "helmet" and helm["armor"] > 0 and GameData.item_model(helm) != "", "helmets drop with armor and a model")
	check(GameData.item_slot(GameData.random_armor("helmet", 2, e.rng)) == "weapon", "below every helmet's drop level a weapon drops instead")
	var cap := GameData.item_of_base("capuz", 6, e.rng, 0.0, "common")
	var cap_rare := GameData.item_of_base("capuz", 30, e.rng, 0.0, "rare")
	check(cap["armor"] == 5.0 and cap_rare["armor"] == 7.0, "a piece's defense is its own (Capuz 5; rare +2), not its item level")
	check(GameData.bases_for("helmet", 6) == ["capuz"] and GameData.bases_for("helmet", 16).has("elmo_bronze")
		and GameData.bases_for("helmet", 26).has("elmo_escamas") and not GameData.bases_for("helmet", 45).has("elmo")
		and GameData.bases_for("helmet", 46).has("elmo") and not GameData.bases_for("helmet", 99).has("elmo_cornudo"),
		"each set drops from its drop level (Couro 6, Bronze 16, Escamas 26, Ferro 46; Elmo Cornudo retired)")
	check(GameData.SETS.has("bronze") and GameData.SETS.has("escamas"), "the Bronze and Escamas sets exist")
	e.add_to_bag(helm)
	e.equip(0)
	check(e.equipment["helmet"] == helm and e.bag.is_empty(), "equipping a helmet fills the empty slot")
	check(e.armor() > 0.0, "worn helmet gives armor (%.1f)" % e.armor())
	var helm2 := GameData.make_armor("capuz", "Capuz de Couro", 3.0, "common")
	e.add_to_bag(helm2)
	e.equip(0)
	check(e.equipment["helmet"] == helm2 and e.bag[0] == helm, "equipping swaps with the item in the same slot")
	check(GameData.is_starter(e.equipment["weapon"]), "the weapon slot is not touched by a helmet")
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
		slots_seen[GameData.item_slot(GameData.random_item(6, e.rng))] = true
	check(slots_seen.has("weapon") and slots_seen.has("helmet"), "drops include weapons and helmets")
	var weak_boss := {}
	var strong_boss := {}
	for i in 600:
		weak_boss[GameData.roll_jewel(6, e.rng, true)] = true
		strong_boss[GameData.roll_jewel(13, e.rng, true)] = true
	check(weak_boss.has("jade") and not strong_boss.has("jade") and strong_boss.has("lapis") and strong_boss.has("obsidian"),
		"bosses below level 13 drop from the normal jewel list; stronger ones from the good list")
	var missing: Array = []
	for id in GameData.ITEM_BASES:
		if not ResourceLoader.exists("res://assets/models/items/%s.glb" % GameData.ITEM_BASES[id]["model"]):
			missing.append(id)
	check(missing.is_empty(), "every item base has a 3D model %s" % str(missing))



## Path of Exile style inventory docked on the right: stats, paper doll, bag, jewel pouch.
## Tap / double-tap / right-click / drag and drop.
func test_inventory_ui() -> void:
	print("Inventory UI")
	var ui = main.camp_ui
	var st = main.state
	st.bag.clear()
	var helm := GameData.make_armor("elmo", "Elmo Teste", 6.0, "magic")
	st.add_to_bag(helm)
	ui.in_tower = false
	ui.open("inventory")
	var cells := {}
	var with_icon := 0
	for b in ui._inv_box.find_children("*", "Button", true, false):
		if b.is_queued_for_deletion() or not b.has_meta("cell"):
			continue
		cells[b.get_meta("cell")] = cells.get(b.get_meta("cell"), 0) + 1
		if not b.find_children("*", "TextureRect", true, false).is_empty():
			with_icon += 1
	check(cells.get("bag", 0) + cells.get("jewel", 0) == maxi(GameState.BAG_SIZE, st.bag_used()) and cells.get("worn", 0) == GameData.SLOTS.size()
		and cells.get("jewel", 0) == GameState.jewel_stacks(st.jewels), "bag squares (jewel stacks among them) and equipment slots shown %s" % [cells])
	check(with_icon == 2, "worn weapon and bag helmet show their icons (%d)" % with_icon)
	check(ui._inv.visible and not ui._panel.visible and ui._root.color.a < 0.01, "the inventory alone leaves the world visible")
	check(ui._preview != null and ui._preview.rig.item_node("weapon") != null, "the paper doll shows the hero holding his weapon")
	var t0 := Time.get_ticks_usec()
	ui._tap("bag", 0)
	var tap_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check(ui._selected_item() == helm and ui._tip.visible, "tapping a square selects the item and shows its card")
	check(tap_ms < 40.0, "rebuilding the inventory on a tap is cheap (%.1f ms)" % tap_ms)
	var cmp: Dictionary = ui._hero_stats(helm)
	check(cmp["defense"] > ui._hero_stats()["defense"] and not st.equipment.has("helmet"), "the stats preview the helmet without wearing it")
	ui._tap("bag", 0)
	check(st.equipment.get("helmet", {}) == helm and ui._preview.rig.item_node("helmet") != null, "double-tap equips: the doll wears it")
	ui._last_tap["ms"] = -10000
	# the card closes on a slow second tap on the same item, or a click on nothing
	ui._tap("worn", "helmet")
	check(ui._tip.visible and not ui._tip_worn.visible, "a worn item's card has no comparison")
	ui._last_tap["ms"] = -10000
	ui._tap("worn", "helmet")
	check(ui._sel.is_empty() and not ui._tip.visible, "tapping the selected item again (slowly) closes its card")
	ui._tap("worn", "helmet")
	ui._tap("worn", "weapon")
	check(ui._sel.get("key") == "weapon" and ui._tip.visible, "tapping another item shows that item's card")
	var away := Vector2(4, ui._root.size.y - 4)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	click.position = away
	ui._input(click)
	check(ui._sel.is_empty() and not ui._tip.visible, "clicking anywhere else closes the card")
	ui._last_tap["ms"] = -10000
	# Diablo 3: a bag helmet next to the worn one shows both cards and the stat changes
	var helm2 := GameData.make_armor("elmo", "Elmo", 1.0, "common")
	st.bag.append(helm2)
	ui.refresh()
	ui._tap("bag", st.bag.size() - 1)
	check(ui._tip_worn.visible and ui._tip.visible, "a bag item shows the EQUIPPED card of the same slot next to it")
	var texts := ""
	for l in ui._tip_box.find_children("*", "Label", true, false):
		texts += l.text + "|"
	check(texts.contains("IF YOU WEAR IT") and texts.contains("Defense"), "the card lists how the stats change (%s)" % texts)
	st.bag.erase(helm2)
	ui._sel = {}
	ui._last_tap["ms"] = -10000
	ui.refresh()
	var data := {"kind": "item", "where": "worn", "key": "helmet"}
	check(ui._can_drop_cell(Vector2.ZERO, data, "bag", 0), "a worn item can be dragged to the bag")
	ui._drop_cell(Vector2.ZERO, data, "bag", 0)
	check(st.bag.size() == 1 and not st.equipment.has("helmet"), "drag from the doll to the bag takes it off")
	check(not ui._can_drop_cell(Vector2.ZERO, {"kind": "item", "where": "bag", "key": 0}, "worn", "boots"), "a helmet can't go in the boots slot")
	ui._drop_cell(Vector2.ZERO, {"kind": "item", "where": "bag", "key": 0}, "worn", "helmet")
	check(st.equipment.get("helmet", {}) == helm, "drag from the bag to its slot equips it")
	st.unequip("helmet")
	# reorder, and jewels used by dropping them on an item
	var ring := GameData.random_item(3, main.rng)
	st.add_to_bag(ring)
	ui._drop_cell(Vector2.ZERO, {"kind": "item", "where": "bag", "key": 1}, "bag", 0)
	check(st.bag[0] == ring and st.bag[1] == helm, "drag inside the bag moves the item")
	st.jewels["jade"] = 1
	ui.refresh()
	var affixes: int = helm["affixes"].size()
	var jdata := {"kind": "jewel", "id": "jade", "from": "jewel"}
	check(ui._can_drop_cell(Vector2.ZERO, jdata, "bag", 1), "a crafting jewel can be dropped on an item")
	ui._drop_cell(Vector2.ZERO, jdata, "bag", 1)
	check(st.jewels["jade"] == 0 and helm["affixes"].size() == affixes + 1, "dropping Jade on the helmet adds an affix")
	check(not ui._can_drop_world(Vector2.ZERO, {"kind": "item", "where": "bag", "key": 0}), "nothing is dropped on the ground in the camp")
	var worn_before: Dictionary = st.equipment.duplicate()
	var bag_before: int = st.bag.size()
	ui._context("bag", 0)
	ui._context("worn", "weapon")
	check(st.equipment == worn_before and st.bag.size() == bag_before, "right-click in the inventory alone never changes your gear")
	# jewels are stacks in the bag: each kind takes one square
	var used: int = st.bag_used()
	var had_amber: int = st.jewels.get("amber", 0)
	st.jewels["amber"] = 0
	st.add_jewel("amber", 2)
	check(st.bag_used() == used + (1 if had_amber == 0 else 0) and st.jewels["amber"] == 2, "a jewel kind takes one square in the bag, however many")
	ui.refresh()
	var stack_cells := 0
	for b in ui._inv_box.find_children("*", "Button", true, false):
		if not b.is_queued_for_deletion() and b.get_meta("cell", "") == "jewel":
			stack_cells += 1
	check(stack_cells == GameState.jewel_stacks(st.jewels), "jewel stacks show as squares in the bag (%d)" % stack_cells)
	check(ui._root.mouse_filter == Control.MOUSE_FILTER_IGNORE and ui.lets_play(), "the inventory lets touches through: the game goes on")
	ui.close_panel()
	# the trader: right-click sells, drag from his stock buys
	ui.open("merchant")
	check(ui._inv.visible and ui._panel.visible, "the trader opens next to the inventory")
	var gold: int = st.gold
	ui._context("bag", 0)
	check(st.bag.size() == 1 and st.gold > gold, "right-click at the trader sells the item")
	st.gold = 100000
	var stock_n: int = ui.stock.size()
	ui._drop_inv(Vector2.ZERO, {"kind": "item", "where": "stock", "key": 0})
	check(st.bag.size() == 2 and ui.stock.size() == stock_n - 1, "drag from the trader to the bag buys it")
	ui.close_panel()
	# the vault: right-click stores, double-tap takes
	ui.open("vault")
	var vn: int = st.vault.size()
	ui._context("bag", 0)
	check(st.vault.size() == vn + 1 and st.bag.size() == 1, "right-click at the vault stores the item")
	ui._activate("vault", st.vault.size() - 1)
	check(st.vault.size() == vn and st.bag.size() == 2, "double-tap in the vault takes it back")
	ui._context("bag", 0)
	check(st.vault.size() == vn + 1 and st.bag.size() == 1, "right-click again: back to the vault")
	ui._context("vault", st.vault.size() - 1)
	check(st.vault.size() == vn and st.bag.size() == 2, "right-click an item in the vault: back to the bag")
	var amber: int = st.jewels["amber"]
	ui._context("jewel", "amber")
	check(st.jewels["amber"] == 0 and st.vault_jewels["amber"] >= amber, "right-click a jewel stack at the vault stores it")
	ui._drop_inv(Vector2.ZERO, {"kind": "jewel", "id": "amber", "from": "vjewel"})
	check(st.jewels["amber"] >= amber and st.vault_jewels["amber"] == 0, "drag a jewel stack from the vault to the bag takes it")
	ui.close_panel()
	st.bag.clear()
	var no_icon: Array = []
	for id in GameData.ITEM_BASES:
		if not ResourceLoader.exists("res://assets/icons/items/%s.png" % GameData.ITEM_BASES[id]["model"]):
			no_icon.append(id)
	check(no_icon.is_empty(), "every item base has an inventory icon %s" % str(no_icon))
	var bad_bases: Array = []
	for id in GameData.ITEM_BASES:
		var b: Dictionary = GameData.ITEM_BASES[id]
		if not GameData.SLOTS.has(b.get("slot", "")) or b.get("name", "") == "" or b.get("desc", "") == "" \
				or (b["slot"] == "weapon" and not b.has("damage")) \
				or (not GameData.SLOTS[b["slot"]].get("jewelry", false) and b["slot"] != "weapon" and not b.has("armor")) \
				or (b.has("set") and not GameData.SETS.has(b["set"])):
			bad_bases.append(id)
	check(GameData.ITEM_BASES.size() >= 22 and bad_bases.is_empty(),
		"data/items.json loads %d item bases, each with slot, name, stat and description %s" % [GameData.ITEM_BASES.size(), bad_bases])


## Path of Exile / Mu style loot: tap an item's name, the hero walks over and takes it.
func test_click_to_pick() -> void:
	main.state.bag.clear()
	var item: Dictionary = GameData.random_item(2, main.rng)
	item["rarity"] = "magic"
	# 3 m away in a direction with nothing in the way (the floor layout is random)
	var from: Vector3 = main.player.global_position + Vector3(0, 0.6, 0)
	var at: Vector3 = main.player.global_position + main.player.facing() * 3.0
	var space: PhysicsDirectSpaceState3D = main.player.get_world_3d().direct_space_state
	for i in 16:
		var dir: Vector3 = main.player.facing().rotated(Vector3.UP, TAU * i / 16.0)
		var q := PhysicsShapeQueryParameters3D.new()
		var sphere := SphereShape3D.new()
		sphere.radius = 0.5
		q.shape = sphere
		q.motion = dir * 3.4
		q.transform = Transform3D(Basis(), from)
		q.exclude = [main.player.get_rid()]
		# clear for physics AND for the forest's walk map (what the hero's pathing follows)
		var walkable: bool = main._forest == null or [1.0, 2.0, 3.0].all(func(d): return not main._forest._nav_blocked(main.player.global_position + dir * d))
		if space.cast_motion(q)[0] >= 1.0 and walkable:
			at = main.player.global_position + dir * 3.0
			break
	var p = main._spawn_pickup("item", {"item": item}, at)
	p.global_position.y = 0.0
	main._snap_camera()
	var beams := 0
	for mi in p.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh is BoxMesh and mi.mesh.size.y > 1.0:
			beams += 1
	check(beams == 0, "no light beam over a common or magic item")
	var screen: Vector2 = main.camera.unproject_position(p.global_position + Vector3(0, p.name_label.position.y, 0))
	check(main.loot_at_screen(screen) == p, "tapping an item's name on screen finds it")
	main._walk_to = p
	main._walk_time = 0.0
	var steps := 0
	while is_instance_valid(p) and not p.is_queued_for_deletion() and steps < 200:
		main._physics_process(1.0 / 60.0)
		main.player._physics_process(1.0 / 60.0)
		steps += 1
	check(main.state.bag.has(item), "the hero walks to it and puts it in the bag (%d frames)" % steps)
	if not main.state.bag.has(item):
		print("DEBUG pick: hero ", main.player.global_position, " item ", p.global_position if is_instance_valid(p) else Vector3.ZERO, " at ", at, " blocked ", main._forest._nav_blocked(at) if main._forest else false, " arrival ", main._arrival.global_position if main._arrival else Vector3.ZERO)
	var rare_item: Dictionary = GameData.random_item(2, main.rng)
	rare_item["rarity"] = "rare"
	var r = main._spawn_pickup("item", {"item": rare_item}, at)
	var rare_beam := false
	for mi in r.find_children("*", "MeshInstance3D", true, false):
		rare_beam = rare_beam or (mi.mesh is BoxMesh and mi.mesh.size.y > 1.0 and mi.mesh.size.y < 2.0)
	check(rare_beam, "rare items get a short, soft beam")
	r.queue_free()


## Every weapon and armor piece can be upgraded (not jewelry); +7/+11/+15 looks; set auras.
func test_gear_upgrades_and_sets() -> void:
	print("Gear upgrades and sets")
	var s := GameState.new()
	s.save_path = "user://test_sets.json"
	s.gold = 100000
	s.jewels["lapis"] = 10
	var helm := GameData.make_armor("capuz", "Capuz Teste", 3.0, "common")
	s.equip_item(helm)
	var armor0: float = GameData.armor_value(helm)
	check(s.upgrade("worn", "helmet")["result"] == "success" and helm["plus"] == 1 and GameData.armor_value(helm) > armor0, "a helmet can be upgraded with jewels (+1, more armor)")
	check(absf(GameData.upgraded_armor(6.64, 6) - 24.64) < 0.05 and absf(GameData.upgraded_armor(6.64, 9) - 37.98) < 0.05
		and absf(GameData.upgraded_armor(6.64, 15) - 105.86) < 0.05 and GameData.upgraded_armor(0.0, 15) == 0.0,
		"armor upgrades: Lapis +3, Carnelian +5% +3, Obsidian +10% +5 (boots 6.6: +6 24.6, +9 38.0, +15 105.9; weapons none)")
	check(absf(GameData.upgraded_damage(20.0, 6) - 38.0) < 0.05 and absf(GameData.upgraded_damage(20.0, 9) - 53.4) < 0.05
		and absf(GameData.upgraded_damage(20.0, 15) - 133.3) < 0.05, "weapon upgrades: the same steps on damage (20: +6 38, +9 53.4, +15 133.3)")
	var ring := GameData.random_armor("ring", 3, s.rng)
	s.bag.append(ring)
	check(s.upgrade("bag", 0)["result"] == "error" and ring["plus"] == 0, "rings and amulets can't be upgraded")
	s.bag.clear()
	var boots := GameData.make_armor("grevas", "Grevas Teste", 5.0, "magic")
	boots["plus"] = 12
	s.bag.append(boots)
	s.jewels["obsidian"] = 50
	var destroyed := false
	for i in 60:
		if s.bag.is_empty():
			destroyed = true
			break
		boots["plus"] = 12
		s.upgrade("bag", 0)
	check(destroyed, "a high upgrade can destroy armor in the bag too")
	# sets
	var eq := {"weapon": GameData.starter_weapon()}
	var bases := {"helmet": "capuz", "armor": "gibao", "gloves": "luvas_couro", "pants": "calca_couro", "boots": "botas_couro"}
	for slot in bases:
		eq[slot] = GameData.make_armor(bases[slot], "x", 3.0, "common")
		eq[slot]["plus"] = 11
	check(GameData.set_aura(eq)["tier"] == 1 and GameData.set_aura(eq)["set"] == "couro", "full Couro set at +11: small aura")
	eq["boots"]["plus"] = 10
	check(GameData.set_aura(eq)["tier"] == 0, "one piece below +11: no aura")
	for slot in bases:
		eq[slot]["plus"] = 15
	check(GameData.set_aura(eq)["tier"] == 2, "full set at +15: the huge aura (the weapon doesn't matter)")
	eq["boots"] = GameData.make_armor("grevas", "x", 5.0, "common")
	eq["boots"]["plus"] = 15
	check(GameData.set_aura(eq)["tier"] == 0, "mixing Couro and Ferro pieces: no aura")
	eq["boots"] = GameData.make_armor("botas_couro", "x", 2.0, "common")
	eq["boots"]["plus"] = 15
	# on the hero: brighter / shiny materials, the rim, the aura
	var rig = main.player.rig
	var saved: Dictionary = main.state.equipment.duplicate()
	main.state.equipment = eq
	rig.set_equipment(eq)
	check(rig.aura_tier() == 2, "the hero wears the huge aura")
	var shiny := false
	var rimmed := false
	for m in rig.item_node("helmet").find_children("*", "MeshInstance3D", true, false):
		var mat = m.get_surface_override_material(0)
		shiny = shiny or (mat is StandardMaterial3D and mat.emission_enabled and mat.metallic >= 0.8)
		rimmed = rimmed or m.material_overlay == CharacterRig.rim_material(3)
	check(shiny and rimmed, "+15 gear shines (emissive, polished, rim of light)")
	eq["helmet"]["plus"] = 7
	rig.set_equipment(eq)
	var bright := false
	var no_rim := true
	for m in rig.item_node("helmet").find_children("*", "MeshInstance3D", true, false):
		var mat = m.get_surface_override_material(0)
		bright = bright or (mat is StandardMaterial3D and mat.emission_enabled)
		no_rim = no_rim and m.material_overlay == null
	check(bright and no_rim and rig.aura_tier() == 0, "+7 is only brighter; the set aura goes away below +11")
	main.state.equipment = saved
	rig.set_equipment(saved)
	# upgrades: drop the jewel on the item itself, one per drop (Arumã has no upgrade buttons)
	var ui = main.camp_ui
	var st = main.state
	st.equip_item(GameData.make_armor("elmo", "Elmo", 6.0, "common"))
	st.gold += 1000
	st.jewels["lapis"] = 2
	st.jewels["obsidian"] = 1
	ui.open("blacksmith")
	var lapis := {"kind": "jewel", "id": "lapis", "from": "jewel"}
	var obsidian := {"kind": "jewel", "id": "obsidian", "from": "jewel"}
	check(ui._can_drop_cell(Vector2.ZERO, lapis, "worn", "helmet"), "a Lapis can be dropped on a worn helmet")
	ui._drop_cell(Vector2.ZERO, lapis, "worn", "helmet")
	check(st.equipment["helmet"]["plus"] == 1 and st.jewels["lapis"] == 1, "one Lapis per drop: the helmet goes +0 -> +1")
	ui._drop_cell(Vector2.ZERO, obsidian, "worn", "helmet")
	check(st.equipment["helmet"]["plus"] == 1 and st.jewels["obsidian"] == 1 and "needs a Lapis" in ui._result_text,
		"the wrong jewel is refused and says which one it needs (%s)" % ui._result_text)
	st.equip_item(GameData.make_armor("anel_ouro", "Anel de Ouro", 0.0, "magic"))
	check(not ui._can_drop_cell(Vector2.ZERO, lapis, "worn", "ring"), "rings take no upgrade jewels")
	var smith_buttons: Array = ui._content.find_children("*", "Button", true, false).map(func(b): return b.text)
	check(not smith_buttons.any(func(t): return "UPGRADE" in t), "Arumã only repairs: no upgrade button")
	st.equipment.erase("ring")
	ui.close_panel()
	main.state.equipment.erase("helmet")
	main.state.equipment.merge(saved, true)
	rig.set_equipment(main.state.equipment)


## XP curve, attributes, monster levels and loot (the numbers in BALANCE.md).
func test_balance() -> void:
	print("Balance")
	check(GameData.xp_total(1) == 0 and GameData.xp_to_next(1) == 100 and GameData.xp_to_next(2) == 340, "XP curve: 100 XP to level 2, 340 to level 3")
	var growing := true
	for lv in range(1, 60):
		growing = growing and GameData.xp_to_next(lv + 1) > GameData.xp_to_next(lv)
	check(growing, "every level needs more XP than the one before")
	var s := GameState.new()
	check(s.max_hp() == 100.0 and s.points == 0, "a new hero has 100 life and no points")
	check(s.add_xp(100) == 1 and s.level == 2 and s.points == GameData.POINTS_PER_LEVEL and s.xp == 0, "level up gives %d attribute points" % GameData.POINTS_PER_LEVEL)
	var hp1: float = s.max_hp()
	check(s.add_stat("vit", 2) == "" and s.max_hp() == hp1 + 6.0, "Vitalidade: +3 life per point")
	check(s.add_stat("str", 99) == "" and s.points == 0 and s.stats["str"] == 23, "can't spend more points than you have")
	check(s.add_stat("agi") != "", "no points left -> refused")
	check(GameData.strength_mult(25) > GameData.strength_mult(20), "Força raises damage")
	check(GameData.defense_reduction(0.0, 1) == 0.0 and GameData.defense_reduction(9999.0, 1) == GameData.MAX_REDUCTION, "defense: none blocks nothing, capped at 85%")
	check(GameData.defense_reduction(10.0, 1) > GameData.defense_reduction(10.0, 9), "stronger monsters pierce more defense")
	var ant := GameData.monster("ant", 1)
	var ant3 := GameData.monster("ant", 3)
	var jag := GameData.monster("armadeira", 1)
	check(ant["hp"] < jag["hp"] and ant["damage"] < jag["damage"] and ant3["hp"] > ant["hp"], "ants are weak, and grow with level")
	check(GameData.monster("tityus", 5)["xp"] >= 12 * roundi(GameData.monster_xp(5)) - 1, "floor bosses give 12x XP")
	check(GameData.monster("jacare", 15)["xp"] >= 6 * roundi(GameData.monster_xp(15)) - 1, "elites give 6x XP")
	for id in ["sucuri", "piranha", "jacare", "onca"]:
		var hit: Dictionary = GameData.ENEMIES[id].get("on_hit", {})
		check(not hit.has("poison") and not hit.has("bleed"), "%s has no venom (biology)" % id)
	# monsters are data (data/monsters.json, edited in the Tower Studio)
	var bad_mobs := []
	for id in GameData.ENEMIES:
		var d: Dictionary = GameData.ENEMIES[id]
		var model: String = d.get("model", "")
		if d.get("name", "") == "" or not (d.get("color", Color.BLACK) is Color) \
				or (model != "" and not ResourceLoader.exists("res://assets/models/monsters/%s.glb" % model)):
			bad_mobs.append(id)
		for dr in d.get("drops", []):
			if not GameData.ITEM_BASES.has(dr.get("item", "")):
				bad_mobs.append("%s drops %s" % [id, dr.get("item", "")])
	check(GameData.ENEMIES.size() >= 12 and bad_mobs.is_empty() and GameData.ENEMIES["coral"]["bands"][0] is Color,
		"data/monsters.json loads %d monsters, each with a name, colors and an existing model %s" % [GameData.ENEMIES.size(), bad_mobs])
	var drng := RandomNumberGenerator.new()
	drng.seed = 3
	var named: Array = GameData.named_drops({"drops": [{"item": "facao", "chance": 1.0, "rarity": "rare"}, {"item": "facao", "chance": 0.0001}]}, 9, drng)
	check(named.size() == 1 and named[0]["item"]["base"] == "facao" and named[0]["item"]["rarity"] == "rare" and named[0]["item"]["ilvl"] == 9,
		"a monster's named drop: that item, of its rarity, at its level")
	# items made in the Tower Studio: the server sends them, the game learns them; retired ones stop dropping
	GameData.learn_items({"studio_test_bow": {"slot": "weapon", "name": "Studio Bow", "model": "no_such_model", "damage": 1.5, "min_level": 2.0}})
	var bow: Dictionary = GameData.item_of_base("studio_test_bow", 4, drng)
	check(bow["name"] == "Studio Bow" and GameData.ITEM_BASES["studio_test_bow"]["min_level"] == 2 and GameData.bases_for("weapon", 4).has("studio_test_bow")
		and GameData.item_icon(bow) == null and GameState.new()._fix_item(bow)["base"] == "studio_test_bow",
		"a studio item is learned, rolls and keeps its base (no model in this build: no icon, no crash)")
	GameData.learn_items({"studio_test_bow": {"slot": "weapon", "name": "Studio Bow", "model": "no_such_model", "damage": 1.5, "retired": true}})
	check(not GameData.bases_for("weapon", 4).has("studio_test_bow")
		and GameData.named_drops({"drops": [{"item": "studio_test_bow", "chance": 1.0}]}, 4, drng).is_empty(),
		"a retired item no longer drops")
	GameData.ITEM_BASES.erase("studio_test_bow")
	# loot rules are data (data/loot.json, the studio's Loot tab)
	check(GameData.LOOT_TABLES.has("chest") and GameData.LOOT["upgrades"].size() >= 3 and GameData.upgrade_rule(10)["jewel"] == "obsidian"
		and absf(GameData.upgrade_rule(10)["chance"] - 0.35) < 1e-9 and GameData.LOOT_TABLES["boss"]["rolls"] is int,
		"data/loot.json loads: tables (with the chest's), jewel weights, upgrades (+10 -> +11 with Obsidian, 35%)")
	var lrng := RandomNumberGenerator.new()
	lrng.seed = 11
	var chest: Array = GameData.roll_loot(5, lrng, "chest")
	check(chest.filter(func(x): return x["type"] == "jewel").size() >= 1, "a chest always holds a jewel")
	var had_loot: Dictionary = GameData.LOOT.duplicate(true)
	var studio_loot: Dictionary = had_loot.duplicate(true)
	studio_loot["upgrades"][1]["chance"] = 0.8
	GameData.learn_loot(JSON.parse_string(JSON.stringify(studio_loot)))
	check(absf(GameData.upgrade_rule(7)["chance"] - 0.8) < 1e-9 and GameData.LOOT_TABLES["normal"]["rolls"] is int,
		"online, the game learns the server's loot rules (the upgrade chances it shows)")
	GameData.learn_loot(had_loot)
	var had_ant: Dictionary = GameData.ENEMIES["ant"]
	GameData.learn_monster("studio_test_mob", {"name": "Studio mob", "model": "ant", "color": "#ff0000", "bands": ["#00ff00"], "hp_mult": 2.0})
	check(GameData.monster("studio_test_mob", 3)["hp"] > GameData.monster("ant", 3)["hp"] and GameData.ENEMIES["studio_test_mob"]["color"] == Color(1, 0, 0),
		"online, a monster made in the studio after the build is learned from the server")
	GameData.ENEMIES.erase("studio_test_mob")
	GameData.ENEMIES["ant"] = had_ant
	check(GameData.xp_level_factor(6, 1) == 1.0 and GameData.xp_level_factor(20, 1) == 0.05 and absf(GameData.xp_level_factor(7, 1) - 0.81) < 0.001,
		"XP penalty for monsters far below your level")
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var swarm_drops := 0
	var normal_drops := 0
	for i in 2000:
		swarm_drops += GameData.roll_loot(2, rng, "swarm").size()
		normal_drops += GameData.roll_loot(2, rng, "normal").size()
	check(swarm_drops < normal_drops * 0.6, "swarm monsters drop less (%d vs %d)" % [swarm_drops, normal_drops])
	var elite := GameData.roll_loot(5, rng, "elite")
	var types := {}
	for d in elite:
		types[d["type"]] = true
	check(types.has("item") and types.has("jewel"), "elites always drop an item and a jewel")
	var lo := GameData.random_weapon(1, rng)
	var hi := GameData.random_weapon(9, rng)
	check(hi["damage"] / GameData.ITEM_BASES[hi["base"]]["damage"] > lo["damage"] / GameData.ITEM_BASES[lo["base"]]["damage"], "higher item level -> more damage")
	check(not GameData.bases_for("weapon", 1).has("machado") and GameData.bases_for("weapon", 5).has("machado"), "axes only drop from level 4+ monsters")
	var g := GameData.gold_amount(1, rng)
	check(g >= 2 and g <= 7, "gold from a level 1 monster (%d)" % g)


## The Amazon animals' special mechanics (GDD: fauna_amazonia).
## Where a maze cell or a wilds clearing is (metres).
func _cell_pos(m: Dictionary, c) -> Vector3:
	return m["centers"][c] if m.has("centers") else main.FloorGenerator.cell_center(c)


## Map: fog of war fills in where the hero walks; markers; full overlay toggles.
func test_minimap() -> void:
	print("Stairs gate")
	var door: Node3D = main._door
	var fwd: Vector3 = door.global_transform.basis.z
	var f0 = main._forest
	check(not f0._nav_blocked(door.global_position) and f0._nav_blocked(door.global_position - fwd * 1.6), "the stairs are set into the forest wall, on open ground")
	check(fwd.dot(Vector3(1, 0, 1).normalized()) > -0.2, "the doorway faces the camera side (the rock never hides the hero)")
	# the way up is always deep in the floor, never near the start (maze and wilds, many seeds)
	var near_doors := 0
	var grng := RandomNumberGenerator.new()
	for seed in 40:
		grng.seed = seed
		var mz: Dictionary = main.FloorGenerator.new().generate(6, 6, grng, 0.22)
		var wl: Dictionary = main.WildsGenerator.new().generate(main.FLOORS[2]["wilds"], grng)
		for m in [mz, wl]:
			var deepest := 0
			for c in m["dist_from_start"]:
				deepest = maxi(deepest, m["dist_from_start"][c])
			var dd: int = m["dist_from_start"][m["door"]]
			var far_m := 0.0
			for c in m["cells"]:
				far_m = maxf(far_m, _cell_pos(m, c).distance_to(_cell_pos(m, m["start"])))
			var door_m := _cell_pos(m, m["door"]).distance_to(_cell_pos(m, m["start"]))
			if m["door"] == m["start"] or m["door"] == m["key"] or dd < ceili(deepest * 0.6) or door_m < far_m * 0.6 - 0.01:
				near_doors += 1
	check(near_doors == 0, "the stairs up are always deep in the floor and far in metres, never by the start (%d bad of 80)" % near_doors)
	print("Minimap")
	var mm = main.hud.minimap
	check(mm.visible and mm._forest == main._forest, "the minimap is on in the tower")
	var before: float = mm.explored()
	var far := Vector3.ZERO
	var best := 0.0
	for x in range(2, int(main._forest.area.x) - 2, 3):
		for z in range(2, int(main._forest.area.y) - 2, 3):
			var q := Vector3(x + 0.5, 0, z + 0.5)
			if main._forest._blocked[main._forest._nav_cell(q).y * main._forest._nav_w + main._forest._nav_cell(q).x] == 0 and not mm.is_seen(q):
				var d := q.distance_to(main.player.global_position)
				if d > best:
					best = d
					far = q
	check(best > 0.0 and not mm.is_seen(far), "unexplored ground is not on the map yet")
	tp(far)
	mm._process(0.0)
	check(mm.is_seen(far) and mm.explored() > before, "walking there maps it (%.0f%% -> %.0f%%)" % [before * 100.0, mm.explored() * 100.0])
	var px: Color = mm._img.get_pixel(int(far.x), int(far.z))
	check(px.a > 0.5, "mapped ground is drawn")
	mm.set_full(true)
	check(mm._big.visible, "the full map opens")
	mm.set_full(false)
	check(not mm._big.visible, "and closes")
	var g: Rect2 = mm.get_global_rect()
	check(main.hud.touch._over_no_joystick(main.hud.touch.get_global_transform().affine_inverse() * g.get_center()), "tapping the minimap does not grab the joystick")


## Crafting jewels (PoE orbs + Mu's Jewel of Life) and the names of loot on the ground.
func test_jewels_and_loot_names() -> void:
	print("Crafting jewels and loot names")
	var snd: Dictionary = main.juice._sounds
	var jewel_sounds := ["jewel_drop", "jewel_apply", "jewel_fail", "jewel_break"].all(func(id): return snd.get(id) is AudioStreamWAV and snd[id].get_length() > 0.5)
	check(jewel_sounds, "jewel sounds are loaded: drop, apply, fail, break (tools/bake_sfx.gd)")
	var st = main.state
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for id in GameData.jewels_of("craft"):
		st.jewels[id] = 10
	var plain := GameData.make_armor("botas_couro", "Botas de Couro", 4.0, "common")
	plain["ilvl"] = 6
	st.bag.clear()
	st.bag.append(plain)
	check(GameData.craft_problem(plain, "amber") != "" and GameData.craft_problem(plain, "emerald") != "", "Amber and Emerald refuse a plain item")
	var r: Dictionary = st.use_jewel("bag", 0, "jade", rng)
	var it: Dictionary = st.bag[0]
	check(r["ok"] and it["rarity"] == "magic" and it["affixes"].size() == 1 and st.jewels["jade"] == 9, "Jade: plain -> magic with one affix (%s)" % it["name"])
	st.use_jewel("bag", 0, "jade", rng)
	check(it["affixes"].size() == 2 and GameData.craft_problem(it, "jade") != "", "a second Jade fills the magic item (1 prefix + 1 suffix), a third is refused")
	st.use_jewel("bag", 0, "emerald", rng)
	check(it["rarity"] == "rare" and it["affixes"].size() == 3 and it["name"] == "Botas de Couro", "Emerald: magic -> rare with a third affix, same plain name (%s)" % it["name"])
	var ids_before: Array = it["affixes"].map(func(a): return a["id"])
	var changed := false
	for i in 4:
		st.use_jewel("bag", 0, "amber", rng)
		changed = changed or it["affixes"].map(func(a): return a["id"]) != ids_before
	check(changed and it["affixes"].size() == 3, "Amber rerolls the affixes, keeping their number")
	var vals_before: Array = it["affixes"].map(func(a): return a["value"])
	var total_before := 0
	for v in vals_before:
		total_before += int(v)
	st.use_jewel("bag", 0, "garnet", rng)
	var total_after := 0
	for a in it["affixes"]:
		total_after += int(a["value"])
	check(total_after > total_before and it["life"] == 1, "Garnet of Life raises one affix (%d -> %d)" % [total_before, total_after])
	st.use_jewel("bag", 0, "garnet", rng)
	st.use_jewel("bag", 0, "garnet", rng)
	check(not st.use_jewel("bag", 0, "garnet", rng)["ok"], "at most %d Garnets per item" % GameData.MAX_LIFE_JEWELS)
	st.use_jewel("bag", 0, "pearl", rng)
	check(it["life"] == 0, "Pearl rerolls the values (and washes the Garnets out)")
	st.jewels["pearl"] = 0
	check(not st.use_jewel("bag", 0, "pearl", rng)["ok"], "no jewel, no crafting")
	var saved: Dictionary = st._fix_item(JSON.parse_string(JSON.stringify(it)))
	check(int(saved["ilvl"]) == 6 and saved["affixes"].size() == 3, "item level and affixes survive a save")
	var seen := {}
	for i in 600:
		seen[GameData.roll_jewel(6, rng)] = true
	check(seen.size() == GameData.JEWELS.size(), "every jewel drops from level-6 monsters (%d kinds)" % seen.size())
	var low := {}
	for i in 300:
		low[GameData.roll_jewel(1, rng)] = true
	check(not low.has("obsidian") and not low.has("emerald") and low.has("jade"), "level-1 monsters drop only the humble jewels")
	# names on the ground
	var rare_item := GameData.random_item(5, rng, 5000.0)
	var p_item = main._spawn_pickup("item", {"item": rare_item, "dropped": true}, main.player.global_position + Vector3(6, 0, 6))
	var p_jewel = main._spawn_pickup("jewel", {"jewel": "garnet", "dropped": true}, main.player.global_position + Vector3(6, 0, 7))
	check(p_item.name_label != null and p_item.name_label.text.begins_with(rare_item["name"]) and p_item.name_label.modulate == GameData.RARITY_COLORS[rare_item["rarity"]], "a dropped item shows its name in its rarity color")
	check(p_jewel.name_label != null and p_jewel.name_label.text == "Garnet of Life" and p_jewel.name_label.modulate == GameData.JEWELS["garnet"]["color"], "a jewel shows its name in its own color")
	check(p_item.name_label.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and p_item.name_label.no_depth_test, "names read over the forest and cast no shadow")
	p_item.queue_free()
	p_jewel.queue_free()
	st.bag.clear()
	for id in GameData.jewels_of("craft"):
		st.jewels[id] = 0


## Phone performance rules found with tests/stress_test.gd (see README "Performance").
func test_performance() -> void:
	print("Performance")
	var fps = main.hud.fps
	var vp: Rect2 = main.hud._safe.get_global_rect()
	check(fps != null and fps.visible and vp.encloses(fps.get_global_rect()), "the FPS meter is on screen (F3 hides it)")
	check(fps.get_global_rect().position.y >= main.hud.minimap.get_global_rect().end.y, "the FPS meter sits under the minimap")
	check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "physics runs on Jolt (half the cost of a crowd)")
	var crowd_e = null
	for e in enemies():
		if e.rank == "normal" and e.champion == "" and not e.hidden:
			crowd_e = e
			break
	var shadows := 0
	for g in crowd_e.find_children("*", "GeometryInstance3D", true, false):
		if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			shadows += 1
	var shape = crowd_e.find_children("*", "CollisionShape3D", true, false)[0].shape
	check(shadows == 0 and shape is CapsuleShape3D, "common monsters: capsule collider, no shadow casting")
	var champ = main._spawn_enemy(crowd_e.def["type"], crowd_e.global_position + Vector3(2, 0, 0), "forte")
	var champ_shadow := false
	for g in champ.find_children("*", "GeometryInstance3D", true, false):
		champ_shadow = champ_shadow or g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	check(champ_shadow, "champions keep their shadow")
	champ.remove_from_group("enemies")
	champ.queue_free()
	var Juice = load("res://scripts/juice.gd")
	for i in Juice.MAX_SPLATS + 20:
		Juice.splat(main._level, main.player.global_position, Color.RED, 0.3, 30.0)
	var live := 0
	for sp in Juice.inst._splats:
		if is_instance_valid(sp) and not sp.is_queued_for_deletion():
			live += 1
	check(live <= Juice.MAX_SPLATS, "blood stains are capped (%d live)" % live)
	check(main.has_method("_warmup_shaders"), "effects are drawn once behind the fade-in (shader warm-up)")


## The forest is solid: sight, attacks and chasing respect the thickets. Dropped items stay put.
func test_cover() -> void:
	print("Cover and sight")
	var p = main.player
	var f = main._forest
	var A := Vector3.ZERO
	var B := Vector3.ZERO
	var found := false
	for bl in f.blobs:
		var c: Vector3 = bl[0]
		var r: float = bl[1]
		for k in 8:
			var d := Vector3(cos(k * PI / 4.0), 0, sin(k * PI / 4.0))
			var a: Vector3 = c + d * (r + 0.6)
			var b: Vector3 = c - d * (r + 0.6)
			var inside: bool = a.x > 2 and a.z > 2 and b.x > 2 and b.z > 2 and a.x < f.area.x - 2 and a.z < f.area.y - 2 and b.x < f.area.x - 2 and b.z < f.area.y - 2
			if inside and f.is_clear(a, 0.35) and f.is_clear(b, 0.35) and not FX.los(p, a, b):
				# both sides must be joined within the chase range (not a sealed pocket)
				f._flow_cell = Vector2i(-999, -999)
				f.update_flow(a)
				if f.flow_meters(b) < 0.0:
					continue
				A = a
				B = b
				found = true
				break
		if found:
			break
	check(found, "found a thicket to hide behind")
	if not found:
		return
	tp(A)
	p.hp = 50000.0
	main._spawn_enemy("ant", B, "")
	var e = enemies().back()
	e._sight_t = 0.0
	e._physics_process(0.016)
	check(not e._aggro, "a monster behind a thicket doesn't notice you")
	var hp_e: float = e.hp
	p._attack_timer = 0.0
	p.global_position = A
	p.attack()
	check(e.hp == hp_e, "your swing doesn't go through the thicket")
	var hp_p: float = p.hp
	e._resolve_attack(p, {"kind": "circle", "reach": 6.0})
	check(p.hp == hp_p, "monster attacks don't go through the thicket")
	f._flow_cell = Vector2i(-999, -999)
	f.update_flow(A)
	var around: float = f.flow_meters(B)
	check(f.flow_dir(B) != Vector3.ZERO and around > A.distance_to(B), "a hunting monster walks around the thicket (%.1f m instead of %.1f)" % [around, A.distance_to(B)])
	e._aggro = true
	e._sight_t = 0.0
	e.global_position = B
	e._physics_process(0.016)
	check(e._lost_t > 0.0, "and knows it lost sight of you")
	e.take_damage(999999.0, e.global_position)
	# dropping: the item stays where it fell until you take it back
	for kind in ["item", "jewel"]:
		for x in pickups(kind):
			x.queue_free()  # loot from the fights above (it no longer jumps into the bag)
	if main.state.bag.size() >= GameState.BAG_SIZE:
		main.state.bag.pop_back()
	var item: Dictionary = GameData.random_item(3, main.rng)
	main._drop_item(item)
	var drop = null
	for x in pickups("item"):
		if x.dropped:
			drop = x
	check(drop != null, "the dropped item lies on the ground")
	var at: Vector3 = drop.global_position
	tp(at)
	var bag0: int = main.state.bag.size()
	for i in 10:
		drop._process(0.1)
	check(is_instance_valid(drop) and not drop.is_queued_for_deletion() and drop.global_position.is_equal_approx(at) and main.state.bag.size() == bag0,
		"a dropped item doesn't follow you or jump back into the bag")
	main._process(0.016)
	check(main.hud._pick_btn.visible, "standing next to it shows PICK UP")
	main._pick_up_dropped()
	check(main.state.bag.size() == bag0 + 1 and drop.is_queued_for_deletion(), "PICK UP puts it back in the bag")
	main._process(0.016)
	check(not main.hud._pick_btn.visible, "and the button goes away")
	var spots: Array = []
	for i in 3:
		if main.state.bag.size() >= GameState.BAG_SIZE:
			main.state.bag.pop_back()
		main._drop_item(GameData.random_item(3, main.rng))
	for x in pickups("item"):
		if x.dropped:
			spots.append(x.global_position)
	var min_gap := 99.0
	for i in spots.size():
		for j in range(i + 1, spots.size()):
			min_gap = minf(min_gap, Vector2(spots[i].x - spots[j].x, spots[i].z - spots[j].z).length())
	check(spots.size() == 3 and min_gap >= 0.8, "dropped items lie side by side, not on top of each other (gap %.2f m)" % min_gap)
	for x in pickups("item"):
		if x.dropped:
			x.queue_free()
	p._attack_timer = 0.0
	p.skill_timer = 0.0


func test_animals() -> void:
	print("Animals")
	# animal mechanics are tested on open ground: the thickets would block sight and blows
	main._forest._body.collision_layer = 0
	_test_animals()
	main._forest._body.collision_layer = FX.LAYER_WORLD


func _test_animals() -> void:
	var p = main.player
	var base_pos: Vector3 = p.global_position
	var old_weapon: Dictionary = main.state.weapon
	main.state.weapon = GameData.starter_weapon()  # no thorns: they would hurt the animals here
	main.state.notify()
	p.max_hp = 50000.0
	p.hp = 50000.0
	# venom: poison ticks ignore defense; bee stings stack
	main._spawn_enemy("abelha", base_pos + Vector3(3, 0, 0), "")
	var bee = enemies().back()
	check(bee.collision_mask == FX.LAYER_PLAYER and bee._visual.position.y > 0.5, "bees fly over the walls")
	bee._deal_damage(p, 1.0, bee.def["on_hit"])
	var one: float = p.effect_power("poison")
	bee._deal_damage(p, 1.0, bee.def["on_hit"])
	check(p.has_effect("poison") and p.effect_power("poison") > one, "bee stings stack the poison")
	var hp0: float = p.hp
	p._tick_effects(1.0)
	check(p.hp < hp0 and p.effects_text().contains("POIS"), "poison hurts over time and shows on the HUD (%s)" % p.effects_text())
	p.clear_effect("poison")
	# alarm pheromones
	main._spawn_enemy("abelha", base_pos + Vector3(4, 0, 0), "")
	var bee2 = enemies().back()
	bee2._aggro = false
	bee._aggro = false
	bee.take_damage(0.1, bee.global_position)
	check(bee2._aggro, "alarm pheromones: hitting one bee angers the swarm")
	bee.take_damage(99999.0, bee.global_position)
	bee2.take_damage(99999.0, bee2.global_position)
	# camouflage
	main._spawn_enemy("coral", base_pos + Vector3(8, 0, 0), "")
	var coral = enemies().back()
	check(coral.hidden and not coral._visual.visible, "the coral hides in the leaves")
	tp(coral.global_position + Vector3(2, 0, 0))
	coral._physics_process(0.016)
	check(not coral.hidden and coral._aggro, "stepping close reveals it")
	coral._deal_damage(p, 1.0, coral.def["on_hit"])
	check(p.has_effect("slow") and p.move_mult() < 1.0, "coral neurotoxin numbs (slows) you")
	p.clear_effect("slow")
	p.clear_effect("poison")
	coral.take_damage(99999.0, coral.global_position)
	# stun (poraquê discharge)
	tp(base_pos)
	main._spawn_enemy("poraque", base_pos + Vector3(2, 0, 0), "")
	var eel = enemies().back()
	eel._resolve_attack(p, {"kind": "circle", "reach": 3.2, "mult": 1.0, "effects": {"stun": {"time": 0.9}}})
	check(p.has_effect("stun") and p.move_mult() == 0.0, "the poraquê discharge stuns")
	var atk_t: float = p._attack_timer
	p._attack_timer = 0.0
	p.attack()
	check(p._attack_timer == 0.0, "stunned heroes can't attack")
	p.clear_effect("stun")
	# leash: water animals stay in their pool
	eel.home = base_pos + Vector3(2, 0, 0)
	eel.global_position = eel.home + Vector3(9, 0, 0)
	eel._aggro = true
	eel._physics_process(0.016)
	check(eel.global_position.distance_to(eel.home) <= eel.leash + 0.01, "water animals never leave their pool")
	eel.take_damage(99999.0, eel.global_position)
	# grab (sucuri)
	main._spawn_enemy("sucuri", base_pos + Vector3(2, 0, 0), "", 3)
	var snake = enemies().back()
	snake._start_grab(p)
	check(p.has_effect("grab") and p.move_mult() == 0.0, "the sucuri constricts the hero")
	var hp1: float = p.hp
	snake._grab_tick = 0.0
	snake._squeeze(0.016, p)
	check(p.hp < hp1, "the squeeze hurts")
	snake.take_damage(snake.max_hp * 0.1, p.global_position)
	check(snake._grabbed == null and not p.has_effect("grab"), "hitting her hard breaks the hold")
	snake.take_damage(99999.0, snake.global_position)
	# jacaré tail sweep when you're behind it
	main._spawn_enemy("jacare", base_pos + Vector3(3, 0, 0), "", 3)
	var croc = enemies().back()
	croc._face(Vector3(1, 0, 0))
	croc._visual.rotation.y = atan2(1.0, 0.0)
	croc._attack_timer = 0.0
	var to_p: Vector3 = (p.global_position - croc.global_position).normalized()
	check(croc.facing().dot(to_p) < -0.1, "the hero is behind the jacaré")
	croc._think_croc(0.016, p, 3.0, to_p)
	check(croc._winding_up and croc._pending.get("kind", "") == "tail", "the jacaré answers with a tail sweep")
	var hp2: float = p.hp
	croc._resolve_attack(p, croc._pending)
	check(p.hp < hp2, "the tail sweep hits behind it")
	croc.take_damage(99999.0, croc.global_position)
	# game feel: sounds, hit-stop, shake, blood
	print("Feedback")
	var j = main.juice
	check(j != null and j._sounds.size() >= 14 and j.camera == main.camera, "feedback system ready (%d procedural sounds)" % j._sounds.size())
	var children: int = main._level.get_child_count()
	main._spawn_enemy("armadeira", base_pos + Vector3(2, 0, 0), "")
	var victim = enemies().back()
	victim.take_damage(1.0, base_pos)
	check(main._level.get_child_count() > children + 1, "hits spray blood particles")
	j._trauma = 0.0
	p._hit(victim, 99999.0)
	check(j._trauma > 0.0 or victim.dead, "heavy hits shake the camera")
	j.hitstop(0.01)
	check(Engine.time_scale < 1.0, "hit-stop freezes the action")
	OS.delay_msec(160)  # longer than any hit-stop that may already be running (crits)
	j._process(0.016)
	check(Engine.time_scale == 1.0, "and the game resumes right after")
	var hp_f: float = p.hp
	p.take_damage(10.0)
	check(p.hp < hp_f and j._trauma > 0.05, "getting hit shakes the screen")
	var hud = main.hud
	check(hud._hp_bar._ghost > hud._hp_bar.value, "the life bar keeps a ghost of the damage taken")
	check(hud._emblem.level == main.state.level, "level medallion shows the hero level")
	var df = ThemeDB.get_default_theme().default_font
	check(df is FontVariation and String(df.base_font.resource_path).contains("Cinzel"), "UI uses the Cinzel font")
	hud.touch._feedback("skill")
	check(hud.touch._ripples.size() > 0 and hud.touch._press.get("skill", 0.0) > 0.0, "touch buttons react to presses")
	p._attack_timer = 0.0
	p.attack()
	check(p.trail.is_emitting() and p.trail.source != null, "swing starts a weapon trail on the blade")
	p.trail._process(0.016)
	p.trail._process(0.016)
	check(p.trail._samples.size() >= 2 and p.trail.mesh.get_surface_count() > 0, "the trail draws a ribbon")
	p.skill_timer = 0.0
	check(p.skill_spin() and p.trail.heavy, "the spin uses the heavy trail")
	OS.delay_msec(160)
	j._process(0.016)
	p._attack_timer = atk_t
	main.state.weapon = old_weapon
	main.state.notify()
	p.max_hp = 50000.0
	p.hp = 50000.0
	tp(base_pos)


## Hardcore death, the remains, and the vault.
func test_hardcore_and_vault() -> void:
	print("Hardcore + vault")
	var s := GameState.new()
	s.save_path = "user://test_hardcore.json"
	var sword := GameData.make_weapon("Espada X", 15.0, "magic", [], "espada")
	var helm := GameData.make_armor("elmo", "Elmo X", 6.0, "common")
	s.equip_item(sword)
	s.equip_item(helm)
	s.add_to_bag(GameData.random_weapon(2, s.rng))
	s.add_to_bag(GameData.random_weapon(2, s.rng))
	s.gold = 50
	s.jewels["lapis"] = 2
	var r: Dictionary = s.die(1, 4)
	check(r["items"] == 4 and not r["lost_old"], "death: all 4 carried items stay behind")
	check(s.gold == 0 and s.bag.is_empty() and s.jewels["lapis"] == 0 and GameData.is_starter(s.weapon) and not s.equipment.has("helmet"),
		"you wake up with only a rusty facão")
	s.save()
	var t := GameState.new()
	t.save_path = s.save_path
	check(t.load_save() and t.corpse["dist"] == 4 and t.corpse["bag"].size() == 2, "remains survive save/load")
	var rec: Dictionary = s.recover_corpse()
	check(rec["items"] == 4 and s.weapon["name"] == "Espada X" and s.equipment["helmet"]["name"] == "Elmo X" and s.bag.size() == 2,
		"recovering puts the gear back on")
	check(s.gold == 50 and s.jewels["lapis"] == 2 and not s.has_corpse(), "gold and jewels come back too")
	s.die(1, 2)
	check(s.die(2, 1)["lost_old"], "dying again before recovering loses the old remains")
	# overflow: a full bag leaves items in the remains
	var u := GameState.new()
	u.add_to_bag(GameData.random_weapon(1, u.rng))
	u.add_to_bag(GameData.random_weapon(1, u.rng))
	u.die(1, 0)
	for i in GameState.BAG_SIZE:
		u.add_to_bag(GameData.starter_weapon())
	var rec2: Dictionary = u.recover_corpse()
	check(rec2["left"] == 2 and u.has_corpse(), "what doesn't fit stays in the remains")
	# vault
	var v := GameState.new()
	v.save_path = "user://test_vault.json"
	var item := GameData.random_weapon(2, v.rng)
	v.add_to_bag(item)
	check(v.store(0) == "" and v.vault.size() == 1 and v.bag.is_empty(), "store an item in the vault")
	v.gold = 80
	v.jewels["carnelian"] = 3
	check(v.move_gold(50) == 50 and v.gold == 30 and v.vault_gold == 50, "deposit gold")
	v.move_jewels(true)
	v.save()
	v.die(1, 0)
	check(v.vault.size() == 1 and v.vault_gold == 50 and v.vault_jewels["carnelian"] == 3, "the vault is safe from death")
	check(v.take(0) == "" and v.bag.size() == 1 and v.vault.is_empty(), "take an item back")
	check(v.move_gold(-999) == -50 and v.vault_gold == 0, "withdraw gold")
	var w := GameState.new()
	w.save_path = v.save_path
	check(w.load_save() and w.vault.size() == 1 and w.vault_gold == 50 and w.vault_jewels["carnelian"] == 3, "vault survives save/load")
	var old := GameState.new()
	old.from_dict({"version": 2, "level": 4, "xp": 999999, "gold": 1})
	check(old.points == 15 and old.xp < old.xp_to_next and old.xp_to_next == GameData.xp_to_next(4), "old saves get their attribute points")
	for path in [s.save_path, v.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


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

	st.weapon["plus"] = 11
	st.notify()
	var mesh = rig.item_node("weapon").find_children("*", "MeshInstance3D", true, false)[0]
	check(mesh.material_overlay == CharacterRig.rim_material(2), "a +11 weapon gets the rim of light (Mu style)")
	st.weapon["plus"] = 3
	st.notify()
	mesh = rig.item_node("weapon").find_children("*", "MeshInstance3D", true, false)[0]
	var dull := true
	for m in rig.item_node("weapon").find_children("*", "MeshInstance3D", true, false):
		var mat = m.get_surface_override_material(0)
		dull = dull and mat is StandardMaterial3D and not mat.emission_enabled and mat.roughness >= 0.99 and mat.metallic <= 0.1
	check(mesh.material_overlay == null and dull, "a +3 weapon does not glow: dull and matte")

	st.unequip("helmet")
	st.notify()
	check(rig.item_node("helmet") == null and rig.part_visible("Hood"), "taking off the helmet shows the hood again")

	# body gear: pieces hang on bones, the survivor's rags under them hide
	check(rig.part_visible("Hands") and rig.part_visible("Feet") and rig.part_visible("Sleeves"), "the plain survivor shows wrapped hands, feet and cloth sleeves")
	var rng := RandomNumberGenerator.new()
	for base in ["couraca", "manoplas", "perneiras", "grevas", "muiraquita", "anel_ouro"]:
		var slot: String = GameData.ITEM_BASES[base]["slot"]
		var gear := GameData.make_armor(base, GameData.ITEM_BASES[base]["name"], 5.0, "magic")
		st.equip_item(gear)
	st.notify()
	var on_bones := {}
	for slot in ["armor", "gloves", "pants", "boots", "amulet", "ring"]:
		var parts: Array = rig._equipped.get(slot, {}).get("parts", [])
		var ok := not parts.is_empty()
		for part in parts:
			ok = ok and part.get_parent() is BoneAttachment3D and part.layers == 2
			on_bones[part.get_parent().bone_name] = true
		check(ok, "%s: %d pieces hang on the hero's bones" % [slot, parts.size()])
	check(on_bones.has("shin.L") and on_bones.has("foot.R") and on_bones.has("chest") and on_bones.has("hand.L"), "gear follows shins, feet, chest and hands")
	var shin_part = null
	for part in rig._equipped["boots"]["parts"]:
		if part.get_parent().bone_name == "shin.L":
			shin_part = part
	var ankle_y: float = shin_part.global_position.y - rig.global_position.y
	check(ankle_y > -0.1 and ankle_y < 0.6, "the left boot sits at the left foot (%.2f m up)" % ankle_y)
	check(not rig.part_visible("Hands") and not rig.part_visible("Feet") and not rig.part_visible("Sleeves"), "gloves, boots and the cuirass hide the rags under them")
	check(st.armor() > 15.0, "every piece adds armor (%.0f)" % st.armor())
	var ring_line := GameData.item_kind_line(st.equipment.get("ring", {}))
	check(ring_line.ends_with("Ring") and not "armor" in ring_line, "jewelry shows as \"Magic Ring\", without armor (%s)" % ring_line)
	for slot in ["armor", "gloves", "pants", "boots", "amulet", "ring"]:
		st.unequip(slot)
	st.notify()
	check(rig._bone_att.values().all(func(a): return a.get_child_count() == 0 or a.get_children().all(func(c): return c.is_queued_for_deletion())), "taking gear off removes its pieces")
	check(rig.part_visible("Hands") and rig.part_visible("Feet"), "and the rags show again")
	var slots_seen := {}
	for i in 400:
		slots_seen[GameData.item_slot(GameData.random_item(10, rng))] = true
	check(slots_seen.size() == GameData.SLOTS.size(), "every slot can drop (%s)" % str(slots_seen.keys()))
	var plain := 0
	for i in 200:
		var j := GameData.random_armor("ring", 3, rng)
		if j["rarity"] == "common":
			plain += 1
	check(plain == 0, "rings and amulets are always magic or better")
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
