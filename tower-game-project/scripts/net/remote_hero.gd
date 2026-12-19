## Another player's hero, as the server reports him: same model and gear as ours, his name
## above him. Drawn ~100 ms in the past, between the two states around that moment, so he
## moves smoothly even though states come only 20 times a second.
extends Node3D

const CharacterRig := preload("res://scripts/character_rig.gd")
const GameState := preload("res://scripts/game_state.gd")
const HERO_MODEL := preload("res://assets/models/hero.glb")
const DELAY_MS := 110.0
const MAX_SNAPS := 12

var hero_id := 0
var rig
var _visual: Node3D
var _label: Label3D
var _snaps: Array = []  # [msec, Vector3 position, float yaw, bool moving]


func _init(id: int) -> void:
	hero_id = id
	_visual = Node3D.new()
	add_child(_visual)
	rig = CharacterRig.new()
	_visual.add_child(rig)
	rig.setup(HERO_MODEL)
	rig.render_layers = 2  # like our hero: no torch shadow blob
	rig.setup_animations()
	_label = Label3D.new()
	_label.font_size = 36
	_label.outline_size = 10
	_label.modulate = Color(0.75, 0.9, 1.0)
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.pixel_size = 0.0055
	_label.position = Vector3(0, 2.3, 0)
	add_child(_label)


func set_look(hero_name: String, level: int, worn: Dictionary) -> void:
	_label.text = "%s  ·  %d" % [hero_name, level]
	var fixer := GameState.new()  # JSON numbers are floats; items need the same clean-up as our save
	var fixed := {}
	for slot in worn:
		if worn[slot] is Dictionary:
			fixed[slot] = fixer._fix_item(worn[slot])
	rig.set_equipment(fixed)


## A state from the server: where he is now.
func push(pos: Vector3, facing: Vector3, moving: bool) -> void:
	var yaw := atan2(facing.x, facing.z) if facing.length() > 0.01 else _visual.rotation.y
	if _snaps.is_empty():
		position = pos
		_visual.rotation.y = yaw
	_snaps.append([Time.get_ticks_msec(), pos, yaw, moving])
	if _snaps.size() > MAX_SNAPS:
		_snaps.pop_front()


func _process(_delta: float) -> void:
	if _snaps.is_empty():
		return
	var t := Time.get_ticks_msec() - DELAY_MS
	# the two states around t (or the newest one, if t is past it)
	var a: Array = _snaps[0]
	var b: Array = _snaps[_snaps.size() - 1]
	for i in range(_snaps.size() - 1):
		if _snaps[i][0] <= t and _snaps[i + 1][0] >= t:
			a = _snaps[i]
			b = _snaps[i + 1]
			break
	var span: float = maxf(1.0, b[0] - a[0])
	var k := clampf((t - a[0]) / span, 0.0, 1.0)
	position = (a[1] as Vector3).lerp(b[1], k)
	_visual.rotation.y = lerp_angle(a[2], b[2], k)
	rig.set_moving(b[3])
