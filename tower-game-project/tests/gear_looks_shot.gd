extends SceneTree
## Screenshots of upgraded gear (needs a window): the hero in a full Ferro set at +7, +11 and
## +15 (the strong aura), in the camp and on floor 1:
##   godot --path . -s res://tests/gear_looks_shot.gd -- <output_dir>

const TEST_SAVE := "user://screenshot_save.json"
const GameData := preload("res://scripts/game_data.gd")

var main: Node
var frame := 0
var out_dir := "user://"
var _last := 0
var _worst := 0
var _phase := "start"
var _skip := 0


func _initialize() -> void:
	Engine.max_fps = 60
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))  # fresh every run
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _shot(name: String) -> void:
	_skip = 2  # saving the PNG is slow: don't count it as a game hitch
	root.get_texture().get_image().save_png(out_dir.path_join(name))
	print("saved ", out_dir.path_join(name))


func _dress(plus: int) -> void:
	for base in ["elmo", "couraca", "manoplas", "perneiras", "grevas"]:
		var it := GameData.make_armor(base, GameData.ITEM_BASES[base]["name"], 8.0, "magic")
		it["plus"] = plus
		main.state.equip_item(it)
	var w: Dictionary = GameData.make_weapon("Espada", 14.0, "magic", [], "espada")
	w["plus"] = plus
	main.state.equip_item(w)
	main.state.notify()


func _mark(next_phase: String) -> void:
	print("PHASE %-14s worst frame %5.1f ms" % [_phase, _worst / 1000.0])
	_phase = next_phase
	_worst = 0


func _process(_delta: float) -> bool:
	frame += 1
	var now := Time.get_ticks_usec()
	if _skip > 0:
		_skip -= 1
	elif _last > 0 and frame > 20:
		_worst = maxi(_worst, now - _last)
	_last = now
	match frame:
		5:
			main.player.global_position = Vector3(-2, 0, 3)
			_dress(7)
			main._snap_camera()
		90:
			_shot("gear_plus7.png")
			_mark("to +11")
			_dress(11)
		120:
			_shot("gear_plus11.png")
			_mark("to +15 (aura)")
			_dress(15)
		150:
			_shot("gear_plus15.png")
			_mark("inventory")
			# one of each rarity in the bag (common, magic, rare, unique), the unique one selected
			for r in ["common", "magic", "rare"]:
				main.state.bag.append(GameData.make_weapon("Foice", 30.0, r, [], "foice"))
			main.state.bag.append(GameData.make_armor("capuz", "Capuz", 3.0, "unique", [{"id": "life", "value": 25},
				{"id": "mf", "value": 20}]))
			main.open_inventory()
			main.camp_ui._tap("bag", main.state.bag.size() - 1)
		180:
			_shot("gear_plus15_inventory.png")
			_mark("floor 1")
			main.camp_ui.close_panel()
			main.camp_ui.enter_tower.emit(1)
		260:
			main._snap_camera()
		275:
			_shot("gear_plus15_floor.png")
		280:
			_mark("end")
			quit()
	return false
