extends RefCounted
## Ground markers that warn the player where an attack will land (Diablo 3 / Lost Ark style).
## A dim outline shows the whole danger area; a brighter fill grows inside it and the hit
## happens when the fill is complete. Shapes: cone (bites, swings), line (dashes, shots),
## circle (slams, eruptions). Each returns the marker node, which frees itself.

const FX := preload("res://scripts/fx.gd")

const COLOR := Color(1.0, 0.12, 0.05)
const OUTLINE_ALPHA := 0.22
const FILL_ALPHA := 0.42
const HEIGHT := 0.04


static func _mat(alpha: float, color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.no_depth_test = false
	m.albedo_color = Color(color.r, color.g, color.b, alpha)
	m.render_priority = 1
	return m


## Flat sector in the XZ plane pointing to local +Z.
static func _sector_mesh(radius: float, arc_deg: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steps := maxi(6, int(arc_deg / 8.0))
	var half := deg_to_rad(arc_deg) / 2.0
	for i in steps:
		var a0 := -half + 2.0 * half * i / steps
		var a1 := -half + 2.0 * half * (i + 1) / steps
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(Vector3(sin(a0), 0, cos(a0)) * radius)
		st.add_vertex(Vector3(sin(a1), 0, cos(a1)) * radius)
	return st.commit()


## Rectangle from the origin along local +Z.
static func _rect_mesh(width: float, length: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w := width / 2.0
	for v in [Vector3(-w, 0, 0), Vector3(w, 0, 0), Vector3(w, 0, length),
			Vector3(-w, 0, 0), Vector3(w, 0, length), Vector3(-w, 0, length)]:
		st.add_vertex(v)
	return st.commit()


static func _spawn(parent: Node, pos: Vector3, dir: Vector3, outline: Mesh, fill: Mesh,
		duration: float, grow: Vector3, color: Color) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	root.global_position = Vector3(pos.x, HEIGHT, pos.z)
	if dir.length() > 0.01:
		root.rotation.y = atan2(dir.x, dir.z)
	var o := MeshInstance3D.new()
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	o.mesh = outline
	o.material_override = _mat(OUTLINE_ALPHA, color)
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(o)
	var f := MeshInstance3D.new()
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.mesh = fill
	f.material_override = _mat(FILL_ALPHA, color)
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.position.y = 0.005
	f.scale = grow
	root.add_child(f)
	var tw := root.create_tween()
	tw.tween_property(f, "scale", Vector3.ONE, duration)
	tw.tween_callback(root.queue_free)
	return root


## Cone in front of `pos` (a bite or a swing). Fills from the center outwards.
static func cone(parent: Node, pos: Vector3, dir: Vector3, radius: float, arc_deg: float,
		duration: float, color := COLOR) -> Node3D:
	var m := _sector_mesh(radius, arc_deg)
	return _spawn(parent, pos, dir, m, m, duration, Vector3(0.05, 1, 0.05), color)


## Strip from `pos` along `dir` (a dash or a thrown projectile). Fills from the start.
static func line(parent: Node, pos: Vector3, dir: Vector3, length: float, width: float,
		duration: float, color := COLOR) -> Node3D:
	var m := _rect_mesh(width, length)
	return _spawn(parent, pos, dir, m, m, duration, Vector3(1, 1, 0.02), color)


## Circle around `pos` (a slam or something erupting from the ground).
static func circle(parent: Node, pos: Vector3, radius: float, duration: float, color := COLOR) -> Node3D:
	var m := _sector_mesh(radius, 360.0)
	return _spawn(parent, pos, Vector3.ZERO, m, m, duration, Vector3(0.05, 1, 0.05), color)


## Hit tests matching the shapes, so what you see is exactly what hits you.
static func in_cone(target: Vector3, pos: Vector3, dir: Vector3, radius: float, arc_deg: float, slack := 0.4) -> bool:
	var to := Vector3(target.x - pos.x, 0, target.z - pos.z)
	if to.length() > radius + slack:
		return false
	if to.length() < 0.6:
		return true
	return rad_to_deg(Vector3(dir.x, 0, dir.z).normalized().angle_to(to.normalized())) <= arc_deg / 2.0 + 8.0


static func in_line(target: Vector3, pos: Vector3, dir: Vector3, length: float, width: float, slack := 0.4) -> bool:
	var d := Vector3(dir.x, 0, dir.z).normalized()
	var to := Vector3(target.x - pos.x, 0, target.z - pos.z)
	var along := to.dot(d)
	var side := (to - d * along).length()
	return along >= -slack and along <= length + slack and side <= width / 2.0 + slack
