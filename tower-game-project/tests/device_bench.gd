extends Node
## On-device GPU benchmark (phones can't run tests/stress_test.gd from the command line).
## main.gd starts it when the file user://bench.json exists (it is deleted at once, so the next
## launch plays normally). Push it with adb on a debug build:
##   adb shell run-as com.example.towergameproject sh -c "echo {} > files/bench.json"
## then launch the game and read the results:  adb logcat -s godot | grep BENCH
## In the camp and on floor 2 it switches one system off at a time (CONFIGS) and logs the frame,
## script, physics, render-CPU and GPU time of each: what a phone actually pays for.
## First runs on a Samsung M62 (Mali-G76): the CPU had room to spare; the GPU was the limit.

const SETTLE := 2.0
const MEASURE := 4.0
const CONFIGS := ["base", "enemies_frozen", "enemies_no_anim", "game_scripts_off", "hud_off", "physics_30",
	"no_3d_world", "base"]

var main: Node
var _scenes := ["camp", "floor2"]
var _scene := -1
var _cfg := 0
var _t := 0.0
var _gpu := 0.0
var _frame := 0.0
var _n := 0
var _hidden: Array = []  # [node, property, old value] to restore
var _ticks := 0
var _phys_us := 0
var _proc_us := 0
var _render_cpu := 0.0
var _first: Node
var _last: Node


## Marks the start and end of the script callbacks of each frame and physics tick.
class Marker extends Node:
	var bench
	var start: bool
	func _process(_d: float) -> void:
		if start:
			bench._p0 = Time.get_ticks_usec()
		else:
			bench._proc_us += Time.get_ticks_usec() - bench._p0
	func _physics_process(_d: float) -> void:
		if start:
			bench._f0 = Time.get_ticks_usec()
		else:
			bench._phys_us += Time.get_ticks_usec() - bench._f0
			bench._ticks += 1

var _p0 := 0
var _f0 := 0


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS  # keeps measuring when the bench pauses the game
	main.mobile = false  # hold the resolution still
	get_viewport().scaling_3d_scale = 0.5
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for first in [true, false]:
		var m := Marker.new()
		m.bench = self
		m.start = first
		m.process_priority = -100000 if first else 100000
		m.process_physics_priority = -100000 if first else 100000
		m.process_mode = Node.PROCESS_MODE_ALWAYS
		main.add_child(m)
	print("BENCH start: ", RenderingServer.get_video_adapter_name(), " ", DisplayServer.window_get_size())
	_next_scene()


func _next_scene() -> void:
	_scene += 1
	if _scene >= _scenes.size():
		print("BENCH done")
		_restore()
		queue_free()
		return
	_cfg = 0
	if _scenes[_scene] == "floor2":
		main.state.best_floor = maxi(main.state.best_floor, 2)
		main.camp_ui.enter_tower.emit(2)
	_apply()


func _process(delta: float) -> void:
	if _scene < 0 or _scene >= _scenes.size():
		return
	if main.player:
		main.player.hp = main.player.max_hp  # nobody dies during a measurement
	_t += delta
	if _t < SETTLE:
		return
	_gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	_render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid())
	_frame += delta * 1000.0
	_n += 1
	if _n == 1:  # count from the first measured frame
		_ticks = 0
		_phys_us = 0
		_proc_us = 0
	if _t < SETTLE + MEASURE:
		return
	print("BENCH %-7s %-16s frame %5.1f | scripts %5.1f  physics-scripts %5.1f (%.1f ticks) physics-total %5.1f/tick | render-cpu %5.1f gpu %5.1f ms" % [
		_scenes[_scene], CONFIGS[_cfg], _frame / _n, _proc_us / 1000.0 / _n, _phys_us / 1000.0 / _n, float(_ticks) / _n,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, _render_cpu / _n, _gpu / _n])
	_cfg += 1
	if _cfg >= CONFIGS.size():
		_restore()
		_next_scene()
	else:
		_apply()


func _set(node: Object, prop: String, value) -> void:
	_hidden.append([node, prop, node.get(prop)])
	node.set(prop, value)


func _restore() -> void:
	for h in _hidden:
		if is_instance_valid(h[0]):
			h[0].set(h[1], h[2])
	_hidden.clear()
	get_viewport().scaling_3d_scale = 0.5


func _apply() -> void:
	_restore()
	_t = 0.0
	_gpu = 0.0
	_frame = 0.0
	_n = 0
	_ticks = 0
	_phys_us = 0
	_proc_us = 0
	_render_cpu = 0.0
	Engine.physics_ticks_per_second = 60
	var name: String = CONFIGS[_cfg]
	match name:
		"game_scripts_off": _set(main, "process_mode", Node.PROCESS_MODE_DISABLED)
		"hud_off": _set(main.hud, "process_mode", Node.PROCESS_MODE_DISABLED)
		"physics_30": Engine.physics_ticks_per_second = 30
		"no_3d_world":
			if main._level:
				_set(main._level, "visible", false)
	for e in main.get_tree().get_nodes_in_group("enemies"):
		if name == "enemies_frozen":
			_set(e, "process_mode", Node.PROCESS_MODE_DISABLED)
		if name == "enemies_no_anim" and e._anim:
			_set(e._anim, "active", false)
