extends CharacterBody3D
## Generic monster driven by a data dictionary (see game_data.gd).
## Behaviors: "melee", "pouncer" (dashes at you), "ranged" (keeps distance, throws),
## "scorpion" (elite: pincer combo up close, long telegraphed sting).
## Monsters with a "model" use a rigged .glb (art/scripts/creatures.py) with the actions
## Idle, Walk, Die and one per attack (ANIMS); the others use placeholder shapes.

const FX := preload("res://scripts/fx.gd")
const Projectile := preload("res://scripts/projectile.gd")
const GameData := preload("res://scripts/game_data.gd")
const Telegraph := preload("res://scripts/telegraph.gd")

## Every attack is telegraphed on the ground (see telegraph.gd), and the hit only lands
## inside the marked area, so players can dodge by stepping out of it.
## Wind-up times in seconds; a monster definition can override them ("windup": {...}).
const WINDUP := {"melee": 0.5, "pounce": 0.6, "shot": 0.5, "sting": 0.9}
const MELEE_ARC := 110.0
const POUNCE_TIME := 0.35
const POUNCE_SPEED := 3.2
## Scorpion sting: a long strip in front of it, hits hard.
const STING_LENGTH := 5.5
const STING_WIDTH := 1.5
const STING_COOLDOWN := 4.5
const STING_DAMAGE := 1.7
## Which model action plays for each attack kind.
const ANIMS := {"melee": "Attack", "pinch": "Pinch", "sting": "Sting"}
const MODELS_DIR := "res://assets/models/monsters/"
static var _model_cache := {}

signal died(enemy: Node)

var def: Dictionary
var display_name := ""
var level := 1
## normal | elite | boss
var rank := "normal"
var max_hp := 10.0
var hp := 10.0
var speed := 3.0
var dmg := 5.0
var attack_range := 1.5
var attack_cooldown := 1.0
var aggro_range := 10.0
var xp_reward := 5
var radius := 0.5
var behavior := "melee"
var dead := false
## Champion modifier id ("" = normal monster). See GameData.CHAMPIONS.
var champion := ""
## Damage taken multiplier (stone skin champions take half).
var armor := 1.0

var _aggro := false
var _attack_timer := 0.5
var _winding_up := false
var _dash_timer := 0.0
var _dash_cooldown := 2.0
var _dash_dir := Vector3.ZERO
## Direction locked when a wind-up starts: the attack goes there even if you move.
var _attack_dir := Vector3.FORWARD
var _stun := 0.0
var _visual: Node3D
var _body_mat: StandardMaterial3D
var _base_color: Color
var _hp_bar: MeshInstance3D
var _hp_bar_root: Node3D
## Rigged model (when the monster has one).
var _anim: AnimationPlayer
var _meshes: Array = []
var _glow_overlay: StandardMaterial3D
var _flash_overlay: StandardMaterial3D
var _anim_busy := 0.0
var _sting_cd := 2.0
var _attack_count := 0


## Must be called before adding the monster to the scene tree.
func setup(p_def: Dictionary, champion_mod := "") -> void:
	def = p_def.duplicate()
	champion = champion_mod
	if champion != "":
		def["hp"] = def["hp"] * 2.5
		def["xp"] = int(def["xp"] * 3)
		def["size"] = def["size"] * 1.15
		def["name"] = "%s %s" % [def["name"], GameData.CHAMPIONS[champion]["name"]]
		match champion:
			"veloz":
				def["speed"] = def["speed"] * 1.6
				def["attack_cooldown"] = def["attack_cooldown"] * 0.7
			"forte":
				def["damage"] = def["damage"] * 1.6
			"pedra":
				armor = 0.5
	display_name = def["name"]
	level = int(def.get("level", 1))
	rank = def.get("rank", "normal")
	max_hp = def["hp"]
	hp = max_hp
	speed = def["speed"]
	dmg = def["damage"]
	attack_range = def["attack_range"]
	attack_cooldown = def["attack_cooldown"]
	aggro_range = def["aggro_range"]
	xp_reward = def["xp"]
	behavior = def["behavior"]
	radius = 0.5 * def["size"]
	_base_color = def["color"]


func _ready() -> void:
	add_to_group("enemies")
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = FX.LAYER_ENEMY
	collision_mask = FX.LAYER_WORLD | FX.LAYER_PLAYER | FX.LAYER_ENEMY

	var size: float = def["size"]
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = radius
	cyl.height = 1.6 * size
	shape.shape = cyl
	shape.position.y = 0.8 * size
	add_child(shape)

	_visual = Node3D.new()
	add_child(_visual)
	_body_mat = FX.mat(_base_color)
	_build_visual(size)
	_build_hp_bar(size)
	if _anim:
		_anim.play("Idle")
		_anim.seek(randf() * _anim.current_animation_length)
	if champion != "":
		_build_champion_aura(size)


## Glowing ring on the ground + name label, so champions stand out in the dark.
func _build_champion_aura(size: float) -> void:
	var c: Color = GameData.CHAMPIONS[champion]["color"]
	var ring := FX.ground_circle(radius + 0.45, Color(c.r, c.g, c.b, 0.5))
	ring.material_override = FX.glow_mat(Color(c.r, c.g, c.b), 2.5)
	ring.material_override.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override.albedo_color.a = 0.45
	ring.position.y = 0.03
	add_child(ring)
	var l := Label3D.new()
	l.text = display_name
	l.font_size = 36
	l.outline_size = 8
	l.modulate = c.lightened(0.3)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.008
	l.position.y = 2.1 * size + 0.65
	add_child(l)
	_body_mat.emission_enabled = true
	_body_mat.emission = c
	_body_mat.emission_energy_multiplier = 0.25
	if _anim:
		_glow_overlay = StandardMaterial3D.new()
		_glow_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow_overlay.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glow_overlay.albedo_color = Color(c.r, c.g, c.b) * 0.15
		_set_overlay(_glow_overlay)


## Every hit on the player goes through here (thorns need to know who hit them).
func _deal_damage(p, amount: float) -> void:
	p.take_damage(amount, self)
	if champion == "vampirico" and not dead:
		hp = minf(max_hp, hp + amount * 0.5)
		_update_hp_bar()


static func model_scene(model: String) -> PackedScene:
	if not _model_cache.has(model):
		var path := MODELS_DIR + model + ".glb"
		_model_cache[model] = load(path) if ResourceLoader.exists(path) else null
	return _model_cache[model]


## Rigged model when there is one, otherwise placeholder shapes.
func _build_visual(size: float) -> void:
	var scene := model_scene(def.get("model", ""))
	if scene:
		var model: Node3D = scene.instantiate()
		model.scale = Vector3.ONE * size
		_visual.add_child(model)
		_anim = model.find_children("*", "AnimationPlayer", true, false)[0]
		for loop_name in ["Idle", "Walk"]:
			_anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
		_meshes = model.find_children("*", "MeshInstance3D", true, false)
		_flash_overlay = StandardMaterial3D.new()
		_flash_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flash_overlay.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flash_overlay.albedo_color = Color(0.8, 0.8, 0.8)
		return
	var eye_mat := FX.glow_mat(Color(1.0, 0.12, 0.04), 6.0)  # corrupted eyes, visible in the dark
	match behavior:
		"pouncer":  # jaguar: long low body
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.7, 0.6, 1.4) * size), _body_mat, Vector3(0, 0.5, 0) * size))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.5, 0.45, 0.45) * size), _body_mat, Vector3(0, 0.8, 0.8) * size))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.35, 0.08, 0.05) * size), eye_mat, Vector3(0, 0.9, 1.03) * size))
		"melee":  # boa: coiled stack + raised head
			for i in 3:
				var t := FX.mesh_instance(FX.sphere(0.55 - i * 0.12), _body_mat, Vector3(0, 0.3 + i * 0.4, 0) * size)
				t.scale = Vector3(1.3, 0.6, 1.3)
				_visual.add_child(t)
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.35, 0.25, 0.5) * size), _body_mat, Vector3(0, 1.5, 0.3) * size))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.3, 0.06, 0.05) * size), eye_mat, Vector3(0, 1.58, 0.56) * size))
		"ranged":  # howler monkey
			_visual.add_child(FX.mesh_instance(FX.capsule(0.35, 1.1), _body_mat, Vector3(0, 0.75, 0) * size))
			_visual.add_child(FX.mesh_instance(FX.sphere(0.32), _body_mat, Vector3(0, 1.55, 0) * size))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.3, 0.07, 0.05)), eye_mat, Vector3(0, 1.62 * size, 0.3)))
		_:
			_visual.add_child(FX.mesh_instance(FX.capsule(radius, 1.6 * size), _body_mat, Vector3(0, 0.8 * size, 0)))


func _set_overlay(m: Material) -> void:
	for mi in _meshes:
		mi.material_overlay = m


## Plays a one-shot model action stretched to `duration` seconds.
func _play_action(action: String, duration: float) -> void:
	if _anim == null or not _anim.has_animation(action):
		return
	var length: float = _anim.get_animation(action).length
	_anim.play(action, 0.08, length / maxf(duration, 0.05))
	_anim_busy = duration


## Walk/Idle follow the movement unless an attack is playing.
func _update_model_anim(delta: float) -> void:
	if _anim == null or dead:
		return
	_anim_busy = maxf(0.0, _anim_busy - delta)
	if _anim_busy > 0.0:
		return
	var moving := Vector2(velocity.x, velocity.z).length() > 0.3
	var want := "Walk" if moving else "Idle"
	if _anim.current_animation != want:
		_anim.play(want, 0.15)
	_anim.speed_scale = clampf(Vector2(velocity.x, velocity.z).length() / maxf(speed * 0.6, 0.1), 0.6, 2.0) if moving else 1.0


func _build_hp_bar(size: float) -> void:
	_hp_bar_root = Node3D.new()
	_hp_bar_root.position.y = def.get("height", 2.1) * size + 0.3
	_hp_bar_root.rotation.y = FX.CAM_YAW
	add_child(_hp_bar_root)
	var w := 1.2 * maxf(size, 0.8)
	_hp_bar_root.add_child(FX.mesh_instance(FX.box(Vector3(w + 0.06, 0.16, 0.02)), FX.mat(Color(0.05, 0.05, 0.05), true)))
	_hp_bar = FX.mesh_instance(FX.box(Vector3(w, 0.11, 0.03)), FX.mat(Color(0.85, 0.15, 0.15), true))
	_hp_bar_root.add_child(_hp_bar)
	_hp_bar_root.visible = false


func _player():
	return get_tree().get_first_node_in_group("player")


func _physics_process(delta: float) -> void:
	if dead:
		return
	_attack_timer = max(0.0, _attack_timer - delta)
	_dash_cooldown = max(0.0, _dash_cooldown - delta)
	if _stun > 0.0:
		_stun -= delta
		velocity = velocity.move_toward(Vector3.ZERO, 30.0 * delta)
		move_and_slide()
		return
	var p = _player()
	if p == null or p.dead:
		velocity = Vector3.ZERO
		_update_model_anim(delta)
		return
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0
	var dist := to_p.length()
	var dir := to_p.normalized() if dist > 0.01 else Vector3.FORWARD

	if not _aggro:
		if dist <= aggro_range:
			_aggro = true
		else:
			return
	elif dist > aggro_range * 2.0:
		_aggro = false
		velocity = Vector3.ZERO
		return

	_think(delta, p, dist, dir)
	move_and_slide()
	position.y = 0.0
	_update_model_anim(delta)


## Per-frame AI. Overridden by the boss.
func _think(delta: float, p, dist: float, dir: Vector3) -> void:
	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity = _dash_dir * speed * POUNCE_SPEED
		if dist <= attack_range + 0.3 and _attack_timer <= 0.0:
			_strike(p, dist)
		return
	if _winding_up:
		_face(_attack_dir)
		velocity = Vector3.ZERO
		return
	_face(dir)
	match behavior:
		"scorpion":
			_sting_cd = maxf(0.0, _sting_cd - delta)
			if _sting_cd <= 0.0 and dist < STING_LENGTH - 0.5 and _attack_timer <= 0.0:
				_sting_windup(p)
			elif dist > attack_range:
				velocity = dir * speed
			else:
				velocity = Vector3.ZERO
				if _attack_timer <= 0.0:
					_melee_windup(p, "pinch")
		"ranged":
			if dist > attack_range:
				velocity = dir * speed
			elif dist < attack_range * 0.5:
				velocity = -dir * speed * 0.8
			else:
				velocity = Vector3.ZERO
				if _attack_timer <= 0.0:
					_shoot(p)
		_:
			if behavior == "pouncer" and _dash_cooldown <= 0.0 and dist > 3.0 and dist < 7.5:
				_pounce_windup(p)
				return
			if dist > attack_range:
				velocity = dir * speed
			else:
				velocity = Vector3.ZERO
				if _attack_timer <= 0.0:
					_melee_windup(p)


func _face(dir: Vector3) -> void:
	_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(dir.x, dir.z), 0.25)


func windup_time(kind: String) -> float:
	var t: float = def.get("windup", {}).get(kind, WINDUP[kind])
	return t * (0.75 if champion == "veloz" else 1.0)


func _lock_direction(p) -> void:
	var to: Vector3 = p.global_position - global_position
	to.y = 0
	_attack_dir = to.normalized() if to.length() > 0.01 else Vector3.FORWARD


## Crouch, then snap back as the attack lands (models play their attack action instead).
func _windup_pose(t: float, kind := "melee") -> void:
	if _anim:
		_play_action(ANIMS.get(kind, "Attack"), t + 0.25)
		return
	var tw := create_tween()
	tw.tween_property(_visual, "scale", Vector3(1.15, 0.85, 1.15), maxf(t - 0.08, 0.05))
	tw.tween_property(_visual, "scale", Vector3.ONE, 0.08)


func melee_reach() -> float:
	return attack_range + 0.6


## Bite/swing/pinch: a cone in front of the monster.
func _melee_windup(p, anim_kind := "melee") -> void:
	_winding_up = true
	_attack_timer = attack_cooldown
	_lock_direction(p)
	var t := windup_time("melee")
	Telegraph.cone(get_parent(), global_position, _attack_dir, melee_reach(), MELEE_ARC, t)
	_windup_pose(t, anim_kind)
	get_tree().create_timer(t, false).timeout.connect(_finish_windup.bind(p))


func _finish_windup(p) -> void:
	_winding_up = false
	if dead or not is_instance_valid(p) or p.dead:
		return
	if Telegraph.in_cone(p.global_position, global_position, _attack_dir, melee_reach(), MELEE_ARC):
		_deal_damage(p, dmg)


## Scorpion sting: a long strip in front; it lands hard, so get out of the line.
func _sting_windup(p) -> void:
	_winding_up = true
	_sting_cd = STING_COOLDOWN
	_attack_timer = attack_cooldown
	_lock_direction(p)
	var t := windup_time("sting")
	Telegraph.line(get_parent(), global_position, _attack_dir, STING_LENGTH, STING_WIDTH, t)
	_windup_pose(t, "sting")
	get_tree().create_timer(t, false).timeout.connect(_finish_sting.bind(p))


func _finish_sting(p) -> void:
	_winding_up = false
	if dead or not is_instance_valid(p) or p.dead:
		return
	if Telegraph.in_line(p.global_position, global_position, _attack_dir, STING_LENGTH, STING_WIDTH):
		_deal_damage(p, dmg * STING_DAMAGE)


## Pounce: a strip shows the leap path, then the monster dashes along it.
func _pounce_windup(p) -> void:
	_winding_up = true
	_dash_cooldown = 3.5
	_lock_direction(p)
	var t := windup_time("pounce")
	var length := speed * POUNCE_SPEED * POUNCE_TIME + attack_range
	Telegraph.line(get_parent(), global_position, _attack_dir, length, radius * 2.0 + 0.6, t)
	_windup_pose(t)
	get_tree().create_timer(t, false).timeout.connect(_start_pounce)


func _start_pounce() -> void:
	_winding_up = false
	if dead:
		return
	_dash_dir = _attack_dir
	_dash_timer = POUNCE_TIME


func _strike(p, _dist: float) -> void:
	_attack_timer = attack_cooldown
	_dash_timer = 0.0
	_deal_damage(p, dmg)


## Throw: a thin strip shows where the projectile will fly; it flies there even if you move.
func _shoot(p) -> void:
	_attack_timer = attack_cooldown
	_winding_up = true
	_lock_direction(p)
	var t := windup_time("shot")
	var dist: float = global_position.distance_to(p.global_position)
	Telegraph.line(get_parent(), global_position, _attack_dir, dist + 3.0, 0.45, t)
	_windup_pose(t)
	get_tree().create_timer(t, false).timeout.connect(_fire)


func _fire() -> void:
	_winding_up = false
	if dead:
		return
	var proj := Projectile.new()
	proj.damage = dmg
	proj.level = level
	var from := global_position + Vector3(0, 1.2, 0)
	proj.velocity = (_attack_dir * 10.0 + Vector3(0, -0.2, 0)).normalized() * 11.0
	get_parent().add_child(proj)
	proj.global_position = from


func take_damage(amount: float, from_pos: Vector3, crit := false) -> void:
	if dead:
		return
	_aggro = true
	amount *= armor
	hp -= amount
	var txt := str(int(amount)) + ("!" if crit else "")
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.0, 0), txt, Color(1, 0.9, 0.3) if crit else Color.WHITE, 64 if crit else 48)
	_update_hp_bar()
	_flash()
	# small knockback
	var kb := global_position - from_pos
	kb.y = 0
	if kb.length() > 0.01 and behavior != "boss":
		velocity = kb.normalized() * 6.0
		_stun = 0.12
	if hp <= 0.0:
		_die()


func _update_hp_bar() -> void:
	_hp_bar_root.visible = true
	var ratio: float = clamp(hp / max_hp, 0.0, 1.0)
	_hp_bar.scale.x = max(ratio, 0.001)
	_hp_bar.position.x = -(1.0 - ratio) * 0.6 * maxf(float(def["size"]), 0.8)


func _flash() -> void:
	if _anim:
		_set_overlay(_flash_overlay)
		var t := create_tween()
		t.tween_interval(0.08)
		t.tween_callback(func(): _set_overlay(_glow_overlay))
		return
	_body_mat.albedo_color = Color.WHITE
	var tw := create_tween()
	tw.tween_interval(0.08)
	tw.tween_callback(func(): _body_mat.albedo_color = _base_color)


func _die() -> void:
	dead = true
	remove_from_group("enemies")
	collision_layer = 0
	collision_mask = 0
	_hp_bar_root.visible = false
	died.emit(self)
	if _anim:
		_set_overlay(null)
		_anim.speed_scale = 1.0
		_anim.play("Die", 0.1)
		var tw2 := create_tween()
		tw2.tween_interval(_anim.get_animation("Die").length + 1.2)
		tw2.tween_property(_visual, "position:y", -0.6, 0.8)
		tw2.tween_callback(queue_free)
		return
	var tw := create_tween()
	tw.tween_property(_visual, "scale", Vector3(1.3, 0.05, 1.3), 0.25)
	tw.tween_callback(queue_free)
