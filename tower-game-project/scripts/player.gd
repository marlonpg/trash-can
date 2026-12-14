extends CharacterBody3D
## The hero. Movement comes from the virtual joystick (or WASD on desktop).
## Attacks auto-aim at the nearest monster, which is essential on a touch screen.

const FX := preload("res://scripts/fx.gd")
const HERO_MODEL := preload("res://assets/models/hero.glb")
const GameData := preload("res://scripts/game_data.gd")

signal health_changed(hp: float, max_hp: float)
signal xp_changed(xp: int, xp_to_next: int, level: int)
signal leveled_up(level: int)
signal died
signal weapon_broke

const SPEED := 6.0
const ATTACK_RANGE := 2.6
const ATTACK_COOLDOWN := 0.45
const AUTO_AIM_RANGE := 7.0
const SKILL_COOLDOWN := 5.0
const SKILL_RADIUS := 3.8

## Shared GameState (inventory, level, equipped weapon). Must be set before _ready.
var state
var max_hp := 100.0
var hp := 100.0
var level: int:
	get: return state.level
var weapon: Dictionary:
	get: return state.weapon
	set(value): state.weapon = value
## Durability lost per swing that hits something.
const WEAR_PER_HIT := 0.35
## Temporary buffs for the current floor (from altars). Reset on every floor.
var buff_damage := 1.0
var buff_light := 0.0
var _regen_acc := 0.0

## Set every frame by the game (joystick / keyboard), in screen space (-1..1).
var move_input := Vector2.ZERO
var dead := false

var _attack_timer := 0.0
var skill_timer := 0.0
var _visual: Node3D
var _anim: AnimationPlayer
var _meshes: Array[MeshInstance3D] = []
var _flash_mat: StandardMaterial3D
var _torch: OmniLight3D
var _flicker_t := 0.0

const TORCH_RANGE := 11.0
const TORCH_ENERGY := 5.0


func _ready() -> void:
	add_to_group("player")
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	collision_layer = FX.LAYER_PLAYER
	collision_mask = FX.LAYER_WORLD | FX.LAYER_ENEMY

	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.45
	cap.height = 1.8
	shape.shape = cap
	shape.position.y = 0.9
	add_child(shape)

	# "O Andarilho": rigged model made in Blender (art/scripts/build_hero.py + rig_hero.py)
	_visual = Node3D.new()
	add_child(_visual)
	var model: Node3D = HERO_MODEL.instantiate()
	_visual.add_child(model)
	_anim = model.find_children("*", "AnimationPlayer", true, false)[0]
	for loop_name in ["Idle", "Run"]:
		_anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	_anim.play("Idle")
	for m in model.find_children("*", "MeshInstance3D", true, false):
		_meshes.append(m)
	# red flash when hit, drawn on top of the real materials
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1, 0.15, 0.1, 0.45)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	# Diablo-style light radius: a flickering torch is the only real light in the forest.
	_torch = OmniLight3D.new()
	_torch.light_color = Color(1.0, 0.68, 0.38)
	_torch.omni_range = TORCH_RANGE
	_torch.omni_attenuation = 0.9
	_torch.light_energy = TORCH_ENERGY
	_torch.shadow_enabled = true
	_torch.position = Vector3(0, 2.6, 0)
	# the hero lives on render layer 2 and is excluded from casting torch shadows
	# (otherwise the overhead torch draws a black blob under the hero)
	_torch.shadow_caster_mask = 1
	add_child(_torch)
	_set_render_layer(_visual, 2)

	max_hp = full_max_hp()
	hp = max_hp
	health_changed.emit(hp, max_hp)
	xp_changed.emit(state.xp, state.xp_to_next, state.level)


## Total of one affix stat on the equipped gear (see GameData.AFFIXES).
func stat(id: String) -> int:
	return GameData.affix_value(state.weapon, id)


func full_max_hp() -> float:
	return state.max_hp() + stat("life")


## Call when gear changes: keeps the same HP percentage with the new max.
func refresh_stats() -> void:
	var new_max := full_max_hp()
	if absf(new_max - max_hp) > 0.01:
		var ratio := hp / max_hp if max_hp > 0.0 else 1.0
		max_hp = new_max
		if not dead:
			hp = clampf(max_hp * ratio, 1.0, max_hp)
		health_changed.emit(hp, max_hp)


func reset_floor_buffs() -> void:
	buff_damage = 1.0
	buff_light = 0.0


func light_radius() -> float:
	return TORCH_RANGE + stat("light") + buff_light


func _set_render_layer(node: Node, layer_bits: int) -> void:
	if node is VisualInstance3D:
		node.layers = layer_bits
	for c in node.get_children():
		_set_render_layer(c, layer_bits)


func _process(delta: float) -> void:
	# torch flicker: layered sines + a little noise
	_flicker_t += delta
	var f := sin(_flicker_t * 9.0) * 0.06 + sin(_flicker_t * 23.0 + 1.7) * 0.04 + randf_range(-0.03, 0.03)
	_torch.light_energy = TORCH_ENERGY * (1.0 + f) * (0.35 if dead else 1.0)
	_torch.omni_range = light_radius() * (1.0 + f * 0.3)


func _physics_process(delta: float) -> void:
	_attack_timer = max(0.0, _attack_timer - delta)
	skill_timer = max(0.0, skill_timer - delta)
	if dead:
		return
	_update_anim()
	var regen := stat("regen")
	if regen > 0 and hp < max_hp:
		_regen_acc += regen * delta
		if _regen_acc >= 1.0:
			hp = minf(max_hp, hp + floorf(_regen_acc))
			_regen_acc -= floorf(_regen_acc)
			health_changed.emit(hp, max_hp)
	var dir := Vector3(move_input.x, 0, move_input.y).rotated(Vector3.UP, FX.CAM_YAW)
	if dir.length() > 1.0:
		dir = dir.normalized()
	velocity = dir * SPEED
	move_and_slide()
	position.y = 0.0
	if dir.length() > 0.1:
		_face(dir)


## Idle/Run while no one-shot animation (Attack, Hit) is playing.
func _update_anim() -> void:
	if _anim.current_animation in ["Attack", "Hit"] and _anim.is_playing():
		return
	var moving := move_input.length() > 0.1
	var want := "Run" if moving else "Idle"
	if _anim.current_animation != want:
		_anim.play(want, 0.15)


func _face(dir: Vector3) -> void:
	_visual.rotation.y = atan2(dir.x, dir.z)


func facing() -> Vector3:
	return Vector3(sin(_visual.rotation.y), 0, cos(_visual.rotation.y))


func damage() -> float:
	return GameData.weapon_damage(weapon) * (1.0 + 0.08 * (level - 1)) * (1.0 + stat("dmg_pct") / 100.0) * buff_damage


func attack_cooldown() -> float:
	return ATTACK_COOLDOWN / (1.0 + stat("speed") / 100.0)


func _nearest_enemy(max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var d := global_position.distance_to(e.global_position)
		if d < best_d:
			best_d = d
			best = e
	return best


## Basic attack: auto-aims, then hits every monster in a frontal cone.
func attack() -> void:
	if dead or _attack_timer > 0.0:
		return
	_attack_timer = attack_cooldown()
	var target := _nearest_enemy(AUTO_AIM_RANGE)
	if target:
		_face((target.global_position - global_position).normalized())
	_swing_anim()
	var fwd := facing()
	var hit_any := false
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var to_e: Vector3 = e.global_position - global_position
		to_e.y = 0
		var reach: float = ATTACK_RANGE + e.radius
		if to_e.length() <= reach and (to_e.length() < 0.8 or fwd.dot(to_e.normalized()) > 0.3):
			_hit(e, damage())
			hit_any = true
	if hit_any and state.wear_weapon(WEAR_PER_HIT):
		weapon_broke.emit()


## Skill: spinning strike that damages everything around the hero.
func skill_spin() -> bool:
	if dead or skill_timer > 0.0:
		return false
	skill_timer = SKILL_COOLDOWN
	var tw := _visual.create_tween()
	tw.tween_property(_visual, "rotation:y", _visual.rotation.y + TAU * 2.0, 0.4)
	var ring := FX.ground_circle(SKILL_RADIUS, Color(0.5, 0.8, 1.0, 0.4))
	ring.position.y = 0.05
	add_child(ring)
	var rt := ring.create_tween()
	rt.tween_property(ring, "scale", Vector3(1.15, 1, 1.15), 0.3)
	rt.tween_callback(ring.queue_free)
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		if global_position.distance_to(e.global_position) <= SKILL_RADIUS + e.radius:
			_hit(e, damage() * 1.8)
	return true


func _hit(enemy: Node, amount: float) -> void:
	var crit := randf() < 0.1 + stat("crit") / 100.0
	if crit:
		amount *= 2.0
	enemy.take_damage(amount, global_position, crit)
	var leech := stat("leech")
	if leech > 0 and hp < max_hp:
		hp = minf(max_hp, hp + amount * leech / 100.0)
		health_changed.emit(hp, max_hp)


func _swing_anim() -> void:
	# the swing always fits inside the attack cooldown, even with attack speed affixes
	var length := _anim.get_animation("Attack").length
	_anim.play("Attack", 0.05, length / maxf(attack_cooldown(), 0.2))
	_anim.seek(0.0, true)


## `source` is the monster that hit us (for thorns), if any.
func take_damage(amount: float, source: Node = null) -> void:
	if dead:
		return
	var thorns := stat("thorns")
	if thorns > 0 and source != null and is_instance_valid(source) and not source.dead:
		source.take_damage(float(thorns), global_position)
	hp = max(0.0, hp - amount)
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), str(int(amount)), Color(1, 0.3, 0.3))
	_set_flash(true)
	var tw := create_tween()
	tw.tween_interval(0.12)
	tw.tween_callback(_set_flash.bind(false))
	health_changed.emit(hp, max_hp)
	if hp <= 0.0:
		dead = true
		_anim.play("Die", 0.1)
		died.emit()
	elif _anim.current_animation != "Attack":
		_anim.play("Hit", 0.05)


func _set_flash(on: bool) -> void:
	for m in _meshes:
		m.material_overlay = _flash_mat if on else null


func heal(amount: float) -> void:
	hp = min(max_hp, hp + amount)
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), "+%d" % int(amount), Color(0.3, 1, 0.4))
	health_changed.emit(hp, max_hp)


func add_xp(amount: int) -> void:
	var levels: int = state.add_xp(amount)
	if levels > 0:
		max_hp = full_max_hp()
		hp = max_hp
		health_changed.emit(hp, max_hp)
		leveled_up.emit(state.level)
	xp_changed.emit(state.xp, state.xp_to_next, state.level)


func revive() -> void:
	dead = false
	max_hp = full_max_hp()
	hp = max_hp
	_anim.play("Idle")
	health_changed.emit(hp, max_hp)
