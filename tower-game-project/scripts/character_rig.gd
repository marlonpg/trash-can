extends Node3D
## A rigged character model that shows what it has equipped (Mu Online style).
##
## How it works:
##   * The model (e.g. hero.glb) has sockets: nodes named "socket_*" attached to bones
##     (socket_hand_R, socket_hand_L, socket_head, socket_back). See art/scripts/rig_hero.py.
##   * Each equipment slot in GameData.SLOTS names its socket. The item's model
##     (res://assets/models/items/<model>.glb) is added to that socket as-is.
##   * Slots/items can hide body parts (separate meshes in the model, e.g. "Hood").
##   * Upgraded items glow like in Mu: +7 blue, +9 gold, +12 red (GameData.glow_tier).
## Items without a model yet simply show nothing; the game keeps working.
##
## Animation (setup_animations): the legs play Idle/Run while one-shot actions (Attack, Hit)
## play on the UPPER BODY only, so the hero keeps running while he swings. Die is full-body.

const GameData := preload("res://scripts/game_data.gd")
const ITEMS_DIR := "res://assets/models/items/"
const GLOW_COLORS := [Color(), Color(0.25, 0.45, 1.0), Color(1.0, 0.7, 0.2), Color(1.0, 0.18, 0.1)]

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
	var glow: Material = _glow_material(tier) if tier > 0 else null
	var meshes: Array = parts if socket_name == "" else node.find_children("*", "MeshInstance3D", true, false)
	for m in meshes:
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


func _glow_material(tier: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = GLOW_COLORS[tier]
	m.set_meta("tier", tier)
	return m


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
	# pulse the upgrade glow
	_t += delta
	for slot in _equipped:
		var glow: StandardMaterial3D = _equipped[slot]["glow"]
		if glow:
			var tier: int = glow.get_meta("tier")
			var pulse := 0.35 + 0.25 * sin(_t * (2.0 + tier)) + 0.12 * tier
			var c: Color = GLOW_COLORS[tier]
			glow.albedo_color = Color(c.r * pulse, c.g * pulse, c.b * pulse, 1.0)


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
