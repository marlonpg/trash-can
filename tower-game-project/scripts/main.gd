extends Node3D
## Game manager: the survivors' cave camp (hub) and the tower floors.
## Flow: camp -> Tower Gate -> floors -> (death / retreat / victory) -> camp.
## Floors 1-2: procedural jungle mazes — find the KEY, reach the DOOR (Druaga-style),
## kill every monster to reveal the floor's hidden treasure chest.
## Floor 1: a tight maze full of bullet ant swarms; the Tityus scorpion guards the key.
## Floor 3: boss arena — Curupira, guardian of the jungle floors.

const FX := preload("res://scripts/fx.gd")
const GameData := preload("res://scripts/game_data.gd")
const FloorGenerator := preload("res://scripts/floor_generator.gd")
const Player := preload("res://scripts/player.gd")
const Enemy := preload("res://scripts/enemy.gd")
const Curupira := preload("res://scripts/curupira.gd")
const Pickup := preload("res://scripts/pickup.gd")
const Hud := preload("res://scripts/hud.gd")
const Atmosphere := preload("res://scripts/atmosphere.gd")
const Ambience := preload("res://scripts/ambience.gd")
const Juice := preload("res://scripts/juice.gd")
const Telegraph := preload("res://scripts/telegraph.gd")
const LevelArt := preload("res://scripts/level_art.gd")
const StairsGate := preload("res://scripts/stairs_gate.gd")
const UiTheme := preload("res://scripts/ui_theme.gd")
const Forest := preload("res://scripts/forest.gd")
const WildsGenerator := preload("res://scripts/wilds_generator.gd")
const GameState := preload("res://scripts/game_state.gd")
const Camp := preload("res://scripts/camp.gd")
const CampUI := preload("res://scripts/camp_ui.gd")
const CharacterRig := preload("res://scripts/character_rig.gd")
const Online := preload("res://scripts/net/online.gd")
const LoginScreen := preload("res://scripts/net/login_screen.gd")

const BOSS_FLOOR := 5
## TEMPORARY, for testing upgrade looks and set auras: Ubirajara also sells full sets at
## +7 (Couro), +11 (Couro) and +15 (Ferro) for 1 gold a piece. Set to false to remove.
const TEST_SETS_IN_SHOP := true
## The tower's first floors follow the Amazon from the forest floor up to the giants
## (see BALANCE.md). Each maze floor:
##   levels: monster levels [near the start, deep inside] · braid: extra walls removed
##   (low = more dead ends) · enemies / groups: how many and in packs of [min, max]
##   boss + boss_level: guards the KEY in the farthest cell and drops it
##   elite + elite_level: a strong monster somewhere in the middle of the maze
##   water: share of cells flooded (slows you; water animals live there)
##   theme: ground / wall colors, trees, logs, leaf litter, ferns, reeds
const FLOORS := {
	1: {"name": "Chão da Floresta", "cols": 7, "rows": 7, "braid": 0.06, "enemies": 54,
		"groups": [3, 5], "levels": [1, 3], "boss": "tityus", "boss_level": 5,
		"theme": {"ground": Color(0.2, 0.14, 0.08), "wall": Color(0.26, 0.2, 0.14), "moss": Color(0.18, 0.2, 0.08),
			"trees": 0.3, "logs": 0.35, "leaves": 0.9, "ferns": 0.2,
			"fog": Color(0.03, 0.022, 0.012), "mist": Color(0.35, 0.3, 0.22, 0.35), "shafts": 0.14, "motes": "spores", "mote_color": Color(0.9, 0.75, 0.4, 0.5), "wet": 0.35, "kapok": 0.2, "roots": 0.6, "rocks": 0.1},
		"intro": "Leaf litter, roots and fallen trunks. The ground hums... the bullet ants have made this floor their nest."},
	2: {"name": "Floresta Fechada", "cols": 7, "rows": 7, "braid": 0.12,
		"wilds": {"size": Vector2(64, 64), "glades": 16, "glade_radius": Vector2(3.0, 5.0), "path_width": Vector2(1.5, 1.8), "loops": 0.3}, "enemies": 40,
		"groups": [2, 3], "levels": [5, 7], "boss": "jararaca", "boss_level": 9,
		"theme": {"ground": Color(0.1, 0.13, 0.07), "wall": Color(0.12, 0.18, 0.09), "moss": Color(0.08, 0.2, 0.06),
			"trees": 0.8, "logs": 0.2, "leaves": 0.5, "ferns": 0.7, "dark": true,
			"fog": Color(0.006, 0.02, 0.01), "mist": Color(0.2, 0.3, 0.2, 0.45), "shafts": 0.07, "motes": "fireflies", "mote_color": Color(0.7, 1.0, 0.35, 0.9), "wet": 0.6, "kapok": 0.55, "roots": 0.4, "rocks": 0.1},
		"intro": "The canopy closes over you. Something in the leaves is perfectly still... watch where you step."},
	3: {"name": "Floresta Alagada", "cols": 7, "rows": 7, "braid": 0.2,
		"wilds": {"size": Vector2(66, 66), "glades": 15, "glade_radius": Vector2(3.6, 6.5), "path_width": Vector2(1.6, 2.1), "loops": 0.4}, "enemies": 42,
		"groups": [3, 5], "levels": [9, 11], "boss": "sucuri", "boss_level": 13, "water": 0.45,
		"theme": {"ground": Color(0.14, 0.13, 0.09), "wall": Color(0.2, 0.22, 0.18), "moss": Color(0.1, 0.18, 0.1),
			"trees": 0.4, "logs": 0.2, "leaves": 0.2, "ferns": 0.2, "reeds": 0.8,
			"fog": Color(0.01, 0.022, 0.026), "mist": Color(0.32, 0.4, 0.42, 0.38), "shafts": 0.1, "motes": "insects", "mote_color": Color(0.7, 0.85, 0.9, 0.35), "wet": 0.9, "kapok": 0.3, "roots": 0.3, "rocks": 0.15},
		"intro": "Black water between the roots. The water slows you down... and things move under it."},
	4: {"name": "Domínio dos Gigantes", "cols": 8, "rows": 8, "braid": 0.35,
		"wilds": {"size": Vector2(76, 76), "glades": 16, "glade_radius": Vector2(4.5, 8.0), "path_width": Vector2(1.9, 2.6), "loops": 0.45}, "enemies": 62,
		"groups": [5, 8], "levels": [13, 15], "boss": "onca", "boss_level": 17,
		"elite": "jacare", "elite_level": 15, "water": 0.25,
		"theme": {"ground": Color(0.26, 0.21, 0.13), "wall": Color(0.28, 0.25, 0.2), "moss": Color(0.15, 0.2, 0.08),
			"trees": 0.35, "logs": 0.25, "leaves": 0.4, "ferns": 0.3, "reeds": 0.5,
			"fog": Color(0.03, 0.025, 0.012), "mist": Color(0.4, 0.36, 0.25, 0.25), "shafts": 0.3, "motes": "pollen", "mote_color": Color(1.0, 0.85, 0.4, 0.45), "wet": 0.45, "kapok": 0.35, "roots": 0.2, "rocks": 0.35},
		"intro": "Wide riverbanks and clearings. A deep buzzing fills the air... and something big is watching from the trees."},
	5: {"name": "Trono do Curupira", "cols": 5, "rows": 5, "enemies": 0, "levels": [18, 19], "intro": "",
		"theme": {"ground": Color(0.2, 0.17, 0.12), "wall": Color(0.3, 0.28, 0.25), "moss": Color(0.14, 0.2, 0.1),
			"trees": 0.45, "logs": 0.1, "leaves": 0.3, "ferns": 0.1,
			"fog": Color(0.04, 0.012, 0.005), "mist": Color(0.4, 0.2, 0.12, 0.35), "shafts": 0.0, "motes": "embers", "mote_color": Color(1.0, 0.45, 0.1, 0.9), "wet": 0.2, "kapok": 0.3, "roots": 0.3, "rocks": 0.1}},
}
## Landmark clearings: two hand-made set pieces per floor (2-4), each with a guarded chest.
##   props: [model id, offset from the clearing centre (x, z, turned to face the camera), scale]
##   guards: [monster, how many] (one of them is always a champion); wet: needs a flooded clearing
const LANDMARKS := {
	2: [
		{"id": "tapper_camp", "name": "Rubber tappers' camp", "wet": false, "light": Color(1.0, 0.6, 0.25), "guards": ["coral", 2],
			"props": [["tapper_hut", Vector2(0.0, -1.2), 1.0]],
			"text": "An abandoned rubber tappers' camp. Whoever lived here left in a hurry..."},
		{"id": "spider_nest", "name": "Armadeira nest", "wet": false, "light": Color(0.7, 0.8, 0.9), "guards": ["armadeira", 4],
			"props": [["spider_web", Vector2(-2.0, -1.6), 1.1], ["spider_web", Vector2(2.1, -0.8), 0.9], ["spider_web", Vector2(0.2, -2.6), 1.2], ["skeleton", Vector2(0.9, 0.9), 1.0]],
			"text": "Webs everywhere, and egg sacs... you walked into the armadeiras' nest."},
	],
	3: [
		{"id": "stilt_house", "name": "Sunken stilt house", "wet": true, "light": Color(0.5, 0.8, 0.85), "guards": ["piranha", 4],
			"props": [["stilt_ruin", Vector2(0.0, -1.0), 1.0]],
			"text": "A stilt house, half swallowed by the flood. Something glints under the planks."},
		{"id": "canoe", "name": "Wrecked canoe", "wet": true, "light": Color(0.45, 0.75, 0.9), "guards": ["poraque", 1],
			"props": [["canoe_wreck", Vector2(-0.6, -0.6), 1.0], ["reeds", Vector2(1.4, -1.2), 1.2], ["reeds", Vector2(-1.8, 0.6), 1.0]],
			"text": "A dugout canoe, holed and half sunk. Its owner never made it out of the water."},
	],
	4: [
		{"id": "hive", "name": "Hive tree", "wet": false, "light": Color(1.0, 0.65, 0.15), "guards": ["abelha", 6],
			"props": [["hive_tree", Vector2(0.0, -1.6), 1.1]],
			"text": "A dead giant full of honeycomb. The buzzing gets louder..."},
		{"id": "urns", "name": "Marajoara urns", "wet": false, "light": Color(0.9, 0.45, 0.3), "guards": ["abelha", 4],
			"props": [["urns", Vector2(0.0, -1.2), 1.1], ["skeleton", Vector2(1.5, 0.2), 1.0]],
			"text": "Painted funeral urns of an ancient people. Some have been broken open..."},
	],
}
## Which monsters appear on each floor (weighted by repetition). Water animals only spawn
## in flooded cells. Floor 5 = the animals the Curupira calls.
const FLOOR_SPAWNS := {
	1: ["ant"],
	2: ["armadeira", "armadeira", "coral"],
	3: ["piranha", "piranha", "piranha", "poraque"],
	4: ["abelha"],
	5: ["armadeira", "coral", "abelha"],
}
const BOSS_LEVEL := 19
## Camera: diagonal like Mu Online (45 degree yaw, see FX.CAM_YAW), tilted 55 degrees down
## and close like Diablo 3, so the hero's gear is easy to read.
const CAM_PITCH := -55.0
const CAM_DIST := 15.5
const CAM_FOV := 50.0

var rng := RandomNumberGenerator.new()
var player: Player
var hud: Hud
var camera: Camera3D
var juice: Node
## Floating particles around the hero (fireflies, spores...), per floor.
var _motes: CPUParticles3D

## 0 = in the camp.
var floor_num := 0
var has_key := false
var state: GameState
var camp_ui: CampUI
var in_camp := false
var _camp: Dictionary = {}
var _interact_id := ""
var _attack_was_down := false
var _intro_shown := false
var _altar: Node3D
var _altar_id := ""
var _altar_used := false
## This floor's landmark clearings: [{"def", "cell", "pos", "found"}]
var landmarks: Array = []
var _altar_rune_mat: StandardMaterial3D
## Extra gold-find % for this floor (Altar de Sangue).
var _floor_gold_bonus := 0.0
## Burning ground left by "Ardente" champions: [{node, pos, time}].
var _fires: Array = []
var _fire_tick := 0.0
const INTERACT_DIST := 3.0
const NAME_SHOW_DIST := 5.5  # camp NPC name labels fade in inside this radius

var _level: Node3D
var _door: Node3D
## The stairs you came up by: the hero steps out of them at the start of every floor.
var _arrival: Node3D
var _door_open := false
var _cells: Array = []
var _secret_found := false
## Online floor: loot the server rolled, net id -> pickup node; how the server said we died.
var _net_drops := {}
var _net_death := {}
var _transitioning := false
var _locked_msg_cooldown := 0.0
var _boss = null
## Floor guardian carrying the key (floor 1: the Tityus scorpion).
var _guardian = null
var _dist_from_start: Dictionary = {}
## Organic floors: where each clearing is and how big (empty on maze floors = grid cells).
var _centers: Dictionary = {}
var _radii: Dictionary = {}
## Flooded cells of the current floor.
var _water: Dictionary = {}
## The floor's forest (thickets, trails, ponds, camera fade); null in the camp.
var _forest
var _ground_mat: ShaderMaterial
## Strong elite in the middle of floor 4.
var _elite = null
var _boss_bar_for = null
var atmosphere: Atmosphere
var ambience: Ambience
var _env: Environment
var _moon: DirectionalLight3D
var _lightning_timer := 12.0
## Playing online (scripts/net/online.gd); null offline.
var online: Online
var _login: LoginScreen
var _remote_root: Node3D
## This floor is run by the server (online, phase 2): its monsters are puppets (net_id -> Enemy).
var net_floor := false
var _net_mobs := {}


func _ready() -> void:
	UiTheme.apply()  # shared font + leather/bronze widgets, before any UI exists
	rng.randomize()
	_setup_input()
	_setup_environment()
	_setup_mobile_rendering()

	atmosphere = Atmosphere.new()
	add_child(atmosphere)
	ambience = Ambience.new()
	add_child(ambience)
	juice = Juice.new()
	add_child(juice)
	juice.atmosphere = atmosphere

	state = GameState.new()
	if OS.has_environment("TOWER_SAVE_PATH"):  # tests use their own save file
		state.save_path = OS.get_environment("TOWER_SAVE_PATH")
	state.load_save()
	state.changed.connect(_refresh_inventory)

	hud = Hud.new()
	add_child(hud)
	hud.minimap.world = self
	hud.touch.skill_pressed.connect(_use_skill)
	hud.touch.potion_pressed.connect(_use_potion)
	hud.overlay_button_pressed.connect(_on_overlay_button)
	hud.camp_button_pressed.connect(_retreat_to_camp)
	hud.bag_button_pressed.connect(open_inventory)
	hud.pick_button_pressed.connect(_pick_up_dropped)

	camp_ui = CampUI.new()
	camp_ui.state = state
	camp_ui.process_mode = Node.PROCESS_MODE_ALWAYS  # works while the tower is paused
	for f in FLOORS:
		camp_ui.floor_names[f] = FLOORS[f]["name"]
	add_child(camp_ui)
	camp_ui.enter_tower.connect(_on_gate_chosen)
	camp_ui.heal_requested.connect(func(): player.heal(player.max_hp - player.hp))
	camp_ui.toast.connect(func(t, c): hud.toast(t, c))
	camp_ui.closed.connect(_on_panel_closed)
	camp_ui.drop_item.connect(_drop_item)
	hud.touch.blockers = [camp_ui._inv, camp_ui._panel, camp_ui._tip, camp_ui._tip_worn]

	player = Player.new()
	player.state = state
	add_child(player)
	if mobile:
		player.set_torch_cheap_shadow()
	camp_ui.player = player
	player.weapon_broke.connect(func(): Juice.sfx("break", player.global_position))
	player.weapon_broke.connect(func(): hud.toast("Your weapon BROKE! Half damage until Arumã repairs it.", Color(1, 0.4, 0.3), 3.5))
	player.health_changed.connect(hud.set_hp)
	player.health_changed.connect(_on_hp_changed)
	player.xp_changed.connect(hud.set_xp)
	player.leveled_up.connect(func(_lv): _level_up_fx())
	player.leveled_up.connect(func(lv): hud.toast("LEVEL UP!  Level %d   +%d attribute points (I)" % [lv, GameData.POINTS_PER_LEVEL], Color(0.8, 0.6, 1.0)))
	player.died.connect(_on_player_died)
	state.changed.connect(player.refresh_stats)
	hud.set_hp(player.hp, player.max_hp)
	hud.set_xp(state.xp, state.xp_to_next, state.level)

	camera = Camera3D.new()
	camera.fov = CAM_FOV
	camera.rotation = Vector3(deg_to_rad(CAM_PITCH), FX.CAM_YAW, 0)
	add_child(camera)
	camera.current = true
	juice.camera = camera

	_refresh_inventory()
	enter_camp()
	# phones: on-device GPU benchmark, started by a file pushed with adb (tests/device_bench.gd)
	if FileAccess.file_exists("user://bench.json"):
		DirAccess.remove_absolute("user://bench.json")
		add_child(load("res://tests/device_bench.gd").new())
	if _wants_login():
		show_login()


# ---------------------------------------------------------------- setup

func _setup_input() -> void:
	_add_action("move_left", [KEY_A, KEY_LEFT])
	_add_action("move_right", [KEY_D, KEY_RIGHT])
	_add_action("move_up", [KEY_W, KEY_UP])
	_add_action("move_down", [KEY_S, KEY_DOWN])
	_add_action("attack", [KEY_J, KEY_SPACE])
	_add_action("skill", [KEY_K])
	_add_action("potion", [KEY_Q, KEY_H])
	_add_action("interact", [KEY_E, KEY_ENTER])
	_add_action("inventory", [KEY_I, KEY_TAB])
	_add_action("map", [KEY_M])
	_add_action("fps", [KEY_F3])


func _add_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


## Phones have very dense screens: draw the 3D world at 75% and upscale it with FSR
## (sharpened), the UI stays at full resolution.
## Phones (or TOWER_MOBILE=1 on a desktop, to try it): the 3D world renders below the screen
## resolution and is upscaled (the HUD stays sharp). The scale follows the GPU: once a second
## it steps down while the GPU needs more than RES_GPU_HIGH ms a frame, and back up while it needs
## less than RES_GPU_LOW, between RES_MIN and RES_MAX. The torch shadow uses 2 passes, not 6.
const RES_START := 0.7
const RES_MIN := 0.5
const RES_MAX := 0.8
const RES_STEP := 0.05
const RES_GPU_HIGH := 13.0
const RES_GPU_LOW := 8.0
var mobile := false
var _res_t := 0.0
var _gpu_sum := 0.0
var _gpu_n := 0


func _setup_mobile_rendering() -> void:
	mobile = OS.has_feature("mobile") or OS.get_environment("TOWER_MOBILE") == "1"
	if not mobile:
		return
	var vp := get_viewport()
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR  # FSR needs Forward+, not the Mobile renderer
	vp.scaling_3d_scale = RES_START
	RenderingServer.viewport_set_measure_render_time(vp.get_viewport_rid(), true)


func _adapt_resolution(delta: float) -> void:
	var vp := get_viewport()
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(vp.get_viewport_rid())
	if gpu > 0.0:  # 0 = the device can't time the GPU: keep RES_START
		_gpu_sum += gpu
		_gpu_n += 1
	_res_t += delta
	if _res_t < 1.0 or _gpu_n == 0:
		return
	var avg := _gpu_sum / _gpu_n
	_res_t = 0.0
	_gpu_sum = 0.0
	_gpu_n = 0
	var s := vp.scaling_3d_scale
	if avg > RES_GPU_HIGH and s > RES_MIN + 0.001:
		vp.scaling_3d_scale = maxf(RES_MIN, s - RES_STEP)
	elif avg < RES_GPU_LOW and s < RES_MAX - 0.001:
		vp.scaling_3d_scale = minf(RES_MAX, s + RES_STEP)
	hud.fps.note = "3D %d%%  gpu %.1f ms" % [roundi(vp.scaling_3d_scale * 100.0), avg]


func _setup_environment() -> void:
	# Darkness: almost no ambient light. The hero's torch is the only real light,
	# like the light radius in the original Diablo.
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color(0.0, 0.0, 0.0)
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color(0.35, 0.4, 0.5)
	_env.ambient_light_energy = 0.1
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.3
	_env.glow_enabled = true
	_env.glow_intensity = 1.0
	_env.glow_bloom = 0.05
	_env.adjustment_enabled = true
	_env.adjustment_saturation = 0.75
	_env.adjustment_contrast = 1.15
	# depth fog swallows everything far from the hero (camera is ~19m away)
	_env.fog_enabled = true
	_env.fog_mode = Environment.FOG_MODE_DEPTH
	_env.fog_light_color = Color(0.01, 0.015, 0.012)
	_env.fog_depth_begin = CAM_DIST + 2.0
	_env.fog_depth_end = CAM_DIST + 13.0
	_env.fog_depth_curve = 1.2
	var we := WorldEnvironment.new()
	we.environment = _env
	add_child(we)

	# faint cold moonlight so silhouettes are barely visible outside the torch
	_moon = DirectionalLight3D.new()
	_moon.rotation = Vector3(deg_to_rad(-65), deg_to_rad(-30), 0)
	_moon.light_color = Color(0.45, 0.55, 0.8)
	_moon.light_energy = 0.05
	add_child(_moon)


# ---------------------------------------------------------------- floors

## The survivors' cave: shops, healer and the Tower Gate. No monsters here.
func enter_camp() -> void:
	if camp_ui.is_open():
		camp_ui.close_panel()
	_set_net_floor(false)
	floor_num = 0
	in_camp = true
	has_key = false
	_door = null
	_arrival = null
	_boss = null
	_transitioning = false
	if _level:
		_level.queue_free()
	_level = Node3D.new()
	add_child(_level)
	hud.set_camp_mode(true)
	player.set_torch_shadow(false)
	hud.set_floor("The Survivors' Cave")
	_env.fog_light_color = Color(0.01, 0.015, 0.012)
	if _motes:
		_motes.queue_free()
		_motes = null
	_forest = null
	Forest.current = null
	hud.minimap.setup(null)
	hud.set_pick("")
	_centers = {}
	_radii = {}
	var camp_rng := RandomNumberGenerator.new()
	camp_rng.seed = Camp.SEED
	_camp = Camp.build(_level, camp_rng)
	# the river trader restocks after every climb (online: the server's goods, see _on_char)
	if not (online and online.logged):
		camp_ui.stock = []
		for i in 4:
			camp_ui.stock.append(GameData.random_item(floor_item_level(state.best_floor), rng))
		if TEST_SETS_IN_SHOP:
			camp_ui.stock.append_array(_test_sets())
	player.global_position = Camp.SPAWN
	player.velocity = Vector3.ZERO
	_snap_camera()
	atmosphere.fade_in()
	_warmup_shaders()
	if not _intro_shown:
		_intro_shown = true
		hud.toast("Lost in the Amazon, you found this cave... and the others who are trapped here.", Color(0.8, 0.72, 0.6), 4.5)
	else:
		hud.toast("Back in the cave. The fire is warm.", Color(0.8, 0.72, 0.6))
	state.save()
	if online:
		online.enter_camp()


## The temporary test stock: three full armor sets (see TEST_SETS_IN_SHOP).
func _test_sets() -> Array:
	var out: Array = []
	var sets := [["couro", 7], ["couro", 11], ["ferro", 15]]
	for sp in sets:
		for slot in GameData.SET_SLOTS:
			for base in GameData.ITEM_BASES:
				var b: Dictionary = GameData.ITEM_BASES[base]
				if b.get("set", "") == sp[0] and b["slot"] == slot:
					var it := GameData.make_armor(base, b["name"], float(b["armor"]), "magic")
					it["plus"] = sp[1]
					it["test_price"] = 1
					out.append(it)
	return out


func _on_gate_chosen(n: int) -> void:
	camp_ui.close_panel()
	if online and online.logged:
		_transitioning = true
		online.enter_tower(n)  # the floor starts when the server answers (_on_tower_entered)
		return
	start_floor(n)


# ---------------------------------------------------------------- online (scripts/net/)

## The title screen with online login; not in tests or headless runs (TOWER_OFFLINE=1 skips it).
func _wants_login() -> bool:
	return DisplayServer.get_name() != "headless" and not OS.has_environment("TOWER_SAVE_PATH") \
		and not OS.has_environment("TOWER_OFFLINE")


func show_login() -> void:
	if _login:
		return
	_login = LoginScreen.new()
	add_child(_login)
	_login.play_offline.connect(_close_login)
	_login.login_requested.connect(go_online)


func _close_login() -> void:
	if _login:
		_login.queue_free()
		_login = null


## Logs in (or creates the hero, `register`) on the server at host[:port].
func go_online(host: String, username: String, password: String, register: bool) -> void:
	if online == null:
		online = Online.new()
		add_child(online)
		_remote_root = Node3D.new()
		_remote_root.name = "OtherPlayers"
		add_child(_remote_root)
		online.heroes_root = _remote_root
		online.logged_in.connect(_on_logged_in)
		online.login_failed.connect(_on_login_failed)
		online.lost.connect(_on_online_lost)
		online.corrected.connect(func(p: Vector3):
			player.global_position = p
			player.velocity = Vector3.ZERO)
		online.tower_entered.connect(_on_tower_entered)
		online.tower_refused.connect(_on_tower_refused)
		online.mobs_moved.connect(_on_mobs_moved)
		online.floor_events.connect(_on_floor_events)
		online.char_changed.connect(_on_char)
		online.inv_changed.connect(_on_inv)
	online.login(host, username, password, register)


func _on_logged_in(save: Variant, pos: Vector3) -> void:
	_close_login()
	if save is Dictionary:
		state.from_dict(save)  # the server's character (a new one is made by the server too)
	else:
		state.new_game()
	state.online = true
	camp_ui.online_act = online.act
	for i in online.floor_names.size():
		camp_ui.floor_names[i + 1] = online.floor_names[i]
	state.notify()
	player.hp = player.max_hp
	player.health_changed.emit(player.hp, player.max_hp)
	enter_camp()  # also saves the character on the server and tells it we're in the camp
	player.global_position = pos
	hud.toast("Welcome, %s. You are online." % online.hero_name, Color(0.6, 0.85, 1.0), 3.5)


func _on_login_failed(message: String) -> void:
	if _login:
		_login.set_busy(false)
		_login.show_status(message, true)


## Back to the offline save on this device.
func _on_online_lost(reason: String) -> void:
	state.online = false
	camp_ui.online_act = Callable()
	_set_net_floor(false)
	if not state.load_save():
		state.new_game()
	state.notify()
	enter_camp()
	hud.toast(reason, Color(1, 0.5, 0.4), 4.0)
	show_login()
	if _login:
		_login.show_status(reason, true)


## The server let us onto floor `n` (the gate or the stairs). With a layout it runs the floor.
func _on_tower_entered(n: int, layout: Dictionary) -> void:
	if floor_num > 0:
		hud.toast("You climb the stairs...", Color(0.7, 0.85, 1))
	start_floor(n, layout)
	if net_floor:
		player.net_status(float(layout.get("hp", player.hp)), float(layout.get("max", player.max_hp)), {})


func _on_tower_refused(message: String) -> void:
	_transitioning = false
	hud.toast(message, Color(1, 0.5, 0.4))


## Online floors: the monsters are the server's; swings, the spin and our life go through it.
func _set_net_floor(on: bool) -> void:
	net_floor = on
	_net_mobs.clear()
	_net_drops.clear()
	player.remote_hp = on
	player.net_attack = online.attack if on else Callable()
	player.net_skill = online.skill if on else Callable()


## [id, type, level, champion, x, z, hp, max hp] for every monster of the server's floor.
func _spawn_net_mobs(layout: Dictionary) -> void:
	var defs: Dictionary = layout.get("defs", {})  # monsters made or changed in the studio since this build
	for id in defs:
		GameData.learn_monster(id, defs[id])
	var guardian_id := int(layout.get("guardian", -1))
	var elite_id := int(layout.get("elite", -1))
	for m in layout.get("mobs", []):
		var e = _spawn_net_mob(m)
		if e.net_id == guardian_id:
			_guardian = e
		elif e.net_id == elite_id:
			_elite = e


## [id, type, level, champion, x, z, hp, max hp, hidden]
func _spawn_net_mob(m: Array) -> Node:
	var e = _spawn_enemy(str(m[1]), Vector3(float(m[4]), 0, float(m[5])), str(m[3]), int(m[2]))
	e.net_id = int(m[0])
	e.max_hp = float(m[7])
	e.hp = float(m[6])
	if m.size() > 8 and int(m[8]) == 0 and e.hidden:
		e.set_hidden(false)
	_net_mobs[e.net_id] = e
	return e


## Loot the server rolled: [id, type, x, z, data]. Taking it asks the server (online.pick).
func _spawn_net_drop(d: Array) -> void:
	var id := int(d[0])
	if _net_drops.has(id):
		return
	var data: Dictionary = d[4] if d[4] is Dictionary else {}
	var pos := Vector3(float(d[2]), 0, float(d[3]))
	var p := _spawn_pickup(str(d[1]), data, pos)
	p.set_meta("net_id", id)
	_net_drops[id] = p
	if d[1] == "jewel":
		Juice.sfx("jewel_drop", pos, 2.0, 0.03)
	elif d[1] == "item" and data.get("item", {}).get("rarity", "") in ["rare", "unique"]:
		Juice.sfx("rare_drop", pos, 3.0, 0.0)
	elif d[1] == "corpse":
		hud.toast("Your remains are somewhere on this floor. Follow the pale light.", Color(0.6, 0.8, 1.0), 4.0)


## The server's character: everything the phone shows comes from here. `res` answers what we asked.
func _on_char(save: Dictionary, stock: Array, res: Dictionary) -> void:
	state.from_dict(save)
	camp_ui.stock = stock
	state.notify()  # (the player's stats, the HUD and open panels follow)
	player.xp_changed.emit(state.xp, state.xp_to_next, state.level)
	if res.is_empty():
		return
	if res.get("op", "") == "pick":
		_on_net_picked(res)
	else:
		camp_ui.server_result(res)


func _on_net_picked(res: Dictionary) -> void:
	var msg := str(res.get("msg", ""))
	if not bool(res.get("ok", true)):
		hud.toast(msg, Color(1, 0.5, 0.4), 1.6)
	elif msg != "":
		var color := Color(1, 0.85, 0.2) if msg.contains("gold") else Color(0.6, 0.85, 1.0)
		if msg.begins_with("+1 potion"):
			color = Color(1, 0.4, 0.4)
		FX.floating_text(_level, player.global_position + Vector3(0, 2.2, 0), msg, color, 36) if not msg.contains("\n") else hud.toast(msg, color, 3.5)


## A fight goes on: gold, potions, xp and the weapon's wear, from the server.
func _on_inv(m: Dictionary) -> void:
	state.gold = int(m.get("gold", state.gold))
	state.potions = int(m.get("potions", state.potions))
	state.level = int(m.get("level", state.level))
	state.xp_to_next = GameData.xp_to_next(state.level)
	state.xp = int(m.get("xp", state.xp))
	state.points = int(m.get("points", state.points))
	var before: float = state.weapon.get("durability", 0.0)
	state.weapon["durability"] = float(m.get("dur", before))
	if before > 0.0 and state.weapon["durability"] <= 0.0:
		player.weapon_broke.emit()
	state.notify()
	player.xp_changed.emit(state.xp, state.xp_to_next, state.level)
	_refresh_inventory()


func _on_mobs_moved(list: Array) -> void:
	for m in list:
		var e = _net_mobs.get(int(m[0]))
		if e != null and is_instance_valid(e):
			e.net_update(Vector3(float(m[1]), 0, float(m[2])), Vector3(float(m[3]), 0, float(m[4])))


func _on_floor_events(list: Array) -> void:
	if not net_floor:
		return
	for ev in list:
		var e = _net_mobs.get(int(ev.get("id", -1)))
		if e != null and not is_instance_valid(e):
			e = null
		match str(ev.get("k", "")):
			"tele":
				if e:
					e.net_telegraph(str(ev["s"]), float(ev["r"]), float(ev["w"]), Vector3(float(ev["dx"]), 0, float(ev["dz"])), float(ev["t"]), str(ev["anim"]))
			"hit":
				if e:
					e.net_hit(float(ev["a"]), ev.has("c"), float(ev["hp"]))
			"die":
				if e:
					_net_mobs.erase(e.net_id)
					e.net_die(int(ev["xp"]))
			"hurt":
				player.net_hurt(float(ev["a"]), float(ev["hp"]))
			"heal":
				player.net_heal(float(ev["a"]), float(ev["hp"]))
			"you":
				player.net_status(float(ev["hp"]), float(ev["max"]), ev.get("fx", {}))
			"dead":
				_net_death = ev
				player.net_dead()
			"drop":
				_spawn_net_drop(ev["d"])
			"gone":
				var p = _net_drops.get(int(ev["id"]))
				_net_drops.erase(int(ev["id"]))
				if p != null and is_instance_valid(p) and not p.is_queued_for_deletion():
					if _walk_to == p:
						_walk_to = null
					p.queue_free()
			"key":
				has_key = true
				_set_door_unlocked()
				hud.set_key_text(_key_hint())
			"fx":
				if e:
					e.net_fx(str(ev["f"]))
					if ev["f"] == "summon":
						hud.toast("%s calls the animals of the forest!" % e.display_name.get_slice(",", 0), Color(1, 0.55, 0.2))
			"spawn":
				_spawn_net_mob(ev["m"])
			"vines":
				if e and e.has_method("net_vines"):
					var pts: Array = []
					for q in ev["p"]:
						pts.append(Vector3(float(q[0]), 0, float(q[1])))
					e.net_vines(pts, float(ev["r"]), float(ev["t"]))
			"fire":
				_spawn_fire(Vector3(float(ev["x"]), 0, float(ev["z"])), float(ev.get("t", 4.0)))
			"altar":
				_net_altar(ev)
			"won":
				_net_won()


## The altar woke (the server applied what it does): its message and look; the moon's light is ours.
func _net_altar(ev: Dictionary) -> void:
	if _altar == null or not GameData.ALTARS.has(_altar_id):
		return
	_altar_used = true
	var def: Dictionary = GameData.ALTARS[_altar_id].duplicate()
	if ev.has("msg"):
		def["msg"] = str(ev["msg"])
	match _altar_id:
		"sussurrante":
			player.buff_damage = 1.5
		"lua":
			player.buff_light = 6.0
	hud.toast("%s: %s" % [def["name"], def["msg"]], def["color"].lightened(0.3), 4.0)
	_altar_silent(def)


## The last guardian fell (the server's word): the stairs out appear, open.
func _net_won() -> void:
	hud.hide_boss()
	hud.set_key_text("The way up is open!")
	hud.toast("CURUPIRA DEFEATED!", Color(1, 0.8, 0.2), 4.0)
	_door_open = true
	if _door == null and not _final_stairs.is_empty():
		_build_door(_final_stairs[0], _final_stairs[1])
	_set_door_unlocked()
	state.curupira_defeated = true


func _retreat_to_camp() -> void:
	if in_camp or player.dead or _transitioning:
		return
	hud.toast("You flee down the stairs...", Color(0.7, 0.7, 0.8))
	enter_camp()


## `layout`: the floor the server made (online, see online.gd); empty = build and run it here.
func start_floor(n: int, layout: Dictionary = {}) -> void:
	if camp_ui.is_open():
		camp_ui.close_panel()
	_set_net_floor(not layout.is_empty())
	if net_floor:
		rng.seed = int(layout.get("seed", 0))  # the plants and props: the same for everyone
	floor_num = n
	in_camp = false
	hud.set_camp_mode(false)
	player.set_torch_shadow(true)
	state.best_floor = max(state.best_floor, n)
	state.save()
	player.reset_floor_buffs()
	_floor_gold_bonus = 0.0
	_altar = null
	_altar_used = false
	landmarks.clear()
	_fires.clear()
	has_key = false
	_door_open = false
	_secret_found = false
	_net_death = {}
	_transitioning = false
	_boss = null
	_guardian = null
	_elite = null
	_boss_bar_for = null
	_water = {}
	_forest = null
	Forest.current = null
	_centers = {}
	_radii = {}
	player.terrain_mult = 1.0
	hud.set_effects("")
	if _level:
		_level.queue_free()
	_level = Node3D.new()
	add_child(_level)
	hud.hide_boss()

	var info: Dictionary = FLOORS.get(n, FLOORS[1])
	if net_floor:
		info = _net_info(n, layout)
	hud.set_floor("Floor %d — %s" % [n, info["name"]])

	if net_floor and layout.get("kind", "maze") == "mask":
		_build_mask_floor(info, layout)
	elif n == BOSS_FLOOR and not net_floor:
		_build_boss_floor(info)
	else:
		_build_maze_floor(info, layout)
	hud.minimap.setup(_forest)  # fresh fog of war for the new floor
	_snap_camera()
	atmosphere.fade_in()
	_warmup_shaders()


## Highest monster level on a floor: the item level of chests and of the trader's goods.
func floor_item_level(n: int) -> int:
	return FLOORS.get(n, FLOORS[1])["levels"][1]


## Monster level for a cell: the maze is split in equal bands by depth (monsters spawn from
## 2 cells away), weakest near the start, strongest deep inside.
func _level_at(dist: int, max_dist: int) -> int:
	var lv: Array = FLOORS[floor_num]["levels"]
	var t := clampf(float(dist - 2) / maxf(1.0, float(max_dist - 2)), 0.0, 0.999)
	return lv[0] + int(t * (lv[1] - lv[0] + 1))


func _build_maze_floor(info: Dictionary, layout: Dictionary = {}) -> void:
	# floor 1 is the ants' maze; the open-forest floors use organic clearings and paths
	var wild: bool = info.has("wilds") and layout.is_empty()
	var maze: Dictionary
	if not layout.is_empty():
		maze = FloorGenerator.new().from_layout(layout)
	elif wild:
		maze = WildsGenerator.new().generate(info["wilds"], rng)
		_centers = maze["centers"]
		_radii = maze["radius"]
	else:
		maze = FloorGenerator.new().generate(info["cols"], info["rows"], rng, info.get("braid", 0.22))
	_cells = maze["cells"]
	_dist_from_start = maze["dist_from_start"]
	var theme: Dictionary = info["theme"]
	# flooded cells (never the start, the key or the door)
	_water = {}
	var wet: float = info.get("water", 0.0)
	if wild and wet > 0.0:
		# few big clearings: flood a fixed share of them (at least 5) instead of rolling each
		var pool: Array = _cells.filter(func(c): return c != maze["start"] and c != maze["door"])
		for i in range(pool.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp = pool[i]
			pool[i] = pool[j]
			pool[j] = tmp
		for i in mini(pool.size(), maxi(5, roundi(pool.size() * wet))):
			_water[pool[i]] = true
	else:
		for c in _cells:
			if wet > 0.0 and c != maze["start"] and c != maze["door"] and rng.randf() < wet:
				_water[c] = true
	_build_ground(maze["size"], theme)
	if wild:
		_forest = Forest.new(_level, rng, _prop)
		Forest.current = _forest
		_forest.build_wilds(maze, theme, _water)
		LevelArt.set_ground_masks(_ground_mat, _forest.trail_tex, _forest.water_tex, _forest.area, theme, _forest.walk_tex)
	elif not layout.is_empty():
		# the server grew this forest: build exactly its colliders, dress them with plants
		_forest = Forest.new(_level, rng, _prop)
		Forest.current = _forest
		_forest.build_plan(layout["blobs"], maze["walls"], int(layout["cols"]), int(layout["rows"]), theme, _water)
		LevelArt.set_ground_masks(_ground_mat, _forest.trail_tex, _forest.water_tex, _forest.area, theme)
	else:
		_build_forest(maze["walls"], info["cols"], info["rows"], theme, true, [maze["start"], maze["key"], maze["door"]])
	_build_water()
	_pick_landmarks(maze)
	var plain: Array = maze["cells"].filter(func(c): return not landmarks.any(func(l): return l["cell"] == c))
	_decorate(plain, theme)

	_build_arrival(_center(maze["start"]))

	_build_door(_center(maze["door"]))
	if not layout.is_empty():
		_spawn_net_mobs(layout)
		for d in layout.get("drops", []):
			_spawn_net_drop(d)  # (his remains, if he died here)
		hud.set_key_text(_key_hint())
		hud.toast(info["intro"], Color(0.75, 0.68, 0.6), 4.0)
		return
	var dist: Dictionary = maze["dist_from_start"]
	var max_dist := 0
	for c in dist:
		max_dist = maxi(max_dist, dist[c])
	# The key: lying on the ground, or carried by the floor's boss in the farthest cell.
	if info.has("boss"):
		_guardian = _spawn_enemy(info["boss"], _center(maze["key"]), "", info["boss_level"])
	else:
		_spawn_pickup("key", {}, _center(maze["key"]))

	_build_landmarks()

	# Monsters in packs: never in the starting cell or right next to it, nor in the boss's lair.
	var spawn_cells: Array = []
	var wet_cells: Array = []
	for c in _cells:
		if dist.get(c, 0) >= 2 and c != maze["key"]:
			spawn_cells.append(c)
			if _water.has(c):
				wet_cells.append(c)
	# an elite halfway in (the jacaré waits in the water when there is some)
	if info.has("elite"):
		var mid: Array = []
		for c in (wet_cells if not wet_cells.is_empty() else spawn_cells):
			if absi(int(dist[c]) - max_dist / 2) <= 1:
				mid.append(c)
		if mid.is_empty():
			mid = spawn_cells
		_elite = _spawn_enemy(info["elite"], _center(mid[rng.randi() % mid.size()]), "", info["elite_level"])
	var pool: Array = FLOOR_SPAWNS[floor_num]
	var group: Array = info.get("groups", [1, 1])
	var left: int = info["enemies"]
	while left > 0:
		var type: String = pool[rng.randi() % pool.size()]
		var water_animal: bool = GameData.ENEMIES[type].get("water", false)
		if water_animal and wet_cells.is_empty():
			type = "armadeira"
			water_animal = false
		var from: Array = wet_cells if water_animal else spawn_cells
		var cell: Vector2i = from[rng.randi() % from.size()]
		var lvl := _level_at(dist.get(cell, 0), max_dist)
		var n := mini(left, rng.randi_range(group[0], group[1])) if type != "poraque" else 1
		# one champion leads some packs
		var champ_index := rng.randi() % n if rng.randf() < GameData.CHAMPION_CHANCE * (2.0 if n > 2 else 1.0) else -1
		for k in n:
			var spread := minf(2.0, _radius(cell) * 0.55)
			var jitter := Vector3(rng.randf_range(-spread, spread), 0, rng.randf_range(-spread, spread))
			var champ := ""
			if k == champ_index:
				var ids := GameData.CHAMPIONS.keys()
				champ = ids[rng.randi() % ids.size()]
			var e = _spawn_enemy(type, _center(cell) + jitter, champ, lvl)
			if water_animal:
				e.home = _center(cell)
		left -= n

	# one mysterious altar per floor, away from the start, key and door
	var altar_cells: Array = []
	for c in _cells:
		if c != maze["start"] and c != maze["key"] and c != maze["door"] and not landmarks.any(func(l): return l["cell"] == c):
			altar_cells.append(c)
	var ids := GameData.ALTARS.keys()
	_build_altar(_forest.free_spot(_center(altar_cells[rng.randi() % altar_cells.size()])), ids[rng.randi() % ids.size()])

	_spawn_remains_if_here()
	hud.set_key_text(_key_hint())
	hud.toast(info["intro"], Color(0.75, 0.68, 0.6), 4.0)


## The server's floor data (edited in the map editor): name, story and look, over the built-in ones.
func _net_info(n: int, layout: Dictionary) -> Dictionary:
	var info: Dictionary = FLOORS.get(n, FLOORS[1]).duplicate(true)
	info["name"] = str(layout.get("name", info["name"]))
	info["intro"] = str(layout.get("intro", info.get("intro", "")))
	var theme: Dictionary = info["theme"]
	var t = layout.get("theme", {})
	if t is Dictionary:
		for k in t:
			var v = t[k]
			theme[k] = Color(float(v[0]), float(v[1]), float(v[2]), float(v[3]) if v.size() > 3 else 1.0) if v is Array and v.size() >= 3 else v
	return info


## Open floors from the server (the forest floors and hand-made maps): its ground, colliders,
## areas, stairs and objects; it rolls the monsters, the altar and the loot.
func _build_mask_floor(info: Dictionary, layout: Dictionary) -> void:
	var theme: Dictionary = info["theme"]
	_cells = []
	var areas: Array = layout.get("areas", [])
	for i in areas.size():
		var a: Array = areas[i]
		var c := Vector2i(i, 0)
		_cells.append(c)
		_centers[c] = Vector3(float(a[0]), 0, float(a[1]))
		_radii[c] = float(a[2])
		_dist_from_start[c] = int(a[3])
		if int(a[4]) == 1:
			_water[c] = true
	_build_ground(Vector2(float(layout["w"]), float(layout["h"])), theme)
	_forest = Forest.new(_level, rng, _prop)
	Forest.current = _forest
	_forest.build_mask(layout, theme)
	LevelArt.set_ground_masks(_ground_mat, _forest.trail_tex, _forest.water_tex, _forest.area, theme, _forest.walk_tex)
	_build_water()
	_build_objects(layout.get("objects", []))
	var plain: Array = _cells.filter(func(c): return not landmarks.any(func(l): return _flat_dist(l["pos"], _center(c)) < 3.0))
	_decorate(plain, theme)
	var ar: Array = layout["arrival"]
	_build_arrival(Vector3(float(ar[0]), 0, float(ar[1])), Vector3(float(ar[2]), 0, float(ar[3])))
	var st: Array = layout["stairs"]
	_final_stairs = [Vector3(float(st[0]), 0, float(st[1])), Vector3(float(st[2]), 0, float(st[3]))]
	if not bool(layout.get("last", false)):
		_build_door(_final_stairs[0], _final_stairs[1])
	var al = layout.get("altar")
	if al is Dictionary and GameData.ALTARS.has(str(al.get("id", ""))):
		_build_altar(Vector3(float(al["x"]), 0, float(al["z"])), str(al["id"]))
		if bool(al.get("used", false)):
			_altar_used = true
			_altar_silent(GameData.ALTARS[_altar_id])
	_spawn_net_mobs(layout)
	for d in layout.get("drops", []):
		_spawn_net_drop(d)
	if bool(layout.get("last", false)):
		hud.set_key_text("Defeat the guardian of the jungle!")
	else:
		hud.set_key_text(_key_hint())
	if info.get("intro", "") != "":
		hud.toast(info["intro"], Color(0.75, 0.68, 0.6), 4.5)


## The stairs of the last floor appear when its guardian falls.
var _final_stairs: Array = []


## Things placed on the map (by the map editor, or the server's landmarks): props, lights, story
## spots (a message the first time you step in), totems.
func _build_objects(list: Array) -> void:
	for o in list:
		if not o is Dictionary:
			continue
		var pos := Vector3(float(o.get("x", 0)), 0, float(o.get("z", 0)))
		match str(o.get("t", "")):
			"prop":
				var sc := float(o.get("s", 1.0))
				var n := _prop(str(o.get("id", "")), pos, Vector2(sc, sc))
				if n and o.has("rot"):
					n.rotation.y = deg_to_rad(float(o["rot"])) + rng.randf_range(-0.25, 0.25)
			"light":
				var glow := OmniLight3D.new()
				var c: Array = o.get("color", [1.0, 0.7, 0.4])
				glow.light_color = Color(float(c[0]), float(c[1]), float(c[2]))
				glow.light_energy = float(o.get("energy", 1.3))
				glow.omni_range = float(o.get("range", 7.0))
				glow.position = pos + Vector3(0, float(o.get("y", 2.6)), 0)
				_level.add_child(glow)
			"text":
				landmarks.append({"def": {"text": str(o.get("text", ""))}, "cell": Vector2i(-1, -1), "pos": pos, "found": false, "r": float(o.get("r", 4.0))})
			"totem":
				_build_totem(pos, false)


func _build_boss_floor(info: Dictionary) -> void:
	var gen := FloorGenerator.new()
	var arena: Dictionary = gen.generate(info["cols"], info["rows"], rng, 1.0)  # no inner walls
	_cells = arena["cells"]
	_water = {}
	_build_ground(arena["size"], info["theme"])
	_build_forest(arena["walls"], info["cols"], info["rows"], info["theme"], false)  # a clearing ringed by jungle
	_decorate(arena["cells"], info["theme"])
	# four carved stone totems as cover
	var s := FloorGenerator.CELL_SIZE
	for p in [Vector2(2, 2), Vector2(3, 2), Vector2(2, 3), Vector2(3, 3)]:
		_build_totem(Vector3(p.x * s, 0, p.y * s))

	_build_arrival(FloorGenerator.cell_center(Vector2i(2, 4)))

	_dist_from_start = {}
	_boss = Curupira.new()
	_boss.setup(GameData.monster("curupira", BOSS_LEVEL))
	_level.add_child(_boss)
	_boss.global_position = FloorGenerator.cell_center(Vector2i(2, 0)) + Vector3(0, 0, 1.0)
	_boss.died.connect(_on_enemy_died)
	_boss.summon_requested.connect(_on_boss_summon)
	_boss.health_changed.connect(hud.set_boss_hp)
	hud.show_boss(_boss.display_name)
	hud.set_boss_hp(_boss.max_hp, _boss.max_hp)
	hud.set_key_text("Defeat the guardian of the jungle!")
	hud.toast("A voice in the dark: \"Turn back, climber... my tracks will only lead you astray.\"", Color(0.9, 0.45, 0.2), 4.5)
	_spawn_remains_if_here()


func _build_ground(area: Vector2, theme: Dictionary) -> void:
	_ground_mat = LevelArt.ground_material(theme)
	var ground := FX.mesh_instance(FX.box(Vector3(area.x + 16, 0.5, area.y + 16)), _ground_mat)
	ground.position = Vector3(area.x * 0.5, -0.25, area.y * 0.5)
	_level.add_child(ground)
	_build_atmosphere(area, theme)


## Fog colour, drifting mist, moonlight shafts through the canopy and floating motes (by theme).
func _build_atmosphere(area: Vector2, theme: Dictionary) -> void:
	_env.fog_light_color = theme.get("fog", Color(0.01, 0.015, 0.012))
	LevelArt.add_mist(_level, area, theme.get("mist", Color(0, 0, 0, 0)))
	var spots: Array = []
	for c in _cells:
		if rng.randf() < theme.get("shafts", 0.0) and _center(c).distance_to(player.global_position) > 4.0:
			spots.append(_center(c) + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5)))
	LevelArt.add_light_shafts(_level, spots, Color(0.45, 0.6, 0.85, 0.12))
	if _motes:
		_motes.queue_free()
		_motes = null
	if theme.has("motes"):
		_motes = LevelArt.motes(theme["mote_color"], theme["motes"])
		player.add_child(_motes)
		_motes.position.y = 1.2


## No walls in a jungle: the maze walls become thickets, trees and boulders (forest.gd),
## with winding trails painted between the clearings and organic ponds.
func _build_forest(boxes: Array, cols: int, rows: int, theme: Dictionary, islands: bool, reserved: Array = []) -> void:
	_forest = Forest.new(_level, rng, _prop)
	Forest.current = _forest
	_forest.build(boxes, cols, rows, theme, _water, islands, reserved)
	LevelArt.set_ground_masks(_ground_mat, _forest.trail_tex, _forest.water_tex, _forest.area, theme)


## Short carved stone totem (kept low so it never hides the hero from the camera).
## collide = false: the server's floors send the totem's collider with the forest's.
func _build_totem(pos: Vector3, collide := true) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = FX.LAYER_WORLD if collide else 0
	body.position = pos
	if collide:
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(1.2, 1.8, 1.2)
		shape.shape = bs
		shape.position.y = 0.9
		body.add_child(shape)
	var carved := _prop("totem", Vector3.ZERO, Vector2.ONE)  # carved jaguar / owl / sun totem
	if carved:
		carved.get_parent().remove_child(carved)
		carved.position = Vector3.ZERO
		carved.rotation.y = rng.randi_range(0, 3) * PI * 0.5
		body.add_child(carved)
		var ember := OmniLight3D.new()
		ember.light_color = Color(1.0, 0.4, 0.1)
		ember.light_energy = 0.8
		ember.omni_range = 3.0
		ember.position = Vector3(0, 1.2, 0)
		body.add_child(ember)
	else:
		body.add_child(FX.mesh_instance(FX.box(Vector3(1.2, 1.8, 1.2)), FX.mat(Color(0.22, 0.2, 0.17)), Vector3(0, 0.9, 0)))
	_level.add_child(body)


## Flooded cells: dark still water with reeds. Slows the hero (see _process).
func _build_water() -> void:
	if _water.is_empty():
		return
	if _forest:
		# one sheet over the floor, cut into ponds by the forest's water mask
		var plane := PlaneMesh.new()
		plane.size = _forest.area
		var m := FX.mesh_instance(plane, LevelArt.water_material(_forest.water_tex, _forest.area), Vector3(_forest.area.x * 0.5, 0.06, _forest.area.y * 0.5))
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_level.add_child(m)
		return
	var water := LevelArt.water_material()  # dark ripples that catch the torchlight
	var s := FloorGenerator.CELL_SIZE
	for c in _water:
		var m := FX.mesh_instance(FX.box(Vector3(s - 0.4, 0.04, s - 0.4)), water, FloorGenerator.cell_center(c) + Vector3(0, 0.04, 0))
		_level.add_child(m)


func in_water(pos: Vector3) -> bool:
	if _forest and not _water.is_empty():
		return _forest.in_water(pos)  # the pond shapes, not the grid
	var s := FloorGenerator.CELL_SIZE
	return _water.has(Vector2i(int(pos.x / s), int(pos.z / s)))


## Forest decoration (purely visual, no collision), by floor theme, with the Blender props
## (art/scripts/props.py): kapok trees and dead trees, stumps, fallen logs, surface roots, ferns,
## mossy rocks, reeds in the water, skeletons of earlier climbers, glowing mushrooms, leaf litter.
const PROPS_DIR := "res://assets/models/props/"
static var _prop_cache := {}


## Low ground cover: its shadow would be a smudge under the leaves, not worth a shadow pass.
const NO_SHADOW_PROPS := ["fern", "roots", "mushrooms", "reeds", "skeleton", "rock", "log", "stump", "urns", "canoe_wreck"]


## shadow = false for plants that sit in the dark behind the path edge (forest.gd).
func _prop(id: String, pos: Vector3, scale_range := Vector2(0.85, 1.2), shadow := true) -> Node3D:
	if not _prop_cache.has(id):
		var path := PROPS_DIR + id + ".glb"
		_prop_cache[id] = load(path) if ResourceLoader.exists(path) else null
	if _prop_cache[id] == null:
		return null
	var n: Node3D = _prop_cache[id].instantiate()
	n.position = pos
	n.rotation.y = rng.randf_range(0, TAU)
	n.scale = Vector3.ONE * rng.randf_range(scale_range.x, scale_range.y)
	_level.add_child(n)
	_cheapen(n, shadow and not id in NO_SHADOW_PROPS)
	return n


## Phones: skip the shadow pass where it doesn't show, and don't draw what the fog already hides.
func _cheapen(n: Node, shadow: bool) -> void:
	for g in n.find_children("*", "GeometryInstance3D", true, false):
		if not shadow:
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.visibility_range_end = CAM_DIST + 16.0  # fog is black from CAM_DIST + 13


## Two landmark clearings: roomy, no big rock/tree island in them, not the start/key/door.
func _pick_landmarks(maze: Dictionary) -> void:
	var defs: Array = LANDMARKS.get(floor_num, [])
	var dist: Dictionary = maze["dist_from_start"]
	var used: Array = [maze["start"], maze["key"], maze["door"]]
	for d in defs:
		var best := Vector2i(-1, -1)
		var best_score := -INF
		for c in _cells:
			if c in used or dist.get(c, 0) < 2 or _water.has(c) != d["wet"]:
				continue
			if not d["wet"] and _forest and not _forest.is_clear(_center(c), 2.6):
				continue
			var score := _radius(c) + rng.randf() * 1.5
			for l in landmarks:  # spread them out
				score -= 6.0 if absi(l["cell"].x - c.x) + absi(l["cell"].y - c.y) < 2 else 0.0
			if score > best_score:
				best_score = score
				best = c
		if best.x < 0:
			continue
		used.append(best)
		landmarks.append({"def": d, "cell": best, "pos": _center(best), "found": false})


func _build_landmarks() -> void:
	var info: Dictionary = FLOORS[floor_num]
	var lvl: int = info["levels"][1]
	for l in landmarks:
		var d: Dictionary = l["def"]
		var c: Vector3 = l["pos"]
		var turn := FX.CAM_YAW  # set pieces face the camera
		for pr in d["props"]:
			var off: Vector2 = Vector2(pr[1]).rotated(-turn)
			var n := _prop(pr[0], c + Vector3(off.x, 0, off.y), Vector2(pr[2], pr[2]))
			if n:
				n.rotation.y = turn + rng.randf_range(-0.25, 0.25)
		# its own light: a landmark should catch the eye from the next path over
		var glow := OmniLight3D.new()
		glow.light_color = d["light"]
		glow.light_energy = 1.3
		glow.omni_range = 7.0
		glow.position = c + Vector3(0, 2.6, 0)
		_level.add_child(glow)
		_spawn_pickup("chest", {}, c + Vector3(0.6, 0, 0.6))
		var type: String = d["guards"][0]
		var count: int = d["guards"][1]
		var ids := GameData.CHAMPIONS.keys()
		for k in count:
			var a := TAU * k / count + rng.randf()
			var e = _spawn_enemy(type, c + Vector3(cos(a), 0, sin(a)) * minf(2.2, _radius(l["cell"]) * 0.6), ids[rng.randi() % ids.size()] if k == 0 else "", lvl)
			if GameData.ENEMIES[type].get("water", false):
				e.home = c


## First time you step into a landmark clearing: its story.
func _check_landmarks() -> void:
	for l in landmarks:
		if not l["found"] and _flat_dist(player.global_position, l["pos"]) < l.get("r", _radius(l["cell"])) + 0.5:
			l["found"] = true
			hud.toast(l["def"]["text"], Color(0.95, 0.82, 0.55), 3.5)


func _decorate(cells: Array, theme: Dictionary = {}) -> void:
	var bone := FX.mat(Color(0.55, 0.52, 0.45))
	var leaf_mats := [FX.mat(Color(0.3, 0.18, 0.07)), FX.mat(Color(0.22, 0.15, 0.06)), FX.mat(Color(0.35, 0.25, 0.08))]
	for c in cells:
		var center: Vector3 = _center(c)
		var sp := minf(2.3, _radius(c) * 0.7)
		var rnd := func() -> Vector3: return center + Vector3(rng.randf_range(-sp, sp), 0, rng.randf_range(-sp, sp))
		# tall things stay near the edges, so the path in the middle stays readable
		var edge := func() -> Vector3:
			return center + Vector3(rng.randf_range(0.7, 1.05) * sp * (1 if rng.randf() < 0.5 else -1), 0, rng.randf_range(0.7, 1.05) * sp * (1 if rng.randf() < 0.5 else -1))
		var wet := _water.has(c)
		if not wet and rng.randf() < theme.get("leaves", 0.0):  # leaf litter (folhiço)
			for k in rng.randi_range(5, 10):
				var lf := FX.mesh_instance(FX.box(Vector3(rng.randf_range(0.12, 0.25), 0.015, rng.randf_range(0.08, 0.16))), leaf_mats[k % 3], rnd.call() + Vector3(0, 0.01, 0))
				lf.rotation.y = rng.randf_range(0, TAU)
				lf.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_level.add_child(lf)
		if not wet and rng.randf() < theme.get("logs", 0.0):
			_prop("log" if rng.randf() < 0.75 else "stump", rnd.call())
		if not wet and rng.randf() < theme.get("roots", 0.0):
			_prop("roots", rnd.call(), Vector2(0.9, 1.5))
		if not wet and rng.randf() < theme.get("ferns", 0.0):
			for k in rng.randi_range(1, 3):
				_prop("fern", rnd.call(), Vector2(0.7, 1.3))
		if rng.randf() < theme.get("rocks", 0.0) * 0.5:
			_prop("rock", edge.call(), Vector2(0.4, 0.8))  # small stones only: big ones are barriers
		if wet and rng.randf() < theme.get("reeds", 0.0):
			for k in rng.randi_range(1, 3):
				_prop("reeds", rnd.call(), Vector2(0.8, 1.3))
		if not wet and rng.randf() < 0.12:
			_prop("skeleton", rnd.call(), Vector2(0.9, 1.1))
		elif rng.randf() < 0.2:
			_bones(rnd.call(), bone)
		if not wet and rng.randf() < 0.22:
			_prop("mushrooms", rnd.call(), Vector2(0.8, 1.5))


func _bones(pos: Vector3, bone: Material) -> void:
	for k in rng.randi_range(2, 4):
		var b := FX.mesh_instance(FX.box(Vector3(0.06, 0.06, rng.randf_range(0.3, 0.6))), bone, pos + Vector3(rng.randf_range(-0.4, 0.4), 0.04, rng.randf_range(-0.4, 0.4)))
		b.rotation.y = rng.randf_range(0, TAU)
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_level.add_child(b)
	if rng.randf() < 0.6:
		var skull := FX.mesh_instance(FX.sphere(0.14), bone, pos + Vector3(0, 0.12, 0))
		skull.scale = Vector3(1, 0.9, 1.15)
		_level.add_child(skull)


## Dark stain left where a monster dies.
## Level up: a pillar of light, a shockwave and a fanfare.
func _level_up_fx() -> void:
	var pos := player.global_position
	Juice.sfx("levelup", null, 2.0, 0.0)
	Juice.ring(_level, pos, Color(0.75, 0.55, 1.0), 4.5, 0.6)
	Juice.burst(_level, pos + Vector3(0, 0.3, 0), Color(0.85, 0.7, 1.0), 40, 7.0, 1.0, true)
	var beam := CylinderMesh.new()
	beam.radial_segments = 16
	beam.top_radius = 0.9
	beam.bottom_radius = 0.6
	beam.height = 8.0
	var m := FX.glow_mat(Color(0.7, 0.5, 1.0), 2.5)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color.a = 0.35
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var mi := FX.mesh_instance(beam, m, Vector3(0, 4.0, 0))
	player.add_child(mi)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(0.1, 1.2, 0.1), 1.0).set_ease(Tween.EASE_IN)
	tw.tween_property(m, "albedo_color:a", 0.0, 1.0)
	tw.chain().tween_callback(mi.queue_free)
	Juice.shake(0.3)


## The stairs up: a black passage in a rock outcrop, set into the forest wall nearest `pos`.
## facing given: the server already set the stairs into the forest edge (online open floors).
func _build_door(pos: Vector3, facing := Vector3.ZERO) -> void:
	if facing != Vector3.ZERO:
		_forest.clear_props(pos, facing, 3.2)
		_door = StairsGate.build(_level, pos, facing, DOOR_LOCKED, "STAIRS UP")
		return
	facing = Vector3.BACK
	if _forest:
		# prefer a wall on the far side of the clearing: the outcrop must never hide the hero
		var cam_fwd := Vector3(-sin(FX.CAM_YAW), 0, -cos(FX.CAM_YAW))
		var spot: Dictionary = _forest.edge_spot(pos, cam_fwd)
		pos = spot["pos"]
		facing = spot["facing"]
		_forest.clear_props(pos, facing, 3.2)
	_door = StairsGate.build(_level, pos, facing, DOOR_LOCKED, "STAIRS UP")


## The stairs down, where the hero arrives: the same outcrop as the way up, set into the forest
## wall of the starting clearing, with the hero standing on its steps, facing into the floor.
## Its runes are cold and unlit (it is only a landmark: RETURN TO CAMP is the way back).
func _build_arrival(pos: Vector3, given := Vector3.ZERO) -> void:
	var facing := given if given != Vector3.ZERO else Vector3.BACK
	if _forest and given != Vector3.ZERO:
		_forest.clear_props(pos, facing, 3.2)
	elif _forest:
		var cam_fwd := Vector3(-sin(FX.CAM_YAW), 0, -cos(FX.CAM_YAW))
		var spot: Dictionary = _forest.edge_spot(pos, cam_fwd)
		pos = spot["pos"]
		facing = spot["facing"]
		_forest.clear_props(pos, facing, 3.2)
	_arrival = StairsGate.build(_level, pos, facing, ARRIVAL_RUNES)
	(_arrival.get_meta("rune_light") as OmniLight3D).visible = false
	player.global_position = pos + facing * ARRIVAL_STEP
	player.velocity = Vector3.ZERO
	player._face(facing)


const ARRIVAL_STEP := 2.4  # m in front of the doorway: on the steps, clear of the rock
const ARRIVAL_RUNES := Color(0.3, 0.32, 0.36)
const DOOR_LOCKED := Color(0.9, 0.12, 0.06)
const DOOR_OPEN := Color(0.35, 0.65, 1.0)


func _set_door_unlocked() -> void:
	StairsGate.set_runes(_door, DOOR_OPEN)


# ---------------------------------------------------------------- spawning

## `lvl` -1 = the floor's lowest monster level.
func _spawn_enemy(type: String, pos: Vector3, champion := "", lvl := -1) -> Node:
	if lvl < 0:
		lvl = FLOORS[maxi(floor_num, 1)]["levels"][0]
	var e: Enemy = Curupira.new() if type == "curupira" else Enemy.new()
	e.setup(GameData.monster(type, lvl), champion)
	e.position = Vector3(pos.x, 0, pos.z)  # before _ready: it becomes the monster's home
	_level.add_child(e)
	e.global_position = Vector3(pos.x, 0, pos.z)
	e.died.connect(_on_enemy_died)
	if type == "curupira":  # (online: the server runs him; the big bar shows his life)
		_boss = e
		e.health_changed.connect(hud.set_boss_hp)
		hud.show_boss(e.display_name)
		hud.set_boss_hp(e.max_hp, e.max_hp)
	return e


func _spawn_pickup(kind: String, data: Dictionary, pos: Vector3) -> Node3D:
	var p := Pickup.new()
	p.kind = kind
	p.data = data
	_level.add_child(p)
	p.global_position = Vector3(pos.x, 0, pos.z)
	p.collected.connect(_on_pickup_collected)
	return p


func _spawn_loot(drops: Array, pos: Vector3) -> void:
	var jewel := false
	var rare := false
	for d in drops:
		var offset := Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2))
		_spawn_pickup(d["type"], d, pos + offset)
		jewel = jewel or d["type"] == "jewel"
		rare = rare or (d["type"] == "item" and d["item"].get("rarity", "") in ["rare", "unique"])
	# you hear what fell before you see it (one sound per pile)
	if jewel:
		Juice.sfx("jewel_drop", pos, 2.0, 0.03)
	if rare:
		Juice.sfx("rare_drop", pos, 3.0, 0.0)


func _on_boss_summon(count: int, center: Vector3) -> void:
	var pool: Array = FLOOR_SPAWNS[BOSS_FLOOR]
	hud.toast("Curupira calls the animals of the forest!", Color(1, 0.55, 0.2))
	var area_max := FloorGenerator.CELL_SIZE * 5.0 - 1.5
	for i in count:
		var a := TAU * i / count
		var pos := center + Vector3(cos(a), 0, sin(a)) * 3.0
		pos.x = clamp(pos.x, 1.5, area_max)
		pos.z = clamp(pos.z, 1.5, area_max)
		_spawn_enemy(pool[rng.randi() % pool.size()], pos, "", BOSS_LEVEL - 1)


# ---------------------------------------------------------------- game loop

func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if online and (in_camp or net_floor):
		online.report(player.global_position, player.facing(), player.move_input.length() > 0.1)
	if _login:  # typing a name, not walking
		player.move_input = Vector2.ZERO
		return
	# NPC screens stop the hero; the inventory doesn't (the game goes on, like Path of Exile)
	if camp_ui.is_open() and not camp_ui.lets_play():
		player.move_input = Vector2.ZERO
		return
	if Input.is_action_just_pressed("inventory"):
		open_inventory()
		return
	var kb := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var touch_vec: Vector2 = hud.touch.move_vector
	player.move_input = touch_vec if touch_vec.length() > 0.05 else kb
	_walk_to_loot()
	var attack_down: bool = hud.touch.attack_held or Input.is_action_pressed("attack")
	if in_camp:
		# in the camp the attack button is the TALK / CLIMB button
		if (attack_down and not _attack_was_down) or Input.is_action_just_pressed("interact"):
			_interact()
	else:
		if attack_down:
			player.attack()
		if Input.is_action_just_pressed("skill"):
			_use_skill()
	_attack_was_down = attack_down
	if Input.is_action_just_pressed("potion"):
		_use_potion()
	hud.touch.skill_cooldown_ratio = player.skill_timer / Player.SKILL_COOLDOWN


func _process(delta: float) -> void:
	if Input.is_action_just_pressed("fps"):
		hud.fps.visible = not hud.fps.visible
	if mobile:
		_adapt_resolution(delta)
	_locked_msg_cooldown = max(0.0, _locked_msg_cooldown - delta)
	# smooth camera follow
	var target := player.global_position + camera.global_transform.basis.z * CAM_DIST + Vector3(0, 1.0, 0)
	camera.global_position = camera.global_position.lerp(target, clamp(delta * 6.0, 0.0, 1.0))
	if in_camp:
		_update_camp(delta)
	else:
		_update_lightning(delta)
		if _forest:
			_forest.update_fade(player.global_position, camera.global_position, delta)
			_forest.update_flow(player.global_position)
		var near := _dropped_near()
		if near:
			var nt: Array = near.name_text()
			hud.set_pick("PICK UP  " + String(nt[0]), nt[1])
			if Input.is_action_just_pressed("interact"):
				_pick_up_dropped()
		else:
			hud.set_pick("")
		player.terrain_mult = 0.65 if in_water(player.global_position) else 1.0
		hud.set_effects(player.effects_text())
		_update_boss_bar()
		_check_door()
		_check_altar()
		_check_landmarks()
		_update_fires(delta)


## Floor bosses and the elite get the big HUD bar once they notice you.
func _update_boss_bar() -> void:
	for b in [_guardian, _elite]:
		if b != null and is_instance_valid(b) and not b.dead and b._aggro and _boss_bar_for != b:
			_boss_bar_for = b
			hud.show_boss("%s  (level %d)" % [b.display_name, b.level])
			hud.set_boss_hp(b.hp, b.max_hp)
			if not b.health_changed.is_connected(hud.set_boss_hp):
				b.health_changed.connect(hud.set_boss_hp)
			return


func _update_camp(delta: float) -> void:
	# campfire flicker
	var fire: OmniLight3D = _camp.get("fire_light")
	if fire:
		fire.light_energy = 3.5 + sin(Time.get_ticks_msec() * 0.011) * 0.3 + randf_range(-0.2, 0.2)
	# NPC names show up only when you are close, so far ones don't pile up on the HUD
	for l in get_tree().get_nodes_in_group("camp_name"):
		var near := _flat_dist(player.global_position, l.global_position) < NAME_SHOW_DIST
		l.modulate.a = move_toward(l.modulate.a, 1.0 if near else 0.0, delta * 4.0)
	# nearest NPC / gate to talk to
	_interact_id = ""
	var best := INTERACT_DIST
	for id in Camp.NPCS:
		var d := _flat_dist(player.global_position, Camp.NPCS[id]["pos"])
		if id == "gate":
			d -= 1.0  # the gate is wide
		if d < best:
			best = d
			_interact_id = id
	hud.touch.action_label = "" if _interact_id == "" else Camp.NPCS[_interact_id]["prompt"]
	# survivors mutter when you walk by
	for s in _camp.get("survivors", []):
		var cd: float = s.get_meta("cooldown") - delta
		s.set_meta("cooldown", cd)
		if cd <= 0.0 and _flat_dist(player.global_position, s.global_position) < 3.2:
			s.set_meta("cooldown", 9.0)
			var lines: Array = s.get_meta("lines")
			var lbl: Label3D = s.get_meta("label")
			lbl.text = lines[rng.randi() % lines.size()]
			var tw := lbl.create_tween()
			tw.tween_property(lbl, "modulate:a", 1.0, 0.4)
			tw.tween_interval(3.5)
			tw.tween_property(lbl, "modulate:a", 0.0, 0.8)


func _flat_dist(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## Stats + gear + bag, from anywhere. The game does NOT pause: monsters keep coming, and you
## can still walk (joystick / keys) while you look.
func open_inventory() -> void:
	if camp_ui.is_open() or player.dead or hud._overlay.visible or _transitioning:
		return
	if Engine.get_physics_frames() - camp_ui.closed_at_frame <= 1:
		return
	camp_ui.in_tower = not in_camp
	camp_ui.open("inventory")


func _on_panel_closed() -> void:
	get_tree().paused = false
	hud.touch.visible = true


## Dropping an item from the bag in the tower: it lands next to the hero.
func _drop_item(item: Dictionary) -> void:
	if in_camp or _level == null or state.online:  # (online: the server drops it, see camp_ui)
		return
	var p := _spawn_pickup("item", {"item": item, "dropped": true}, _drop_spot())
	p.global_position.y = 0.0


## A free spot on the ground around the hero for a dropped item: never on top of another
## dropped item, never inside a thicket. Spirals outward from in front of the hero.
func _drop_spot() -> Vector3:
	var base := player.global_position
	var ang0 := atan2(player.facing().x, player.facing().z)
	for ring in [1.3, 2.0, 2.7, 3.4]:
		var n := int(TAU * ring / 0.9)
		for k in n:
			var a: float = ang0 + int((k + 1) / 2.0) * (TAU / n) * (1 if k % 2 == 0 else -1)
			var p: Vector3 = base + Vector3(sin(a), 0, cos(a)) * ring
			if _forest and not _forest.is_clear(p, 0.5):
				continue
			if _forest and _forest.walk_img and not _forest.is_walkable(p):
				continue
			var taken := false
			for c in _level.get_children():
				if (c.get("dropped") or c.get("kind") == "item") and not c.is_queued_for_deletion() and _flat_dist(c.global_position, p) < 0.85:
					taken = true
					break
			if not taken:
				return p
	return base + player.facing() * 1.3


const PICK_DIST := 1.8


## The item or jewel on the ground the hero is standing next to (null if none).
func _dropped_near() -> Node:
	if _level == null:
		return null
	var best: Node = null
	var best_d := PICK_DIST
	for c in _level.get_children():
		if (c.get("dropped") or c.get("manual")) and not c.is_queued_for_deletion():
			var d := _flat_dist(c.global_position, player.global_position)
			if d < best_d:
				best_d = d
				best = c
	return best


## PICK UP / E: the item or jewel next to the hero.
func _pick_up_dropped() -> void:
	var p := _dropped_near()
	if p != null:
		_pick_up_loot(p)


## Takes an item (into the bag, never auto-equipped) or a jewel (its stack in the bag) off the
## ground. A full bag leaves the item where it is. Returns true when it was taken.
func _pick_up_loot(p: Node) -> bool:
	if p == null or not is_instance_valid(p) or p.is_queued_for_deletion():
		return false
	if p.has_meta("net_id"):  # online: asked; it goes away when the server says "gone"
		online.pick(int(p.get_meta("net_id")))
		Juice.sfx("pickup", p.global_position, -4.0)
		if _walk_to == p:
			_walk_to = null
		return true
	if p.kind == "jewel":
		_take_jewel(p)
	else:
		var item: Dictionary = p.data["item"]
		if not state.add_to_bag(item):
			hud.toast("Bag full (%d/%d)" % [state.bag_used(), GameState.BAG_SIZE], Color(1, 0.5, 0.4), 1.6)
			return false
		Juice.sfx("pickup", p.global_position, -4.0)
		hud.toast("%s → bag (%d/%d)" % [item["name"], state.bag_used(), GameState.BAG_SIZE], GameData.RARITY_COLORS[item["rarity"]].darkened(0.2), 1.6)
	p.dropped = false
	p.manual = false
	p.queue_free()
	hud.set_pick("")
	if _walk_to == p:
		_walk_to = null
	return true


func _take_jewel(p: Node) -> void:
	var kind: String = p.data.get("jewel", "lapis")
	state.add_jewel(kind)
	var j: Dictionary = GameData.JEWELS[kind]
	Juice.sfx("pickup", p.global_position)
	Juice.burst(_level, p.global_position + Vector3(0, 0.5, 0), j["color"], 18, 3.0, 1.0, true)
	hud.toast("%s!  Take it to Arumã, the blacksmith." % j["name"] if j["kind"] == "upgrade" else "%s → bag" % j["name"], j["color"])


# ---------------------------------------------------------------- click / tap on loot

## Loot the player tapped: the hero walks there and takes it (any move input cancels).
var _walk_to: Node = null
var _walk_time := 0.0
var _touch_start := {}
const TAP_MOVE_PX := 24.0
const TAP_MS := 450


func _unhandled_input(event: InputEvent) -> void:
	# the mouse is a finger too (emulate_touch_from_mouse), so only touches are needed here
	if not event is InputEventScreenTouch:
		return
	var t := event as InputEventScreenTouch
	if t.pressed:
		_touch_start[t.index] = [t.position, Time.get_ticks_msec()]
	elif _touch_start.has(t.index):
		var s: Array = _touch_start[t.index]
		_touch_start.erase(t.index)
		if t.position.distance_to(s[0]) <= TAP_MOVE_PX and Time.get_ticks_msec() - int(s[1]) <= TAP_MS:
			tap_world(t.position)


## A tap on the screen: if it is on an item or jewel (its name or the thing itself), go get it.
func tap_world(screen_pos: Vector2) -> void:
	if in_camp or _level == null or player.dead or (camp_ui.is_open() and not camp_ui.lets_play()):
		return
	if hud.touch.blocks_tap(screen_pos):
		return  # a game button, the minimap or a panel
	var hovered := get_viewport().gui_get_hovered_control()
	if hovered is BaseButton:
		return
	var p := loot_at_screen(screen_pos)
	if p == null:
		return
	if _flat_dist(p.global_position, player.global_position) <= PICK_DIST:
		_pick_up_loot(p)
	else:
		_walk_to = p
		_walk_time = 0.0


## The item or jewel whose name (or model) is under a screen position, null if none.
func loot_at_screen(screen_pos: Vector2) -> Node:
	var best: Node = null
	var best_d := INF
	for c in _level.get_children():
		if not (c.get("manual") or c.get("dropped")) or c.is_queued_for_deletion():
			continue
		if camera.is_position_behind(c.global_position):
			continue
		var label: Label3D = c.get("name_label")
		var half_w := 22.0 + (label.text.length() * 6.5 if label else 0.0)
		var lp := camera.unproject_position(c.global_position + Vector3(0, label.position.y if label else 1.25, 0))
		var ip := camera.unproject_position(c.global_position + Vector3(0, 0.3, 0))
		var d := INF
		if absf(screen_pos.x - lp.x) <= half_w and absf(screen_pos.y - lp.y) <= 22.0:
			d = absf(screen_pos.y - lp.y)
		if screen_pos.distance_to(ip) <= 45.0:
			d = minf(d, screen_pos.distance_to(ip))
		if d < best_d:
			best_d = d
			best = c
	return best


func _walk_to_loot() -> void:
	if _walk_to == null:
		return
	if player.move_input.length() > 0.05 or not is_instance_valid(_walk_to) or _walk_to.is_queued_for_deletion():
		_walk_to = null
		return
	_walk_time += get_physics_process_delta_time()
	var to: Vector3 = _walk_to.global_position - player.global_position
	to.y = 0.0
	if to.length() <= 1.0:
		_pick_up_loot(_walk_to)
		_walk_to = null
	elif _walk_time > 5.0:
		_walk_to = null  # something is in the way
	else:
		# move_input is in screen space (turned by the camera yaw in player.gd)
		player.move_input = Vector2(to.x, to.z).rotated(FX.CAM_YAW).normalized()


func _interact() -> void:
	if _interact_id == "":
		return
	hud.touch.visible = false
	hud.touch.attack_held = false
	camp_ui.player_hp_full = player.hp >= player.max_hp
	camp_ui.in_tower = false
	camp_ui.open(_interact_id)


## Distant lightning: the whole forest is revealed for a split second, then thunder.
func _update_lightning(delta: float) -> void:
	_lightning_timer -= delta
	if _lightning_timer > 0.0:
		return
	_lightning_timer = rng.randf_range(15.0, 35.0) if floor_num != BOSS_FLOOR else rng.randf_range(8.0, 16.0)
	var tw := create_tween()
	tw.tween_property(_moon, "light_energy", 1.4, 0.04)
	tw.tween_property(_moon, "light_energy", 0.05, 0.1)
	tw.tween_interval(0.12)
	tw.tween_property(_moon, "light_energy", 0.9, 0.03)
	tw.tween_property(_moon, "light_energy", 0.05, 0.5)
	tw.tween_interval(rng.randf_range(0.4, 1.2))
	tw.tween_callback(func(): ambience.thunder(rng.randf_range(0.6, 1.0)))


func _on_hp_changed(hp: float, max_hp: float) -> void:
	var ratio := hp / max_hp
	var danger := clampf((0.4 - ratio) / 0.4, 0.0, 1.0) if hp > 0.0 else 0.0
	atmosphere.set_danger(danger)
	ambience.heartbeat = danger > 0.0


## Phones compile a shader the first time a kind of material is drawn, and that stalls the
## game for a moment (measured on PC with an empty shader cache: first glowing burst 79 ms,
## first blood stain 77 ms; phones are several times slower). So, while the screen is still
## black from the fade-in, every effect the fight can make is drawn once in front of the
## camera and thrown away: the first real hit, kill or loot drop then costs nothing extra.
## tests/stress_test.gd (only=firsts) measures it.
func _warmup_shaders() -> void:
	var holder := Node3D.new()
	holder.name = "ShaderWarmup"
	_level.add_child(holder)
	var at := player.global_position
	holder.global_position = at
	var up := at + Vector3(0, 1.0, 0)
	# combat effects (Juice)
	Juice.burst(holder, up, Color(0.5, 0.0, 0.0), 4, 1.0, 0.5)
	Juice.burst(holder, up, Color(0.5, 0.8, 1.0), 4, 1.0, 0.5, true)
	Juice.splat(holder, at, Color(0.5, 0.0, 0.0), 0.4, 1.0)
	Juice.slash(holder, at, Vector3.FORWARD, Color.WHITE, 1.0)
	Juice.ring(holder, at, Color.WHITE, 1.0, 0.3)
	# enemy attack telegraphs
	Telegraph.cone(holder, at, Vector3.FORWARD, 2.0, 90.0, 0.3)
	Telegraph.line(holder, at, Vector3.FORWARD, 2.0, 1.0, 0.3)
	Telegraph.circle(holder, at, 1.5, 0.3)
	# material kinds made in code: plain, see-through, unshaded, glowing, additive overlay
	var kinds: Array = [FX.mat(Color.GRAY), FX.mat(Color(1, 1, 1, 0.5)), FX.mat(Color.GRAY, true),
		FX.mat(Color(1, 1, 1, 0.5), true), FX.glow_mat(Color.RED)]
	var add := StandardMaterial3D.new()
	add.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	kinds.append(add)
	for i in kinds.size():
		var mi := FX.mesh_instance(FX.box(Vector3.ONE * 0.2), kinds[i], Vector3(i * 0.1 - 0.3, 1.0, 0))
		mi.material_overlay = add  # monsters flash with an additive overlay pass
		holder.add_child(mi)
	# upgraded gear: shiny emissive metal, the +11 / +15 rim of light, the set auras
	# (the real item materials, brightened like character_rig does: every variant they compile to)
	var rig_mats: Array = []
	for m in player.rig._all_meshes():
		if m.mesh:
			for i in m.mesh.get_surface_count():
				var base = m.get_active_material(i)
				if base is StandardMaterial3D and not rig_mats.has(base):
					rig_mats.append(base)
	for base in rig_mats.slice(0, 6):
		for tier in [1, 3]:
			var shiny: StandardMaterial3D = base.duplicate()
			shiny.emission_enabled = true
			if base.albedo_texture:
				shiny.emission_texture = base.albedo_texture
			shiny.metallic = 0.8 if tier == 3 else base.metallic
			var gear_box := FX.mesh_instance(FX.box(Vector3.ONE * 0.2), shiny, up)
			gear_box.material_overlay = CharacterRig.rim_material(3) if tier == 3 else null
			holder.add_child(gear_box)
	for t in [1, 2]:
		holder.add_child(CharacterRig.build_aura(Color.WHITE, t))
	# damage numbers / loot text at every size the game uses (glyphs are rasterized per size)
	for fs in [32, 40, 44, 48, 52, 72]:
		FX.floating_text(holder, up, "0123456789!+ xp gold", Color.WHITE, fs, fs == 72)
	# every kind of loot on the ground (left in place: "dropped" pickups never fly or collect)
	for kind in ["gold", "potion", "jewel", "item", "key", "chest", "corpse"]:
		var p := Pickup.new()
		p.kind = kind
		p.data = {"dropped": true, "amount": 1, "jewel": "lapis",
			"item": GameData.random_item(1, rng)}
		holder.add_child(p)
		p.remove_from_group("pickups")  # not real loot: no minimap dot, no PICK UP button
		p.global_position = at
	# a few frames are enough to draw them all (real time: hitstop can't stretch it)
	var tw := holder.create_tween().set_ignore_time_scale(true)  # dies with the holder
	tw.tween_interval(0.2)
	tw.tween_callback(holder.queue_free)


func _snap_camera() -> void:
	camera.global_position = player.global_position + camera.global_transform.basis.z * CAM_DIST + Vector3(0, 1.0, 0)


func _check_door() -> void:
	if _door == null or not is_instance_valid(_door) or _transitioning or player.dead:
		return
	var flat := player.global_position - _door.global_position
	flat.y = 0
	if flat.length() > 1.8:
		return
	if has_key or _door_open:
		_transitioning = true
		if floor_num >= BOSS_FLOOR:
			state.curupira_defeated = true
			state.save()
			hud.show_overlay("THE JUNGLE IS FREE", "Curupira has fallen. The jungle floors are conquered.\nThe stairs above are still sealed... for now.\n(End of the current content — more floors coming)", "Return to the camp", Color(0.95, 0.75, 0.3))
		elif online and online.logged:
			online.enter_tower(floor_num + 1)  # the server checks the key and where we stand
		else:
			hud.toast("You climb the stairs...", Color(0.7, 0.85, 1))
			start_floor(floor_num + 1)
	elif _locked_msg_cooldown <= 0.0:
		_locked_msg_cooldown = 3.0
		hud.toast("The door is locked. Find the key!", Color(1, 0.5, 0.4))


func _use_skill() -> void:
	player.skill_spin()


func _use_potion() -> void:
	if state.potions <= 0:
		hud.toast("No potions! Potira sells them in the camp.", Color(1, 0.5, 0.4), 1.5)
		return
	if player.dead or player.hp >= player.max_hp:
		return
	if net_floor:
		online.potion()  # the server takes one from the belt and heals us (net_heal, inv)
	else:
		state.potions -= 1
		player.heal(player.max_hp * 0.45)
	Juice.sfx("potion", player.global_position)
	Juice.burst(_level, player.global_position + Vector3(0, 1.0, 0), Color(1, 0.3, 0.35), 16, 2.5, 1.0, true)
	state.notify()


func _refresh_inventory() -> void:
	hud.set_inventory(state.gold, state.jewels, state.potions, state.bag_used(), GameState.BAG_SIZE)
	var w: Dictionary = state.weapon
	var detail := "Durability %d/%d" % [ceil(w["durability"]), w["max_durability"]]
	var color: Color = GameData.RARITY_COLORS[w["rarity"]]
	var detail_color := Color(0.7, 0.66, 0.58)
	if w["durability"] <= w["max_durability"] * 0.2:
		detail_color = Color(1, 0.35, 0.3)
	var armor: float = state.armor()
	if armor > 0.0:
		detail += "   ·   Armor %d" % int(armor)
	hud.set_weapon(GameData.weapon_label(w), color, detail, detail_color)


# ---------------------------------------------------------------- events

func _on_enemy_died(e) -> void:
	# XP shrinks for monsters far below your level (Diablo 2 rule, see BALANCE.md)
	var xp: int = e.net_xp if e.net_id >= 0 else maxi(1, roundi(e.xp_reward * GameData.xp_level_factor(state.level, e.level)))
	player.add_xp(xp)
	FX.floating_text(_level, e.global_position + Vector3(0, 2.6, 0), "+%d xp" % xp, Color(0.75, 0.6, 1.0), 32)
	var is_boss: bool = e.behavior == "boss"
	var mf := float(player.stat("mf"))
	if not net_floor:  # (online: the server rolls the loot and sends it as "drop")
		var loot := GameData.roll_loot(e.level, rng, e.def.get("loot", "normal"), mf)
		loot.append_array(GameData.named_drops(e.def, e.level, rng, mf))
		_spawn_loot(loot, e.global_position)
	if e == _boss_bar_for:
		_boss_bar_for = null
		hud.hide_boss()
	if e == _elite:
		_elite = null
		hud.toast("%s is down!" % e.display_name, Color(1, 0.85, 0.3), 3.0)
	if e == _guardian:
		_guardian = null
		_spawn_pickup("key", {}, e.global_position)
		hud.toast("%s falls... it was guarding the KEY!" % e.display_name, Color(1, 0.85, 0.3), 3.0)
	if e.champion != "" and not net_floor:
		# champions: extra loot and a good chance of a jewel
		var extra := GameData.roll_loot(e.level + 1, rng, "normal", mf + 50.0)
		extra.append_array(GameData.roll_loot(e.level + 1, rng, "normal", mf + 50.0))
		if rng.randf() < 0.4:
			extra.append({"type": "jewel", "jewel": GameData.roll_jewel(e.level, rng)})
		_spawn_loot(extra, e.global_position)
		if e.champion == "ardente" and not net_floor:  # (online: not run by the server yet)
			_spawn_fire(e.global_position)
	_refresh_inventory()  # durability changes with every hit
	if is_boss and net_floor:
		return  # (the server's "won" event opens the way)
	if is_boss:
		hud.hide_boss()
		hud.set_key_text("The way up is open!")
		hud.toast("CURUPIRA DEFEATED!", Color(1, 0.8, 0.2), 4.0)
		# kill remaining summoned animals: they are freed from his command
		for other in get_tree().get_nodes_in_group("enemies"):
			other.take_damage(99999.0, other.global_position)
		_door_open = true
		_build_door(FloorGenerator.cell_center(Vector2i(2, 0)))
		_set_door_unlocked()
		state.curupira_defeated = true
		state.save()
		return
	# Druaga-style hidden treasure: clear the whole floor to reveal it.
	if floor_num != BOSS_FLOOR and not net_floor and not _secret_found and get_tree().get_nodes_in_group("enemies").is_empty():
		_secret_found = true
		var far_cells: Array = []
		for c in _cells:
			if _center(c).distance_to(player.global_position) > 8.0:
				far_cells.append(c)
		if far_cells.is_empty():
			far_cells = _cells
		var cell: Vector2i = far_cells[rng.randi() % far_cells.size()]
		_spawn_pickup("chest", {}, _center(cell))
		hud.set_key_text(_key_hint())
		hud.toast("SECRET! The forest falls silent... a hidden chest appeared.", Color(1, 0.85, 0.3), 3.5)


func _on_pickup_collected(p) -> void:
	var pos: Vector3 = p.global_position + Vector3(0, 1.5, 0)
	if p.has_meta("net_id"):  # online: the server decides what we get (answer in _on_char)
		_net_drops.erase(int(p.get_meta("net_id")))
		online.pick(int(p.get_meta("net_id")))
		match p.kind:
			"gold":
				Juice.sfx("coin", p.global_position, -4.0)
			"chest":
				Juice.sfx("levelup", null, -6.0, 0.0)
		return
	match p.kind:
		"gold":
			var amount := int(p.data["amount"] * (1.0 + (player.stat("gold") + _floor_gold_bonus) / 100.0))
			state.gold += amount
			FX.floating_text(_level, pos, "+%d gold" % amount, Color(1, 0.85, 0.2), 40)
			Juice.sfx("coin", p.global_position, -4.0)
		"potion":
			if state.potions < GameState.MAX_POTIONS:
				state.potions += 1
				FX.floating_text(_level, pos, "+1 potion", Color(1, 0.4, 0.4), 40)
			else:
				state.gold += 10
				FX.floating_text(_level, pos, "potion belt full: +10 gold", Color(1, 0.85, 0.2), 36)
		"jewel":
			_take_jewel(p)
		"item":
			_on_item_found(p.data["item"])
		"key":
			Juice.sfx("levelup", null, -2.0, 0.0)
			Juice.burst(_level, p.global_position + Vector3(0, 0.5, 0), Color(1, 0.85, 0.3), 24, 4.0, 1.0, true)
			has_key = true
			if net_floor:
				online.take_key()
			_set_door_unlocked()
			hud.set_key_text(_key_hint())
			hud.toast("You found the KEY!", Color(1, 0.9, 0.3))
		"corpse":
			var r: Dictionary = state.recover_corpse()
			var msg := "You recover your remains: %d items, %d gold." % [r["items"], r["gold"]]
			if r["left"] > 0:
				msg += "\nYour bag is full: %d items stay here." % r["left"]
				_spawn_pickup("corpse", {"wait": true}, p.global_position)
			hud.toast(msg, Color(0.6, 0.85, 1.0), 3.5)
		"chest":
			var drops: Array = []
			var ilvl := floor_item_level(floor_num) + 1
			for i in 3:
				drops.append_array(GameData.roll_loot(ilvl, rng))
			drops.append({"type": "jewel", "jewel": GameData.roll_jewel(ilvl, rng)})
			_spawn_loot(drops, p.global_position)
	state.notify()


## Better items are equipped right away (the old one goes to the bag); others go to the bag.
## When the bag is full the item is sold on the spot.
func _on_item_found(w: Dictionary) -> void:
	var color: Color = GameData.RARITY_COLORS[w["rarity"]]
	var current: Dictionary = state.equipment.get(GameData.item_slot(w), {})
	if GameData.item_power(w) > GameData.item_power(current):
		var old: Dictionary = state.equip_item(w)
		if not old.is_empty() and not GameData.is_starter(old):
			if not state.add_to_bag(old):
				state.gold += GameData.item_value(old)
		var lines := GameData.affix_lines(w)
		hud.toast("Equipped: %s%s" % [GameData.item_label(w), ("\n" + ", ".join(lines)) if not lines.is_empty() else ""], color, 3.0)
	elif state.add_to_bag(w):
		hud.toast("%s → bag (%d/%d)" % [w["name"], state.bag_used(), GameState.BAG_SIZE], color.darkened(0.2), 1.6)
	else:
		var value := GameData.item_value(w)
		state.gold += value
		hud.toast("Bag full! %s sold for %d gold" % [w["name"], value], color.darkened(0.2), 1.6)


## Hardcore: everything carried stays on this floor (see GameState.die).
func _on_player_died() -> void:
	if camp_ui.is_open():
		camp_ui.close_panel()
	var r: Dictionary
	if net_floor:  # the server already took everything (its "dead" event, then the character)
		r = {"items": int(_net_death.get("items", 0)), "gold": int(_net_death.get("gold", 0)), "lost_old": bool(_net_death.get("lost_old", false))}
	else:
		r = state.die(floor_num, _cell_dist(player.global_position))
		state.save()
	var text := "The tower claims another climber...\n"
	if state.has_corpse() or bool(_net_death.get("corpse", false)):
		text += "Everything you carried (%d items, %d gold, your jewels and potions) lies on Floor %d.\n" % [r["items"], r["gold"], floor_num]
		text += "Climb back and take it. Die again before that, and it is lost forever."
	else:
		text += "You carried nothing worth losing."
	if r["lost_old"]:
		text += "\nYour older remains are gone for good."
	hud.show_overlay("YOU DIED", text, "Wake up in the camp", Color(0.75, 0.05, 0.05))


## How many maze cells (or clearings) away from the floor's start a position is.
func _cell_dist(pos: Vector3) -> int:
	if not _centers.is_empty():
		var best: Vector2i = _centers.keys()[0]
		for c in _centers:
			if _flat_dist(_centers[c], pos) < _flat_dist(_centers[best], pos):
				best = c
		return int(_dist_from_start.get(best, 0))
	var s := FloorGenerator.CELL_SIZE
	return int(_dist_from_start.get(Vector2i(int(pos.x / s), int(pos.z / s)), 0))


## World position of a maze cell or of a clearing (organic floors).
func _center(c: Vector2i) -> Vector3:
	if _centers.has(c):
		return _centers[c]
	return FloorGenerator.cell_center(c)


## Free radius around a cell / clearing centre.
func _radius(c: Vector2i) -> float:
	return _radii.get(c, FloorGenerator.CELL_SIZE * 0.5)


## Your remains from an earlier death, at about the same depth of the maze where you fell.
func _spawn_remains_if_here() -> void:
	if net_floor or not state.has_corpse() or int(state.corpse["floor"]) != floor_num:
		return
	var pos := FloorGenerator.cell_center(Vector2i(2, 3))
	if not _dist_from_start.is_empty():
		var target: int = state.corpse["dist"]
		var best := 9999
		var options: Array = []
		for c in _dist_from_start:
			var d: int = absi(int(_dist_from_start[c]) - target)
			if d < best:
				best = d
				options = [c]
			elif d == best:
				options.append(c)
		pos = _center(options[rng.randi() % options.size()])
	_spawn_pickup("corpse", {}, pos + Vector3(1.2, 0, -1.2))
	hud.toast("Your remains are somewhere on this floor. Follow the pale light.", Color(0.6, 0.8, 1.0), 4.0)


func _key_hint() -> String:
	var k := "KEY found — go to the DOOR."
	if not has_key:
		k = "Kill the guardian for the KEY, then the DOOR." if _guardian != null else "Find the KEY, then the DOOR."
	return k + ("   Secret: chest revealed!" if _secret_found else "   Secret: ???")


func _on_overlay_button() -> void:
	hud.hide_overlay()
	player.revive()
	enter_camp()


# ---------------------------------------------------------------- altars (D1 shrines)

func _build_altar(pos: Vector3, id: String) -> void:
	_altar_id = id
	var def: Dictionary = GameData.ALTARS[id]
	_altar = Node3D.new()
	_altar.position = pos
	_level.add_child(_altar)
	var stone := FX.mat(Color(0.28, 0.26, 0.24))
	_altar.add_child(FX.mesh_instance(FX.box(Vector3(1.4, 0.7, 0.9)), stone, Vector3(0, 0.35, 0)))
	_altar.add_child(FX.mesh_instance(FX.box(Vector3(1.6, 0.12, 1.1)), stone, Vector3(0, 0.76, 0)))
	_altar_rune_mat = FX.glow_mat(def["color"], 3.0)
	for x in [-0.4, 0.0, 0.4]:
		_altar.add_child(FX.mesh_instance(FX.box(Vector3(0.18, 0.25, 0.05)), _altar_rune_mat, Vector3(x, 0.4, 0.46)))
	var light := OmniLight3D.new()
	light.light_color = def["color"]
	light.omni_range = 3.5
	light.light_energy = 1.2
	light.position = Vector3(0, 1.2, 0.6)
	_altar.add_child(light)
	var lbl := Label3D.new()
	lbl.name = "Label"
	lbl.text = def["name"]
	lbl.font_size = 36
	lbl.outline_size = 8
	lbl.modulate = def["color"].lightened(0.4)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.pixel_size = 0.008
	lbl.position = Vector3(0, 1.8, 0)
	_altar.add_child(lbl)


## Walking onto the altar activates it (once).
func _check_altar() -> void:
	if net_floor or _altar == null or not is_instance_valid(_altar) or _altar_used or player.dead:
		return
	if _flat_dist(player.global_position, _altar.global_position) > 1.6:
		return
	activate_altar()


func activate_altar() -> void:
	_altar_used = true
	var def: Dictionary = GameData.ALTARS[_altar_id]
	match _altar_id:
		"sussurrante":
			player.buff_damage = 1.5
		"lua":
			player.buff_light = 6.0
		"ossos":
			player.heal(player.max_hp - player.hp)
			state.potions = mini(GameState.MAX_POTIONS, state.potions + 2)
		"encharcado":
			state.weapon["durability"] = state.weapon["max_durability"]
		"sangue":
			player.take_damage(maxf(0.0, minf(player.hp - 1.0, player.max_hp * 0.3)))
			_floor_gold_bonus = 100.0
		"esquecido":
			if rng.randf() < 0.5:
				_spawn_pickup("jewel", {"jewel": GameData.roll_jewel(floor_item_level(floor_num), rng)}, _altar.global_position + Vector3(0, 0, 1.2))
				Juice.sfx("jewel_drop", _altar.global_position, 2.0, 0.03)
				def = def.duplicate()
				def["msg"] = "Under the altar, a forgotten jewel glimmers."
			else:
				var pool: Array = FLOOR_SPAWNS[floor_num]
				for i in 3:
					var a := TAU * i / 3.0
					_spawn_enemy(pool[rng.randi() % pool.size()], player.global_position + Vector3(cos(a), 0, sin(a)) * 3.5, "ardente" if i == 0 and rng.randf() < 0.3 else "", floor_item_level(floor_num))
				def = def.duplicate()
				def["msg"] = "Something was sleeping under the altar... AMBUSH!"
	hud.toast("%s: %s" % [def["name"], def["msg"]], def["color"].lightened(0.3), 4.0)
	_altar_silent(def)
	state.notify()


## A used altar: its runes go dark.
func _altar_silent(def: Dictionary) -> void:
	_altar_rune_mat.emission_energy_multiplier = 0.0
	_altar_rune_mat.albedo_color = Color(0.1, 0.1, 0.1)
	var lbl: Label3D = _altar.get_node("Label")
	lbl.text = def["name"] + " (silent)"
	lbl.modulate = Color(0.5, 0.5, 0.5)


# ---------------------------------------------------------------- burning ground

func _spawn_fire(pos: Vector3, time := 4.0) -> void:
	var node := Node3D.new()
	_level.add_child(node)
	node.global_position = Vector3(pos.x, 0.04, pos.z)
	var ring := FX.ground_circle(2.0, Color(1.0, 0.4, 0.05, 0.5))
	ring.material_override = FX.glow_mat(Color(1.0, 0.35, 0.05), 2.0)
	node.add_child(ring)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.5, 0.15)
	light.omni_range = 4.0
	light.position.y = 0.8
	node.add_child(light)
	_fires.append({"node": node, "pos": node.global_position, "time": time})


func _update_fires(delta: float) -> void:
	if _fires.is_empty():
		return
	_fire_tick -= delta
	var tick := _fire_tick <= 0.0
	if tick:
		_fire_tick = 0.5
	for f in _fires.duplicate():
		f["time"] -= delta
		if f["time"] <= 0.0:
			if is_instance_valid(f["node"]):
				f["node"].queue_free()
			_fires.erase(f)
		elif tick and not net_floor and not player.dead and _flat_dist(player.global_position, f["pos"]) < 2.0:
			player.take_damage(5.0 + 2.0 * floor_num)
