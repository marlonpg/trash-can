extends SceneTree
## Saves screenshots of floor 1 and the boss floor (needs a window, not --headless):
##   godot --path . -s res://tests/screenshot.gd -- <output_dir>

var main: Node
var frame := 0
var out_dir := "user://"


func _initialize() -> void:
	Engine.max_fps = 60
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
	if frame == 20:
		# walk toward the nearest monster so it is on screen
		var e = get_nodes_in_group("enemies")[0]
		var p = main.player
		var best = e
		for x in get_nodes_in_group("enemies"):
			if x.global_position.distance_to(p.global_position) < best.global_position.distance_to(p.global_position):
				best = x
		p.global_position = best.global_position + Vector3(3, 0, 3)
		main._snap_camera()
		main.player.max_hp = 9999.0
		main.player.hp = 9999.0
	if frame == 140:
		main.player.attack()
	if frame == 144:
		_shot("floor1.png")
		main.start_floor(3)
		main.player.global_position = main._boss.global_position + Vector3(0, 0, 5)
		main._snap_camera()
		main.player.max_hp = 99999.0
		main.player.hp = 99999.0
		main._on_hp_changed(12.0, 100.0)  # show the low-HP effect
	if frame == 300:
		_shot("boss.png")
		quit()
	return false
