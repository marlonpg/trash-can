extends RefCounted
## The way up: a carved stone arch in a rock outcrop, steps climbing into a pitch-black passage
## (assets/models/props/stairs_gate.glb, art/scripts/props.py build_stairs_gate).
## Used for the stairs at the end of each floor and for the Tower gate in the camp.
## The doorway is at the node origin; the outcrop extends behind it (-Z), the steps in front (+Z).

const FX := preload("res://scripts/fx.gd")
const MODEL := "res://assets/models/props/stairs_gate.glb"


## facing: direction the doorway looks at (toward where the hero comes from).
## Returns the gate node; set_runes(gate, color) recolours the carved runes.
static func build(parent: Node3D, pos: Vector3, facing: Vector3, rune_color: Color, label := "") -> Node3D:
	var gate := Node3D.new()
	gate.position = pos
	facing.y = 0.0
	if facing.length() < 0.01:
		facing = Vector3.BACK
	gate.rotation.y = atan2(facing.x, facing.z)
	parent.add_child(gate)
	var scene: PackedScene = load(MODEL) if ResourceLoader.exists(MODEL) else null
	if scene:
		var model: Node3D = scene.instantiate()
		gate.add_child(model)
		_blacken_void(model)
	else:  # fallback: plain stone frame around a black void
		var stone := FX.mat(Color(0.25, 0.23, 0.2))
		for side in [-1.0, 1.0]:
			gate.add_child(FX.mesh_instance(FX.box(Vector3(0.42, 2.6, 0.5)), stone, Vector3(side, 1.3, 0)))
		gate.add_child(FX.mesh_instance(FX.box(Vector3(2.6, 0.42, 0.6)), stone, Vector3(0, 2.8, 0)))
		gate.add_child(FX.mesh_instance(FX.box(Vector3(1.6, 2.6, 0.1)), FX.mat(Color.BLACK), Vector3(0, 1.3, -0.3)))
	# carved runes on the keystone and the pillars: the only coloured light of the gate
	var rune := FX.glow_mat(rune_color, 3.0)
	gate.set_meta("rune_mat", rune)
	gate.add_child(FX.mesh_instance(FX.box(Vector3(0.26, 0.2, 0.04)), rune, Vector3(0, 3.08, 0.46)))
	for side in [-1.0, 1.0]:
		for y in [0.9, 1.6]:
			gate.add_child(FX.mesh_instance(FX.box(Vector3(0.14, 0.24, 0.04)), rune, Vector3(side * 0.98, y, 0.38)))
	var glow := OmniLight3D.new()
	glow.light_color = rune_color
	glow.omni_range = 3.0
	glow.light_energy = 0.6
	glow.position = Vector3(0, 2.4, 1.0)
	gate.add_child(glow)
	gate.set_meta("rune_light", glow)
	# two braziers on the steps: a warm beacon in the dark
	var stone := FX.mat(Color(0.2, 0.18, 0.16))
	for side in [-1.7, 1.7]:
		gate.add_child(FX.mesh_instance(FX.box(Vector3(0.45, 0.8, 0.45)), stone, Vector3(side, 0.4, 0.9)))
		gate.add_child(FX.mesh_instance(FX.sphere(0.2), FX.glow_mat(Color(1.0, 0.45, 0.1), 5.0), Vector3(side, 0.95, 0.9)))
	var fire := OmniLight3D.new()
	fire.light_color = Color(1.0, 0.5, 0.2)
	fire.omni_range = 6.0
	fire.light_energy = 1.4
	fire.position = Vector3(0, 1.6, 1.6)
	gate.add_child(fire)
	if label != "":
		var lbl := Label3D.new()
		lbl.text = label
		lbl.modulate = Color(0.75, 0.7, 0.6)
		lbl.font_size = 40
		lbl.outline_size = 10
		lbl.pixel_size = 0.007
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.position = Vector3(0, 4.9, 0.4)
		gate.add_child(lbl)
	return gate


## The passage must read as pure darkness: no light, no fog tint on the "Void" surfaces.
static func _blacken_void(model: Node) -> void:
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	black.disable_fog = true
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		var mesh: Mesh = mi.mesh
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m and m.resource_name.begins_with("Void"):
				mi.set_surface_override_material(i, black)


static func set_runes(gate: Node3D, color: Color) -> void:
	if gate == null or not gate.has_meta("rune_mat"):
		return
	var m: StandardMaterial3D = gate.get_meta("rune_mat")
	m.albedo_color = color
	m.emission = color
	var l: OmniLight3D = gate.get_meta("rune_light")
	l.light_color = color
