extends CharacterBody3D
## The hero. Movement comes from the virtual joystick (or WASD on desktop).
## Attacks auto-aim at the nearest monster, which is essential on a touch screen.

const WeaponTrail := preload("res://scripts/weapon_trail.gd")
const FX := preload("res://scripts/fx.gd")
const HERO_MODEL := preload("res://assets/models/hero.glb")
const CharacterRig := preload("res://scripts/character_rig.gd")
const GameData := preload("res://scripts/game_data.gd")
const Juice := preload("res://scripts/juice.gd")

signal health_changed(hp: float, max_hp: float)
signal xp_changed(xp: int, xp_to_next: int, level: int)
signal leveled_up(level: int)
signal died
signal weapon_broke

const SPEED := 6.0
const ATTACK_RANGE := 2.6
## Base swing time; Agilidade and attack speed affixes shorten it.
const ATTACK_COOLDOWN := 0.5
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
## Status effects from venom, electricity and constriction: id -> {time, power, source}.
##   poison / bleed: power = damage per second (ignores defense)
##   slow: power = speed multiplier · stun: can't move or attack · grab: can't move
var _effects := {}
var _dot_acc := 0.0
var _dot_text_timer := 0.0
## Speed multiplier from the ground (water slows you down). Set by the game every frame.
var terrain_mult := 1.0
const EFFECT_NAMES := {"poison": "POISONED", "bleed": "BLEEDING", "slow": "NUMB", "stun": "STUNNED", "grab": "CONSTRICTED"}
const EFFECT_COLORS := {"poison": Color(0.45, 1.0, 0.3), "bleed": Color(1.0, 0.2, 0.2), "slow": Color(0.7, 0.6, 1.0),
	"stun": Color(0.5, 0.8, 1.0), "grab": Color(1.0, 0.6, 0.3)}
const MAX_POISON_STACK := 5.0

## Online, on a floor the server runs: swings and the spin are sent there (with our aim) and the
## server decides what they hit; our life and venom come from the server (net_* below).
var net_attack := Callable()
var net_skill := Callable()
var remote_hp := false
## Set every frame by the game (joystick / keyboard), in screen space (-1..1).
var move_input := Vector2.ZERO
var dead := false

var _attack_timer := 0.0
var skill_timer := 0.0
var _visual: Node3D
## The hero model + everything he wears (see character_rig.gd).
var rig
var _torch: OmniLight3D
## Ribbon behind the blade (weapon_trail.gd).
var trail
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
	rig = CharacterRig.new()
	_visual.add_child(rig)
	rig.setup(HERO_MODEL)
	# the hero lives on render layer 2 and is excluded from casting torch shadows
	# (otherwise the overhead torch draws a black blob under the hero)
	rig.render_layers = 2
	rig.set_equipment(state.equipment)
	rig.setup_animations()
	trail = WeaponTrail.new()
	add_child(trail)

	# Diablo-style light radius: a flickering torch is the only real light in the forest.
	_torch = OmniLight3D.new()
	_torch.light_color = Color(1.0, 0.68, 0.38)
	_torch.omni_range = TORCH_RANGE
	_torch.omni_attenuation = 0.9
	_torch.light_energy = TORCH_ENERGY
	_torch.shadow_enabled = true
	_torch.position = Vector3(0, 2.6, 0)
	_torch.shadow_caster_mask = 1
	add_child(_torch)

	max_hp = full_max_hp()
	hp = max_hp
	health_changed.emit(hp, max_hp)
	xp_changed.emit(state.xp, state.xp_to_next, state.level)


## Total of one affix stat on everything equipped (see GameData.AFFIXES).
func stat(id: String) -> int:
	var total := 0
	for slot in state.equipment:
		total += GameData.affix_value(state.equipment[slot], id)
	return total


func full_max_hp() -> float:
	return state.max_hp() + stat("life")


## Call when gear changes: shows the new gear and keeps the same HP percentage with the new max.
func refresh_stats() -> void:
	rig.set_equipment(state.equipment)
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
	_tick_effects(delta)
	if dead:
		return
	_update_anim()
	var regen := stat("regen")
	if regen > 0 and hp < max_hp and not remote_hp:
		_regen_acc += regen * delta
		if _regen_acc >= 1.0:
			hp = minf(max_hp, hp + floorf(_regen_acc))
			_regen_acc -= floorf(_regen_acc)
			health_changed.emit(hp, max_hp)
	var dir := Vector3(move_input.x, 0, move_input.y).rotated(Vector3.UP, FX.CAM_YAW)
	if dir.length() > 1.0:
		dir = dir.normalized()
	velocity = dir * SPEED * move_mult()
	move_and_slide()
	position.y = 0.0
	if dir.length() > 0.1:
		_face(dir)


## Legs follow movement; attacks/hits play on top (upper body) in the rig's AnimationTree.
func _update_anim() -> void:
	rig.set_moving(move_input.length() > 0.1 and move_mult() > 0.0)


# ------------------------------------------------------------------ status effects

## `stack`: poison from many attackers (a bee swarm) adds up, up to 5x one sting.
func apply_effect(id: String, time: float, power := 0.0, source = null, stack := false) -> void:
	if dead:
		return
	var old: Dictionary = _effects.get(id, {})
	var p := power
	if not old.is_empty():
		if stack:
			p = minf(old["power"] + power, power * MAX_POISON_STACK)
		elif id == "slow":
			p = minf(old["power"], power)
		else:
			p = maxf(old["power"], power)
	if old.is_empty():
		FX.floating_text(get_parent(), global_position + Vector3(0, 2.6, 0), EFFECT_NAMES[id], EFFECT_COLORS[id], 44)
	_effects[id] = {"time": maxf(old.get("time", 0.0), time), "power": p, "source": source}


func clear_effect(id: String) -> void:
	_effects.erase(id)


func has_effect(id: String) -> bool:
	return _effects.has(id)


func effect_power(id: String) -> float:
	return _effects.get(id, {}).get("power", 0.0)


## 0 = can't move (stunned / constricted), < 1 = slowed.
func move_mult() -> float:
	if has_effect("stun") or has_effect("grab"):
		return 0.0
	var m := terrain_mult
	if has_effect("slow"):
		m *= effect_power("slow")
	return m


## "POISONED 3s · NUMB 1s" for the HUD.
func effects_text() -> String:
	var parts: Array = []
	for id in _effects:
		parts.append("%s %ds" % [EFFECT_NAMES[id], ceili(_effects[id]["time"])])
	return "  ·  ".join(parts)


func _tick_effects(delta: float) -> void:
	if _effects.is_empty():
		return
	var dps := 0.0
	for id in _effects.keys():
		var e: Dictionary = _effects[id]
		e["time"] -= delta
		if id == "grab" and not remote_hp and (e["source"] == null or not is_instance_valid(e["source"]) or e["source"].dead):
			e["time"] = 0.0
		if e["time"] <= 0.0:
			_effects.erase(id)
		elif id == "poison" or id == "bleed":
			dps += e["power"]
	if dps <= 0.0 or remote_hp:  # online the server takes the venom's toll
		return
	# venom ignores defense and armor
	_dot_acc += dps * delta
	_dot_text_timer -= delta
	hp = maxf(0.0, hp - dps * delta)
	health_changed.emit(hp, max_hp)
	if _dot_text_timer <= 0.0:
		_dot_text_timer = 0.6
		FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), str(maxi(1, roundi(_dot_acc))),
			EFFECT_COLORS["bleed" if has_effect("bleed") else "poison"], 36)
		_dot_acc = 0.0
	if hp <= 0.0:
		_die()


func _face(dir: Vector3) -> void:
	_visual.rotation.y = atan2(dir.x, dir.z)


func facing() -> Vector3:
	return Vector3(sin(_visual.rotation.y), 0, cos(_visual.rotation.y))


## Weapon damage x Força (+2% per point) x damage affixes x altar buff.
func damage() -> float:
	return GameData.weapon_damage(weapon) * GameData.strength_mult(int(state.stats["str"])) \
		* (1.0 + stat("dmg_pct") / 100.0) * buff_damage


func attack_cooldown() -> float:
	var speed := 1.0 + GameData.agility_speed(int(state.stats["agi"])) + stat("speed") / 100.0
	return maxf(0.2, ATTACK_COOLDOWN / speed)


func crit_chance() -> float:
	return GameData.BASE_CRIT + stat("crit") / 100.0


func _nearest_enemy(max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var d := global_position.distance_to(e.global_position)
		if d < best_d and _can_reach(e):  # don't turn toward something behind the thicket
			best_d = d
			best = e
	return best


## Swings that looked like a hit here (the online test compares them with the server's hits).
var swings_landed := 0


## Basic attack: auto-aims, then hits every monster in a frontal cone.
func attack() -> void:
	if dead or _attack_timer > 0.0 or has_effect("stun"):
		return
	_attack_timer = attack_cooldown()
	var target := _nearest_enemy(AUTO_AIM_RANGE)
	if target:
		_face((target.global_position - global_position).normalized())
	_swing_anim()
	_start_trail(attack_cooldown() * 0.75, false)
	var fwd := facing()
	var hit_any := false
	Juice.sfx("swing", global_position, -6.0)
	Juice.slash(get_parent(), global_position + fwd * 0.3, fwd, slash_color(), ATTACK_RANGE)
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		var to_e: Vector3 = e.global_position - global_position
		to_e.y = 0
		var reach: float = ATTACK_RANGE + e.radius
		if to_e.length() <= reach and (to_e.length() < 0.8 or fwd.dot(to_e.normalized()) > 0.3) and _can_reach(e):
			if not net_attack.is_valid():
				_hit(e, damage())
			hit_any = true
	if net_attack.is_valid():
		net_attack.call(fwd, global_position, move_input.length() > 0.1)
	if hit_any:
		swings_landed += 1
		Juice.shake(0.12)
		Juice.hitstop(0.025)  # a sliver of freeze: the blade "bites"
	if hit_any and not net_attack.is_valid() and state.wear_weapon(WEAR_PER_HIT):  # (online: the server wears it)
		weapon_broke.emit()


## Skill: spinning strike that damages everything around the hero.
func skill_spin() -> bool:
	if dead or skill_timer > 0.0 or has_effect("stun"):
		return false
	skill_timer = SKILL_COOLDOWN
	var spin_col := Color(0.55, 0.85, 1.0)
	# crouch, then whirl twice with a stretch: the body sells the weight
	var tw := _visual.create_tween()
	tw.set_parallel(true)
	tw.tween_property(_visual, "rotation:y", _visual.rotation.y + TAU * 2.0, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_visual, "scale", Vector3(1.12, 0.86, 1.12), 0.06)
	tw.chain().tween_property(_visual, "scale", Vector3(0.95, 1.06, 0.95), 0.14)
	tw.chain().tween_property(_visual, "scale", Vector3.ONE, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_start_trail(0.45, true, spin_col)
	var parent := get_parent()
	var p := global_position
	Juice.ring(parent, p, spin_col, SKILL_RADIUS, 0.3)
	Juice.slash(parent, p, facing(), spin_col, SKILL_RADIUS, true)
	Juice.sfx("swing", p, 2.0, 0.05)
	Juice.sfx("crit", p, -8.0)  # low thud under the whoosh
	Juice.burst(parent, p + Vector3(0, 0.2, 0), Color(0.45, 0.38, 0.28), 32, 7.0, 0.25)
	Juice.splat(parent, p, Color(0.04, 0.03, 0.02), SKILL_RADIUS * 0.55, 6.0)  # scorched scuff on the ground
	Juice.shake(0.3)
	_spin_flash(spin_col)
	# a second, wider shock ring right after the first
	get_tree().create_timer(0.12).timeout.connect(func():
		if is_inside_tree():
			Juice.ring(parent, global_position, spin_col.lerp(Color.WHITE, 0.4), SKILL_RADIUS * 1.25, 0.35))
	var hits := 0
	for e in get_tree().get_nodes_in_group("enemies"):
		if e.dead:
			continue
		if global_position.distance_to(e.global_position) <= SKILL_RADIUS + e.radius and _can_reach(e):
			if not net_skill.is_valid():
				_hit(e, damage() * 1.8)
			hits += 1
	if net_skill.is_valid():
		net_skill.call(global_position, facing(), move_input.length() > 0.1)
	if hits > 0:
		Juice.hitstop(minf(0.04 + 0.015 * hits, 0.09))  # the more you catch, the heavier it lands
		Juice.shake(minf(0.3 + 0.08 * hits, 0.55))
	return true


## No hitting through the forest (flying things above it are fair game).
func _can_reach(e) -> bool:
	return e.get("flying") or global_position.distance_to(e.global_position) < 1.2 \
		or FX.los(self, global_position, e.global_position)


func _start_trail(seconds: float, heavy: bool, col = null) -> void:
	if trail == null:
		return
	trail.source = rig.item_node("weapon")
	trail.heavy = heavy
	trail.color = slash_color() if col == null else col
	trail.emit_for(seconds)


## Short burst of blue-white light from the spin.
func _spin_flash(col: Color) -> void:
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 4.0
	l.omni_range = SKILL_RADIUS * 1.6
	l.position = Vector3(0, 1.0, 0)
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.35)
	tw.tween_callback(l.queue_free)


func _hit(enemy: Node, amount: float) -> void:
	var crit := randf() < crit_chance()
	if crit:
		amount *= 2.0
		Juice.hitstop(0.06)
		Juice.shake(0.2)
	enemy.take_damage(amount, global_position, crit)
	var leech := stat("leech")
	if leech > 0 and hp < max_hp:
		hp = minf(max_hp, hp + amount * leech / 100.0)
		health_changed.emit(hp, max_hp)


## The swing's trail: the weapon's rarity color, golden once it's upgraded to +7 or more.
func slash_color() -> Color:
	var w: Dictionary = state.weapon
	var c: Color = GameData.RARITY_COLORS.get(w.get("rarity", "normal"), Color.WHITE)
	if int(w.get("plus", 0)) >= 7:
		c = Color(1.0, 0.8, 0.35)
	return c.lerp(Color.WHITE, 0.25) * 0.9


func _swing_anim() -> void:
	# the swing always fits inside the attack cooldown, even with attack speed affixes
	var length: float = rig.anim.get_animation("Attack").length
	rig.play_attack(length / maxf(attack_cooldown(), 0.2))


## `source` is the monster that hit us (for thorns), if any.
## `attacker_level` is for hits without a source (projectiles); -1 = use source / own level.
func take_damage(amount: float, source: Node = null, attacker_level := -1) -> void:
	if dead:
		return
	var thorns := stat("thorns")
	if thorns > 0 and source != null and is_instance_valid(source) and not source.dead:
		source.take_damage(float(thorns), global_position)
	# defense (Agilidade + armor) blocks a share of the hit; stronger monsters pierce more
	if source != null and is_instance_valid(source) and "level" in source:
		attacker_level = source.level
	elif attacker_level < 0:
		attacker_level = state.level
	amount *= 1.0 - GameData.defense_reduction(state.defense(), attacker_level)
	hp = max(0.0, hp - amount)
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), str(int(amount)), Color(1, 0.3, 0.3), 52, true)
	Juice.hurt(amount / maxf(max_hp, 1.0))
	Juice.sfx("hurt", global_position)
	Juice.burst(get_parent(), global_position + Vector3(0, 1.2, 0), Color(0.5, 0.02, 0.02), 8, 3.0)
	_set_flash(true)
	var tw := create_tween()
	tw.tween_interval(0.12)
	tw.tween_callback(_set_flash.bind(false))
	health_changed.emit(hp, max_hp)
	if hp <= 0.0:
		_die()
	else:
		rig.play_hit()


# ------------------------------------------------------------------ online (the server's numbers)

## A monster's hit, already worked out by the server (defense included).
func net_hurt(amount: float, new_hp: float) -> void:
	if dead:
		return
	hp = clampf(new_hp, 0.0, max_hp)
	FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), str(maxi(1, roundi(amount))), Color(1, 0.3, 0.3), 52, true)
	Juice.hurt(amount / maxf(max_hp, 1.0))
	Juice.sfx("hurt", global_position)
	Juice.burst(get_parent(), global_position + Vector3(0, 1.2, 0), Color(0.5, 0.02, 0.02), 8, 3.0)
	_set_flash(true)
	var tw := create_tween()
	tw.tween_interval(0.12)
	tw.tween_callback(_set_flash.bind(false))
	health_changed.emit(hp, max_hp)
	rig.play_hit()


func net_heal(amount: float, new_hp: float) -> void:
	hp = clampf(new_hp, 0.0, max_hp)
	if amount >= 1.0:
		FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), "+%d" % int(amount), Color(0.3, 1, 0.4))
	health_changed.emit(hp, max_hp)


## Life, max life and venom ({id: [seconds left, power]}) as the server sees them.
func net_status(new_hp: float, new_max: float, fx: Dictionary) -> void:
	if dead:
		return
	max_hp = new_max
	var before := hp
	hp = clampf(new_hp, 0.0, max_hp)
	for id in fx:
		if not _effects.has(id) and EFFECT_NAMES.has(id):
			FX.floating_text(get_parent(), global_position + Vector3(0, 2.6, 0), EFFECT_NAMES[id], EFFECT_COLORS[id], 44)
	for id in _effects.keys():
		if not fx.has(id):
			_effects.erase(id)
	for id in fx:
		if EFFECT_NAMES.has(id):
			_effects[id] = {"time": float(fx[id][0]), "power": float(fx[id][1]), "source": null}
	if hp < before - 0.5 and (_effects.has("poison") or _effects.has("bleed")):
		_dot_acc += before - hp
		_dot_text_timer -= 0.25
		if _dot_text_timer <= 0.0:
			_dot_text_timer = 0.6
			FX.floating_text(get_parent(), global_position + Vector3(0, 2.2, 0), str(maxi(1, roundi(_dot_acc))),
				EFFECT_COLORS["bleed" if _effects.has("bleed") else "poison"], 36)
			_dot_acc = 0.0
	health_changed.emit(hp, max_hp)


func net_dead() -> void:
	hp = 0.0
	health_changed.emit(hp, max_hp)
	_die()


func _die() -> void:
	if dead:
		return
	dead = true
	_effects.clear()
	rig.play_death()
	died.emit()


func _set_flash(on: bool) -> void:
	rig.flash(on)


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
	_effects.clear()
	max_hp = full_max_hp()
	hp = max_hp
	rig.play_alive()
	health_changed.emit(hp, max_hp)


## In the camp the campfire already casts the shadows: a second shadow light there only costs.
## Phones: the moving torch re-renders its shadow every frame; dual paraboloid takes 2 passes
## instead of the cube's 6 (slightly softer shadow edges).
func set_torch_cheap_shadow() -> void:
	_torch.omni_shadow_mode = OmniLight3D.SHADOW_DUAL_PARABOLOID


func set_torch_shadow(on: bool) -> void:
	if _torch:
		_torch.shadow_enabled = on
