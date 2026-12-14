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
signal health_changed(hp: float, max_hp: float)

const VINE_RADIUS := 2.0
const VINE_DELAY := 1.1

var _whistle_timer := 4.0
var _summon_thresholds := [0.7, 0.35]
var _enraged := false
var _footprint_timer := 0.0
var _footprint_mat: StandardMaterial3D


func _ready() -> void:
	super._ready()
	_hp_bar_root.visible = false  # the boss uses the big HUD bar instead
	_footprint_mat = FX.mat(Color(0.15, 0.08, 0.03, 0.8), true)
	_dash_cooldown = 3.0


func _build_visual(size: float) -> void:
	var skin := _body_mat
	var hair := FX.mat(Color(1.0, 0.3, 0.05))
	hair.emission_enabled = true
	hair.emission = Color(1.0, 0.35, 0.0)
	hair.emission_energy_multiplier = 1.5
	# body
	_visual.add_child(FX.mesh_instance(FX.capsule(0.45 * size, 1.5 * size), skin, Vector3(0, 0.95 * size, 0)))
	# head
	_visual.add_child(FX.mesh_instance(FX.sphere(0.35 * size), skin, Vector3(0, 1.95 * size, 0)))
	# fiery hair (several flame spikes)
	for i in 6:
		var flame := FX.mesh_instance(FX.box(Vector3(0.18, 0.7, 0.18) * size), hair)
		var a := i * TAU / 6.0
		flame.position = Vector3(cos(a) * 0.22, 2.35, sin(a) * 0.22 - 0.1) * size
		flame.rotation = Vector3(sin(a) * 0.5 - 0.3, 0, cos(a) * 0.5)
		_visual.add_child(flame)
	var light := OmniLight3D.new()
	light.light_color = Color(1, 0.45, 0.1)
	light.omni_range = 6.0
	light.light_energy = 1.5
	light.position.y = 2.6 * size
	_visual.add_child(light)
	# glowing eyes
	_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 0.08, 0.05) * size), FX.glow_mat(Color(1, 0.75, 0.1), 6.0), Vector3(0, 2.0, 0.33) * size))
	# BACKWARDS feet: toes point behind him (-Z), his iconic trait
	for side in [-1, 1]:
		_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.22, 0.15, 0.6) * size), FX.mat(Color(0.3, 0.2, 0.1)), Vector3(0.22 * side, 0.08, -0.2) * size))
	# wooden staff
	_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.1, 2.2, 0.1) * size), FX.mat(Color(0.35, 0.22, 0.1)), Vector3(0.6, 1.1, 0.2) * size))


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
	_windup_pose(t)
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
	FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "*FIIIIU*", Color(1, 0.6, 0.2), 56)
	var targets: Array[Vector3] = [p.global_position]
	var extra := 2 if not _enraged else 4
	for i in extra:
		targets.append(p.global_position + Vector3(randf_range(-5, 5), 0, randf_range(-5, 5)))
	for t in targets:
		_spawn_vine_trap(t, p)


func _spawn_vine_trap(pos: Vector3, p) -> void:
	var circle := FX.ground_circle(VINE_RADIUS, Color(0.9, 0.15, 0.1, 0.35))
	get_parent().add_child(circle)
	circle.global_position = Vector3(pos.x, 0.04, pos.z)
	circle.scale = Vector3(0.2, 1, 0.2)
	var tw := circle.create_tween()
	tw.tween_property(circle, "scale", Vector3.ONE, VINE_DELAY)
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
	if is_instance_valid(p) and not p.dead:
		var flat: Vector3 = p.global_position - pos
		flat.y = 0
		if flat.length() <= VINE_RADIUS:
			_deal_damage(p, dmg * 1.4)


func take_damage(amount: float, from_pos: Vector3, crit := false) -> void:
	super.take_damage(amount, from_pos, crit)
	_hp_bar_root.visible = false
	health_changed.emit(max(hp, 0.0), max_hp)
	if dead:
		return
	var ratio := hp / max_hp
	while not _summon_thresholds.is_empty() and ratio <= _summon_thresholds[0]:
		_summon_thresholds.pop_front()
		summon_requested.emit(3, global_position)
		FX.floating_text(get_parent(), global_position + Vector3(0, 3.6, 0), "Animals, to me!", Color(1, 0.5, 0.1), 64)
	if not _enraged and ratio <= 0.35:
		_enraged = true
		speed *= 1.3
		_base_color = Color(0.5, 0.15, 0.1)
		_body_mat.albedo_color = _base_color
