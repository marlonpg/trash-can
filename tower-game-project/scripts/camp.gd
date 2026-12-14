extends RefCounted
## Builds the survivors' camp: a dark cave lit by one campfire, where people lost in the
## Amazon gathered after finding the tower. The only way out is to climb it.

const FX := preload("res://scripts/fx.gd")
const StairsGate := preload("res://scripts/stairs_gate.gd")

const RADIUS := 15.0
const SPAWN := Vector3(0, 0, 6)

## Interactable NPCs and objects: id -> data.
const NPCS := {
	"blacksmith": {
		"name": "Arumã", "title": "O Ferreiro",
		"pos": Vector3(-7.5, 0, -2.5), "color": Color(0.35, 0.25, 0.18), "prompt": "TALK", "model": "blacksmith",
	},
	"merchant": {
		"name": "Ubirajara", "title": "O Comerciante",
		"pos": Vector3(7.5, 0, -2.5), "color": Color(0.2, 0.3, 0.35), "prompt": "TALK", "model": "trader",
	},
	"healer": {
		"name": "Potira", "title": "A Curandeira",
		"pos": Vector3(-5.5, 0, 6.5), "color": Color(0.4, 0.32, 0.4), "prompt": "TALK", "model": "healer",
	},
	"vault": {
		"name": "Baú dos Sobreviventes", "title": "Vault · safe from death",
		"pos": Vector3(6.5, 0, 6.5), "color": Color(0.35, 0.22, 0.1), "prompt": "OPEN",
	},
	"gate": {
		"name": "The Tower", "title": "",
		"pos": Vector3(0, 0, -12.6), "color": Color(0.3, 0.8, 0.7), "prompt": "CLIMB",
	},
}

## Survivors who just sit by the fire and mutter.
const SURVIVORS := [
	{"pos": Vector3(3.2, 0, 2.2), "color": Color(0.3, 0.28, 0.2),
		"lines": ["Three rainy seasons I've been in this cave...", "Every floor you climb, the forest gets angrier."]},
	{"pos": Vector3(-2.8, 0, 2.8), "color": Color(0.25, 0.2, 0.2), "model": "survivor_b",
		"lines": ["My brother climbed last moon. His torch never came back down.", "Don't follow the backwards footprints, friend."]},
	{"pos": Vector3(1.5, 0, -3.2), "color": Color(0.22, 0.25, 0.3),
		"lines": ["They say the top of the tower opens to the sky. Nobody has seen it.", "Hear that whistling? Pretend you didn't."]},
]


## Builds the camp under `root`. Returns {"fire_light": OmniLight3D, "survivors": Array[Node3D]}.
static func build(root: Node3D, rng: RandomNumberGenerator) -> Dictionary:
	_ground(root)
	_cave_walls(root, rng)
	var fire_light := _campfire(root)
	_tents(root)
	for id in NPCS:
		var d: Dictionary = NPCS[id]
		if id == "gate":
			_tower_gate(root, d["pos"])
		elif id == "vault":
			_vault_chest(root, d)
		else:
			_npc(root, d)
	_props(root)
	var survivors: Array = []
	for s in SURVIVORS:
		survivors.append(_survivor(root, s))
	return {"fire_light": fire_light, "survivors": survivors}


## Instances assets/models/camp/<id>.glb under parent (null when the model is missing).
static func _model(parent: Node3D, id: String, pos: Vector3, scale: float, dir := "res://assets/models/camp/") -> Node3D:
	if id == "":
		return null
	var path := dir + id + ".glb"
	if not ResourceLoader.exists(path):
		return null
	var n: Node3D = (load(path) as PackedScene).instantiate()
	n.position = pos
	n.scale = Vector3.ONE * scale
	parent.add_child(n)
	return n


static func _static_body(root: Node3D, pos: Vector3, shape: Shape3D, shape_offset := Vector3.ZERO) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = FX.LAYER_WORLD
	body.collision_mask = 0
	body.position = pos
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.position = shape_offset
	body.add_child(cs)
	root.add_child(body)
	return body


static func _ground(root: Node3D) -> void:
	var disc := CylinderMesh.new()
	disc.radial_segments = 40
	disc.top_radius = RADIUS + 3.0
	disc.bottom_radius = RADIUS + 3.0
	disc.height = 0.5
	root.add_child(FX.mesh_instance(disc, FX.mat(Color(0.17, 0.15, 0.13)), Vector3(0, -0.25, 0)))
	# trampled dirt around the fire
	var dirt := CylinderMesh.new()
	dirt.radial_segments = 40
	dirt.top_radius = 5.0
	dirt.bottom_radius = 5.0
	dirt.height = 0.02
	root.add_child(FX.mesh_instance(dirt, FX.mat(Color(0.22, 0.17, 0.12)), Vector3(0, 0.01, 0)))


## A ring of boulders: the cave's walls. A gap at the north leads to the tower.
static func _cave_walls(root: Node3D, rng: RandomNumberGenerator) -> void:
	var rock := FX.mat(Color(0.24, 0.22, 0.2))
	var count := 34
	for i in count:
		var a := TAU * i / count
		var dir := Vector3(sin(a), 0, cos(a))
		# leave an opening towards the tower gate (north = -Z)
		if dir.z < -0.97:
			continue
		var r := rng.randf_range(1.6, 2.6)
		var pos := dir * (RADIUS + rng.randf_range(-0.5, 0.8))
		var sphere := SphereShape3D.new()
		sphere.radius = r
		var body := _static_body(root, pos, sphere, Vector3(0, r * 0.5, 0))
		body.rotation.y = atan2(-dir.x, -dir.z) + rng.randf_range(-0.4, 0.4)
		var rock_node := _model(body, "cave_rock", Vector3(0, 0, 0), r * 0.85)
		if rock_node:
			rock_node.scale.y *= rng.randf_range(0.8, 1.3)
		else:
			var m := FX.mesh_instance(FX.sphere(r), rock, Vector3(0, r * 0.5, 0))
			m.scale = Vector3(1.0, rng.randf_range(0.8, 1.4), 1.0)
			body.add_child(m)
	# stalagmites
	for i in 18:
		var a := rng.randf_range(0, TAU)
		var d := rng.randf_range(9.0, RADIUS - 1.5)
		var pos := Vector3(sin(a) * d, 0, cos(a) * d)
		if pos.distance_to(NPCS["gate"]["pos"]) < 4.0:
			continue
		var cone := CylinderMesh.new()
		cone.radial_segments = 16
		cone.top_radius = 0.0
		cone.bottom_radius = rng.randf_range(0.25, 0.6)
		cone.height = rng.randf_range(0.8, 2.0)
		root.add_child(FX.mesh_instance(cone, rock, pos + Vector3(0, cone.height * 0.5, 0)))


static func _campfire(root: Node3D) -> OmniLight3D:
	var cyl := CylinderShape3D.new()
	cyl.radius = 1.0
	cyl.height = 1.0
	var body := _static_body(root, Vector3.ZERO, cyl, Vector3(0, 0.5, 0))
	var stone := FX.mat(Color(0.3, 0.28, 0.25))
	for i in 10:
		var a := TAU * i / 10.0
		body.add_child(FX.mesh_instance(FX.sphere(0.22), stone, Vector3(sin(a), 0.1, cos(a)) * 1.0))
	var wood := FX.mat(Color(0.2, 0.12, 0.07))
	for i in 4:
		var lg := FX.mesh_instance(FX.box(Vector3(0.18, 0.18, 1.3)), wood, Vector3(0, 0.2, 0))
		lg.rotation = Vector3(0.4, TAU * i / 4.0, 0)
		body.add_child(lg)
	var flame := FX.glow_mat(Color(1.0, 0.45, 0.08), 6.0)
	for i in 5:
		var c := CylinderMesh.new()
		c.radial_segments = 16
		c.top_radius = 0.0
		c.bottom_radius = 0.22
		c.height = 0.9 + 0.15 * (i % 2)
		var off := Vector3(sin(i * 1.3) * 0.25, 0.65, cos(i * 1.3) * 0.25)
		body.add_child(FX.mesh_instance(c, flame, off))
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.25)
	light.omni_range = 13.0
	light.light_energy = 3.5
	light.shadow_enabled = true
	light.position = Vector3(0, 1.6, 0)
	body.add_child(light)
	return light


static func _tents(root: Node3D) -> void:
	var cloth := FX.mat(Color(0.3, 0.26, 0.18))
	for t in [[Vector3(-9.5, 0, 4.5), 0.8], [Vector3(9.5, 0, 4.5), -0.8], [Vector3(5.5, 0, 9.5), -2.4]]:
		var tent := Node3D.new()
		tent.position = t[0]
		tent.rotation.y = t[1]
		root.add_child(tent)
		if _model(tent, "tent", Vector3.ZERO, 1.2):
			continue
		for side in [-1, 1]:
			var panel := FX.mesh_instance(FX.box(Vector3(1.6, 0.05, 2.4)), cloth, Vector3(0.55 * side, 0.75, 0))
			panel.rotation.z = -0.95 * side
			tent.add_child(panel)


static func _npc(root: Node3D, d: Dictionary) -> void:
	var cap := CapsuleShape3D.new()
	cap.radius = 0.5
	cap.height = 1.8
	var body := _static_body(root, d["pos"], cap, Vector3(0, 0.9, 0))
	body.rotation.y = atan2(-d["pos"].x, -d["pos"].z)  # face the fire
	if not _model(body, d.get("model", ""), Vector3.ZERO, 1.05):
		body.add_child(FX.mesh_instance(FX.capsule(0.45, 1.6), FX.mat(d["color"]), Vector3(0, 0.8, 0)))
		body.add_child(FX.mesh_instance(FX.sphere(0.3), FX.mat(Color(0.7, 0.55, 0.42)), Vector3(0, 1.8, 0)))
	var lantern := OmniLight3D.new()
	lantern.light_color = Color(1.0, 0.7, 0.4)
	lantern.omni_range = 4.0
	lantern.light_energy = 1.2
	lantern.position = Vector3(0.6, 1.4, 0.4)
	body.add_child(lantern)
	body.add_child(FX.mesh_instance(FX.box(Vector3(0.16, 0.22, 0.16)), FX.glow_mat(Color(1.0, 0.7, 0.3), 3.0), Vector3(0.6, 1.1, 0.4)))
	_name_label(body, d["name"], d["title"], 2.4)


## The vault: a heavy iron-bound chest under a lantern, away from the trader.
static func _vault_chest(root: Node3D, d: Dictionary) -> void:
	var box := BoxShape3D.new()
	box.size = Vector3(1.6, 1.0, 1.0)
	var body := _static_body(root, d["pos"], box, Vector3(0, 0.5, 0))
	body.rotation.y = atan2(-d["pos"].x, -d["pos"].z)
	if not _model(body, "vault_chest", Vector3.ZERO, 1.0):
		var wood := FX.mat(d["color"])
		body.add_child(FX.mesh_instance(FX.box(Vector3(1.6, 0.8, 1.0)), wood, Vector3(0, 0.4, 0)))
		body.add_child(FX.mesh_instance(FX.box(Vector3(1.65, 0.3, 1.05)), wood, Vector3(0, 0.95, 0)))
	var lantern := OmniLight3D.new()
	lantern.light_color = Color(1.0, 0.7, 0.4)
	lantern.omni_range = 4.0
	lantern.light_energy = 1.2
	lantern.position = Vector3(0.9, 1.8, 0.3)
	body.add_child(lantern)
	body.add_child(FX.mesh_instance(FX.box(Vector3(0.16, 0.22, 0.16)), FX.glow_mat(Color(1.0, 0.7, 0.3), 3.0), Vector3(0.9, 1.5, 0.3)))
	_name_label(body, d["name"], "Vault", 2.2)


static func _name_label(parent: Node3D, n: String, title: String, height: float) -> void:
	var l := Label3D.new()
	l.text = n if title == "" else "%s\n%s" % [n, title]
	l.font_size = 40
	l.outline_size = 10
	l.modulate = Color(0.95, 0.85, 0.6, 0.0)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.pixel_size = 0.0055
	l.position = Vector3(0, height, 0)
	l.add_to_group("camp_name")  # main fades these in only near the hero, so they never cover the HUD
	parent.add_child(l)


## The Tower gate: the same carved arch as the stairs, set into the cave wall at the north.
static func _tower_gate(root: Node3D, pos: Vector3) -> void:
	var gate := StairsGate.build(root, pos, Vector3.BACK, Color(0.3, 0.9, 0.8))
	# the rock behind the arch closes the gap in the cave wall
	var box := BoxShape3D.new()
	box.size = Vector3(7.0, 4.0, 3.0)
	_static_body(root, pos + Vector3(0, 0, -2.4), box, Vector3(0, 2.0, 0))
	_name_label(gate, "THE TOWER", "The only way out", 4.3)


static func _props(root: Node3D) -> void:
	var b: Vector3 = NPCS["blacksmith"]["pos"]
	var iron := FX.mat(Color(0.2, 0.2, 0.22))
	var box := BoxShape3D.new()
	box.size = Vector3(1.0, 0.8, 0.6)
	var anvil := _static_body(root, b + Vector3(1.4, 0, 0.8), box, Vector3(0, 0.4, 0))
	anvil.rotation.y = atan2(-b.x, -b.z)
	if _model(anvil, "forge", Vector3.ZERO, 1.1):
		var coals := OmniLight3D.new()  # the coal basin glows on the old man
		coals.light_color = Color(1.0, 0.35, 0.08)
		coals.light_energy = 1.2
		coals.omni_range = 3.5
		coals.position = Vector3(-1.0, 0.7, 0.15)
		anvil.add_child(coals)
	else:
		anvil.add_child(FX.mesh_instance(FX.box(Vector3(1.0, 0.8, 0.6)), iron, Vector3(0, 0.4, 0)))
		anvil.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 0.15, 0.35)), FX.glow_mat(Color(1.0, 0.3, 0.05), 4.0), Vector3(0, 0.85, 0)))
	var m: Vector3 = NPCS["merchant"]["pos"]
	var crate := FX.mat(Color(0.35, 0.25, 0.14))
	for o in [Vector3(-1.3, 0, 0.9), Vector3(-1.2, 0, -0.5), Vector3(-1.25, 0.8, 0.2)]:
		root.add_child(FX.mesh_instance(FX.box(Vector3(0.75, 0.75, 0.75)), crate, m + o + Vector3(0, 0.38, 0)))
	var canoe := Node3D.new()
	canoe.position = m + Vector3(1.7, 0, 1.5)
	canoe.rotation.y = 0.3
	root.add_child(canoe)
	if not _model(canoe, "canoe_wreck", Vector3.ZERO, 1.0, "res://assets/models/props/"):
		canoe.add_child(FX.mesh_instance(FX.box(Vector3(0.8, 0.35, 3.5)), FX.mat(Color(0.3, 0.2, 0.1)), Vector3(0, 0.18, 0)))
	var h: Vector3 = NPCS["healer"]["pos"]
	var herb := FX.glow_mat(Color(0.4, 0.9, 0.4), 1.5)
	for i in 4:
		root.add_child(FX.mesh_instance(FX.sphere(0.15), herb, h + Vector3(1.0 + i * 0.25, 0.15, 0.8)))


static func _survivor(root: Node3D, s: Dictionary) -> Node3D:
	var n := Node3D.new()
	n.position = s["pos"]
	n.rotation.y = atan2(-s["pos"].x, -s["pos"].z)
	root.add_child(n)
	# sitting on a log by the fire, two kinds of weary
	if not _model(n, s.get("model", "survivor_a"), Vector3.ZERO, 1.0):
		n.add_child(FX.mesh_instance(FX.capsule(0.4, 1.0), FX.mat(s["color"]), Vector3(0, 0.5, 0)))
		n.add_child(FX.mesh_instance(FX.sphere(0.27), FX.mat(Color(0.6, 0.48, 0.38)), Vector3(0, 1.15, 0.12)))
	var lbl := Label3D.new()
	lbl.font_size = 34
	lbl.outline_size = 10
	lbl.modulate = Color(0.95, 0.9, 0.78, 0.0)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.fixed_size = false
	lbl.pixel_size = 0.0055
	lbl.position = Vector3(0, 1.75, 0)
	lbl.width = 520
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	n.add_child(lbl)
	n.set_meta("lines", s["lines"])
	n.set_meta("label", lbl)
	n.set_meta("cooldown", 0.0)
	return n
