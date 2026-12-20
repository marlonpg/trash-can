extends "res://scripts/enemy.gd"
## BOSS — Curupira, guardian of the jungle floors.
## Brazilian folklore: fiery red hair and feet turned backwards, so his tracks
## always point the wrong way. Here he has been corrupted by the tower and
## commands the transformed animals of the Amazon.
##
## Attacks:
##  - Claw swipe (melee, with wind-up)
##  - "Rastro Invertido": dashes at you, leaving backwards footprints
##  - "Assobio da Mata": whistles; thorny vines erupt from marked circles
##  - "Chamado da Floresta": at 70% and 35% HP, summons jungle animals
##  - Enrage under 35% HP: faster, whistles more often

signal summon_requested(count: int, center: Vector3)

const VINE_RADIUS := 2.0
const VINE_DELAY := 1.1

var _whistle_timer := 4.0
var _summon_thresholds := [0.7, 0.35]
var _footprint_timer := 0.0
var _footprint_mat: StandardMaterial3D


func _ready() -> void:
	super._ready()
	_hp_bar_root.visible = false  # the boss uses the big HUD bar instead
	_footprint_mat = FX.mat(Color(0.15, 0.08, 0.03, 0.8), true)
	_dash_cooldown = 3.0


## The Blender model (art/scripts/curupira.py) with REAL fire in his hair: a flickering light and
## embers rising from the "hair" bone. Without the model, the old placeholder shapes.
func _build_visual(size: float) -> void:
	if model_scene(def.get("model", "")) != null:
		super._build_visual(size)
		_attach_fire(size)
		return
	_placeholder_visual(size)


var _fire_light: OmniLight3D
var _embers: CPUParticles3D
var _flames: CPUParticles3D


func _attach_fire(size: float) -> void:
	var skel: Skeleton3D = _visual.find_children("*", "Skeleton3D", true, false)[0]
	var at := BoneAttachment3D.new()
	at.bone_name = "hair"
	skel.add_child(at)
	_fire_light = OmniLight3D.new()
	_fire_light.light_color = Color(1, 0.42, 0.1)
	_fire_light.omni_range = 7.0
	_fire_light.light_energy = 2.2
	_fire_light.position = Vector3(0, 0.15, 0)
	at.add_child(_fire_light)
	var fire_mat := StandardMaterial3D.new()
	fire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fire_mat.vertex_color_use_as_albedo = true
	fire_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	fire_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var glow := GradientTexture2D.new()  # soft round blob instead of a hard square
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	var gg := Gradient.new()
	gg.set_color(0, Color(1, 1, 1, 1))
	gg.set_color(1, Color(1, 1, 1, 0))
	glow.gradient = gg
	fire_mat.albedo_texture = glow
	# tongues of fire licking up from the hair
	_flames = _fire_particles(fire_mat, 26, 0.55, Vector2(0.12, 0.22) * size, 1.6, [Color(1, 0.75, 0.25, 0.9), Color(1, 0.3, 0.04, 0.7), Color(0.4, 0.03, 0.0, 0.0)])
	_flames.emission_sphere_radius = 0.12 * size
	at.add_child(_flames)
	# embers drifting away
	_embers = _fire_particles(fire_mat, 14, 1.6, Vector2(0.025, 0.045) * size, 1.2, [Color(1, 0.7, 0.2, 1), Color(1, 0.3, 0.05, 0.8), Color(0.5, 0.05, 0.0, 0.0)])
	_embers.emission_sphere_radius = 0.2 * size
	_embers.spread = 60.0
	_embers.initial_velocity_max = 1.8
	at.add_child(_embers)


func _fire_particles(m: Material, amount: int, life: float, size_range: Vector2, up: float, colors: Array) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = m
	p.mesh = quad
	p.amount = amount
	p.lifetime = life
	p.local_coords = false
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.direction = Vector3.UP
	p.spread = 25.0
	p.gravity = Vector3(0, up, 0)
	p.initial_velocity_min = 0.3
	p.initial_velocity_max = 0.9
	p.scale_amount_min = size_range.x / 0.1
	p.scale_amount_max = size_range.y / 0.1
	quad.size = Vector2.ONE * 0.1
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.1))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	g.set_color(0, colors[0])
	g.set_color(1, colors[2])
	g.add_point(0.4, colors[1])
	p.color_ramp = g
	return p


## The fire in his hair: brighter and wilder when he is enraged, dying out when he falls.
func set_fire(strength: float) -> void:
	if _fire_light == null:
		return
	_fire_light.light_energy = 2.2 * strength
	_fire_light.omni_range = 7.0 * clampf(strength, 0.3, 1.5)
	_flames.emitting = strength > 0.05
	_embers.emitting = strength > 0.05
	_flames.amount = maxi(1, int(26 * clampf(strength, 0.2, 2.0)))
	_embers.amount = maxi(1, int(14 * clampf(strength, 0.2, 2.5)))


func _process(delta: float) -> void:
	if _fire_light and not dead:
		_fire_light.light_energy = lerpf(_fire_light.light_energy, (3.2 if _enraged else 2.2) * randf_range(0.8, 1.2), clampf(delta * 12.0, 0.0, 1.0))


func _die() -> void:
	super._die()
	set_fire(0.0)


func _placeholder_visual(size: float) -> void:
	var skin := _body_mat
	var hair := FX.mat(Color(1.0, 0.3, 0.05))
	hair.emission_enabled = true
	hair.emission = Color(1.0, 0.35, 0.0)
	hair.emission_energy_multiplier = 1.5
	_visual.add_child(FX.mesh_instance(FX.capsule(0.45 * size, 1.5 * size), skin, Vector3(0, 0.95 * size, 0)))
	_visual.add_child(FX.mesh_instance(FX.sphere(0.35 * size), skin, Vector3(0, 1.95 * size, 0)))
	for i in 6:
		var flame := FX.mesh_instance(FX.box(Vector3(0.18, 0.7, 0.18) * size), hair)
		var a := i * TAU / 6.0
		flame.position = Vector3(cos(a) * 0.22, 2.35, sin(a) * 0.22 - 0.1) * size
		flame.rotation = Vector3(sin(a) * 0.5 - 0.3, 0, cos(a) * 0.5)
		_visual.add_child(flame)
	_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 0.08, 0.05) * size), FX.glow_mat(Color(1, 0.75, 0.1), 6.0), Vector3(0, 2.0, 0.33) * size))
	for side in [-1, 1]:  # BACKWARDS feet: toes point behind him (-Z)
		_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.22, 0.15, 0.6) * size), FX.mat(Color(0.3, 0.2, 0.1)), Vector3(0.22 * side, 0.08, -0.2) * size))


func _think(delta: float, p, dist: float, dir: Vector3) -> void:
	_whistle_timer -= delta

	if _dash_timer > 0.0:
		_dash_timer -= delta
		velocity = _dash_dir * speed * 3.5
		_footprint_timer -= delta
		if _footprint_timer <= 0.0:
			_footprint_timer = 0.07
			_leave_footprint()
		if dist <= attack_range + 0.4 and _attack_timer <= 0.0:
			_strike(p, dist)
		return
	if _winding_up:
		velocity = Vector3.ZERO
		return
	_face(dir)

	if _whistle_timer <= 0.0:
		_whistle(p)
		return
	if _dash_cooldown <= 0.0 and dist > 5.0:
		_boss_dash_windup(p)
		return
	if dist > attack_range:
		velocity = dir * speed
	else:
		velocity = Vector3.ZERO
		if _attack_timer <= 0.0:
			_melee_windup(p)


## "Rastro Invertido": a long strip marks his charge, then he runs along it.
func _boss_dash_windup(p) -> void:
	_winding_up = true
	_dash_cooldown = 4.5 if not _enraged else 3.0
	_lock_direction(p)
	var t := 0.7 if not _enraged else 0.5
	Telegraph.line(get_parent(), global_position, _attack_dir, speed * 3.5 * 0.5 + attack_range, 1.8, t)
	_windup_pose(t, "dash")
	get_tree().create_timer(t, false).timeout.connect(_start_boss_dash)


func _start_boss_dash() -> void:
	_winding_up = false
	if dead:
		return
	_dash_dir = _attack_dir
	_dash_timer = 0.5


## Footprints point the OPPOSITE way he is moving — players who follow them get lost.
func _leave_footprint() -> void:
	var fp := FX.mesh_instance(FX.box(Vector3(0.25, 0.02, 0.5)), _footprint_mat)
	get_parent().add_child(fp)
	fp.global_position = global_position + Vector3(0, 0.03, 0)
	fp.rotation.y = atan2(-_dash_dir.x, -_dash_dir.z)
	var tw := fp.create_tween()
	tw.tween_interval(4.0)
	tw.tween_property(fp, "scale", Vector3(0.01, 1, 0.01), 0.5)
	tw.tween_callback(fp.queue_free)


## Whistle: marks circles on the ground (one under the player), then vines erupt.
func _whistle(p) -> void:
	_whistle_timer = 7.0 if not _enraged else 4.5
	velocity = Vector3.ZERO
	_play_action("Whistle", 1.1)
	Juice.sfx("whistle", global_position, 4.0, 0.05)
	FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "*FIIIIU*", Color(1, 0.6, 0.2), 56, true)
	var targets: Array[Vector3] = [p.global_position]
	var extra := 2 if not _enraged else 4
	for i in extra:
		targets.append(p.global_position + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)))
	for t in targets:
		_spawn_vine_trap(t, p)


# ------------------------------------------------------------------ online (the server runs him)

var _net_dash_t := 0.0


## The server's show: calling the animals, the rage (the summons themselves come as monsters).
func net_fx(what: String) -> void:
	match what:
		"summon":
			_play_action("Summon", 1.4)
			Juice.sfx("roar", global_position, 4.0, 0.0)
			Juice.shake(0.45)
			Juice.ring(get_parent(), global_position, Color(1, 0.45, 0.1), 7.0, 0.6)
			FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "Animals, to me!", Color(1, 0.5, 0.1), 64, true)
		"enrage":
			_enraged = true
			_base_color = Color(0.5, 0.15, 0.1)
			_body_mat.albedo_color = _base_color
			set_fire(1.8)
			Juice.ring(get_parent(), global_position, Color(1, 0.35, 0.05), 8.0, 0.5)
			Juice.burst(get_parent(), global_position + Vector3(0, 2.6, 0), Color(1, 0.5, 0.1), 40, 6.0, 1.0, true)
		_:
			super.net_fx(what)


## His whistle: circles on the ground where the server put them, then the vines (the server hurts).
func net_vines(spots: Array, _radius: float, delay: float) -> void:
	_play_action("Whistle", 1.1)
	Juice.sfx("whistle", global_position, 4.0, 0.05)
	FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "*FIIIIU*", Color(1, 0.6, 0.2), 56, true)
	for t in spots:
		_spawn_vine_trap(t, null, delay)


## The backwards footprints of his charge.
func net_telegraph(shape: String, reach: float, width: float, dir: Vector3, t: float, anim: String) -> void:
	super.net_telegraph(shape, reach, width, dir, t, anim)
	if anim == "dash":
		_dash_dir = dir
		get_tree().create_timer(t, false).timeout.connect(func(): _net_dash_t = 0.5)


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if net_id >= 0 and _net_dash_t > 0.0 and not dead:
		_net_dash_t -= delta
		_footprint_timer -= delta
		if _footprint_timer <= 0.0:
			_footprint_timer = 0.07
			_leave_footprint()


func _spawn_vine_trap(pos: Vector3, p, delay := VINE_DELAY) -> void:
	var circle := FX.ground_circle(VINE_RADIUS, Color(0.9, 0.15, 0.1, 0.35))
	get_parent().add_child(circle)
	circle.global_position = Vector3(pos.x, 0.04, pos.z)
	circle.scale = Vector3(0.2, 1, 0.2)
	var tw := circle.create_tween()
	tw.tween_property(circle, "scale", Vector3.ONE, delay)
	tw.tween_callback(_erupt_vines.bind(circle, p))


func _erupt_vines(circle: Node3D, p) -> void:
	var pos := circle.global_position
	circle.queue_free()
	if dead:
		return
	var vine_mat := FX.mat(Color(0.2, 0.5, 0.15))
	for i in 5:
		var v := FX.mesh_instance(FX.box(Vector3(0.25, 1.8, 0.25)), vine_mat)
		get_parent().add_child(v)
		v.global_position = pos + Vector3(randf_range(-1.4, 1.4), 0.9, randf_range(-1.4, 1.4))
		v.rotation = Vector3(randf_range(-0.4, 0.4), 0, randf_range(-0.4, 0.4))
		v.scale = Vector3(1, 0.1, 1)
		var tw := v.create_tween()
		tw.tween_property(v, "scale", Vector3.ONE, 0.12)
		tw.tween_interval(0.6)
		tw.tween_property(v, "scale", Vector3(1, 0.05, 1), 0.25)
		tw.tween_callback(v.queue_free)
	if p != null and is_instance_valid(p) and not p.dead:
		var flat: Vector3 = p.global_position - pos
		flat.y = 0
		if flat.length() <= VINE_RADIUS:
			_deal_damage(p, dmg * 1.4)


func take_damage(amount: float, from_pos: Vector3, crit := false) -> void:
	super.take_damage(amount, from_pos, crit)
	_hp_bar_root.visible = false
	if dead:
		return
	var ratio := hp / max_hp
	while not _summon_thresholds.is_empty() and ratio <= _summon_thresholds[0]:
		_summon_thresholds.pop_front()
		summon_requested.emit(3, global_position)
		_play_action("Summon", 1.4)
		Juice.sfx("roar", global_position, 4.0, 0.0)
		Juice.shake(0.45)
		Juice.ring(get_parent(), global_position, Color(1, 0.45, 0.1), 7.0, 0.6)
		FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "Animals, to me!", Color(1, 0.5, 0.1), 64, true)
	if not _enraged and ratio <= 0.35:
		_enraged = true
		speed *= 1.3
		_base_color = Color(0.5, 0.15, 0.1)
		_body_mat.albedo_color = _base_color
		set_fire(1.8)  # his hair blazes
		Juice.ring(get_parent(), global_position, Color(1, 0.35, 0.05), 8.0, 0.5)
		Juice.burst(get_parent(), global_position + Vector3(0, 2.6, 0), Color(1, 0.5, 0.1), 40, 6.0, 1.0, true)
