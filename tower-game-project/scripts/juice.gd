extends Node
## Game feel ("juice"): everything that makes a hit FEEL like a hit.
##   shake(trauma)          camera shake (trauma model: small hits add a little, it decays)
##   hitstop(seconds)       freezes the action for a few frames on heavy hits / kills
##   burst(pos, color, n)   one-shot particles (blood, ichor, sparks, dust)
##   splat(pos, color, r)   blood stain on the ground that fades after a while
##   slash(pos, dir, color) a glowing crescent showing the weapon's swing
##   ring(pos, color, r)    expanding shockwave ring on the ground
##   sfx(name, pos)         procedural sound effects (no audio files needed)
##   hurt(amount)           red flash at the screen edges + shake + vibration
## All functions are static and do nothing when there's no Juice node (unit tests).

const FX := preload("res://scripts/fx.gd")
const MIX := 22050.0

static var inst: Node = null

## Optional: the atmosphere overlay (for the red hurt flash) and the camera to shake.
var camera: Camera3D
var atmosphere: Node
var hitstop_enabled := true

var _trauma := 0.0
var _t := 0.0
var _stop_until := 0.0
var _sounds := {}
var _players: Array = []
var _next_player := 0
var _spark_mesh: BoxMesh
var _drop_mat: StandardMaterial3D
var _arc_mesh: ArrayMesh
var _rng := RandomNumberGenerator.new()
## Blood stains on the ground, oldest first: each one is a see-through draw call, so a long
## fight would pile up hundreds; past MAX_SPLATS the oldest goes.
const MAX_SPLATS := 40
var _splats: Array = []


func _enter_tree() -> void:
	inst = self


func _exit_tree() -> void:
	if inst == self:
		inst = null
	Engine.time_scale = 1.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_spark_mesh = BoxMesh.new()
	_spark_mesh.size = Vector3(0.07, 0.07, 0.07)
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.vertex_color_use_as_albedo = true
	_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_spark_mesh.material = _drop_mat
	_arc_mesh = _build_arc()
	_build_sounds()
	for i in 12:
		var p := AudioStreamPlayer3D.new()
		p.unit_size = 8.0
		p.max_distance = 40.0
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.001)
	_t += real_dt
	if _stop_until > 0.0 and Time.get_ticks_msec() / 1000.0 >= _stop_until:
		_stop_until = 0.0
		Engine.time_scale = 1.0
	_trauma = maxf(0.0, _trauma - real_dt * 1.6)
	if camera and is_instance_valid(camera):
		var s := _trauma * _trauma
		camera.h_offset = s * 0.45 * _noise(1.0)
		camera.v_offset = s * 0.45 * _noise(2.7)


func _noise(seed_off: float) -> float:
	var x := _t * 38.0 + seed_off * 17.0
	return sin(x) * 0.6 + sin(x * 2.31 + 1.7) * 0.4


# ------------------------------------------------------------------ static API

static func shake(trauma: float) -> void:
	if inst:
		inst._trauma = minf(1.0, inst._trauma + trauma)


## Freezes the game for a moment (real time), the classic "impact frame".
static func hitstop(seconds: float) -> void:
	if inst == null or not inst.hitstop_enabled:
		return
	var until := Time.get_ticks_msec() / 1000.0 + seconds
	if until > inst._stop_until:
		inst._stop_until = until
		Engine.time_scale = 0.06


static func vibrate(ms: int) -> void:
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms)


## Red flash at the edges of the screen, sized by the share of life lost.
static func hurt(share: float) -> void:
	if inst == null:
		return
	# small stings barely register; big hits really hurt
	shake(clampf(0.08 + share * 2.5, 0.08, 0.7))
	vibrate(int(clampf(25.0 + share * 300.0, 25.0, 120.0)))
	if inst.atmosphere and inst.atmosphere.has_method("hurt_flash"):
		inst.atmosphere.hurt_flash(clampf(0.12 + share * 3.5, 0.12, 1.0))


## One-shot burst of little cubes (blood drops, chitin bits, sparks, dust).
static func burst(parent: Node, pos: Vector3, color: Color, amount := 14, speed := 4.0, up := 0.6, glow := false) -> void:
	if inst == null or parent == null:
		return
	var p := CPUParticles3D.new()
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF  # effects: no shadow passes
	p.mesh = inst._spark_mesh
	p.amount = amount
	p.one_shot = true
	p.explosiveness = 0.95
	p.lifetime = 0.55
	p.direction = Vector3(0, up, 0).normalized() if up > 0.0 else Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = speed * 0.5
	p.initial_velocity_max = speed
	p.gravity = Vector3(0, -14.0, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.6
	var ramp := Gradient.new()
	ramp.set_color(0, color)
	ramp.set_color(1, Color(color.r * 0.5, color.g * 0.5, color.b * 0.5, 0.0))
	p.color_ramp = ramp
	if glow:
		var m := StandardMaterial3D.new()
		m.vertex_color_use_as_albedo = true
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = 3.0
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		p.material_override = m
	parent.add_child(p)
	p.global_position = pos
	p.emitting = true
	p.finished.connect(p.queue_free)


## A stain on the ground that slowly fades (blood stays a while: it's a dark game).
static func splat(parent: Node, pos: Vector3, color: Color, radius := 0.6, life := 25.0) -> void:
	if inst == null or parent == null:
		return
	var c := CylinderMesh.new()
	c.radial_segments = 16
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = 0.01
	c.radial_segments = 10
	var m := FX.mat(Color(color.r * 0.6, color.g * 0.6, color.b * 0.6, 0.85))
	m.roughness = 0.15
	var mi := FX.mesh_instance(c, m)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	inst._splats.append(mi)
	if inst._splats.size() > MAX_SPLATS:
		inst._splats = inst._splats.filter(func(s): return is_instance_valid(s))
	while inst._splats.size() > MAX_SPLATS:
		var old = inst._splats.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	mi.global_position = Vector3(pos.x, 0.025 + inst._rng.randf() * 0.01, pos.z)
	mi.scale = Vector3(0.3, 1, 0.3)
	mi.rotation.y = inst._rng.randf() * TAU
	var tw := mi.create_tween()
	var sx: float = inst._rng.randf_range(0.8, 1.3)
	tw.tween_property(mi, "scale", Vector3(sx, 1, inst._rng.randf_range(0.7, 1.1)), 0.18).set_ease(Tween.EASE_OUT)
	tw.tween_interval(life)
	tw.tween_property(m, "albedo_color:a", 0.0, 3.0)
	tw.tween_callback(mi.queue_free)


## Glowing crescent in front of `pos`, facing `dir` (the weapon's arc).
static func slash(parent: Node, pos: Vector3, dir: Vector3, color: Color, radius := 2.4, spin := false) -> void:
	if inst == null or parent == null:
		return
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = color
	var mi := MeshInstance3D.new()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.mesh = inst._arc_mesh
	mi.material_override = m
	parent.add_child(mi)
	mi.global_position = pos + Vector3(0, 1.0, 0)
	mi.rotation.y = atan2(dir.x, dir.z)
	mi.scale = Vector3.ONE * radius * 0.7
	var tw := mi.create_tween().set_parallel(true)
	if spin:
		mi.scale = Vector3(radius, 1, radius) * 0.9
		tw.tween_property(mi, "rotation:y", mi.rotation.y + TAU, 0.3)
	tw.tween_property(mi, "scale", Vector3.ONE * radius if not spin else Vector3(radius * 1.1, 1, radius * 1.1), 0.14).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.22).set_delay(0.06)
	tw.chain().tween_callback(mi.queue_free)


## Expanding shockwave on the ground.
static func ring(parent: Node, pos: Vector3, color: Color, radius := 2.0, time := 0.35) -> void:
	if inst == null or parent == null:
		return
	var t := TorusMesh.new()
	t.rings = 24
	t.ring_segments = 8
	t.inner_radius = 0.85
	t.outer_radius = 1.0
	t.rings = 24
	t.ring_segments = 4
	var m := FX.glow_mat(color, 3.0)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var mi := FX.mesh_instance(t, m)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = Vector3(pos.x, 0.08, pos.z)
	mi.scale = Vector3(0.2, 0.05, 0.2)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(radius, 0.05, radius), time).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, time)
	tw.chain().tween_callback(mi.queue_free)


## Plays a generated sound at a position (or flat, when pos is null).
static func sfx(sound: String, pos = null, volume_db := 0.0, pitch_var := 0.12) -> void:
	if inst == null or not inst._sounds.has(sound):
		return
	var p: AudioStreamPlayer3D = inst._players[inst._next_player]
	inst._next_player = (inst._next_player + 1) % inst._players.size()
	p.stream = inst._sounds[sound]
	p.volume_db = volume_db
	p.pitch_scale = 1.0 + inst._rng.randf_range(-pitch_var, pitch_var)
	if pos != null:
		p.global_position = pos
	elif inst.camera:
		p.global_position = inst.camera.global_position
	p.play()


# ------------------------------------------------------------------ building blocks

## Flat crescent (120 degrees) as a triangle strip, bright at the leading edge.
func _build_arc() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var n := 16
	var arc := deg_to_rad(130.0)
	for i in n:
		var a0 := -arc / 2.0 + arc * i / n
		var a1 := -arc / 2.0 + arc * (i + 1) / n
		var k0 := float(i) / n
		var k1 := float(i + 1) / n
		var pts := [
			[Vector3(sin(a0), 0, cos(a0)) * 0.55, Color(1, 1, 1, 0.0)],
			[Vector3(sin(a0), 0, cos(a0)), Color(1, 1, 1, 0.9 * k0)],
			[Vector3(sin(a1), 0, cos(a1)), Color(1, 1, 1, 0.9 * k1)],
			[Vector3(sin(a1), 0, cos(a1)) * 0.55, Color(1, 1, 1, 0.0)],
		]
		for idx in [0, 1, 2, 0, 2, 3]:
			st.set_color(pts[idx][1])
			st.add_vertex(pts[idx][0])
	return st.commit()


## Procedural sounds: short PCM buffers made from sines and filtered noise.
func _build_sounds() -> void:
	_sounds["swing"] = _make(0.16, func(t: float, n: float) -> float:
		var env := sin(PI * t / 0.16)
		return n * env * 0.5)  # whoosh: band of noise
	_sounds["hit"] = _make(0.14, func(t: float, n: float) -> float:
		return (sin(TAU * (120.0 - 300.0 * t) * t) * 0.9 + n * 0.5) * exp(-t * 30.0))
	_sounds["crit"] = _make(0.35, func(t: float, n: float) -> float:
		var thud := (sin(TAU * (90.0 - 120.0 * t) * t) + n * 0.6) * exp(-t * 22.0)
		var ring_s := (sin(TAU * 1250.0 * t) + 0.5 * sin(TAU * 1870.0 * t)) * exp(-t * 12.0) * 0.25
		return thud + ring_s)
	_sounds["chitin"] = _make(0.1, func(t: float, n: float) -> float:
		return (n * 0.8 + sin(TAU * 2200.0 * t) * 0.3) * exp(-t * 45.0))  # crunchy insect hit
	_sounds["hurt"] = _make(0.22, func(t: float, n: float) -> float:
		return (sin(TAU * (70.0 + 30.0 * sin(t * 40.0)) * t) + n * 0.3) * exp(-t * 14.0))
	_sounds["death"] = _make(0.45, func(t: float, n: float) -> float:
		return (sin(TAU * (160.0 - 260.0 * t) * t) * 0.6 + n * 0.5) * exp(-t * 7.0))
	_sounds["coin"] = _make(0.25, func(t: float, _n: float) -> float:
		var f := 1500.0 if t < 0.07 else 2000.0
		return sin(TAU * f * t) * exp(-fmod(t, 0.07) * 18.0) * 0.4)
	_sounds["pickup"] = _make(0.2, func(t: float, _n: float) -> float:
		return sin(TAU * (500.0 + 900.0 * t) * t) * exp(-t * 12.0) * 0.4)
	_sounds["levelup"] = _make(0.9, func(t: float, _n: float) -> float:
		var notes := [262.0, 330.0, 392.0, 523.0]
		var i := mini(int(t / 0.12), 3)
		var lt := t - i * 0.12
		return (sin(TAU * notes[i] * t) + 0.3 * sin(TAU * notes[i] * 2.0 * t)) * exp(-lt * 3.0) * 0.35)
	_sounds["warn"] = _make(0.3, func(t: float, n: float) -> float:
		return (n * 0.4 + sin(TAU * 180.0 * t) * 0.3) * sin(PI * t / 0.3) * 0.6)
	_sounds["zap"] = _make(0.4, func(t: float, n: float) -> float:
		return (signf(sin(TAU * 60.0 * t)) * 0.3 + n * 0.6) * exp(-t * 6.0) * (0.6 + 0.4 * sin(TAU * 25.0 * t)))
	_sounds["roar"] = _make(0.8, func(t: float, n: float) -> float:
		var f := 95.0 + 25.0 * sin(t * 9.0)
		return (sin(TAU * f * t) * 0.6 + n * 0.5) * sin(PI * minf(t / 0.8, 1.0)) * 0.8)
	_sounds["whistle"] = _make(1.0, func(t: float, n: float) -> float:
		var f := 1700.0 + 900.0 * sin(PI * minf(t / 0.9, 1.0)) + 25.0 * sin(t * 40.0)
		return (sin(TAU * f * t) * 0.45 + n * 0.06) * sin(PI * minf(t / 1.0, 1.0)))
	_sounds["potion"] = _make(0.35, func(t: float, _n: float) -> float:
		return sin(TAU * (300.0 + 200.0 * sin(t * 60.0)) * t) * exp(-t * 6.0) * 0.35)
	_sounds["click"] = _make(0.07, func(t: float, n: float) -> float:
		return (sin(TAU * 420.0 * t) * 0.6 + n * 0.4) * exp(-t * 70.0) * 0.5)  # wooden UI tick
	# loot drops you should HEAR (Path of Exile / Mu style): jewels shimmer, rares toll
	_sounds["jewel_drop"] = _make(0.9, func(t: float, _n: float) -> float:
		var notes := [1568.0, 2093.0, 2637.0, 3136.0]  # G6 C7 E7 G7, a rising sparkle
		var i := mini(int(t / 0.07), 3)
		var lt := t - i * 0.07
		var bell := sin(TAU * notes[i] * t) + 0.35 * sin(TAU * notes[i] * 2.01 * t)
		var shimmer := sin(TAU * 4186.0 * t) * 0.15 * (0.5 + 0.5 * sin(t * 60.0))
		return (bell * exp(-lt * 9.0) * 0.32 + shimmer * exp(-t * 3.5)))
	_sounds["rare_drop"] = _make(1.1, func(t: float, _n: float) -> float:
		var f := 196.0  # low G: a heavy bronze bell
		var tone := sin(TAU * f * t) + 0.6 * sin(TAU * f * 2.76 * t) + 0.35 * sin(TAU * f * 5.4 * t)
		return tone * exp(-t * 3.2) * 0.35 + sin(TAU * 784.0 * t) * exp(-t * 7.0) * 0.12)
	_sounds["break"] = _make(0.3, func(t: float, n: float) -> float:
		return (n + sin(TAU * 900.0 * t) * 0.5) * exp(-t * 15.0) * 0.8)


func _make(duration: float, f: Callable) -> AudioStreamWAV:
	var count := int(duration * MIX)
	var data := PackedByteArray()
	data.resize(count * 2)
	var lp := 0.0
	for i in count:
		var t := i / MIX
		lp += (_rng.randf_range(-1.0, 1.0) - lp) * 0.35  # slightly soft noise
		var v: float = clampf(f.call(t, lp), -1.0, 1.0)
		# 2 ms fade in/out avoids clicks
		v *= minf(1.0, minf(t / 0.002, (duration - t) / 0.002))
		data.encode_s16(i * 2, int(v * 30000.0))
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_16_BITS
	w.mix_rate = int(MIX)
	w.data = data
	return w
