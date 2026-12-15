extends SceneTree
## Saves screenshots of the camp, panels, floors 1-4 and the Curupira (needs a window):
##   godot --path . -s res://tests/screenshot.gd -- <output_dir>

const TEST_SAVE := "user://screenshot_save.json"

var main: Node
var frame := 0
var out_dir := "user://"


func _initialize() -> void:
	Engine.max_fps = 60
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _shot(name: String) -> void:
	var img := root.get_texture().get_image()
	img.save_png(out_dir.path_join(name))
	print("saved ", out_dir.path_join(name))


func _process(_delta: float) -> bool:
	frame += 1
	match frame:
		5:
			main.player.global_position = Vector3(-2, 0, 1)
			# dress the hero to show equipment on the model: horned helm and a +9 (gold glow) axe
			var GameData = load("res://scripts/game_data.gd")
			main.state.equip_item(GameData.make_armor("elmo_cornudo", "Elmo Cornudo", 9.0, "rare"))
			var axe: Dictionary = GameData.make_weapon("Machado", 14.0, "magic", [], "machado")
			axe["plus"] = 9
			main.state.equip_item(axe)
			for base in ["couraca", "manoplas", "perneiras", "grevas", "muiraquita", "anel_ouro"]:
				main.state.equip_item(GameData.make_armor(base, GameData.ITEM_BASES[base]["name"], 8.0, "magic"))
			main.state.notify()
			main._snap_camera()
		120:
			main.player.global_position = main.Camp.NPCS["gate"]["pos"] + Vector3(0.5, 0, 3.0)
			main._snap_camera()
		128:
			_shot("camp_gate.png")
			main.player.global_position = Vector3(-2, 0, 1)
			main._snap_camera()
		136:
			_shot("camp.png")
			# give the player things to upgrade
			main.state.gold = 1500
			main.state.jewels = {"lapis": 3, "carnelian": 2, "obsidian": 1}
			main.state.weapon["plus"] = 6
			main.state.weapon["durability"] = 12.0
			main.player.global_position = main.Camp.NPCS["blacksmith"]["pos"] + Vector3(1.5, 0, 1)
		140:
			main._interact()
		160:
			_shot("blacksmith.png")
			main.camp_ui.close_panel()
			var GD = load("res://scripts/game_data.gd")
			for i in 7:
				main.state.vault.append(GD.random_item(3 + i, main.rng, 150.0))
			for i in 5:
				main.state.bag.append(GD.random_item(2 + i, main.rng, 150.0))
			main.state.bag[0]["plus"] = 7
			main.camp_ui.open("vault")
			main.camp_ui._select("vault", 1)
		178:
			_shot("vault.png")
			main.camp_ui.close_panel()
			main.camp_ui.enter_tower.emit(1)
		190:
			var p = main.player
			var best = null
			for x in get_nodes_in_group("enemies"):
				if best == null or x.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
					best = x
			p.global_position = best.global_position + Vector3(3, 0, 3)
			main._snap_camera()
			p.max_hp = 9999.0
			p.hp = 9999.0
		260:
			main.camp_ui.close_panel()
		286:
			# show a telegraphed bite and the hero attacking while running
			var p = main.player
			for x in get_nodes_in_group("enemies"):
				if x.global_position.distance_to(p.global_position) < 4.0 and x.has_method("_melee_windup"):
					x._lock_direction(p)
					x._melee_windup(p)
					break
			p.move_input = Vector2(0.6, 0.0)
		296:
			main.player.attack()
		302:
			_shot("floor1.png")
			main.player.move_input = Vector2.ZERO
			var el = main._guardian
			main.player.global_position = el.global_position - Vector3(2.5, 0, 2.5)
			el._aggro = true
			main._snap_camera()
		350:
			var el = main._guardian
			el._attack_timer = 0.0
			el._sting_cd = 0.0
		372:
			_shot("scorpion.png")
			main.state.points = 10
			var give := {"jade": 3, "amber": 2, "emerald": 1, "garnet": 1, "pearl": 2}
			for j in give:
				main.state.jewels[j] = give[j]
			main.open_inventory()
			main.camp_ui._select("bag", 0)
		382:
			_shot("character.png")
			main.camp_ui.close_panel()
			_visit(2, "armadeira")
		430:
			# a loot pile next to the hero: names on the ground in rarity / jewel colors
			var GameData = load("res://scripts/game_data.gd")
			var lr := RandomNumberGenerator.new()
			lr.seed = 11
			var at: Vector3 = main.player.global_position
			var pile := [["item", {"item": GameData.random_item(6, lr, 5000.0)}], ["item", {"item": GameData.random_item(6, lr, 300.0)}],
				["item", {"item": GameData.random_armor("boots", 6, lr)}], ["jewel", {"jewel": "garnet"}], ["jewel", {"jewel": "jade"}],
				["jewel", {"jewel": "lapis"}], ["gold", {"amount": 37}], ["potion", {}]]
			for i in pile.size():
				var a := TAU * i / pile.size()
				var d: Dictionary = pile[i][1]
				d["dropped"] = true
				main._spawn_pickup(pile[i][0], d, at + Vector3(cos(a), 0, sin(a)) * 2.6)
		440:
			_shot("floor2.png")
			# walk the map around (reveals it) and open the full map
			var mm = main.hud.minimap
			var f = main._forest
			for x in range(0, int(f.area.x), 6):
				for z in range(0, int(f.area.y), 6):
					if (x + z) % 12 == 0:
						var q := Vector3(x + 0.5, 0, z + 0.5)
						if f.is_walkable(q):
							main.player.global_position = q
							mm._last_cell = Vector2i(-9, -9)
							mm._process(0.0)
			main.player.global_position = main._door.global_position + main._door.global_transform.basis.z * 2.5
			main._snap_camera()
		444:
			_shot("door.png")
			main.hud.minimap.set_full(true)
		448:
			_shot("map.png")
			main.hud.minimap.set_full(false)
		450:
			_at_landmark(0)
		456:
			_shot("landmark2a.png")
			_at_landmark(1)
		462:
			_shot("landmark2b.png")
			_visit(3, "poraque")
		500:
			_shot("floor3.png")
			_at_landmark(0)
		506:
			_shot("landmark3a.png")
			_at_landmark(1)
		512:
			_shot("landmark3b.png")
			_visit(4, "abelha")
		560:
			_shot("floor4.png")
			_at_landmark(0)
		566:
			_shot("landmark4a.png")
			_at_landmark(1)
		572:
			_shot("landmark4b.png")
			var o = main._guardian
			main.player.global_position = o.global_position - Vector3(3, 0, 3)
			o._aggro = true
			main._snap_camera()
		620:
			_shot("onca.png")
			main.start_floor(5)
			main.player.global_position = main._boss.global_position + Vector3(0, 0, 5)
			main._snap_camera()
			main.player.max_hp = 99999.0
			main.player.hp = 99999.0
			main._on_hp_changed(12.0, 100.0)
		780:
			_shot("boss.png")
			DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
			quit()
	return false


## Stands the hero in front of landmark k of this floor (guards calmed down for the picture).
func _at_landmark(k: int) -> void:
	if k >= main.landmarks.size():
		return
	var pos: Vector3 = main.landmarks[k]["pos"]
	main.player.global_position = pos + Vector3(0.8, 0, 1.6)
	main.landmarks[k]["found"] = true  # no story toast over the picture
	for x in get_nodes_in_group("enemies"):
		if x.home.distance_to(pos) < 5.0:
			x.queue_free()
	main._snap_camera()


## Starts floor n next to a monster of the given type.
func _visit(n: int, type: String) -> void:
	main.start_floor(n)
	main.player.max_hp = 99999.0
	main.player.hp = 99999.0
	for x in get_nodes_in_group("enemies"):
		if x.def["type"] == type and not x.is_queued_for_deletion():
			main.player.global_position = x.home + Vector3(3.5, 0, 3.5) if type != "poraque" else x.home + Vector3(2.5, 0, 2.5)
			break
	main._snap_camera()
