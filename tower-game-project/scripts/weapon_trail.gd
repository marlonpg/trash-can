extends MeshInstance3D
## Ribbon that follows the real blade: every frame it samples two points on the
## equipped weapon (near the hilt and at the tip, along the item's local +Y, which
## is the blade axis by the art convention) and draws the last few samples as a
## fading additive strip. Call `emit_for(seconds)` when a swing starts.

const LIFE := 0.16        # how long a sample stays on screen
const MAX_SAMPLES := 24

var color := Color(1, 1, 1)
## Brighter, longer ribbon (the spin skill).
var heavy := false
## Node the blade belongs to (the weapon model on the hand socket).
var source: Node3D

var _samples: Array = []  # [base: Vector3, tip: Vector3, age: float]
var _emit_time := 0.0
var _imesh := ImmediateMesh.new()
var _blade := Vector2(0.15, 0.8)  # (hilt end, tip) along +Y in the weapon's space
var _blade_of := 0


func _ready() -> void:
	top_level = true
	mesh = _imesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = false
	material_override = m


func emit_for(seconds: float) -> void:
	_emit_time = maxf(_emit_time, seconds)


func is_emitting() -> bool:
	return _emit_time > 0.0


func _process(delta: float) -> void:
	global_transform = Transform3D.IDENTITY
	for s in _samples:
		s[2] += delta
	_samples = _samples.filter(func(s): return s[2] < LIFE * (1.6 if heavy else 1.0))
	if _emit_time > 0.0:
		_emit_time -= delta
		if is_instance_valid(source) and source.is_inside_tree():
			_measure_blade()
			var xf := source.global_transform
			_samples.push_front([xf * Vector3(0, _blade.x, 0), xf * Vector3(0, _blade.y, 0), 0.0])
			if _samples.size() > MAX_SAMPLES:
				_samples.resize(MAX_SAMPLES)
	_rebuild()


## Find how long the blade is from the weapon model's meshes (once per weapon).
func _measure_blade() -> void:
	if _blade_of == source.get_instance_id():
		return
	_blade_of = source.get_instance_id()
	var inv := source.global_transform.affine_inverse()
	var top := 0.0
	for mi in source.find_children("*", "MeshInstance3D", true, false):
		var box: AABB = (inv * (mi as MeshInstance3D).global_transform) * (mi as MeshInstance3D).get_aabb()
		top = maxf(top, box.end.y)
	if top > 0.2:
		_blade = Vector2(top * 0.28, top * 1.05)


func _rebuild() -> void:
	_imesh.clear_surfaces()
	if _samples.size() < 2:
		return
	var life := LIFE * (1.6 if heavy else 1.0)
	var bright := 1.6 if heavy else 1.0
	_imesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for s in _samples:
		var k: float = 1.0 - s[2] / life
		var a: float = k * k * 0.85 * bright
		_imesh.surface_set_color(Color(color.r, color.g, color.b, 0.0))
		_imesh.surface_add_vertex(s[0])
		_imesh.surface_set_color(Color(color.r * bright, color.g * bright, color.b * bright, a).lerp(Color(1, 1, 1, a), 0.35 * k))
		_imesh.surface_add_vertex(s[1])
	_imesh.surface_end()
