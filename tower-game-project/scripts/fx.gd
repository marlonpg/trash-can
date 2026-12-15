extends RefCounted
## Small shared helpers: materials, placeholder meshes, floating damage numbers.

## Camera yaw for the isometric view (45 degrees, like classic ARPGs).
## Camera yaw: 45 degrees, so the world reads as a diamond (like Mu Online maps).
## The joystick is rotated by the same angle, so screen-up is always "up".
const CAM_YAW := PI / 4.0

const LAYER_WORLD := 1
const LAYER_PLAYER := 2
const LAYER_ENEMY := 4


## True if nothing solid (thickets, trees, walls) stands between a and b, at chest height.
## Used for monster sight and so no attack goes through the forest.
static func los(node: Node3D, a: Vector3, b: Vector3) -> bool:
	if node == null or not node.is_inside_tree():
		return true
	var q := PhysicsRayQueryParameters3D.create(Vector3(a.x, 0.9, a.z), Vector3(b.x, 0.9, b.z), LAYER_WORLD)
	return node.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


static func mat(color: Color, unshaded := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	if color.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static func mesh_instance(mesh: Mesh, material: Material, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material
	mi.position = pos
	return mi


static func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func capsule(radius: float, height: float) -> CapsuleMesh:
	var c := CapsuleMesh.new()
	c.radius = radius
	c.height = height
	c.radial_segments = 12  # low-poly look, and phones pay per triangle (default is 64)
	c.rings = 3
	return c


static func sphere(radius: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2.0
	s.radial_segments = 12  # the default 64 x 32 is ~4000 triangles per pebble
	s.rings = 6
	return s


## Emissive material that glows in the dark (eyes, runes, embers).
static func glow_mat(color: Color, energy := 4.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


## Floating text that rises and fades (damage numbers, "+12 gold", etc).
## `pop`: punches in big, then settles (crits and hits on the hero).
static func floating_text(parent: Node, pos: Vector3, text: String, color: Color, size := 48, pop := false) -> void:
	var l := Label3D.new()
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	l.text = text
	l.modulate = color
	l.font_size = size
	l.outline_size = 10
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.01
	parent.add_child(l)
	l.global_position = pos + Vector3(randf_range(-0.3, 0.3), 0, randf_range(-0.3, 0.3))
	var tw := l.create_tween()
	tw.set_parallel(true)
	if pop:
		l.scale = Vector3.ONE * 1.9
		tw.tween_property(l, "scale", Vector3.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		l.outline_modulate = Color(0.15, 0, 0)
	var drift := randf_range(-0.6, 0.6)
	tw.tween_property(l, "global_position:x", l.global_position.x + drift, 0.8)
	tw.tween_property(l, "global_position:y", pos.y + 1.4, 0.8).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tw.tween_property(l, "modulate:a", 0.0, 0.8).set_delay(0.3)
	tw.chain().tween_callback(l.queue_free)


## Flat circle on the ground used to telegraph attacks (boss AoE, etc).
static func ground_circle(radius: float, color: Color) -> MeshInstance3D:
	var c := CylinderMesh.new()
	c.radial_segments = 16
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = 0.05
	var mi := mesh_instance(c, mat(color, true))
	return mi
