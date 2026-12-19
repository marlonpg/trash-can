## Screenshots of online play (needs a running server and a window):
##   godot --path . -s res://tests/online_shot.gd -- 127.0.0.1:7777 C:/path/to/folder
## login.png: the title screen; camp_online.png: another player next to our hero;
## floor_online.png: floor 1 as the server runs it, with its ants coming at us.
extends SceneTree

const Online := preload("res://scripts/net/online.gd")

var main: Node
var host := "127.0.0.1:7777"
var out := "user://"


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		host = args[0]
	if args.size() > 1:
		out = args[1]
	OS.set_environment("TOWER_SAVE_PATH", "user://online_shot_save.json")
	main = load("res://scenes/main.tscn").instantiate()
	get_root().add_child(main)
	_run.call_deferred()


func _shot(file: String) -> void:
	await RenderingServer.frame_post_draw
	get_root().get_texture().get_image().save_png(out.path_join(file))
	print("saved ", out.path_join(file))


func _wait(cond: Callable) -> void:
	var end := Time.get_ticks_msec() + 6000
	while not cond.call() and Time.get_ticks_msec() < end:
		await process_frame


func _run() -> void:
	for i in 30:
		await process_frame
	main.show_login()
	for i in 10:
		await process_frame
	await _shot("login.png")
	main._close_login()
	var tag := str(randi() % 100000)
	main.go_online(host, "Iara" + tag, "secret1", true)
	await _wait(func(): return main.online.logged)
	var other := Online.new()
	other.heroes_root = Node3D.new()
	get_root().add_child(other.heroes_root)
	get_root().add_child(other)
	other.login(host, "Jaci" + tag, "secret1", true)
	await _wait(func(): return other.logged)
	# the other player wears iron armor and walks up next to us
	var gear: Dictionary = main.state.equipment.duplicate(true)
	for it in main._test_sets():
		if str(it.get("name", "")).contains("Ferro") or str(it.get("base", "")).contains("ferro"):
			gear[it["slot"]] = it
	other.save({"level": 12, "equipment": gear})
	var p: Vector3 = main.player.global_position
	for i in 12:
		other._send_t = 1.0
		other.report(p + Vector3(1.6 - i * 0.02, 0, 0.4), Vector3(-1, 0, 0), i < 11)
		await create_timer(0.08).timeout
	await _wait(func(): return main.online.remote_count() == 1)
	for i in 30:
		await process_frame
	main.hud.toast("Online: %d other player(s) here" % main.online.remote_count(), Color(0.6, 0.85, 1.0))
	await _shot("camp_online.png")
	other.logout()
	# floor 1 from the server: walk toward the nearest ants and let them come
	main._on_gate_chosen(1)
	await _wait(func(): return main.net_floor)
	var end := Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < end:
		var near := 99.0
		var target = null
		for e in main._net_mobs.values():
			if is_instance_valid(e) and e != main._guardian:
				var d: float = e.global_position.distance_to(main.player.global_position)
				if d < near:
					near = d
					target = e
		if target == null or near < 4.0:
			break
		main._forest.update_flow(target.global_position)
		var dir: Vector3 = main._forest.flow_dir(main.player.global_position)
		if dir == Vector3.ZERO:
			dir = (target.global_position - main.player.global_position).normalized()
		var mv := dir.rotated(Vector3.UP, -main.FX.CAM_YAW)
		main.hud.touch.move_vector = Vector2(mv.x, mv.z)
		await physics_frame
	main.hud.touch.move_vector = Vector2.ZERO
	for i in 50:
		await physics_frame
	main.hud.touch.attack_held = true
	for i in 25:
		await physics_frame
	main.hud.touch.attack_held = false
	await _shot("floor_online.png")
	main.online.logout()
	quit()
