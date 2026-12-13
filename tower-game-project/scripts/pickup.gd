extends Node3D
## Loot lying on the ground. Gets pulled toward the hero and collected on touch
## (no tapping needed — important on small touch screens).

const FX := preload("res://scripts/fx.gd")
const GameData := preload("res://scripts/game_data.gd")

signal collected(pickup: Node)

const COLLECT_DIST := 1.1
const MAGNET_DIST := 3.0

## gold | potion | jewel | weapon | key | chest
var kind := "gold"
var data: Dictionary = {}
var _t := 0.0
var _visual: Node3D
var _done := false
## Chests and keys don't fly to the player; you have to walk to them.
var _magnet := true


func _ready() -> void:
	_visual = Node3D.new()
	add_child(_visual)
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
		"weapon":
			var c: Color = GameData.RARITY_COLORS[data["weapon"]["rarity"]]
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
		"chest":
			_magnet = false
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(1.0, 0.6, 0.7)), FX.mat(Color(0.5, 0.3, 0.1)), Vector3(0, -0.3, 0)))
			_visual.add_child(FX.mesh_instance(FX.box(Vector3(1.05, 0.15, 0.75)), FX.mat(Color(1, 0.8, 0.2))))


func _process(delta: float) -> void:
	if _done:
		return
	_t += delta
	_visual.position.y = 0.5 + sin(_t * 3.0) * 0.12
	if kind != "chest":
		_visual.rotation.y += delta * 2.0
	var p = get_tree().get_first_node_in_group("player")
	if p == null or p.dead:
		return
	var to_p: Vector3 = p.global_position - global_position
	to_p.y = 0
	var d := to_p.length()
	if d < COLLECT_DIST:
		_done = true
		collected.emit(self)
		queue_free()
	elif _magnet and d < MAGNET_DIST:
		global_position += to_p.normalized() * delta * 7.0
