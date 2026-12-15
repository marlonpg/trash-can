extends Node3D
## A rigged character model that shows what it has equipped (Mu Online style).
##
## How it works:
##   * The model (e.g. hero.glb) has sockets: nodes named "socket_*" attached to bones
##     (socket_hand_R, socket_hand_L, socket_head, socket_back). See art/scripts/rig_hero.py.
##   * Each equipment slot in GameData.SLOTS names its socket. The item's model
##     (res://assets/models/items/<model>.glb) is added to that socket as-is.
##   * Slots/items can hide body parts (separate meshes in the model, e.g. "Hood").
##   * Upgraded items shine like in Mu (GameData.glow_tier): +7 brighter, +11 reflective with a
##     soft rim of light, +15 very bright with sparkles. A full armor set at +11 / +15 gives the
##     hero a small / huge aura (GameData.set_aura).
## Items without a model yet simply show nothing; the game keeps working.
##
## Animation (setup_animations): the legs play Idle/Run while one-shot actions (Attack, Hit)
## play on the UPPER BODY only, so the hero keeps running while he swings. Die is full-body.

const GameData := preload("res://scripts/game_data.gd")
const ITEMS_DIR := "res://assets/models/items/"
## Rim light of upgraded gear: none, none (+7 is only brighter), +11 silver, +15 white-gold.
const RIM_COLORS := [Color(), Color(), Color(0.75, 0.88, 1.0), Color(1.0, 0.88, 0.55)]

const RIM_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_back, shadows_disabled;
uniform vec4 color : source_color;
uniform float strength = 1.0;
uniform float sparkle = 0.0;
void fragment() {
	float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	float pulse = 0.75 + 0.25 * sin(TIME * 3.0);
	vec3 c = color.rgb * (f * strength * pulse + 0.06 * strength);
	// +15: tiny glints running over the metal
	vec2 cell = floor(FRAGCOORD.xy / 3.0);
	float h = fract(sin(dot(cell, vec2(12.9898, 78.233)) + floor(TIME * 7.0) * 3.17) * 43758.5453);
	c += vec3(step(0.993, h)) * sparkle;
	ALBEDO = c;
}
"""

const AURA_RING_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 color : source_color;
uniform float strength = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ring = smoothstep(1.0, 0.8, r) * smoothstep(0.45, 0.78, r);
	float runes = 0.55 + 0.45 * sin(atan(p.y, p.x) * 10.0 + TIME * 1.6);
	float fill = smoothstep(1.0, 0.0, r) * 0.3;
	ALBEDO = color.rgb * (ring * runes + fill) * strength * (0.85 + 0.15 * sin(TIME * 2.4));
}
"""

const AURA_COLUMN_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform vec4 color : source_color;
uniform float strength = 1.0;
void fragment() {
	float edge = pow(abs(dot(NORMAL, VIEW)), 1.3);
	// UV.y: 0 at the top of the cylinder, 1 at the bottom: bright at the feet, fading up
	float rise = smoothstep(0.0, 0.85, UV.y) * smoothstep(1.0, 0.94, UV.y);
	float streak = 0.55 + 0.45 * sin(UV.x * 6.2832 * 7.0 + UV.y * 9.0 - TIME * 2.2);
	ALBEDO = color.rgb * edge * rise * streak * strength;
}
"""

## Render layers given to the model and every item attached later.
var render_layers := 1:
	set(value):
		render_layers = value
		_set_layers(self)
var anim: AnimationPlayer
var tree: AnimationTree
## Bones driven by upper-body actions (attack/hit). Everything else keeps the locomotion.
const UPPER_BODY := ["spine", "chest", "head", "upper_arm.L", "upper_arm.R", "forearm.L",
	"forearm.R", "hand.L", "hand.R"]
var _move_blend := 0.0
var _move_target := 0.0

var _model: Node3D
var _sockets := {}    # socket name -> Node3D
var _parts := {}      # body part name -> MeshInstance3D
var _equipped := {}   # slot -> {"key": String, "node": Node3D, "glow": Material, "parts": [MeshInstance3D]}
var _skeleton: Skeleton3D
var _bone_att := {}   # bone name -> BoneAttachment3D carrying body gear
var _flash_mat: StandardMaterial3D
var _aura: Node3D
var _aura_key := ""
static var _bright_cache := {}
static var _rim_mats := {}
static var _shaders := {}
var _flashing := false
var _t := 0.0

static var _scene_cache := {}


static func item_scene(model: String) -> PackedScene:
	if model == "":
		return null
	if not _scene_cache.has(model):
		var path := ITEMS_DIR + model + ".glb"
		_scene_cache[model] = load(path) if ResourceLoader.exists(path) else null
	return _scene_cache[model]


func setup(model_scene: PackedScene) -> void:
	_model = model_scene.instantiate()
	add_child(_model)
	var skels := _model.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		_skeleton = skels[0]
	var players := _model.find_children("*", "AnimationPlayer", true, false)
	if not players.is_empty():
		anim = players[0]
	for n in _model.find_children("*", "", true, false):
		if n.name.begins_with("socket_"):
			_sockets[String(n.name)] = n
		elif n is MeshInstance3D:
			_parts[String(n.name)] = n
	_flash_mat = StandardMaterial3D.new()
	_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_flash_mat.albedo_color = Color(1, 0.15, 0.1, 0.45)
	_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_set_layers(self)


## Shows exactly what `equipment` (slot -> item) contains. Cheap to call on every change:
## models are only swapped when the item model or glow tier actually changes.
func set_equipment(equipment: Dictionary) -> void:
	var hidden := {}
	for slot in GameData.SLOTS:
		var item: Dictionary = equipment.get(slot, {})
		_show_item(slot, item)
		if not item.is_empty():
			for part in GameData.item_hides(item):
				hidden[part] = true
	for part in _parts:
		if part != "Hero":
			_parts[part].visible = not hidden.has(part)
	_update_aura(equipment)


## The node showing a slot's item (null if nothing is shown). Used by tests and effects.
func item_node(slot: String) -> Node3D:
	return _equipped.get(slot, {}).get("node", null)


func part_visible(part: String) -> bool:
	return _parts.has(part) and _parts[part].visible


func has_socket(socket: String) -> bool:
	return _sockets.has(socket)


## Red overlay while hit.
func flash(on: bool) -> void:
	_flashing = on
	for m in _all_meshes():
		m.material_overlay = _flash_mat if on else (m.get_meta("glow") if m.has_meta("glow") else null)


func _show_item(slot: String, item: Dictionary) -> void:
	var model := GameData.item_model(item) if not item.is_empty() else ""
	var tier := GameData.glow_tier(int(item.get("plus", 0))) if not item.is_empty() else 0
	var key := "%s/%d" % [model, tier]
	if _equipped.get(slot, {}).get("key", "") == key:
		return
	if _equipped.has(slot):
		var old: Node3D = _equipped[slot]["node"]
		if old.get_parent():
			old.get_parent().remove_child(old)
		old.queue_free()
		for part in _equipped[slot]["parts"]:
			part.queue_free()
		_equipped.erase(slot)
	var scene := item_scene(model)
	var socket_name: String = GameData.SLOTS[slot]["socket"]
	var socket: Node3D = _sockets.get(socket_name, null)
	if scene == null or (socket == null and socket_name != ""):
		return
	var node: Node3D = scene.instantiate()
	node.name = "item_" + slot
	var parts: Array = []
	if socket_name == "":
		if _skeleton == null:
			node.free()
			return
		parts = _hang_on_bones(node)
		_skeleton.add_child(node)  # the empty holder stays in the tree, so it is freed with the hero
	else:
		socket.add_child(node)
	var glow: Material = rim_material(tier) if tier >= 2 else null
	var meshes: Array = parts if socket_name == "" else node.find_children("*", "MeshInstance3D", true, false)
	for m in meshes:
		if tier > 0:
			_brighten(m, tier)
		m.set_meta("glow", glow)
		m.material_overlay = _flash_mat if _flashing else glow
		_set_layers(m)
	_equipped[slot] = {"key": key, "node": node, "glow": glow, "parts": parts}
	_set_layers(node)


## Body gear: the item scene's pieces are named gear_<bone> (gear_shin_L = bone "shin.L") and were
## modeled around the body in its rest pose; each moves onto a BoneAttachment3D of that bone,
## keeping where it sits relative to the bone. `holder` (now empty) stays as the item's node.
func _hang_on_bones(holder: Node3D) -> Array:
	var parts: Array = []
	for c in holder.get_children():
		if not (c is MeshInstance3D and String(c.name).begins_with("gear_")):
			continue
		var bone := String(c.name).substr(5)
		if bone.ends_with("_L") or bone.ends_with("_R"):
			bone = bone.substr(0, bone.length() - 2) + "." + bone.right(1)
		var idx := _skeleton.find_bone(bone)
		if idx < 0:
			continue
		if not _bone_att.has(bone):
			var att := BoneAttachment3D.new()
			att.name = "gear_" + bone.replace(".", "_")
			att.bone_name = bone
			_skeleton.add_child(att)
			_bone_att[bone] = att
		var xf: Transform3D = c.transform
		c.owner = null
		holder.remove_child(c)
		_bone_att[bone].add_child(c)
		c.transform = _skeleton.get_bone_global_rest(idx).affine_inverse() * xf
		parts.append(c)
	return parts


static func _shader(code: String) -> Shader:
	if not _shaders.has(code):
		var sh := Shader.new()
		sh.code = code
		_shaders[code] = sh
	return _shaders[code]


## The rim of light over +11 / +15 gear (one shared material per tier).
static func rim_material(tier: int) -> ShaderMaterial:
	if not _rim_mats.has(tier):
		var m := ShaderMaterial.new()
		m.shader = _shader(RIM_SHADER)
		m.set_shader_parameter("color", RIM_COLORS[tier])
		m.set_shader_parameter("strength", 0.7 if tier == 2 else 1.1)
		m.set_shader_parameter("sparkle", 0.0 if tier == 2 else 1.8)
		_rim_mats[tier] = m
	return _rim_mats[tier]


## Upgraded gear: the same colors, brighter (+7), then shiny metal (+11), then glowing (+15).
## The tuned copies are shared by every model wearing the same piece at the same tier.
func _brighten(m: MeshInstance3D, tier: int) -> void:
	if m.mesh == null:
		return
	for i in m.mesh.get_surface_count():
		var base := m.get_active_material(i)
		if not base is StandardMaterial3D:
			continue
		var key := "%d/%d" % [base.get_instance_id(), tier]
		if not _bright_cache.has(key):
			var b: StandardMaterial3D = base.duplicate()
			b.albedo_color = base.albedo_color.lightened([0.0, 0.22, 0.2, 0.25][tier])
			b.emission_enabled = true
			b.emission = base.albedo_color
			if base.albedo_texture:
				b.emission_texture = base.albedo_texture
			b.emission_energy_multiplier = [0.0, 0.5, 0.4, 0.75][tier]
			if tier >= 2:
				b.metallic = maxf(base.metallic, 0.75 if tier == 2 else 0.85)
				b.roughness = minf(base.roughness, 0.28 if tier == 2 else 0.16)
				b.metallic_specular = 0.8
			_bright_cache[key] = b
		m.set_surface_override_material(i, _bright_cache[key])


## A full armor set at +11 (small) or +15 (huge): light rising around the hero in the set's color.
func _update_aura(equipment: Dictionary) -> void:
	var a := GameData.set_aura(equipment)
	var key := "%s/%d" % [a["set"], a["tier"]]
	if key == _aura_key:
		return
	_aura_key = key
	if _aura:
		_aura.queue_free()
		_aura = null
	if a["tier"] == 0:
		return
	_aura = build_aura(GameData.SETS[a["set"]]["color"], a["tier"])
	add_child(_aura)
	_set_layers(_aura)


func aura_tier() -> int:
	return int(_aura_key.get_slice("/", 1)) if _aura else 0


static var _dot: GradientTexture2D


static func _soft_dot() -> GradientTexture2D:
	if _dot == null:
		_dot = GradientTexture2D.new()
		_dot.width = 32
		_dot.height = 32
		_dot.fill = GradientTexture2D.FILL_RADIAL
		_dot.fill_from = Vector2(0.5, 0.5)
		_dot.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot.gradient = g
	return _dot


static func build_aura(color: Color, tier: int) -> Node3D:
	var root := Node3D.new()
	root.name = "SetAura"
	var big := tier >= 2
	var ring_m := ShaderMaterial.new()
	ring_m.shader = _shader(AURA_RING_SHADER)
	ring_m.set_shader_parameter("color", color)
	ring_m.set_shader_parameter("strength", 1.3 if big else 0.9)
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * (3.0 if big else 1.7)
	var ring := MeshInstance3D.new()
	ring.mesh = plane
	ring.material_override = ring_m
	ring.position.y = 0.04
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(ring)
	if big:
		var col_m := ShaderMaterial.new()
		col_m.shader = _shader(AURA_COLUMN_SHADER)
		col_m.set_shader_parameter("color", color)
		col_m.set_shader_parameter("strength", 0.8)
		var cyl := CylinderMesh.new()
		cyl.radial_segments = 20
		cyl.rings = 1
		cyl.top_radius = 0.55
		cyl.bottom_radius = 1.15
		cyl.height = 5.0
		cyl.cap_top = false
		cyl.cap_bottom = false
		var column := MeshInstance3D.new()
		column.mesh = cyl
		column.material_override = col_m
		column.position.y = 2.5
		column.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(column)
	# sparks rising from the feet
	var p := CPUParticles3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.07, 0.07)
	var pm := StandardMaterial3D.new()
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	pm.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	pm.vertex_color_use_as_albedo = true
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.albedo_texture = _soft_dot()
	quad.material = pm
	p.mesh = quad
	p.amount = 28 if big else 10
	p.lifetime = 2.2 if big else 1.2
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	p.emission_ring_axis = Vector3.UP
	p.emission_ring_radius = 0.9 if big else 0.6
	p.emission_ring_inner_radius = 0.5 if big else 0.3
	p.emission_ring_height = 0.05
	p.direction = Vector3.UP
	p.spread = 8.0
	p.gravity = Vector3.ZERO
	p.initial_velocity_min = 1.2 if big else 0.6
	p.initial_velocity_max = 2.4 if big else 1.0
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var g := Gradient.new()
	g.set_color(0, Color(color.r, color.g, color.b, 1.0).lightened(0.4))
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	p.position.y = 0.1
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(p)
	return root


## Builds the AnimationTree:
##   Idle/Run blend -> Attack (upper body one-shot, with speed) -> Hit (upper body) -> alive/dead.
func setup_animations(idle := "Idle", run := "Run", attack := "Attack", hit := "Hit", die := "Die") -> void:
	for loop_name in [idle, run]:
		anim.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	var bt := AnimationNodeBlendTree.new()
	bt.add_node("idle", _anim_node(idle))
	bt.add_node("run", _anim_node(run))
	var loco := AnimationNodeBlend2.new()
	bt.add_node("loco", loco)
	bt.connect_node("loco", 0, "idle")
	bt.connect_node("loco", 1, "run")
	bt.add_node("attack_anim", _anim_node(attack))
	bt.add_node("attack_speed", AnimationNodeTimeScale.new())
	bt.connect_node("attack_speed", 0, "attack_anim")
	bt.add_node("attack", _upper_body_shot(attack, 0.05, 0.12))
	bt.connect_node("attack", 0, "loco")
	bt.connect_node("attack", 1, "attack_speed")
	bt.add_node("hit_anim", _anim_node(hit))
	bt.add_node("hit", _upper_body_shot(hit, 0.03, 0.1))
	bt.connect_node("hit", 0, "attack")
	bt.connect_node("hit", 1, "hit_anim")
	bt.add_node("die_anim", _anim_node(die))
	var state := AnimationNodeTransition.new()
	state.add_input("alive")
	state.add_input("dead")
	state.xfade_time = 0.15
	bt.add_node("state", state)
	bt.connect_node("state", 0, "hit")
	bt.connect_node("state", 1, "die_anim")
	bt.connect_node("output", 0, "state")

	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	anim.get_parent().add_child(tree)  # same root as the AnimationPlayer, so track paths match
	tree.anim_player = tree.get_path_to(anim)
	tree.tree_root = bt
	tree.active = true
	# a Transition starts with NO state selected and then outputs nothing (frozen hero)
	tree.set("parameters/state/transition_request", "alive")


func _anim_node(anim_name: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = anim_name
	return n


func _upper_body_shot(anim_name: String, fade_in: float, fade_out: float) -> AnimationNodeOneShot:
	var shot := AnimationNodeOneShot.new()
	shot.fadein_time = fade_in
	shot.fadeout_time = fade_out
	shot.filter_enabled = true
	var a := anim.get_animation(anim_name)
	for i in a.get_track_count():
		var path := a.track_get_path(i)
		if path.get_concatenated_subnames() in UPPER_BODY:
			shot.set_filter_path(path, true)
	return shot


## 0 = standing, 1 = running (blended smoothly).
func set_moving(moving: bool) -> void:
	_move_target = 1.0 if moving else 0.0


func play_attack(speed := 1.0) -> void:
	tree.set("parameters/attack_speed/scale", speed)
	tree.set("parameters/attack/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func is_attacking() -> bool:
	return tree.get("parameters/attack/active")


func play_hit() -> void:
	if not is_attacking():
		tree.set("parameters/hit/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func play_death() -> void:
	tree.set("parameters/state/transition_request", "dead")


func play_alive() -> void:
	tree.set("parameters/attack/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_ABORT)
	tree.set("parameters/state/transition_request", "alive")


func _process(delta: float) -> void:
	if tree:
		_move_blend = move_toward(_move_blend, _move_target, delta * 8.0)
		tree.set("parameters/loco/blend_amount", _move_blend)


func _all_meshes() -> Array:
	var out: Array = _parts.values()
	for slot in _equipped:
		out.append_array(_equipped[slot]["node"].find_children("*", "MeshInstance3D", true, false))
		out.append_array(_equipped[slot]["parts"])
	return out


func _set_layers(node: Node) -> void:
	if node is VisualInstance3D:
		node.layers = render_layers
	for c in node.get_children():
		_set_layers(c)
