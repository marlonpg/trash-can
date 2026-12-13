extends Node3D
## Game manager for the prototype.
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
const CAM_PITCH := -62.0
const CAM_DIST := 19.0

var rng := RandomNumberGenerator.new()
var player: Player
var hud: Hud
var camera: Camera3D

var floor_num := 1
var gold := 0
var jewels := 0
var potions := 3
var has_key := false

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

	hud = Hud.new()
	add_child(hud)
	hud.touch.skill_pressed.connect(_use_skill)
	hud.touch.potion_pressed.connect(_use_potion)
	hud.overlay_button_pressed.connect(_on_overlay_button)

	player = Player.new()
	add_child(player)
	player.health_changed.connect(hud.set_hp)
	player.health_changed.connect(_on_hp_changed)
	player.xp_changed.connect(hud.set_xp)
	player.leveled_up.connect(func(lv): hud.toast("LEVEL UP!  Level %d" % lv, Color(0.8, 0.6, 1.0)))
	player.died.connect(_on_player_died)
	hud.set_hp(player.hp, player.max_hp)
	hud.set_xp(player.xp, player.xp_to_next, player.level)

	camera = Camera3D.new()
	camera.fov = 45.0
	camera.rotation = Vector3(deg_to_rad(CAM_PITCH), FX.CAM_YAW, 0)
	add_child(camera)
	camera.current = true

	_refresh_inventory()
	start_floor(1)


# ---------------------------------------------------------------- setup

func _setup_input() -> void:
	_add_action("move_left", [KEY_A, KEY_LEFT])
	_add_action("move_right", [KEY_D, KEY_RIGHT])
	_add_action("move_up", [KEY_W, KEY_UP])
	_add_action("move_down", [KEY_S, KEY_DOWN])
	_add_action("attack", [KEY_J, KEY_SPACE])
	_add_action("skill", [KEY_K])
	_add_action("potion", [KEY_Q, KEY_H])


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
	_env.fog_depth_begin = 21.0
	_env.fog_depth_end = 32.0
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

func start_floor(n: int) -> void:
	floor_num = n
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
		_spawn_enemy(pool[rng.randi() % pool.size()], FloorGenerator.cell_center(cell) + jitter)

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

func _spawn_enemy(type: String, pos: Vector3) -> void:
	var e := Enemy.new()
	e.setup(GameData.scaled_enemy(GameData.ENEMIES[type], floor_num))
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
	var kb := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var touch_vec: Vector2 = hud.touch.move_vector
	player.move_input = touch_vec if touch_vec.length() > 0.05 else kb
	if hud.touch.attack_held or Input.is_action_pressed("attack"):
		player.attack()
	if Input.is_action_just_pressed("skill"):
		_use_skill()
	if Input.is_action_just_pressed("potion"):
		_use_potion()
	hud.touch.skill_cooldown_ratio = player.skill_timer / Player.SKILL_COOLDOWN


func _process(delta: float) -> void:
	_locked_msg_cooldown = max(0.0, _locked_msg_cooldown - delta)
	_update_lightning(delta)
	# smooth camera follow
	var target := player.global_position + camera.global_transform.basis.z * CAM_DIST + Vector3(0, 1.0, 0)
	camera.global_position = camera.global_position.lerp(target, clamp(delta * 6.0, 0.0, 1.0))
	_check_door()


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
			hud.show_overlay("THE JUNGLE IS FREE", "Curupira has fallen. Floors 1-%d conquered!\n(End of the prototype — more floors coming)\nGold: %d    Lapis of Dawn: %d    Level: %d" % [BOSS_FLOOR, gold, jewels, player.level], "Climb again", Color(0.95, 0.75, 0.3))
		else:
			hud.toast("You climb the stairs...", Color(0.7, 0.85, 1))
			start_floor(floor_num + 1)
	elif _locked_msg_cooldown <= 0.0:
		_locked_msg_cooldown = 3.0
		hud.toast("The door is locked. Find the key!", Color(1, 0.5, 0.4))


func _use_skill() -> void:
	player.skill_spin()


func _use_potion() -> void:
	if potions <= 0:
		hud.toast("No potions!", Color(1, 0.5, 0.4), 1.2)
		return
	if player.dead or player.hp >= player.max_hp:
		return
	potions -= 1
	player.heal(player.max_hp * 0.45)
	_refresh_inventory()


func _refresh_inventory() -> void:
	hud.set_inventory(gold, jewels, potions)
	var w: Dictionary = player.weapon
	hud.set_weapon(GameData.weapon_label(w), GameData.RARITY_COLORS[w["rarity"]])


# ---------------------------------------------------------------- events

func _on_enemy_died(e) -> void:
	player.add_xp(e.xp_reward)
	_blood(e.global_position, e.def["size"])
	var is_boss: bool = e.behavior == "boss"
	_spawn_loot(GameData.roll_loot(floor_num, rng, is_boss), e.global_position)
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
			var amount: int = p.data["amount"]
			gold += amount
			FX.floating_text(_level, pos, "+%d gold" % amount, Color(1, 0.85, 0.2), 40)
		"potion":
			potions += 1
			FX.floating_text(_level, pos, "+1 potion", Color(1, 0.4, 0.4), 40)
		"jewel":
			jewels += 1
			hud.toast("Lapis of Dawn! (upgrade jewel — blacksmith coming soon)", Color(0.4, 0.6, 1.0))
		"weapon":
			_on_weapon_found(p.data["weapon"])
		"key":
			has_key = true
			_set_door_unlocked()
			hud.set_key_text("KEY found — go to the DOOR." + ("   Secret: chest revealed!" if _secret_found else "   Secret: ???"))
			hud.toast("You found the KEY!", Color(1, 0.9, 0.3))
		"chest":
			var drops: Array = []
			for i in 3:
				drops.append_array(GameData.roll_loot(floor_num + 1, rng))
			drops.append({"type": "jewel"})
			_spawn_loot(drops, p.global_position)
	_refresh_inventory()


func _on_weapon_found(w: Dictionary) -> void:
	var color: Color = GameData.RARITY_COLORS[w["rarity"]]
	if GameData.weapon_damage(w) > GameData.weapon_damage(player.weapon):
		player.weapon = w
		hud.toast("Equipped: %s" % GameData.weapon_label(w), color)
	else:
		var value := int(w["damage"] * 2.0)
		gold += value
		hud.toast("%s auto-sold for %d gold" % [w["name"], value], color.darkened(0.2), 1.6)


func _on_player_died() -> void:
	var lost := int(gold * 0.1)
	gold -= lost
	_refresh_inventory()
	hud.show_overlay("YOU DIED", "The tower claims another climber...\nLost %d gold." % lost, "Try again — Floor %d" % floor_num, Color(0.75, 0.05, 0.05))


func _on_overlay_button() -> void:
	hud.hide_overlay()
	player.revive()
	if floor_num >= BOSS_FLOOR and _door_open:
		start_floor(1)  # victory -> climb again
	else:
		start_floor(floor_num)
