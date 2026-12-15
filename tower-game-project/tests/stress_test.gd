extends SceneTree
## Performance stress test (run WINDOWED, it measures real rendering):
##   godot --path . -s res://tests/stress_test.gd [-- floor=2 crowd=25 only=kills,drops enemy_shadows=0]
## Scenarios: idle, walk, crowd, attack, kills, drops, skill, crowd-noai (monsters animate but
## don't think/move), crowd-frozen (only drawn), parts (cost of each effect call, triangles per
## monster model), firsts (first use of each effect: shader compile hitches; run it alone, with
## the shader cache folder deleted to see what a fresh phone install sees).
## Plays scripted combat scenarios on a floor and prints, per scenario:
##   real frame time (avg / p95 / max), frames over 33 ms ("spikes"), script / physics /
##   GPU time, draw calls, triangles, nodes, and the cost of single game calls
##   (one attack, one loot drop...). Spikes are listed with what happened just before,
##   so a hitch can be traced to "first item drop", "kill", "skill"...
## VSync is turned off so the numbers are the true cost, not the monitor's 60 Hz.

const TEST_SAVE := "user://stress_test_save.json"
const SPIKE_MS := 33.0

var main
var floor_n := 2
var crowd := 25
var only := ""
var enemy_shadows := true
var rng := RandomNumberGenerator.new()

var _scenarios: Array = []
var _si := -1
var _f := 0
var _warm := 0
var _last_us := 0
var _rec: Dictionary
var _tags: Array = []        # what the scenario did in each of the last frames
var _calls := {}             # call name -> [count, total_us, max_us, first_us]
var _summary: Array = []


func _initialize() -> void:
	rng.seed = 7
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=")
		if kv.size() == 2:
			match kv[0]:
				"floor": floor_n = int(kv[1])
				"crowd": crowd = int(kv[1])
				"only": only = kv[1]
				"enemy_shadows": enemy_shadows = kv[1] != "0"
	OS.set_environment("TOWER_SAVE_PATH", TEST_SAVE)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	_scenarios = [
		{"name": "idle", "frames": 150, "setup": func(): pass, "tick": func(_f): return ""},
		{"name": "walk", "frames": 240, "setup": func(): pass, "tick": _tick_walk},
		{"name": "crowd", "frames": 240, "setup": _setup_crowd.bind(false), "tick": func(_f): return ""},
		{"name": "attack", "frames": 300, "setup": _setup_crowd.bind(false), "tick": _tick_attack},
		{"name": "kills", "frames": 360, "setup": _setup_crowd.bind(true), "tick": _tick_kills},
		{"name": "drops", "frames": 300, "setup": _clear_enemies, "tick": _tick_drops},
		{"name": "skill", "frames": 300, "setup": _setup_crowd.bind(false), "tick": _tick_skill},
		{"name": "crowd-inv", "frames": 240, "setup": _setup_crowd_inventory, "tick": _tick_crowd_inventory},
		{"name": "crowd-aura", "frames": 240, "setup": _setup_crowd_aura, "tick": func(_f): return ""},
		{"name": "crowd-noai", "frames": 240, "setup": _setup_crowd_mode.bind("noai"), "tick": func(_f): return ""},
		{"name": "crowd-frozen", "frames": 240, "setup": _setup_crowd_mode.bind("frozen"), "tick": func(_f): return ""},
		{"name": "camp", "frames": 240, "setup": func(): main.enter_camp(), "tick": _tick_walk},
		{"name": "parts", "frames": 60, "setup": _setup_parts, "tick": func(_f): return ""},
		{"name": "firsts", "frames": 15 * 16, "setup": _setup_firsts, "tick": _tick_firsts},
	]
	if only != "":
		_scenarios = _scenarios.filter(func(s): return s["name"] in only.split(","))


func _process(_delta: float) -> bool:
	var now := Time.get_ticks_usec()
	var dt_ms := (now - _last_us) / 1000.0 if _last_us > 0 else 0.0
	_last_us = now
	if _si == -1:
		# first frames: let the game build its camp, then go to the floor
		_warm += 1
		if _warm == 5:
			main.player.max_hp = 1e9
			main.player.hp = 1e9
			# fully dressed: what a real hero costs to draw (every body slot hangs pieces on bones)
			var gd = load("res://scripts/game_data.gd")
			for base in ["elmo", "couraca", "manoplas", "perneiras", "grevas", "muiraquita", "anel_ouro"]:
				main.state.equip_item(gd.make_armor(base, "test", 5.0, "magic"))
			main.state.notify()
			main.rng.seed = 12345  # same floor layout every run: numbers compare
			seed(12345)
			main.start_floor(floor_n)
			main._snap_camera()
		if _warm > 60:
			_next()
		return false
	if _si >= _scenarios.size():
		return false
	var sc: Dictionary = _scenarios[_si]
	_f += 1
	if _f > 20:  # the scenario's first frames are its own setup cost: recorded separately
		_record(dt_ms)
	elif _f > 1:
		_rec["setup_ms"] = maxf(_rec["setup_ms"], dt_ms)
	main.player.hp = main.player.max_hp
	var tag: String = sc["tick"].call(_f)
	_tags.push_front(tag)
	if _tags.size() > 3:
		_tags.pop_back()
	if _f >= sc["frames"] + 20:
		_report(sc["name"])
		_next()
	return false


func _next() -> void:
	_si += 1
	if _si >= _scenarios.size():
		_print_summary()
		DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_SAVE))
		quit()
		return
	_f = 0
	_tags.clear()
	_calls.clear()
	_rec = {"dt": [], "proc": [], "phys": [], "gpu": [], "cpu_r": [], "spikes": [], "setup_ms": 0.0,
		"draws": 0.0, "tris": 0.0, "objs": 0.0}
	_scenarios[_si]["setup"].call()


func _record(dt_ms: float) -> void:
	var vp := root.get_viewport_rid()
	_rec["dt"].append(dt_ms)
	_rec["proc"].append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_rec["phys"].append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_rec["gpu"].append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	_rec["cpu_r"].append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
	_rec["draws"] = maxf(_rec["draws"], Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	_rec["tris"] = maxf(_rec["tris"], Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_rec["objs"] = maxf(_rec["objs"], Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME))
	if _scenarios[_si]["name"] == "firsts" and _f > 21:
		var step := (_f - 22) / 15
		if step < _first_steps.size():
			var k: String = _first_steps[step][0]
			_first_worst[k] = maxf(_first_worst.get(k, 0.0), dt_ms)
	if dt_ms > SPIKE_MS:
		var what := ", ".join(_tags.filter(func(t): return t != ""))
		_rec["spikes"].append("%.0f ms after [%s]" % [dt_ms, what if what != "" else "nothing"])


## Runs `f` and books its cost under `name` (first call separately: loading / compiling shows up there).
func _timed(name: String, f: Callable):
	var t0 := Time.get_ticks_usec()
	var r = f.call()
	var us := Time.get_ticks_usec() - t0
	if not _calls.has(name):
		_calls[name] = [0, 0, 0, us]
	var c: Array = _calls[name]
	c[0] += 1
	c[1] += us
	c[2] = maxi(c[2], us)
	return r


# ------------------------------------------------------------------ scenarios

func _enemies() -> Array:
	return main.get_tree().get_nodes_in_group("enemies")


func _clear_enemies() -> void:
	for e in _enemies():
		e.remove_from_group("enemies")
		e.queue_free()


func _spawn_near(kill_easy: bool) -> Node:
	var pool: Array = main.FLOOR_SPAWNS[floor_n]
	var a := rng.randf() * TAU
	var r := rng.randf_range(2.0, 6.0)
	var pos: Vector3 = main.player.global_position + Vector3(cos(a), 0, sin(a)) * r
	var e = _timed("spawn enemy", func(): return main._spawn_enemy(pool[rng.randi() % pool.size()], pos))
	if kill_easy:
		e.hp = 1.0
	else:
		e.max_hp = 1e9
		e.hp = 1e9
	e._aggro = true
	if not enemy_shadows:
		for mi in e.find_children("*", "GeometryInstance3D", true, false):
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if e.hidden:
		e.set_hidden(false)
	return e


func _setup_crowd(kill_easy: bool) -> void:
	_clear_enemies()
	for i in crowd:
		_spawn_near(kill_easy)


## A crowd around a hero in a full +15 Ferro set: shiny gear, rim of light and the huge aura.
func _setup_crowd_aura() -> void:
	_setup_crowd(false)
	var GD = load("res://scripts/game_data.gd")
	for base in ["elmo", "couraca", "manoplas", "perneiras", "grevas"]:
		var it: Dictionary = GD.make_armor(base, "x", 8.0, "magic")
		it["plus"] = 15
		main.state.equip_item(it)
	main.state.weapon["plus"] = 15
	main.state.notify()


## A crowd fighting you while the inventory is open (the game no longer pauses for it): the
## paper doll renders a second 3D view and the panel redraws when loot comes in.
func _setup_crowd_inventory() -> void:
	_setup_crowd(false)
	main.open_inventory()
	main.camp_ui._tap("bag", 0)


func _tick_crowd_inventory(f: int) -> String:
	if f == 120:
		main.state.add_jewel("lapis")  # loot arriving while it is open -> one redraw
		return "inv-refresh"
	if f == 239:
		main.camp_ui.close_panel()
	return ""


## noai: monsters keep animating but don't think or move (AI + physics cost removed);
## frozen: nothing runs at all (only drawing them is left).
func _setup_crowd_mode(mode: String) -> void:
	_setup_crowd(false)
	for e in _enemies():
		if mode == "noai":
			e.set_physics_process(false)
		else:
			e.process_mode = Node.PROCESS_MODE_DISABLED


func _tick_walk(f: int) -> String:
	# walks in a slow circle through the forest (keyboard actions, like a player would)
	var a := f * 0.025
	var v := Vector2(cos(a), sin(a))
	Input.action_press("move_right", maxf(v.x, 0.0))
	Input.action_press("move_left", maxf(-v.x, 0.0))
	Input.action_press("move_down", maxf(v.y, 0.0))
	Input.action_press("move_up", maxf(-v.y, 0.0))
	if f >= 240:
		for act in ["move_right", "move_left", "move_down", "move_up"]:
			Input.action_release(act)
	return ""


func _tick_attack(_f: int) -> String:
	if main.player._attack_timer > 0.0:
		return ""
	_timed("attack (swing + hits)", main.player.attack)
	return "attack"


func _tick_kills(f: int) -> String:
	var tag := ""
	if main.player._attack_timer <= 0.0:
		var before := _enemies().size()
		_timed("attack (swing + hits)", main.player.attack)
		var killed := before - _enemies().size()
		tag = "attack" if killed == 0 else "attack killed %d" % killed
	# keep the crowd full: new victims walk in
	if f % 10 == 0:
		while _enemies().size() < crowd:
			_spawn_near(true)
	return tag


func _tick_drops(f: int) -> String:
	if f % 15 != 0:
		return ""
	# a champion's worth of loot falls 2-5 m from the hero (inside the magnet: it gets picked up)
	var drops: Array = GameData_roll()
	var a := rng.randf() * TAU
	var pos: Vector3 = main.player.global_position + Vector3(cos(a), 0, sin(a)) * rng.randf_range(2.0, 5.0)
	var kinds := {}
	for d in drops:
		kinds[d["type"]] = true
	_timed("spawn loot (%d)" % drops.size(), func(): main._spawn_loot(drops, pos))
	return "drop " + "+".join(kinds.keys())


func GameData_roll() -> Array:
	var gd = load("res://scripts/game_data.gd")
	var lvl: int = main.FLOORS[floor_n]["levels"][1]
	var drops: Array = gd.roll_loot(lvl, rng, "normal", 300.0)
	drops.append({"type": "item", "item": gd.random_item(lvl, rng, 300.0)})
	return drops


func _tick_skill(f: int) -> String:
	var tag := _tick_attack(f)
	if f % 40 == 0:
		main.player.skill_timer = 0.0
		_timed("skill (spin)", main.player.skill_spin)
		tag = "skill"
	return tag


## First use of each effect, one every 15 frames: the slowest frame right after it.
## A first use that costs much more than a repeat = a shader compiled on the spot (phones
## stall for that). Run it alone (only=firsts) so nothing was used before.
var _first_steps: Array = []
var _first_worst := {}


func _setup_firsts() -> void:
	_setup_crowd(false)
	var Juice = load("res://scripts/juice.gd")
	var FXs = load("res://scripts/fx.gd")
	var gd = load("res://scripts/game_data.gd")
	var lvl: Node = main._level
	var item_lvl: int = main.FLOORS[floor_n]["levels"][1]
	var at := func() -> Vector3: return main.player.global_position + Vector3(1.5, 0.8, 1.5)
	var e = func(): return _enemies()[0]
	_first_steps = [
		["nothing (baseline)", func(): pass],
		["burst", func(): Juice.burst(lvl, at.call(), Color(0.5, 0, 0), 16, 5.0, 0.7)],
		["burst again", func(): Juice.burst(lvl, at.call(), Color(0.5, 0, 0), 16, 5.0, 0.7)],
		["burst glow", func(): Juice.burst(lvl, at.call(), Color(0.5, 0.8, 1), 24, 6.0, 0.4, true)],
		["splat", func(): Juice.splat(lvl, at.call(), Color(0.5, 0, 0), 0.5, 12.0)],
		["slash", func(): Juice.slash(lvl, at.call(), Vector3.FORWARD, Color.WHITE, 2.4)],
		["slash again", func(): Juice.slash(lvl, at.call(), Vector3.FORWARD, Color.WHITE, 2.4)],
		["ring", func(): Juice.ring(lvl, at.call(), Color.WHITE, 3.0, 0.3)],
		["floating text", func(): FXs.floating_text(lvl, at.call(), "123", Color.WHITE, 48)],
		["enemy hit flash", func(): e.call()._flash()],
		["pickup gold", func(): main._spawn_pickup("gold", {"amount": 5}, at.call())],
		["pickup potion", func(): main._spawn_pickup("potion", {}, at.call())],
		["pickup jewel", func(): main._spawn_pickup("jewel", {"jewel": "lapis"}, at.call())],
		["pickup item", func(): main._spawn_pickup("item", {"item": gd.random_item(item_lvl, rng, 300.0)}, at.call() + Vector3(3, 0, 0))],
		["enemy death", func(): e.call().take_damage(1e12, main.player.global_position, false)],
		["skill", func(): main.player.skill_timer = 0.0; main.player.skill_spin()],
	]
	_first_worst.clear()


func _tick_firsts(f: int) -> String:
	var g := f - 21  # after the 20 setup frames
	if g < 0:
		return ""
	var step := g / 15
	if g % 15 == 0 and step < _first_steps.size():
		_timed("call " + _first_steps[step][0], _first_steps[step][1])
		_first_worst[_first_steps[step][0]] = 0.0
	return ""


## Cost of each effect / game call on its own (CPU, 30 calls each), and triangles per monster
## model: tells WHICH part of "attack" or "kill" is expensive.
func _setup_parts() -> void:
	_setup_crowd(false)
	var Juice = load("res://scripts/juice.gd")
	var FXs = load("res://scripts/fx.gd")
	var lvl: Node = main._level
	var e = _enemies()[0]
	var at: Vector3 = main.player.global_position + Vector3(1, 0.8, 1)
	var gd = load("res://scripts/game_data.gd")
	var item_lvl: int = main.FLOORS[floor_n]["levels"][1]
	for i in 30:
		_timed("Juice.burst (blood)", func(): Juice.burst(lvl, at, Color(0.5, 0, 0), 16, 5.0, 0.7))
		_timed("Juice.burst glow", func(): Juice.burst(lvl, at, Color(0.5, 0.8, 1), 24, 6.0, 0.4, true))
		_timed("Juice.splat", func(): Juice.splat(lvl, at, Color(0.5, 0, 0), 0.5, 12.0))
		_timed("Juice.slash", func(): Juice.slash(lvl, at, Vector3.FORWARD, Color.WHITE, 2.4))
		_timed("Juice.ring", func(): Juice.ring(lvl, at, Color.WHITE, 3.0, 0.3))
		_timed("Juice.sfx", func(): Juice.sfx("hit", at))
		_timed("FX.floating_text", func(): FXs.floating_text(lvl, at, str(100 + i), Color.WHITE, 48))
		_timed("enemy._flash", e._flash)
		_timed("enemy._impact", func(): e._impact(10.0, false))
		_timed("enemy.take_damage", func(): e.take_damage(1.0, main.player.global_position, false))
		_timed("pickup gold", func(): main._spawn_pickup("gold", {"amount": 5}, at))
		_timed("pickup item", func(): main._spawn_pickup("item", {"item": gd.random_item(item_lvl, rng, 300.0)}, at + Vector3(3, 0, 0)))
		_timed("_refresh_inventory", main._refresh_inventory)
	for k in main.FLOOR_SPAWNS:
		for t in main.FLOOR_SPAWNS[k]:
			if _calls.has("tris " + t):
				continue
			var m = main._spawn_enemy(t, at + Vector3(0, 0, 4))
			_calls["tris " + t] = [1, _tris(m) * 1000, 0, 0]
			m.remove_from_group("enemies")
			m.queue_free()
	_calls["tris hero"] = [1, _tris(main.player) * 1000, 0, 0]


func _tris(n: Node) -> int:
	var t := 0
	for mi in n.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh == null or not mi.visible:
			continue
		for s in mi.mesh.get_surface_count():
			var arr: Array = mi.mesh.surface_get_arrays(s)
			var idx = arr[Mesh.ARRAY_INDEX]
			t += (idx.size() if idx != null and idx.size() > 0 else arr[Mesh.ARRAY_VERTEX].size()) / 3
	return t


# ------------------------------------------------------------------ report

func _avg(a: Array) -> float:
	if a.is_empty():
		return 0.0
	var s := 0.0
	for v in a:
		s += v
	return s / a.size()


func _pct(a: Array, p: float) -> float:
	if a.is_empty():
		return 0.0
	var b := a.duplicate()
	b.sort()
	return b[mini(b.size() - 1, int(b.size() * p))]


func _report(name: String) -> void:
	var dt: Array = _rec["dt"]
	var nodes: int = main.get_tree().get_node_count()
	var line := "STRESS %-7s fps %4d  frame avg %5.1f p95 %5.1f max %6.1f ms  spikes %2d | script %4.1f  physics %4.1f  render-cpu %4.1f  gpu %4.1f ms | draws %4d  tris %6dk  objs %4d  nodes %5d  enemies %d  setup-hitch %.0f ms" % [
		name, roundi(1000.0 / maxf(_avg(dt), 0.01)), _avg(dt), _pct(dt, 0.95), _pct(dt, 1.0), _rec["spikes"].size(),
		_avg(_rec["proc"]), _avg(_rec["phys"]), _avg(_rec["cpu_r"]), _avg(_rec["gpu"]),
		_rec["draws"], _rec["tris"] / 1000.0, _rec["objs"], nodes, _enemies().size(), _rec["setup_ms"]]
	print(line)
	_summary.append(line)
	for k in _calls:
		var c: Array = _calls[k]
		var cl := "    call %-24s x%-4d avg %6.2f ms  max %6.2f ms  first %6.2f ms" % [k, c[0], c[1] / 1000.0 / c[0], c[2] / 1000.0, c[3] / 1000.0]
		print(cl)
	if name == "firsts":
		for k in _first_worst:
			print("    first %-22s worst frame after it %6.1f ms" % [k, _first_worst[k]])
	var sp: Array = _rec["spikes"]
	for i in mini(sp.size(), 6):
		print("    spike " + sp[i])
	if sp.size() > 6:
		print("    ... %d more spikes" % (sp.size() - 6))


func _print_summary() -> void:
	print("STRESS done: floor %d, crowd %d, %s renderer" % [floor_n, crowd, ProjectSettings.get_setting("rendering/renderer/rendering_method")])
