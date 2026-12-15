extends Node3D
## Loot lying on the ground. Gets pulled toward the hero and collected on touch
## (no tapping needed — important on small touch screens).

const FX := preload("res://scripts/fx.gd")
const GameData := preload("res://scripts/game_data.gd")
const CharacterRig := preload("res://scripts/character_rig.gd")

signal collected(pickup: Node)

const COLLECT_DIST := 1.1
const MAGNET_DIST := 3.0

## gold | potion | jewel | item | key | chest | corpse (your remains after a death)
var kind := "gold"
var data: Dictionary = {}
var _t := 0.0
var _visual: Node3D
var _done := false
## Chests and keys don't fly to the player; you have to walk to them.
var _magnet := true
## Dropped on purpose (or left over): only collected after the hero walks away and back.
var _wait_leave := false
## Thrown away by the hero from the bag: stays where it fell, never flies to the hero and is
## only taken back with the PICK UP button (main.gd).
var dropped := false


func _ready() -> void:
	add_to_group("pickups")
	_visual = Node3D.new()
	add_child(_visual)
	_wait_leave = data.get("wait", false)
	dropped = data.get("dropped", false)
	if dropped:
		_magnet = false
	match kind:
		"gold":
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.3, 0.12, 0.3)), FX.mat(Color(1, 0.82, 0.2))))
		"potion":
			_visual.add_child(FX.mesh_instance(FX.capsule(0.15, 0.45), FX.mat(Color(0.9, 0.1, 0.15))))
		"jewel":
			var jc: Color = GameData.JEWELS[data.get("jewel", "lapis")]["color"]
			var j := FX.mesh_instance(FX.box(Vector3(0.28, 0.28, 0.28)), FX.glow_mat(jc, 3.0))
			j.rotation = Vector3(PI / 4, 0, PI / 4)
			_visual.add_child(j)
		"item":
			var item: Dictionary = data["item"]
			var c: Color = GameData.RARITY_COLORS[item["rarity"]]
			# the real item model when there is one (same as what the hero will wear)
			var scene := CharacterRig.item_scene(GameData.item_model(item))
			if scene:
				var model: Node3D = scene.instantiate()
				model.scale = Vector3.ONE * (1.4 if GameData.item_slot(item) == "weapon" else 1.8)
				model.position.y = -0.3 if GameData.item_slot(item) == "weapon" else 0.0
				if GameData.SLOTS[GameData.item_slot(item)]["socket"] == "":
					_center_gear(model)
				_visual.add_child(model)
			else:
				_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.12, 0.12, 1.1)), FX.mat(c)))
			var beam := FX.mesh_instance(FX.box(Vector3(0.05, 3.0, 0.05)), FX.mat(Color(c.r, c.g, c.b, 0.35), true), Vector3(0, 1.5, 0))
			add_child(beam)
		"key":
			_magnet = false
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.15, 0.6, 0.08)), FX.mat(Color(1, 0.85, 0.1), true)))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(0.4, 0.4, 0.08)), FX.mat(Color(1, 0.85, 0.1), true), Vector3(0, 0.45, 0)))
			var glow := OmniLight3D.new()
			glow.light_color = Color(1, 0.85, 0.3)
			glow.omni_range = 4.0
			glow.position.y = 1.0
			add_child(glow)
		"corpse":
			_magnet = false
			var bone := FX.mat(Color(0.55, 0.52, 0.45))
			var skull := FX.mesh_instance(FX.sphere(0.2), bone, Vector3(0.3, -0.3, 0.1))
			skull.scale = Vector3(1, 0.9, 1.15)
			_visual.add_child(skull)
			for k in 4:
				var b := FX.mesh_instance(FX.box(Vector3(0.07, 0.07, 0.55)), bone, Vector3(-0.2 + k * 0.12, -0.45, -0.1))
				b.rotation.y = k * 0.7
				_visual.add_child(b)
			_visual.add_child(FX.mesh_instance(FX.sphere(0.32), FX.mat(Color(0.3, 0.22, 0.12)), Vector3(-0.3, -0.3, 0.2)))  # sack
			var soul := OmniLight3D.new()
			soul.light_color = Color(0.5, 0.75, 1.0)
			soul.omni_range = 6.0
			soul.light_energy = 2.0
			soul.position.y = 1.2
			add_child(soul)
			add_child(FX.mesh_instance(FX.box(Vector3(0.08, 5.0, 0.08)), FX.mat(Color(0.5, 0.75, 1.0, 0.35), true), Vector3(0, 2.5, 0)))
			var l := Label3D.new()
			l.text = "Your remains"
			l.font_size = 40
			l.outline_size = 8
			l.modulate = Color(0.6, 0.8, 1.0)
			l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			l.pixel_size = 0.008
			l.position.y = 1.6
			add_child(l)
		"chest":
			_magnet = false
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(1.0, 0.6, 0.7)), FX.mat(Color(0.5, 0.3, 0.1)), Vector3(0, -0.3, 0)))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(1.05, 0.15, 0.75)), FX.mat(Color(1, 0.8, 0.2))))


## Body gear is modeled where it sits on the body (boots at the feet, armor at the chest):
## center it on the pickup and size it so the biggest side is about 0.8 m.
func _center_gear(model: Node3D) -> void:
	var box := AABB()
	var first := true
	for c in model.get_children():
		if c is MeshInstance3D:
			var b: AABB = c.transform * c.get_aabb()
			box = b if first else box.merge(b)
			first = false
	if first:
		return
	var k := clampf(0.8 / maxf(box.get_longest_axis_size(), 0.01), 1.0, 6.0)
	model.scale = Vector3.ONE * k
	model.position = -box.get_center() * k


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	_visual.position.y = 0.5 + sin(_t * 3.0) * 0.12
	if kind == "corpse":
		_visual.position.y = 0.5
	elif kind != "chest":
		_visual.rotation.y += delta * 2.0
	if dropped:
		return
	var p = get_tree().get_first_node_in_group("player")
	if p == null or p.dead:
		return
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0
	var d := to_p.length()
	if _wait_leave:
		if d > 2.2:
			_wait_leave = false
		return
	if d < COLLECT_DIST:
		_done = true
		collected.emit(self)
		queue_free()
	elif _magnet and d < MAGNET_DIST:
		global_position += to_p.normalized() * delta * 7.0

