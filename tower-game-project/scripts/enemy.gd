extends CharacterBody3D
## Generic monster driven by a data dictionary (see game_data.gd).
## Behaviors: "melee", "pouncer" (leaps at you), "ranged" (keeps distance, throws),
## "scorpion" (pincers + long sting + defensive sting), "ambusher" (jararaca: hides, then a
## lightning strike, retreats and hides again), "eel" (poraquê: electric pulses that stun),
## "constrictor" (sucuri: bite that grabs and squeezes), "croc" (jacaré: bite in front, tail
## sweep behind, short charge), "stalker" (onça: circles you, leaps, claws and bites).
## Optional traits in the definition: camouflage (hidden until close), counter (bites back
## when hit), alarm (hitting one alerts its kind nearby), flying (crosses walls), leash
## (stays near home, e.g. in its water), on_hit (venom: poison / bleed / slow / stun).
## Monsters with a "model" use a rigged .glb (art/scripts/creatures.py) with the actions
## Idle, Walk, Die and one per attack (ANIMS); the others use placeholder shapes.

const FX := preload("res://scripts/fx.gd")
const Projectile := preload("res://scripts/projectile.gd")
const GameData := preload("res://scripts/game_data.gd")
const Telegraph := preload("res://scripts/telegraph.gd")
const Juice := preload("res://scripts/juice.gd")
const Forest := preload("res://scripts/forest.gd")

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
const ANIMS := {"melee": "Attack", "pinch": "Pinch", "sting": "Sting", "tail": "Tail", "dash": "Dash"}
const MODELS_DIR := "res://assets/models/monsters/"
static var _model_cache := {}

signal died(enemy: Node)
signal health_changed(hp: float, max_hp: float)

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
## Can it see the hero? (re-checked a few times a second; the forest blocks sight)
var _sees := true
var _sight_t := 0.0
var _lost_t := 0.0
## How long it keeps hunting after losing sight of you.
const GIVE_UP := 8.0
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
## Leash: never strays further than this from home (0 = free). Water animals stay in their pool.
var home := Vector3.ZERO
var leash := 0.0
var flying := false
## Camouflaged and still (jararaca, coral): invisible until you come close.
var hidden := false
var _rustle: MeshInstance3D
var _counter_cd := 0.0
var _special_cd := 2.5
var _retreat := 0.0
var _stalk := 0.0
var _enraged := false
## Constrictor: the hero it is squeezing (null = none).
var _grabbed = null
var _grab_time := 0.0
var _grab_tick := 0.0
var _grab_taken := 0.0
## Attack being wound up by _attack() (see there).
var _pending: Dictionary = {}
## Online, on a floor the server runs (server/.../Monster.java): no AI here, the monster only
## shows what the server says (net_update / net_telegraph / net_hit / net_die).
var net_id := -1
## XP the server gave for it (read by main.gd when it dies).
var net_xp := 0
var _net_pos := Vector3.ZERO
var _net_face := Vector3.ZERO
var _net_cull_t := 0.0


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
	leash = def.get("leash", 0.0)
	flying = def.get("flying", false)


func _ready() -> void:
	add_to_group("enemies")
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = FX.LAYER_ENEMY
	collision_mask = FX.LAYER_WORLD | FX.LAYER_PLAYER | FX.LAYER_ENEMY
	if flying:  # flies over the maze walls and through the swarm
		collision_mask = FX.LAYER_PLAYER
	if home == Vector3.ZERO:
		home = global_position

	var size: float = def["size"]
	var shape := CollisionShape3D.new()
	# capsule, not cylinder: with Jolt it halves the cost of move_and_slide, which is most of
	# what a monster costs per frame (tests/stress_test.gd)
	var cap := CapsuleShape3D.new()
	cap.radius = radius
	cap.height = maxf(1.6 * size, radius * 2.0)
	shape.shape = cap
	shape.position.y = 0.8 * size
	add_child(shape)

	_visual = Node3D.new()
	add_child(_visual)
	_body_mat = FX.mat(_base_color)
	_build_visual(size)
	_build_hp_bar(size)
	if rank == "normal" and champion == "":
		# the common crowd casts no shadow (it doubled their triangles: torch + moon passes);
		# champions, elites and bosses keep theirs
		for g in find_children("*", "GeometryInstance3D", true, false):
			g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for g in _hp_bar_root.find_children("*", "GeometryInstance3D", true, false):
		g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # nobody's HP bar casts one
	if _anim:
		_anim.play("Idle")
		_anim.seek(randf() * _anim.current_animation_length)
	if champion != "":
		_build_champion_aura(size)
	if flying:
		_visual.position.y = 0.9
	if def.get("camouflage", false):
		_rustle = FX.ground_circle(radius + 0.3, Color(0.5, 0.45, 0.3, 0.12))
		_rustle.position.y = 0.03
		add_child(_rustle)
		set_hidden(true)


## Camouflage: invisible (only a faint rustle of leaves shows) until revealed.
func set_hidden(on: bool) -> void:
	hidden = on
	_visual.visible = not on
	if _rustle:
		_rustle.visible = on
	if on:
		_hp_bar_root.visible = false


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
## effects: {"poison": {"dps": x damage, "time": s, "stack": bool}, "bleed": {...},
##           "slow": {"mult": speed x, "time": s}, "stun": {"time": s}}
func _deal_damage(p, amount: float, effects: Dictionary = {}) -> void:
	p.take_damage(amount, self)
	if not p.dead:
		for id in effects:
			var e: Dictionary = effects[id]
			match id:
				"poison", "bleed":
					p.apply_effect(id, e["time"], dmg * e["dps"], self, e.get("stack", false))
				"slow":
					p.apply_effect(id, e["time"], e["mult"], self)
				"stun":
					p.apply_effect(id, e["time"], 0.0, self)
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
	if def.has("shape"):
		_placeholder(def["shape"], size, eye_mat)
		return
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


## Simple shapes, used when an animal's Blender model is missing ("shape" in its definition).
func _placeholder(shape: String, size: float, eye_mat: Material) -> void:
	var v := _visual
	var dark := FX.mat(_base_color.darkened(0.5))
	match shape:
		"spider":  # aranha-armadeira: body + abdomen + 8 legs, front pair raised
			v.add_child(FX.mesh_instance(FX.sphere(0.22 * size), _body_mat, Vector3(0, 0.35, 0.12) * size))
			var ab := FX.mesh_instance(FX.sphere(0.3 * size), _body_mat, Vector3(0, 0.38, -0.32) * size)
			ab.scale = Vector3(1, 0.85, 1.25)
			v.add_child(ab)
			for i in 4:
				for side in [-1, 1]:
					var leg := FX.mesh_instance(FX.box(Vector3(0.05, 0.05, 0.75) * size), dark)
					var a := deg_to_rad(-50 + i * 33)
					leg.position = Vector3(side * 0.35 * cos(a), 0.32 + (0.25 if i == 0 else 0.0), 0.12 + 0.35 * sin(-a)) * size
					leg.rotation = Vector3(-0.5 if i == 0 else 0.25, side * (PI / 2 - a), 0)
					v.add_child(leg)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.2, 0.05, 0.04) * size), eye_mat, Vector3(0, 0.45, 0.32) * size))
		"snake":  # serpent: body segments + head (coral: red/black/yellow bands)
			var bands: Array = def.get("bands", [])
			var n := 9
			for i in n:
				var m: Material = _body_mat if bands.is_empty() else FX.mat(bands[i % bands.size()])
				var r := (0.16 - i * 0.008) * size
				var seg := FX.mesh_instance(FX.sphere(r), m, Vector3(sin(i * 0.9) * 0.25, r * 0.9, -i * 0.26) * size)
				v.add_child(seg)
			var head := FX.mesh_instance(FX.box(Vector3(0.26, 0.14, 0.34) * size), _body_mat, Vector3(0, 0.16, 0.3) * size)
			v.add_child(head)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.22, 0.04, 0.04) * size), eye_mat, Vector3(0, 0.22, 0.42) * size))
		"fish":  # piranha: deep body, red belly, tail fin
			var body := FX.mesh_instance(FX.sphere(0.3 * size), _body_mat, Vector3(0, 0.35, 0) * size)
			body.scale = Vector3(0.45, 0.9, 1.0)
			v.add_child(body)
			var belly := FX.mesh_instance(FX.sphere(0.24 * size), FX.mat(Color(0.75, 0.12, 0.05)), Vector3(0, 0.25, 0.04) * size)
			belly.scale = Vector3(0.42, 0.6, 0.8)
			v.add_child(belly)
			var tail := FX.mesh_instance(FX.box(Vector3(0.04, 0.32, 0.2) * size), dark, Vector3(0, 0.35, -0.36) * size)
			tail.rotation.x = 0.0
			v.add_child(tail)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.16, 0.04, 0.04) * size), eye_mat, Vector3(0, 0.42, 0.24) * size))
		"eel":  # poraquê: long dark body with a faint electric glow
			var glow := FX.glow_mat(Color(0.3, 0.7, 1.0), 0.6)
			for i in 10:
				var seg := FX.mesh_instance(FX.sphere(0.16 * size), _body_mat if i % 3 else glow, Vector3(sin(i * 0.7) * 0.2, 0.2, 0.6 - i * 0.22) * size)
				seg.scale = Vector3(1, 0.8, 1.4)
				v.add_child(seg)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.16, 0.04, 0.04) * size), eye_mat, Vector3(0, 0.26, 0.78) * size))
		"bee":  # abelha: striped body + wings
			for i in 3:
				var seg := FX.mesh_instance(FX.sphere(0.16 * size), _body_mat if i % 2 == 0 else FX.mat(Color(0.05, 0.04, 0.02)), Vector3(0, 0, 0.12 - i * 0.14) * size)
				seg.scale = Vector3(0.9, 0.9, 1.1)
				v.add_child(seg)
			var wing_mat := FX.mat(Color(0.8, 0.85, 0.9, 0.35), true)
			for side in [-1, 1]:
				var w := FX.mesh_instance(FX.box(Vector3(0.36, 0.02, 0.18) * size), wing_mat, Vector3(side * 0.2, 0.14, 0.02) * size)
				w.rotation.z = side * 0.4
				v.add_child(w)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.12, 0.03, 0.03) * size), eye_mat, Vector3(0, 0.05, 0.22) * size))
		"croc":  # jacaré-açu: long armored body, snout, heavy tail, 4 legs
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.7, 0.35, 1.4) * size), _body_mat, Vector3(0, 0.3, 0) * size))
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.42, 0.22, 0.8) * size), _body_mat, Vector3(0, 0.28, 1.05) * size))
			for i in 4:
				var t := FX.mesh_instance(FX.box(Vector3(0.5 - i * 0.1, 0.25 - i * 0.04, 0.45) * size), _body_mat, Vector3(0, 0.25, -0.9 - i * 0.42) * size)
				v.add_child(t)
			for x in [-0.42, 0.42]:
				for z in [0.45, -0.45]:
					v.add_child(FX.mesh_instance(FX.box(Vector3(0.18, 0.25, 0.22) * size), dark, Vector3(x, 0.12, z) * size))
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 0.05, 0.05) * size), eye_mat, Vector3(0, 0.45, 0.72) * size))
		"cat":  # onça-pintada: long body, rosettes, tail
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.6, 0.55, 1.4) * size), _body_mat, Vector3(0, 0.6, 0) * size))
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.48, 0.42, 0.45) * size), _body_mat, Vector3(0, 0.85, 0.85) * size))
			var spot := FX.mat(Color(0.05, 0.035, 0.02))
			for i in 8:
				v.add_child(FX.mesh_instance(FX.box(Vector3(0.14, 0.04, 0.14) * size), spot, Vector3((i % 2 - 0.5) * 0.3, 0.88, -0.55 + i * 0.15) * size))
			for x in [-0.22, 0.22]:
				for z in [0.5, -0.5]:
					v.add_child(FX.mesh_instance(FX.box(Vector3(0.16, 0.4, 0.16) * size), _body_mat, Vector3(x, 0.2, z) * size))
			var tail := FX.mesh_instance(FX.box(Vector3(0.1, 0.1, 0.8) * size), _body_mat, Vector3(0, 0.75, -1.05) * size)
			tail.rotation.x = 0.4
			v.add_child(tail)
			v.add_child(FX.mesh_instance(FX.box(Vector3(0.36, 0.06, 0.05) * size), FX.glow_mat(Color(1.0, 0.8, 0.2), 6.0), Vector3(0, 0.95, 1.08) * size))
		_:
			v.add_child(FX.mesh_instance(FX.capsule(radius, 1.6 * size), _body_mat, Vector3(0, 0.8 * size, 0)))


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


## Beyond this distance from the hero (in the black fog, off screen) idle monsters freeze their animation.
const ANIM_CULL := 30.0


func _physics_process(delta: float) -> void:
	if dead:
		return
	if net_id >= 0:
		_net_step(delta)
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
	_sight_t -= delta
	if _sight_t <= 0.0:
		_sight_t = randf_range(0.2, 0.3)
		# no raycast for idle monsters far out of reach (most of the floor, most of the time)
		_sees = dist < 1.0 or ((_aggro or dist <= aggro_range * 1.5) and FX.los(self, global_position, p.global_position))
		# out in the fog nobody sees them: stop animating the skeleton (a big cost on phones)
		if _anim:
			_anim.active = _aggro or dist < ANIM_CULL

	_counter_cd = maxf(0.0, _counter_cd - delta)
	if _grabbed != null:
		_squeeze(delta, p)
		_update_model_anim(delta)
		return
	if hidden:
		# camouflaged: perfectly still until you step too close
		velocity = Vector3.ZERO
		if dist <= def.get("reveal", 4.0) and _sees:
			_reveal(p)
		return
	if not _aggro:
		# only what it can SEE: not the hero walking down the next lane behind the thicket
		if dist <= aggro_range and _sees:
			_aggro = true
		else:
			return
	elif dist > aggro_range * 2.0:
		_aggro = false
		velocity = Vector3.ZERO
		return
	if _sees:
		_lost_t = 0.0
	else:
		_lost_t += delta
		if _lost_t > GIVE_UP:
			_aggro = false
			velocity = Vector3.ZERO
			_update_model_anim(delta)
			return
		# hunting: go around the thicket instead of pushing into it, and no attacks through it
		var f = Forest.current
		if f != null and not flying:
			var fd: Vector3 = f.flow_dir(global_position)
			dir = fd  # ZERO = no known way round: wait instead of pushing into the thicket
			dist = maxf(dist, f.flow_meters(global_position))
		dist = maxf(dist, attack_range + 3.0)

	_think(delta, p, dist, dir)
	move_and_slide()
	position.y = 0.0
	if leash > 0.0:  # water animals never leave their pool
		var off := global_position - home
		off.y = 0.0
		if off.length() > leash:
			global_position = home + off.limit_length(leash)
	_update_model_anim(delta)


# ------------------------------------------------------------------ online (server-run floors)

## Where the server says it is (sent ~20 times a second while it moves).
func net_update(pos: Vector3, face: Vector3) -> void:
	_net_pos = pos
	if face.length_squared() > 0.01:
		_net_face = face


## Glides toward the server's position (the server is ahead by a tick or two: smooth, no snap).
func _net_step(delta: float) -> void:
	if _net_pos == Vector3.ZERO:
		_net_pos = global_position
	var to := _net_pos - global_position
	to.y = 0.0
	if to.length() > 4.0:
		global_position = Vector3(_net_pos.x, 0, _net_pos.z)
		velocity = Vector3.ZERO
	else:
		var step := to * minf(1.0, delta * 12.0)
		global_position += step
		velocity = step / maxf(delta, 0.001)
	if _winding_up:
		_face(_attack_dir)
	elif _net_face != Vector3.ZERO:
		_face(_net_face)
	_net_cull_t -= delta
	if _net_cull_t <= 0.0 and _anim:
		_net_cull_t = 0.3
		var p = _player()
		_anim.active = p == null or global_position.distance_to(p.global_position) < ANIM_CULL
	_update_model_anim(delta)


## The server started an attack: its marker on the ground and the wind-up pose.
func net_telegraph(shape: String, reach: float, width: float, dir: Vector3, t: float, anim: String) -> void:
	if hidden:
		set_hidden(false)
	_attack_dir = dir
	_winding_up = true
	_aggro = true
	if shape == "line":
		Telegraph.line(get_parent(), global_position, dir, reach, width, t)
	elif shape == "circle":
		Telegraph.circle(get_parent(), global_position, reach, t)
	else:
		Telegraph.cone(get_parent(), global_position, dir, reach, width, t)
	_windup_pose(t, anim)
	get_tree().create_timer(t, false).timeout.connect(func(): _winding_up = false)


## The server says it was hit: the numbers, the blood, the flash (no knockback: the server moves it).
func net_hit(amount: float, crit: bool, new_hp: float) -> void:
	if dead:
		return
	if hidden:
		set_hidden(false)
	_aggro = true
	hp = new_hp
	health_changed.emit(maxf(hp, 0.0), max_hp)
	var txt := str(int(amount)) + ("!" if crit else "")
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.0, 0), txt, Color(1, 0.85, 0.25) if crit else Color.WHITE, 72 if crit else 48, crit)
	_update_hp_bar()
	_flash()
	_impact(amount, crit)


## A show the server asked for: coming out of hiding, hiding again, a roar, an electric discharge...
func net_fx(what: String) -> void:
	if dead:
		return
	match what:
		"reveal":
			if hidden:
				set_hidden(false)
				FX.floating_text(get_parent(), global_position + Vector3(0, 1.6, 0), "!", Color(1, 0.4, 0.2), 72, true)
				Juice.sfx("warn", global_position, 2.0)
				Juice.burst(get_parent(), global_position + Vector3(0, 0.3, 0), Color(0.35, 0.25, 0.1), 16, 3.5, 0.5)
			_aggro = true
		"hide":
			set_hidden(true)
		"roar":
			_enraged = true
			FX.floating_text(get_parent(), global_position + Vector3(0, 2.4, 0), "ROAR!", Color(1, 0.6, 0.2), 72, true)
			Juice.sfx("roar", global_position, 4.0, 0.0)
			Juice.shake(0.5)
			Juice.ring(get_parent(), global_position, Color(1, 0.55, 0.2), 6.0, 0.5)
		"zap":
			Juice.sfx("zap", global_position, 2.0)
			Juice.ring(get_parent(), global_position, Color(0.6, 0.85, 1.0), 3.4, 0.3)
			Juice.burst(get_parent(), global_position + Vector3(0, 0.4, 0), Color(0.6, 0.9, 1.0), 24, 6.0, 0.4, true)
			Juice.shake(0.3)
		"pulse":
			FX.floating_text(get_parent(), global_position + Vector3(0, 1.4, 0), "zzt", Color(0.5, 0.8, 1.0), 40)
			Juice.sfx("zap", global_position, -6.0)
			Juice.ring(get_parent(), global_position, Color(0.5, 0.8, 1.0), 3.2, 0.25)
		"free":
			FX.floating_text(get_parent(), global_position + Vector3(0, 2.4, 0), "Broke free!", Color(0.6, 1, 0.6), 48)


func net_die(xp: int) -> void:
	if dead:
		return
	net_xp = xp
	hp = 0.0
	_die()


## Comes out of hiding; ambushers strike at once.
func _reveal(p) -> void:
	set_hidden(false)
	_aggro = true
	FX.floating_text(get_parent(), global_position + Vector3(0, 1.6, 0), "!", Color(1, 0.4, 0.2), 72, true)
	Juice.sfx("warn", global_position, 2.0)
	Juice.burst(get_parent(), global_position + Vector3(0, 0.3, 0), Color(0.35, 0.25, 0.1), 16, 3.5, 0.5)
	if behavior == "ambusher":
		_bote(p, 0.45)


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
	_special_cd = maxf(0.0, _special_cd - delta)
	match behavior:
		"ambusher":
			_think_ambusher(delta, p, dist, dir)
		"eel":
			if dist > 2.6:
				velocity = dir * speed
			else:
				velocity = Vector3.ZERO
			if dist <= 3.4 and _attack_timer <= 0.0:
				_discharge(p)
		"constrictor":
			if _special_cd <= 0.0 and dist > 3.0 and dist < 7.0:
				_special_cd = 6.0
				_attack(p, {"kind": "line", "reach": 7.0, "width": 1.6, "windup": 0.8, "mult": 1.0, "grab": true, "dash": true})
			elif dist > attack_range:
				velocity = dir * speed
			else:
				velocity = Vector3.ZERO
				if _attack_timer <= 0.0:
					_attack(p, {"kind": "cone", "reach": melee_reach(), "arc": 80.0, "windup": 0.7, "mult": 1.0, "grab": true})
		"croc":
			_think_croc(delta, p, dist, dir)
		"stalker":
			_think_stalker(delta, p, dist, dir)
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
			var pr: Array = def.get("pounce_range", [3.0, 7.5])
			if behavior == "pouncer" and _dash_cooldown <= 0.0 and dist > pr[0] and dist < pr[1]:
				_pounce_windup(p)
				return
			if dist > attack_range:
				velocity = dir * speed
			else:
				velocity = Vector3.ZERO
				if _attack_timer <= 0.0:
					_melee_windup(p)


func _face(dir: Vector3) -> void:
	if dir.length_squared() < 0.01:
		return
	_visual.rotation.y = lerp_angle(_visual.rotation.y, atan2(dir.x, dir.z), def.get("turn", 0.25))


func facing() -> Vector3:
	return Vector3(sin(_visual.rotation.y), 0, cos(_visual.rotation.y))


# ------------------------------------------------------------------ generic telegraphed attack

## Winds up one attack described by `spec`, draws its marker, and resolves it when the wind-up ends:
##   kind: "cone" | "line" | "circle" (around the monster) | "tail" (cone behind it)
##   reach, arc (cone), width (line), windup, mult (x damage), effects (on hit, see _deal_damage),
##   grab (constrictor: holds the hero), dash (lunges along the line), anim (model action)
func _attack(p, spec: Dictionary) -> void:
	_winding_up = true
	_attack_timer = attack_cooldown
	_lock_direction(p)
	if spec["kind"] == "tail":
		_attack_dir = -facing()
	var t: float = spec["windup"] * (0.75 if champion == "veloz" or _enraged else 1.0)
	match spec["kind"]:
		"cone", "tail":
			Telegraph.cone(get_parent(), global_position, _attack_dir, spec["reach"], spec.get("arc", MELEE_ARC), t)
		"line":
			Telegraph.line(get_parent(), global_position, _attack_dir, spec["reach"], spec.get("width", 1.2), t)
		"circle":
			Telegraph.circle(get_parent(), global_position, spec["reach"], t)
	_windup_pose(t, spec.get("anim", "melee"))
	_pending = spec
	get_tree().create_timer(t, false).timeout.connect(_resolve_attack.bind(p, spec))


func _resolve_attack(p, spec: Dictionary) -> void:
	_winding_up = false
	_pending = {}
	if dead:
		return
	if spec.get("dash", false):
		_dash_dir = _attack_dir
		_dash_timer = minf(0.3, spec["reach"] / (speed * POUNCE_SPEED))
	if not is_instance_valid(p) or p.dead:
		return
	var hit := false
	if not flying and not FX.los(self, global_position, p.global_position):
		return  # the thicket took the blow
	match spec["kind"]:
		"cone", "tail":
			hit = Telegraph.in_cone(p.global_position, global_position, _attack_dir, spec["reach"], spec.get("arc", MELEE_ARC))
		"line":
			hit = Telegraph.in_line(p.global_position, global_position, _attack_dir, spec["reach"], spec.get("width", 1.2))
		"circle":
			var flat: Vector3 = p.global_position - global_position
			flat.y = 0.0
			hit = flat.length() <= spec["reach"] + 0.3
	if not hit:
		return
	_deal_damage(p, dmg * spec.get("mult", 1.0), spec.get("effects", def.get("on_hit", {})))
	if spec.get("grab", false) and not p.dead:
		_start_grab(p)
	if spec.has("then"):
		spec["then"].call()


# ------------------------------------------------------------------ animal behaviors

## Jararaca: from hiding, a lightning strike along a line; then it backs off and hides again.
func _think_ambusher(delta: float, p, dist: float, dir: Vector3) -> void:
	if _retreat > 0.0:
		_retreat -= delta
		velocity = -dir * speed
		if _retreat <= 0.0:
			set_hidden(true)
		return
	if _special_cd <= 0.0 and dist < 6.0:
		_bote(p, 0.6 if not _enraged else 0.45)
	elif dist > attack_range:
		velocity = dir * speed
	else:
		velocity = Vector3.ZERO
		if _attack_timer <= 0.0:
			_attack(p, {"kind": "cone", "reach": melee_reach(), "arc": 70.0, "windup": 0.5, "mult": 1.0})


## Bote: fast venomous strike along a line, then retreat into the leaves.
func _bote(p, windup: float) -> void:
	_special_cd = 5.0
	_attack(p, {"kind": "line", "reach": 6.0, "width": 1.3, "windup": windup, "mult": 1.5, "dash": true,
		"then": func(): _retreat = 1.4 if hp > max_hp * 0.25 else 0.0})
	get_tree().create_timer(windup + 0.35, false).timeout.connect(func():
		if not dead and _retreat <= 0.0 and hp > max_hp * 0.25:
			_retreat = 1.4)


## Poraquê: a strong discharge around it (stuns), followed by two weaker pulses.
func _discharge(p) -> void:
	_attack(p, {"kind": "circle", "reach": 3.2, "windup": 0.8, "mult": 1.0, "effects": {"stun": {"time": 0.9}}, "anim": "melee",
		"then": func(): Juice.shake(0.3)})
	get_tree().create_timer(0.8, false).timeout.connect(func():
		if not dead:
			Juice.sfx("zap", global_position, 2.0)
			Juice.ring(get_parent(), global_position, Color(0.6, 0.85, 1.0), 3.4, 0.3)
			Juice.burst(get_parent(), global_position + Vector3(0, 0.4, 0), Color(0.6, 0.9, 1.0), 24, 6.0, 0.4, true))
	for k in 2:
		get_tree().create_timer(1.0 + 0.45 * k, false).timeout.connect(func():
			if dead or not is_instance_valid(p):
				return
			var flat: Vector3 = p.global_position - global_position
			flat.y = 0.0
			FX.floating_text(get_parent(), global_position + Vector3(0, 1.4, 0), "zzt", Color(0.5, 0.8, 1.0), 40)
			Juice.sfx("zap", global_position, -6.0)
			Juice.ring(get_parent(), global_position, Color(0.5, 0.8, 1.0), 3.2, 0.25)
			if flat.length() <= 3.2:
				_deal_damage(p, dmg * 0.35, {}))


## Jacaré: heavy bite in front, tail sweep if you get behind or beside it, short charges.
func _think_croc(_delta: float, p, dist: float, dir: Vector3) -> void:
	var behind := facing().dot(dir) < -0.1
	if behind and dist < 3.4 and _attack_timer <= 0.0:
		velocity = Vector3.ZERO
		_attack(p, {"kind": "tail", "reach": 3.4, "arc": 150.0, "windup": 0.55, "mult": 1.1, "anim": "tail"})
	elif _dash_cooldown <= 0.0 and dist > 3.5 and dist < 8.0:
		_pounce_windup(p)
	elif dist > attack_range:
		velocity = dir * speed
	else:
		velocity = Vector3.ZERO
		if _attack_timer <= 0.0:
			_attack(p, {"kind": "cone", "reach": melee_reach() + 0.4, "arc": 70.0, "windup": 0.65, "mult": 1.4})


## Onça: circles you in the dark, then leaps; up close, claw swipes and a crushing bite.
func _think_stalker(delta: float, p, dist: float, dir: Vector3) -> void:
	if not _enraged and hp < max_hp * 0.5:
		_enraged = true
		speed *= 1.25
		FX.floating_text(get_parent(), global_position + Vector3(0, 2.4, 0), "ROAR!", Color(1, 0.6, 0.2), 72, true)
		Juice.sfx("roar", global_position, 4.0, 0.0)
		Juice.shake(0.5)
		Juice.ring(get_parent(), global_position, Color(1, 0.55, 0.2), 6.0, 0.5)
	if dist > 3.5 and dist < 9.0 and _dash_cooldown <= 0.0:
		if _stalk <= 0.0:
			_stalk = 2.2 if not _enraged else 1.2
		_stalk -= delta
		var side := Vector3(-dir.z, 0, dir.x)
		velocity = (side * 0.9 + dir * 0.15).normalized() * speed * 0.7
		if _stalk <= 0.0:
			_pounce_windup(p)
			if _enraged:
				_dash_cooldown = 1.6
		return
	if dist > attack_range:
		velocity = dir * speed
	else:
		velocity = Vector3.ZERO
		if _attack_timer <= 0.0:
			_attack_count += 1
			if _attack_count % 3 == 0:
				_attack(p, {"kind": "cone", "reach": melee_reach(), "arc": 60.0, "windup": 0.7, "mult": 1.6})
			else:
				_attack(p, {"kind": "cone", "reach": melee_reach(), "arc": 140.0, "windup": 0.45, "mult": 0.8})


## Sucuri: holds the hero still and squeezes. Hitting her hard enough breaks the hold.
func _start_grab(p) -> void:
	_grabbed = p
	_grab_time = 3.5
	_grab_tick = 0.5
	_grab_taken = 0.0
	p.apply_effect("grab", _grab_time, 0.0, self)
	FX.floating_text(get_parent(), p.global_position + Vector3(0, 2.6, 0), "CONSTRICTED! Attack to break free", Color(1, 0.6, 0.3), 44, true)
	Juice.shake(0.4)


func _squeeze(delta: float, p) -> void:
	velocity = Vector3.ZERO
	_grab_time -= delta
	_grab_tick -= delta
	if p == null or p.dead or _grab_time <= 0.0 or not is_instance_valid(_grabbed):
		release()
		return
	if _grab_tick <= 0.0:
		_grab_tick = 0.5
		_deal_damage(p, dmg * 0.3, {})


func release() -> void:
	if _grabbed != null and is_instance_valid(_grabbed):
		_grabbed.clear_effect("grab")
	_grabbed = null
	_attack_timer = attack_cooldown * 1.5


func windup_time(kind: String) -> float:
	var t: float = def.get("windup", {}).get(kind, WINDUP[kind])
	return t * (0.75 if champion == "veloz" else 1.0)


func _lock_direction(p) -> void:
	var to: Vector3 = p.global_position - global_position
	to.y = 0
	_attack_dir = to.normalized() if to.length() > 0.01 else Vector3.FORWARD


## Crouch, then snap back as the attack lands (models play their attack action instead).
func _windup_pose(t: float, kind := "melee") -> void:
	if rank != "normal":  # big monsters growl before a heavy attack
		Juice.sfx("warn", global_position, -4.0)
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
		_deal_damage(p, dmg, def.get("on_hit", {}))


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
		_deal_damage(p, dmg * STING_DAMAGE, def.get("sting_effects", {}))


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
	_deal_damage(p, dmg, def.get("on_hit", {}))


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
	if hidden:
		set_hidden(false)
	if not _aggro and def.get("alarm", false):
		_alarm()
	_aggro = true
	amount *= armor
	hp -= amount
	health_changed.emit(maxf(hp, 0.0), max_hp)
	if _grabbed != null:
		_grab_taken += amount
		if _grab_taken >= max_hp * 0.06:
			FX.floating_text(get_parent(), global_position + Vector3(0, 2.4, 0), "Broke free!", Color(0.6, 1, 0.6), 48)
			release()
	if def.get("counter", false) and _counter_cd <= 0.0 and not _winding_up and hp > 0.0:
		var pl = _player()
		if pl != null and not pl.dead and global_position.distance_to(pl.global_position) <= melee_reach() + 0.5:
			_counter_cd = 2.5
			_attack(pl, {"kind": "cone", "reach": melee_reach(), "arc": 90.0, "windup": 0.3, "mult": 0.8, "anim": "sting" if behavior == "scorpion" else "melee",
				"effects": def.get("sting_effects", def.get("on_hit", {}))})
	var txt := str(int(amount)) + ("!" if crit else "")
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.0, 0), txt, Color(1, 0.85, 0.25) if crit else Color.WHITE, 72 if crit else 48, crit)
	_update_hp_bar()
	_flash()
	_impact(amount, crit)
	# small knockback
	var kb := global_position - from_pos
	kb.y = 0
	if kb.length() > 0.01 and rank == "normal" and _grabbed == null:
		velocity = kb.normalized() * 6.0
		_stun = 0.12
	if hp <= 0.0:
		_die()


## Alarm pheromones: hitting one alerts every one of its kind nearby.
func _alarm() -> void:
	for e in get_tree().get_nodes_in_group("enemies"):
		if e != self and e.def.get("type", "") == def.get("type", "") and e.global_position.distance_to(global_position) < 12.0 \
				and (e.global_position.distance_to(global_position) < 4.0 or FX.los(self, global_position, e.global_position)):
			e._aggro = true
			if e.hidden:
				e.set_hidden(false)


func _update_hp_bar() -> void:
	if rank == "boss" or hidden:
		return
	_hp_bar_root.visible = true
	var ratio: float = clamp(hp / max_hp, 0.0, 1.0)
	_hp_bar.scale.x = max(ratio, 0.001)
	_hp_bar.position.x = -(1.0 - ratio) * 0.6 * maxf(float(def["size"]), 0.8)


## Hit feedback: blood (or hemolymph), a squash of the body, and a meaty / crunchy sound.
func _impact(amount: float, crit: bool) -> void:
	var blood: Color = def.get("blood", Color(0.45, 0.02, 0.02))
	var size: float = def["size"]
	var chest := global_position + Vector3(0, 0.6 * size + (0.9 if flying else 0.0), 0)
	var heavy := crit or amount >= max_hp * 0.25
	Juice.burst(get_parent(), chest, blood, 16 if heavy else 8, 5.0 if heavy else 3.5, 0.7)
	if heavy or randf() < 0.25:
		Juice.splat(get_parent(), global_position + Vector3(randf_range(-0.5, 0.5), 0, randf_range(-0.5, 0.5)), blood, 0.25 + 0.2 * size, 12.0)
	Juice.sfx("chitin" if def.get("insect", false) else ("crit" if crit else "hit"), global_position, 2.0 if crit else -2.0)
	if _visual and hp > 0.0:
		var base := Vector3.ONE
		_visual.scale = Vector3(1.18, 0.8, 1.18)
		var tw := create_tween()
		tw.tween_property(_visual, "scale", base, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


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


## Death: a gush of blood, a stain that stays, a thud; big monsters freeze the frame and shake it.
func _death_fx() -> void:
	var blood: Color = def.get("blood", Color(0.45, 0.02, 0.02))
	var size: float = def["size"]
	var big := rank != "normal"
	Juice.burst(get_parent(), global_position + Vector3(0, 0.5 * size + (0.9 if flying else 0.0), 0), blood, 40 if big else 18, 6.0 if big else 4.0, 0.8)
	Juice.splat(get_parent(), global_position, blood, (0.55 if big else 0.4) * size + 0.2, 40.0 if big else 20.0)
	Juice.sfx("death", global_position, 4.0 if big else -3.0, 0.2)
	if big:
		Juice.hitstop(0.14)
		Juice.shake(0.6)
		Juice.ring(get_parent(), global_position, blood.lerp(Color.WHITE, 0.3), 4.0 * size, 0.45)


func _die() -> void:
	if _grabbed != null:
		release()
	dead = true
	remove_from_group("enemies")
	collision_layer = 0
	collision_mask = 0
	_hp_bar_root.visible = false
	_death_fx()
	died.emit(self)
	if _anim:
		_set_overlay(null)
		_anim.active = true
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
