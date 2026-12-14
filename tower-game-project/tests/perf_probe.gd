extends SceneTree
## Rendering cost per scene (run windowed, not headless):
##   godot --path . -s res://tests/perf_probe.gd
## Prints draw calls, visible objects, triangles, lights and frame time for the camp and floors 1-5,
## so changes for phones (shadows, render scale, plant culling) can be compared.

const TEST_SAVE := "user://perf_probe_save.json"

var main
var frame := 0
var stage := 0
var samples: Array = []
const SCENES := [0, 1, 2, 3, 4, 5]


func _initialize() -> void:
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)


func _process(_delta: float) -> bool:
	frame += 1
	if frame < 30:
		return false
	var f := frame - 30
	var per := 90
	var idx := f / per
	var t := f % per
	if idx >= SCENES.size():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
		quit()
		return false
	if t == 0:
		var n: int = SCENES[idx]
		if n == 0:
			main.enter_camp()
		else:
			main.player.max_hp = 999999.0
			main.player.hp = 999999.0
			main.start_floor(n)
		main._snap_camera()
		samples.clear()
	elif t > 40:
		var fps_ms := Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		samples.append([
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
			fps_ms])
		if t == per - 1:
			var avg := [0.0, 0.0, 0.0, 0.0]
			for s in samples:
				for i in 4:
					avg[i] += s[i] / samples.size()
			var lights := 0
			for l in main.find_children("*", "Light3D", true, false):
				if l.is_visible_in_tree():
					lights += 1
			var nodes: int = main.find_children("*", "MeshInstance3D", true, false).size()
			print("PERF %-6s draws %5d  objects %5d  tris %7d  lights %3d  meshes %5d  fps %3d" % [
				"camp" if SCENES[idx] == 0 else "floor%d" % SCENES[idx], avg[0], avg[1], avg[2], lights, nodes, Engine.get_frames_per_second()])
	return false
