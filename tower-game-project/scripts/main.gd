extends Node3D
## Game manager: the survivors' cave camp (hub) and the tower floors.
## Flow: camp -> Tower Gate -> floors -> (death / retreat / victory) -> camp.
## Floors 1-2: procedural jungle mazes — find the KEY, reach the DOOR (Druaga-style),
## kill every monster to reveal the floor's hidden treasure chest.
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
const GameState := preload("res://scripts/game_state.gd")
const Camp := preload("res://scripts/camp.gd")
const CampUI := preload("res://scripts/camp_ui.gd")

const BOSS_FLOOR := 3
const FLOORS := {
	1: {"name": "Selva Corrompida", "cols": 5, "rows": 5, "enemies": 8,
		"intro": "The trees are dead here. Something watches from the dark..."},
	2: {"name": "Igapó Sombrio", "cols": 6, "rows": 6, "enemies": 12,
		"intro": "The flooded forest. You hear whistling... coming from every direction."},
	3: {"name": "Trono do Curupira", "cols": 5, "rows": 5, "enemies": 0, "intro": ""},
}
## Which monsters appear on each floor (weighted by repetition).
const FLOOR_SPAWNS := {
	1: ["jaguar", "jaguar", "monkey", "monkey", "boa"],
	2: ["jaguar", "monkey", "boa", "boa", "jaguar", "monkey"],
	3: ["jaguar", "monkey", "boa"],
}
## Camera: diagonal like Mu Online (45 degree yaw, see FX.CAM_YAW), tilted 55 degrees down
## and close like Diablo 3, so the hero's gear is easy to read.
const CAM_PITCH := -55.0
const CAM_DIST := 12.5
const CAM_FOV := 50.0

var rng := RandomNumberGenerator.new()
var player: Player
var hud: Hud
var camera: Camera3D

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
var _altar_rune_mat: StandardMaterial3D
## Extra gold-find % for this floor (Altar de Sangue).
var _floor_gold_bonus := 0.0
## Burning ground left by "Ardente" champions: [{node, pos, time}].
var _fires: Array = []
var _fire_tick := 0.0
const INTERACT_DIST := 3.0

var _level: Node3D
var _door: Node3D
var _door_portal_mat: StandardMaterial3D
var _door_open := false
var _cells: Array = []
var _secret_found := false
var _transitioning := false
var _locked_msg_cooldown := 0.0
var _boss = null
var atmosphere: Atmosphere
var ambience: Ambience
var _env: Environment
var _moon: DirectionalLight3D
var _lightning_timer := 12.0


func _ready() -> void:
	rng.randomize()
	_setup_input()
	_setup_environment()

	atmosphere = Atmosphere.new()
	add_child(atmosphere)
	ambience = Ambience.new()
	add_child(ambience)

	state = GameState.new()
	if OS.has_environment("TOWER_SAVE_PATH"):  # tests use their own save file
		state.save_path = OS.get_environment("TOWER_SAVE_PATH")
	state.load_save()
	state.changed.connect(_refresh_inventory)

	hud = Hud.new()
	add_child(hud)
	hud.touch.skill_pressed.connect(_use_skill)
	hud.touch.potion_pressed.connect(_use_potion)
	hud.overlay_button_pressed.connect(_on_overlay_button)
	hud.camp_button_pressed.connect(_retreat_to_camp)

	camp_ui = CampUI.new()
	camp_ui.state = state
	for f in FLOORS:
		camp_ui.floor_names[f] = FLOORS[f]["name"]
	add_child(camp_ui)
	camp_ui.enter_tower.connect(_on_gate_chosen)
	camp_ui.heal_requested.connect(func(): player.heal(player.max_hp - player.hp))
	camp_ui.toast.connect(func(t, c): hud.toast(t, c))
	camp_ui.closed.connect(func(): hud.touch.visible = true)

	player = Player.new()
	player.state = state
	add_child(player)
	player.weapon_broke.connect(func(): hud.toast("Your weapon BROKE! Half damage until Raimundo repairs it.", Color(1, 0.4, 0.3), 3.5))
	player.health_changed.connect(hud.set_hp)
	player.health_changed.connect(_on_hp_changed)
	player.xp_changed.connect(hud.set_xp)
	player.leveled_up.connect(func(lv): hud.toast("LEVEL UP!  Level %d" % lv, Color(0.8, 0.6, 1.0)))
	player.died.connect(_on_player_died)
	state.changed.connect(player.refresh_stats)
	hud.set_hp(player.hp, player.max_hp)
	hud.set_xp(state.xp, state.xp_to_next, state.level)

	camera = Camera3D.new()
	camera.fov = CAM_FOV
	camera.rotation = Vector3(deg_to_rad(CAM_PITCH), FX.CAM_YAW, 0)
	add_child(camera)
	camera.current = true

	_refresh_inventory()
	enter_camp()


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


func _add_action(action: String, keys: Array) -> void:
	if InputMap.has_action(action):
		return
	InputMap.add_action(action)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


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
	floor_num = 0
	in_camp = true
	has_key = false
	_door = null
	_boss = null
	_transitioning = false
	if _level:
		_level.queue_free()
	_level = Node3D.new()
	add_child(_level)
	hud.set_camp_mode(true)
	hud.set_floor("The Survivors' Cave")
	_camp = Camp.build(_level, rng)
	# the river trader restocks after every climb
	camp_ui.stock = []
	for i in 4:
		camp_ui.stock.append(GameData.random_item(state.best_floor + 1, rng))
	player.global_position = Camp.SPAWN
	player.velocity = Vector3.ZERO
	_snap_camera()
	atmosphere.fade_in()
	if not _intro_shown:
		_intro_shown = true
		hud.toast("Lost in the Amazon, you found this cave... and the others who are trapped here.", Color(0.8, 0.72, 0.6), 4.5)
	else:
		hud.toast("Back in the cave. The fire is warm.", Color(0.8, 0.72, 0.6))
	state.save()


func _on_gate_chosen(n: int) -> void:
	camp_ui.close_panel()
	start_floor(n)


func _retreat_to_camp() -> void:
	if in_camp or player.dead or _transitioning:
		return
	hud.toast("You flee down the stairs...", Color(0.7, 0.7, 0.8))
	enter_camp()


func start_floor(n: int) -> void:
	floor_num = n
	in_camp = false
	hud.set_camp_mode(false)
	state.best_floor = max(state.best_floor, n)
	state.save()
	player.reset_floor_buffs()
	_floor_gold_bonus = 0.0
	_altar = null
	_altar_used = false
	_fires.clear()
	has_key = false
	_door_open = false
	_secret_found = false
	_transitioning = false
	_boss = null
	if _level:
		_level.queue_free()
	_level = Node3D.new()
	add_child(_level)
	hud.hide_boss()

	var info: Dictionary = FLOORS[n]
	hud.set_floor("Floor %d — %s" % [n, info["name"]])

	if n == BOSS_FLOOR:
		_build_boss_floor(info)
	else:
		_build_maze_floor(info)
	_snap_camera()
	atmosphere.fade_in()


func _build_maze_floor(info: Dictionary) -> void:
	var gen := FloorGenerator.new()
	var maze: Dictionary = gen.generate(info["cols"], info["rows"], rng, 0.22)
	_cells = maze["cells"]
	_build_ground(maze["size"])
	_build_walls(maze["walls"])
	_decorate(maze["cells"])

	player.global_position = FloorGenerator.cell_center(maze["start"])
	player.velocity = Vector3.ZERO

	_spawn_pickup("key", {}, FloorGenerator.cell_center(maze["key"]))
	_build_door(FloorGenerator.cell_center(maze["door"]))

	# Monsters: never in the starting cell or right next to it.
	var dist: Dictionary = maze["dist_from_start"]
	var spawn_cells: Array = []
	for c in _cells:
		if dist.get(c, 0) >= 2:
			spawn_cells.append(c)
	var pool: Array = FLOOR_SPAWNS[floor_num]
	for i in info["enemies"]:
		var cell: Vector2i = spawn_cells[rng.randi() % spawn_cells.size()]
		var jitter := Vector3(rng.randf_range(-1.8, 1.8), 0, rng.randf_range(-1.8, 1.8))
		var champ := ""
		if rng.randf() < GameData.CHAMPION_CHANCE:
			var ids := GameData.CHAMPIONS.keys()
			champ = ids[rng.randi() % ids.size()]
		_spawn_enemy(pool[rng.randi() % pool.size()], FloorGenerator.cell_center(cell) + jitter, champ)

	# one mysterious altar per floor, away from the start, key and door
	var altar_cells: Array = []
	for c in _cells:
		if c != maze["start"] and c != maze["key"] and c != maze["door"]:
			altar_cells.append(c)
	var ids := GameData.ALTARS.keys()
	_build_altar(FloorGenerator.cell_center(altar_cells[rng.randi() % altar_cells.size()]) + Vector3(1.5, 0, 1.5), ids[rng.randi() % ids.size()])

	hud.set_key_text("Find the KEY, then the DOOR.   Secret: ???")
	hud.toast(info["intro"], Color(0.75, 0.68, 0.6), 4.0)


func _build_boss_floor(info: Dictionary) -> void:
	var gen := FloorGenerator.new()
	var arena: Dictionary = gen.generate(info["cols"], info["rows"], rng, 1.0)  # no inner walls
	_cells = arena["cells"]
	_build_ground(arena["size"])
	_build_walls(arena["walls"])
	_decorate(arena["cells"])
	# four carved stone totems as cover
	var s := FloorGenerator.CELL_SIZE
	for p in [Vector2(2, 2), Vector2(3, 2), Vector2(2, 3), Vector2(3, 3)]:
		_build_totem(Vector3(p.x * s, 0, p.y * s))

	player.global_position = FloorGenerator.cell_center(Vector2i(2, 4))
	player.velocity = Vector3.ZERO

	_boss = Curupira.new()
	_boss.setup(GameData.BOSS_CURUPIRA)
	_level.add_child(_boss)
	_boss.global_position = FloorGenerator.cell_center(Vector2i(2, 0)) + Vector3(0, 0, 1.0)
	_boss.died.connect(_on_enemy_died)
	_boss.summon_requested.connect(_on_boss_summon)
	_boss.health_changed.connect(hud.set_boss_hp)
	hud.show_boss(GameData.BOSS_CURUPIRA["name"])
	hud.set_boss_hp(_boss.max_hp, _boss.max_hp)
	hud.set_key_text("Defeat the guardian of the jungle!")
	hud.toast("A voice in the dark: \"Turn back, climber... my tracks will only lead you astray.\"", Color(0.9, 0.45, 0.2), 4.5)


func _build_ground(area: Vector2) -> void:
	var ground := FX.mesh_instance(FX.box(Vector3(area.x + 4, 0.5, area.y + 4)), FX.mat(Color(0.2, 0.17, 0.12)))
	ground.position = Vector3(area.x * 0.5, -0.25, area.y * 0.5)
	_level.add_child(ground)


func _build_walls(boxes: Array) -> void:
	var wall_mat := FX.mat(Color(0.3, 0.28, 0.25))  # old wet stone
	var moss_mat := FX.mat(Color(0.14, 0.2, 0.1))
	for b in boxes:
		var size: Vector3 = b["size"]
		var body := StaticBody3D.new()
		body.collision_layer = FX.LAYER_WORLD
		body.collision_mask = 0
		body.position = b["center"]
		var shape := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = size
		shape.shape = bs
		body.add_child(shape)
		body.add_child(FX.mesh_instance(FX.box(size), wall_mat))
		body.add_child(FX.mesh_instance(FX.box(Vector3(size.x + 0.05, 0.15, size.z + 0.05)), moss_mat, Vector3(0, size.y * 0.5, 0)))
		_level.add_child(body)


## Short carved stone totem (kept low so it never hides the hero from the camera).
func _build_totem(pos: Vector3) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = FX.LAYER_WORLD
	body.position = pos
	var shape := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(1.2, 1.8, 1.2)
	shape.shape = bs
	shape.position.y = 0.9
	body.add_child(shape)
	body.add_child(FX.mesh_instance(FX.box(Vector3(1.2, 1.8, 1.2)), FX.mat(Color(0.22, 0.2, 0.17)), Vector3(0, 0.9, 0)))
	var glow := FX.glow_mat(Color(1.0, 0.35, 0.05), 3.0)
	for side in [Vector3(0, 1.1, 0.61), Vector3(0, 1.1, -0.61), Vector3(0.61, 1.1, 0), Vector3(-0.61, 1.1, 0)]:
		var rune := FX.mesh_instance(FX.box(Vector3(0.3, 0.5, 0.3) if side.x == 0 else Vector3(0.3, 0.5, 0.3)), glow, side)
		rune.scale = Vector3(1, 1, 0.1) if side.x == 0 else Vector3(0.1, 1, 1)
		body.add_child(rune)
	_level.add_child(body)


## Dead forest decoration (purely visual, no collision):
## leafless twisted trees, bones and skulls, roots, and eerie glowing mushrooms.
func _decorate(cells: Array) -> void:
	var bark := FX.mat(Color(0.16, 0.13, 0.1))
	var bone := FX.mat(Color(0.55, 0.52, 0.45))
	var grass := FX.mat(Color(0.14, 0.17, 0.08))
	var shroom := FX.glow_mat(Color(0.25, 0.9, 0.75), 2.5)
	for c in cells:
		var center: Vector3 = FloorGenerator.cell_center(c)
		var rnd := func() -> Vector3: return center + Vector3(rng.randf_range(-2.3, 2.3), 0, rng.randf_range(-2.3, 2.3))
		if rng.randf() < 0.45:
			_dead_tree(rnd.call(), bark)
		if rng.randf() < 0.35:
			_bones(rnd.call(), bone)
		if rng.randf() < 0.2:
			var base: Vector3 = rnd.call()
			for k in rng.randi_range(3, 6):
				var m := FX.mesh_instance(FX.sphere(rng.randf_range(0.06, 0.13)), shroom, base + Vector3(rng.randf_range(-0.4, 0.4), 0.05, rng.randf_range(-0.4, 0.4)))
				m.scale = Vector3(1, 0.5, 1)
				_level.add_child(m)
		for k in rng.randi_range(1, 3):
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = rng.randf_range(0.12, 0.3)
			cone.height = rng.randf_range(0.3, 0.6)
			var pos: Vector3 = rnd.call() + Vector3(0, cone.height * 0.5, 0)
			_level.add_child(FX.mesh_instance(cone, grass, pos))


func _dead_tree(pos: Vector3, bark: Material) -> void:
	var tree := Node3D.new()
	tree.position = pos
	tree.rotation.y = rng.randf_range(0, TAU)
	_level.add_child(tree)
	var h := rng.randf_range(1.8, 3.0)
	var trunk := CylinderMesh.new()
	trunk.top_radius = 0.05
	trunk.bottom_radius = 0.22
	trunk.height = h
	var t := FX.mesh_instance(trunk, bark, Vector3(0, h * 0.5, 0))
	t.rotation.z = rng.randf_range(-0.15, 0.15)
	tree.add_child(t)
	for k in rng.randi_range(2, 4):
		var len := rng.randf_range(0.6, 1.3)
		var br := FX.mesh_instance(FX.box(Vector3(0.06, len, 0.06)), bark)
		br.position = Vector3(0, h * rng.randf_range(0.45, 0.85), 0)
		br.rotation = Vector3(0, rng.randf_range(0, TAU), rng.randf_range(0.6, 1.2))
		br.translate_object_local(Vector3(0, len * 0.5, 0))
		tree.add_child(br)


func _bones(pos: Vector3, bone: Material) -> void:
	for k in rng.randi_range(2, 4):
		var b := FX.mesh_instance(FX.box(Vector3(0.06, 0.06, rng.randf_range(0.3, 0.6))), bone, pos + Vector3(rng.randf_range(-0.4, 0.4), 0.04, rng.randf_range(-0.4, 0.4)))
		b.rotation.y = rng.randf_range(0, TAU)
		_level.add_child(b)
	if rng.randf() < 0.6:
		var skull := FX.mesh_instance(FX.sphere(0.14), bone, pos + Vector3(0, 0.12, 0))
		skull.scale = Vector3(1, 0.9, 1.15)
		_level.add_child(skull)


## Dark stain left where a monster dies.
func _blood(pos: Vector3, size: float) -> void:
	var c := CylinderMesh.new()
	c.top_radius = 0.6 * size
	c.bottom_radius = 0.6 * size
	c.height = 0.02
	var m := FX.mesh_instance(c, FX.mat(Color(0.18, 0.01, 0.01, 0.85)), Vector3(pos.x, 0.015, pos.z))
	m.scale = Vector3(rng.randf_range(0.8, 1.4), 1, rng.randf_range(0.8, 1.4))
	_level.add_child(m)


func _build_door(pos: Vector3) -> void:
	_door = Node3D.new()
	_door.position = pos
	_level.add_child(_door)
	var stone := FX.mat(Color(0.25, 0.23, 0.2))
	# two braziers: the only other light on the floor, a beacon in the dark
	for side in [-1.6, 1.6]:
		_door.add_child(FX.mesh_instance(FX.box(Vector3(0.5, 0.9, 0.5)), stone, Vector3(side, 0.45, 0.6)))
		_door.add_child(FX.mesh_instance(FX.sphere(0.22), FX.glow_mat(Color(1.0, 0.45, 0.1), 5.0), Vector3(side, 1.05, 0.6)))
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.5, 0.2)
	fire.omni_range = 6.0
	fire.light_energy = 1.6
	fire.position = Vector3(0, 1.6, 0.8)
	_door.add_child(fire)
	_door.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 3.0, 0.4)), stone, Vector3(-1.1, 1.5, 0)))
	_door.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 3.0, 0.4)), stone, Vector3(1.1, 1.5, 0)))
	_door.add_child(FX.mesh_instance(FX.box(Vector3(2.8, 0.4, 0.5)), stone, Vector3(0, 3.1, 0)))
	_door_portal_mat = FX.mat(Color(0.6, 0.05, 0.05, 0.6), true)
	_door.add_child(FX.mesh_instance(FX.box(Vector3(1.8, 2.8, 0.1)), _door_portal_mat, Vector3(0, 1.4, 0)))
	var lbl := Label3D.new()
	lbl.text = "STAIRS UP"
	lbl.modulate = Color(0.75, 0.7, 0.6)
	lbl.font_size = 48
	lbl.outline_size = 10
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.position = Vector3(0, 3.8, 0)
	_door.add_child(lbl)


func _set_door_unlocked() -> void:
	if _door_portal_mat:
		_door_portal_mat.albedo_color = Color(0.35, 0.6, 0.9, 0.55)


# ---------------------------------------------------------------- spawning

func _spawn_enemy(type: String, pos: Vector3, champion := "") -> void:
	var e := Enemy.new()
	e.setup(GameData.scaled_enemy(GameData.ENEMIES[type], floor_num), champion)
	_level.add_child(e)
	e.global_position = Vector3(pos.x, 0, pos.z)
	e.died.connect(_on_enemy_died)


func _spawn_pickup(kind: String, data: Dictionary, pos: Vector3) -> Node3D:
	var p := Pickup.new()
	p.kind = kind
	p.data = data
	_level.add_child(p)
	p.global_position = Vector3(pos.x, 0, pos.z)
	p.collected.connect(_on_pickup_collected)
	return p


func _spawn_loot(drops: Array, pos: Vector3) -> void:
	for d in drops:
		var offset := Vector3(rng.randf_range(-1.2, 1.2), 0, rng.randf_range(-1.2, 1.2))
		_spawn_pickup(d["type"], d, pos + offset)


func _on_boss_summon(count: int, center: Vector3) -> void:
	var pool: Array = FLOOR_SPAWNS[BOSS_FLOOR]
	hud.toast("Curupira calls the animals of the forest!", Color(1, 0.55, 0.2))
	var area_max := FloorGenerator.CELL_SIZE * 5.0 - 1.5
	for i in count:
		var a := TAU * i / count
		var pos := center + Vector3(cos(a), 0, sin(a)) * 3.0
		pos.x = clamp(pos.x, 1.5, area_max)
		pos.z = clamp(pos.z, 1.5, area_max)
		_spawn_enemy(pool[rng.randi() % pool.size()], pos)


# ---------------------------------------------------------------- game loop

func _physics_process(_delta: float) -> void:
	if player == null:
		return
	if camp_ui.is_open():
		player.move_input = Vector2.ZERO
		return
	var kb := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var touch_vec: Vector2 = hud.touch.move_vector
	player.move_input = touch_vec if touch_vec.length() > 0.05 else kb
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
	_locked_msg_cooldown = max(0.0, _locked_msg_cooldown - delta)
	# smooth camera follow
	var target := player.global_position + camera.global_transform.basis.z * CAM_DIST + Vector3(0, 1.0, 0)
	camera.global_position = camera.global_position.lerp(target, clamp(delta * 6.0, 0.0, 1.0))
	if in_camp:
		_update_camp(delta)
	else:
		_update_lightning(delta)
		_check_door()
		_check_altar()
		_update_fires(delta)


func _update_camp(delta: float) -> void:
	# campfire flicker
	var fire: OmniLight3D = _camp.get("fire_light")
	if fire:
		fire.light_energy = 3.5 + sin(Time.get_ticks_msec() * 0.011) * 0.3 + randf_range(-0.2, 0.2)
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


func _interact() -> void:
	if _interact_id == "":
		return
	hud.touch.visible = false
	hud.touch.attack_held = false
	camp_ui.player_hp_full = player.hp >= player.max_hp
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
		hud.toast("No potions! Vó Benedita sells them in the camp.", Color(1, 0.5, 0.4), 1.5)
		return
	if player.dead or player.hp >= player.max_hp:
		return
	state.potions -= 1
	player.heal(player.max_hp * 0.45)
	state.notify()


func _refresh_inventory() -> void:
	hud.set_inventory(state.gold, state.jewels, state.potions, state.bag.size(), GameState.BAG_SIZE)
	var w: Dictionary = state.weapon
	var dur := "   dur %d/%d" % [ceil(w["durability"]), w["max_durability"]]
	var color: Color = GameData.RARITY_COLORS[w["rarity"]]
	if w["durability"] <= w["max_durability"] * 0.2:
		color = Color(1, 0.35, 0.3)
	var armor: float = state.armor()
	hud.set_weapon(GameData.weapon_label(w) + dur + ("   armor %d" % int(armor) if armor > 0.0 else ""), color)


# ---------------------------------------------------------------- events

func _on_enemy_died(e) -> void:
	player.add_xp(e.xp_reward)
	_blood(e.global_position, e.def["size"])
	var is_boss: bool = e.behavior == "boss"
	var mf := float(player.stat("mf"))
	_spawn_loot(GameData.roll_loot(floor_num, rng, is_boss, mf), e.global_position)
	if e.champion != "":
		# champions: extra loot and a good chance of a jewel
		var extra := GameData.roll_loot(floor_num + 1, rng, false, mf + 50.0)
		extra.append_array(GameData.roll_loot(floor_num + 1, rng, false, mf + 50.0))
		if rng.randf() < 0.4:
			extra.append({"type": "jewel", "jewel": GameData.roll_jewel(floor_num + 1, rng)})
		_spawn_loot(extra, e.global_position)
		if e.champion == "ardente":
			_spawn_fire(e.global_position)
	_refresh_inventory()  # durability changes with every hit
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
	if floor_num != BOSS_FLOOR and not _secret_found and get_tree().get_nodes_in_group("enemies").is_empty():
		_secret_found = true
		var far_cells: Array = []
		for c in _cells:
			if FloorGenerator.cell_center(c).distance_to(player.global_position) > 8.0:
				far_cells.append(c)
		if far_cells.is_empty():
			far_cells = _cells
		var cell: Vector2i = far_cells[rng.randi() % far_cells.size()]
		_spawn_pickup("chest", {}, FloorGenerator.cell_center(cell))
		hud.set_key_text(("KEY found — go to the DOOR." if has_key else "Find the KEY, then the DOOR.") + "   Secret: chest revealed!")
		hud.toast("SECRET! The forest falls silent... a hidden chest appeared.", Color(1, 0.85, 0.3), 3.5)


func _on_pickup_collected(p) -> void:
	var pos: Vector3 = p.global_position + Vector3(0, 1.5, 0)
	match p.kind:
		"gold":
			var amount := int(p.data["amount"] * (1.0 + (player.stat("gold") + _floor_gold_bonus) / 100.0))
			state.gold += amount
			FX.floating_text(_level, pos, "+%d gold" % amount, Color(1, 0.85, 0.2), 40)
		"potion":
			if state.potions < GameState.MAX_POTIONS:
				state.potions += 1
				FX.floating_text(_level, pos, "+1 potion", Color(1, 0.4, 0.4), 40)
			else:
				state.gold += 10
				FX.floating_text(_level, pos, "potion belt full: +10 gold", Color(1, 0.85, 0.2), 36)
		"jewel":
			var kind: String = p.data.get("jewel", "lapis")
			state.add_jewel(kind)
			var j: Dictionary = GameData.JEWELS[kind]
			hud.toast("%s!  Take it to Raimundo, the blacksmith." % j["name"], j["color"])
		"item":
			_on_item_found(p.data["item"])
		"key":
			has_key = true
			_set_door_unlocked()
			hud.set_key_text("KEY found — go to the DOOR." + ("   Secret: chest revealed!" if _secret_found else "   Secret: ???"))
			hud.toast("You found the KEY!", Color(1, 0.9, 0.3))
		"chest":
			var drops: Array = []
			for i in 3:
				drops.append_array(GameData.roll_loot(floor_num + 1, rng))
			drops.append({"type": "jewel", "jewel": GameData.roll_jewel(floor_num + 1, rng)})
			_spawn_loot(drops, p.global_position)
	state.notify()


## Better items are equipped right away (the old one goes to the bag); others go to the bag.
## When the bag is full the item is sold on the spot.
func _on_item_found(w: Dictionary) -> void:
	var color: Color = GameData.RARITY_COLORS[w["rarity"]]
	var current: Dictionary = state.equipment.get(GameData.item_slot(w), {})
	if GameData.item_power(w) > GameData.item_power(current):
		var old: Dictionary = state.equip_item(w)
		if not old.is_empty() and (old["name"] != "Facão Enferrujado" or old["plus"] > 0):
			if not state.add_to_bag(old):
				state.gold += GameData.item_value(old)
		var lines := GameData.affix_lines(w)
		hud.toast("Equipped: %s%s" % [GameData.item_label(w), ("\n" + ", ".join(lines)) if not lines.is_empty() else ""], color, 3.0)
	elif state.add_to_bag(w):
		hud.toast("%s → bag (%d/%d)" % [w["name"], state.bag.size(), GameState.BAG_SIZE], color.darkened(0.2), 1.6)
	else:
		var value := GameData.item_value(w)
		state.gold += value
		hud.toast("Bag full! %s sold for %d gold" % [w["name"], value], color.darkened(0.2), 1.6)


func _on_player_died() -> void:
	var lost: int = state.death_penalty()
	state.save()
	hud.show_overlay("YOU DIED", "The tower claims another climber...\nYou dropped %d gold in the dark." % lost, "Wake up in the camp", Color(0.75, 0.05, 0.05))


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
	if _altar == null or not is_instance_valid(_altar) or _altar_used or player.dead:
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
				_spawn_pickup("jewel", {"jewel": GameData.roll_jewel(floor_num + 1, rng)}, _altar.global_position + Vector3(0, 0, 1.2))
				def = def.duplicate()
				def["msg"] = "Under the altar, a forgotten jewel glimmers."
			else:
				var pool: Array = FLOOR_SPAWNS[floor_num]
				for i in 3:
					var a := TAU * i / 3.0
					_spawn_enemy(pool[rng.randi() % pool.size()], player.global_position + Vector3(cos(a), 0, sin(a)) * 3.5)
				def = def.duplicate()
				def["msg"] = "Something was sleeping under the altar... AMBUSH!"
	hud.toast("%s: %s" % [def["name"], def["msg"]], def["color"].lightened(0.3), 4.0)
	_altar_rune_mat.emission_energy_multiplier = 0.0
	_altar_rune_mat.albedo_color = Color(0.1, 0.1, 0.1)
	var lbl: Label3D = _altar.get_node("Label")
	lbl.text = def["name"] + " (silent)"
	lbl.modulate = Color(0.5, 0.5, 0.5)
	state.notify()


# ---------------------------------------------------------------- burning ground

func _spawn_fire(pos: Vector3) -> void:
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
	_fires.append({"node": node, "pos": node.global_position, "time": 4.0})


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
		elif tick and not player.dead and _flat_dist(player.global_position, f["pos"]) < 2.0:
			player.take_damage(5.0 + 2.0 * floor_num)
