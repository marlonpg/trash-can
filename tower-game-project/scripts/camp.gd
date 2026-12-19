extends RefCounted
## Builds the survivors' camp: a dark cave lit by one campfire, where people lost in the
## Amazon gathered after finding the tower. The only way out is to climb it.

const FX := preload("res://scripts/fx.gd")
const StairsGate := preload("res://scripts/stairs_gate.gd")
const LevelArt := preload("res://scripts/level_art.gd")

const RADIUS := 15.0
## The camp is always built from this seed: every player (and the server's walk map,
## tools/export_walk_map.gd) sees the same rocks in the same places.
const SEED := 20261219
const SPAWN := Vector3(0, 0, 6)
## A spring under a crack in the ceiling (moonlight falls into it).
const POOL := Vector3(-9.6, 0, -6.8)
const POOL_R := 1.7
## The cave floor: rock and packed dirt, worn paths, damp spots (same shader as the tower floors).
const FLOOR_THEME := {"ground": Color(0.25, 0.2, 0.16), "moss": Color(0.09, 0.11, 0.06), "ferns": 0.05, "wet": 0.55}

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
	_details(root, rng)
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


## Rock floor with packed dirt: trampled around the fire and along the paths people walk every
## day (to each NPC and to the Tower), mossy and damp near the walls, a muddy bank at the spring.
static func _ground(root: Node3D) -> void:
	var disc := CylinderMesh.new()
	disc.radial_segments = 48
	disc.top_radius = RADIUS + 6.0
	disc.bottom_radius = RADIUS + 6.0
	disc.height = 0.5
	var mat := LevelArt.ground_material(FLOOR_THEME)
	var size := (RADIUS + 6.0) * 2.0
	var origin := Vector2(-size * 0.5, -size * 0.5)
	LevelArt.set_ground_masks(mat, _paths_mask(size, origin), _pool_mask(size, origin), Vector2(size, size), FLOOR_THEME)
	mat.set_shader_parameter("mask_origin", origin)
	mat.set_shader_parameter("trail_color", Color(0.2, 0.14, 0.09))
	root.add_child(FX.mesh_instance(disc, mat, Vector3(0, -0.25, 0)))


const MASK_PX := 160


static func _mask_image() -> Image:
	var img := Image.create(MASK_PX, MASK_PX, false, Image.FORMAT_L8)
	img.fill(Color(0, 0, 0))
	return img


static func _paint(img: Image, size: float, origin: Vector2, at: Vector2, radius: float, value := 1.0) -> void:
	var px := MASK_PX / size
	var c := (at - origin) * px
	var r := radius * px
	for y in range(maxi(0, int(c.y - r - 1)), mini(MASK_PX, int(c.y + r + 2))):
		for x in range(maxi(0, int(c.x - r - 1)), mini(MASK_PX, int(c.x + r + 2))):
			var d := Vector2(x + 0.5, y + 0.5).distance_to(c) / r
			if d <= 1.0:
				var v := value * (1.0 - smoothstep(0.6, 1.0, d))
				img.set_pixel(x, y, Color(maxf(img.get_pixel(x, y).r, v), 0, 0))


## Worn paths: a circle of beaten earth around the fire, and a path to everything people use.
static func _paths_mask(size: float, origin: Vector2) -> ImageTexture:
	var img := _mask_image()
	_paint(img, size, origin, Vector2.ZERO, 4.6)
	var goals: Array = [Vector2(SPAWN.x, SPAWN.z), Vector2(POOL.x, POOL.z) * 0.85]
	for id in NPCS:
		var p: Vector3 = NPCS[id]["pos"]
		goals.append(Vector2(p.x, p.z))
	for g in goals:
		var steps := int(g.length() / 0.4)
		for i in steps + 1:
			var t := float(i) / maxf(1.0, steps)
			# paths wander a little, like real ones
			var side := Vector2(-g.y, g.x).normalized() * sin(t * PI * 2.0 + g.x) * 0.5
			_paint(img, size, origin, g * t + side * sin(t * PI), 0.95)
		_paint(img, size, origin, g, 1.7)
	return ImageTexture.create_from_image(img)


static func _pool_mask(size: float, origin: Vector2) -> ImageTexture:
	var img := _mask_image()
	_paint(img, size, origin, Vector2(POOL.x, POOL.z), POOL_R + 0.9)
	return ImageTexture.create_from_image(img)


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
	# the rock rises behind them: a second, taller ring (looks only, beyond reach)
	for i in 26:
		var a := TAU * (i + 0.5) / 26.0
		var dir := Vector3(sin(a), 0, cos(a))
		if dir.z < -0.9:
			continue  # the tower gate's own rock
		var r := rng.randf_range(2.4, 3.4)
		var back := _model(root, "cave_rock", dir * (RADIUS + 2.6 + rng.randf_range(0.0, 1.2)), r)
		if back:
			back.rotation.y = rng.randf_range(0, TAU)
			back.scale.y *= rng.randf_range(1.6, 2.4)
			_no_shadow(back)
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


static func _no_shadow(n: Node) -> void:
	if n is GeometryInstance3D:
		n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for c in n.get_children():
		_no_shadow(c)


## Places one of the forest props (assets/models/props) without shadows (small things).
static func _prop(root: Node3D, id: String, pos: Vector3, scale: float, rot := 0.0) -> Node3D:
	var n := _model(root, id, pos, scale, "res://assets/models/props/")
	if n:
		n.rotation.y = rot
		_no_shadow(n)
	return n


## A random spot in the ring between `r0` and `r1` that is not in front of anything people use.
static func _free_spot(rng: RandomNumberGenerator, r0: float, r1: float, taken: Array) -> Vector3:
	for attempt in 30:
		var a := rng.randf_range(0, TAU)
		var p := Vector3(sin(a), 0, cos(a)) * rng.randf_range(r0, r1)
		var ok := p.distance_to(NPCS["gate"]["pos"]) > 4.5 and p.distance_to(POOL) > POOL_R + 1.2
		for id in NPCS:
			ok = ok and p.distance_to(NPCS[id]["pos"]) > 2.8
		for t in taken:
			ok = ok and p.distance_to(t) > 1.4
		if ok:
			taken.append(p)
			return p
	return Vector3.INF


## Everything that makes it a place people live in: seats and firewood by the fire, bedrolls,
## clutter along the walls (rocks, glowing mushrooms, roots, webs, an old climber's bones), the
## spring under a crack of moonlight, braziers at the Tower gate, embers and dust in the air.
static func _details(root: Node3D, rng: RandomNumberGenerator) -> void:
	var taken: Array = []
	# --- around the fire: log seats and a pile of firewood
	for l in [[Vector3(0.2, 0, 2.7), 1.45], [Vector3(-2.4, 0, -1.4), 0.5], [Vector3(2.6, 0, -0.9), -0.6]]:
		_prop(root, "log", l[0], 0.55, l[1])
	var wood := FX.mat(Color(0.22, 0.13, 0.07))
	var pile := Node3D.new()
	pile.position = Vector3(2.2, 0, 1.6)
	pile.rotation.y = 0.7
	root.add_child(pile)
	for i in 7:
		var lg := FX.mesh_instance(FX.box(Vector3(0.16, 0.16, 1.1)), wood, Vector3((i % 4) * 0.18 - 0.27, 0.09 + int(i / 4) * 0.15, 0))
		lg.rotation.y = rng.randf_range(-0.12, 0.12)
		pile.add_child(lg)
	_no_shadow(pile)
	# --- bedrolls by the tents and the fire
	var cloths := [Color(0.2, 0.12, 0.08), Color(0.1, 0.13, 0.1), Color(0.18, 0.14, 0.1)]
	for b in [[Vector3(-8.0, 0, 6.6), 0.9], [Vector3(8.4, 0, 6.8), -0.7], [Vector3(-3.6, 0, 4.6), 0.3], [Vector3(3.9, 0, 9.6), -2.2]]:
		var roll := Node3D.new()
		roll.position = b[0]
		roll.rotation.y = b[1]
		root.add_child(roll)
		var c: Color = cloths[rng.randi() % cloths.size()]
		roll.add_child(FX.mesh_instance(FX.box(Vector3(0.9, 0.06, 1.9)), FX.mat(c), Vector3(0, 0.03, 0)))
		var pillow := FX.mesh_instance(FX.capsule(0.13, 0.85), FX.mat(c.darkened(0.25)), Vector3(0, 0.12, -0.8))
		pillow.rotation.z = PI * 0.5
		roll.add_child(pillow)
		_no_shadow(roll)
	# --- along the walls
	for i in 14:
		var p := _free_spot(rng, 10.5, RADIUS - 1.2, taken)
		if p != Vector3.INF:
			_prop(root, "rock", p, rng.randf_range(0.4, 0.8), rng.randf_range(0, TAU))
	for i in 4:
		var p := _free_spot(rng, 11.5, RADIUS - 1.0, taken)
		if p != Vector3.INF:
			var b := _prop(root, "boulders", p, rng.randf_range(0.6, 0.85), rng.randf_range(0, TAU))
			if b:
				var sphere := SphereShape3D.new()
				sphere.radius = 0.9
				_static_body(root, p, sphere, Vector3(0, 0.3, 0))
	var glow_spots: Array = []
	for i in 6:
		var p := _free_spot(rng, 9.5, RADIUS - 1.0, taken)
		if p != Vector3.INF:
			_prop(root, "mushrooms", p, rng.randf_range(0.7, 1.1), rng.randf_range(0, TAU))
			glow_spots.append(p)
	# two of the mushroom patches give a faint cold glow on the rock
	for i in mini(2, glow_spots.size()):
		var g := OmniLight3D.new()
		g.light_color = Color(0.35, 0.9, 0.75)
		g.light_energy = 0.5
		g.omni_range = 2.6
		g.position = glow_spots[i] + Vector3(0, 0.5, 0)
		root.add_child(g)
	for i in 5:
		var p := _free_spot(rng, RADIUS - 1.6, RADIUS - 0.8, taken)
		if p != Vector3.INF:
			_prop(root, "roots", p, rng.randf_range(0.9, 1.3), atan2(p.x, p.z))
	for a in [2.2, 3.9, -2.4]:
		var dir := Vector3(sin(a), 0, cos(a))
		_prop(root, "spider_web", dir * (RADIUS - 1.4) + Vector3(0, 0.3, 0), 1.0, atan2(-dir.x, -dir.z))
	# a climber who came back down to die, his torch long cold
	_prop(root, "skeleton", Vector3(11.2, 0, -5.2), 1.0, -2.2)
	_prop(root, "urns", NPCS["healer"]["pos"] + Vector3(-1.4, 0, 1.0), 0.8, 0.6)
	_prop(root, "stump", Vector3(-4.2, 0, -7.6), 0.8, 0.0)
	_spring(root)
	_gate_braziers(root)
	# embers rising from the fire, dust hanging in the air
	var embers := LevelArt.motes(Color(1.0, 0.5, 0.15, 0.95), "embers")
	embers.emission_box_extents = Vector3(0.5, 0.3, 0.5)
	embers.amount = 16
	embers.lifetime = 3.0
	embers.preprocess = 3.0
	embers.gravity = Vector3(0, 0.9, 0)
	embers.position = Vector3(0, 1.0, 0)
	root.add_child(embers)
	var dust := LevelArt.motes(Color(0.95, 0.8, 0.6, 0.35), "dust")
	dust.emission_box_extents = Vector3(9, 1.5, 9)
	dust.amount = 24
	dust.position = Vector3(0, 1.5, 0)
	root.add_child(dust)


## A small spring where the survivors get their water, under a crack in the ceiling.
static func _spring(root: Node3D) -> void:
	var disc := CylinderMesh.new()
	disc.radial_segments = 32
	disc.top_radius = POOL_R
	disc.bottom_radius = POOL_R
	disc.height = 0.02
	var water := FX.mesh_instance(disc, LevelArt.water_material(), POOL + Vector3(0, 0.03, 0))
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(water)
	var stone := FX.mat(Color(0.26, 0.24, 0.22))
	var rim := Node3D.new()
	rim.position = POOL
	root.add_child(rim)
	for i in 11:
		var a := TAU * i / 11.0 + 0.2
		var st := FX.mesh_instance(FX.sphere(0.2 + 0.06 * (i % 3)), stone, Vector3(sin(a), 0.05, cos(a)) * (POOL_R + 0.15))
		st.scale.y = 0.6
		rim.add_child(st)
	_no_shadow(rim)
	_prop(root, "reeds", POOL + Vector3(-1.2, 0, -1.0), 0.6, 0.4)
	var gourd := FX.mesh_instance(FX.sphere(0.18), FX.mat(Color(0.5, 0.36, 0.18)), POOL + Vector3(1.9, 0.16, 0.6))
	root.add_child(gourd)
	LevelArt.add_light_shafts(root, [POOL], Color(0.55, 0.7, 1.0, 0.08))


## Two braziers burning on each side of the way to the Tower: the eye goes there.
static func _gate_braziers(root: Node3D) -> void:
	var gate: Vector3 = NPCS["gate"]["pos"]
	var iron := FX.mat(Color(0.16, 0.15, 0.15))
	var flame := FX.glow_mat(Color(1.0, 0.5, 0.12), 5.0)
	for side in [-1, 1]:
		var b := Node3D.new()
		b.position = gate + Vector3(3.0 * side, 0, 2.6)
		root.add_child(b)
		b.add_child(FX.mesh_instance(FX.box(Vector3(0.12, 1.1, 0.12)), iron, Vector3(0, 0.55, 0)))
		var bowl := CylinderMesh.new()
		bowl.top_radius = 0.34
		bowl.bottom_radius = 0.16
		bowl.height = 0.24
		b.add_child(FX.mesh_instance(bowl, iron, Vector3(0, 1.2, 0)))
		var cone := CylinderMesh.new()
		cone.radial_segments = 12
		cone.top_radius = 0.0
		cone.bottom_radius = 0.24
		cone.height = 0.55
		b.add_child(FX.mesh_instance(cone, flame, Vector3(0, 1.55, 0)))
		_no_shadow(b)
		var l := OmniLight3D.new()
		l.light_color = Color(1.0, 0.55, 0.2)
		l.light_energy = 1.4
		l.omni_range = 5.0
		l.position = Vector3(0, 1.8, 0)
		b.add_child(l)
		var e := LevelArt.motes(Color(1.0, 0.55, 0.2, 0.9), "embers")
		e.emission_box_extents = Vector3(0.15, 0.1, 0.15)
		e.amount = 5
		e.lifetime = 2.0
		e.preprocess = 2.0
		e.gravity = Vector3(0, 0.8, 0)
		e.position = Vector3(0, 1.6, 0)
		b.add_child(e)
