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

const GameData := preload("res://scripts/game_data.gd")
const ITEMS_DIR := "res://assets/models/items/"
const GLOW_COLORS := [Color(), Color(0.25, 0.45, 1.0), Color(1.0, 0.7, 0.2), Color(1.0, 0.18, 0.1)]

## Render layers given to the model and every item attached later.
var render_layers := 1:
	set(value):
		render_layers = value
		_set_layers(self)
var anim: AnimationPlayer

var _model: Node3D
var _sockets := {}    # socket name -> Node3D
var _parts := {}      # body part name -> MeshInstance3D
var _equipped := {}   # slot -> {"key": String, "node": Node3D, "glow": Material}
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
		old.get_parent().remove_child(old)
		old.queue_free()
		_equipped.erase(slot)
	var scene := item_scene(model)
	var socket: Node3D = _sockets.get(GameData.SLOTS[slot]["socket"], null)
	if scene == null or socket == null:
		return
	var node: Node3D = scene.instantiate()
	node.name = "item_" + slot
	socket.add_child(node)
	var glow: Material = _glow_material(tier) if tier > 0 else null
	for m in node.find_children("*", "MeshInstance3D", true, false):
		m.set_meta("glow", glow)
		m.material_overlay = _flash_mat if _flashing else glow
	_equipped[slot] = {"key": key, "node": node, "glow": glow}
	_set_layers(node)


func _glow_material(tier: int) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = GLOW_COLORS[tier]
	m.set_meta("tier", tier)
	return m


func _process(delta: float) -> void:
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
	return out


func _set_layers(node: Node) -> void:
	if node is VisualInstance3D:
		node.layers = render_layers
	for c in node.get_children():
		_set_layers(c)
