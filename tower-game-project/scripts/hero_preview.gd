extends SubViewportContainer
## The hero wearing his current gear, slowly turning, for the inventory "paper doll"
## (Mu Online style: you see exactly what is equipped). Has its own small 3D world, so the
## dark tower lighting doesn't affect it. Works while the game is paused.

const HERO_MODEL := preload("res://assets/models/hero.glb")
const CharacterRig := preload("res://scripts/character_rig.gd")

var rig
var _viewport: SubViewport
var _pivot: Node3D


func _init() -> void:
	stretch = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_2X
	add_child(_viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.45, 0.4)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.glow_enabled = true
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation = Vector3(deg_to_rad(-35), deg_to_rad(-30), 0)
	key.light_color = Color(1.0, 0.8, 0.6)
	key.light_energy = 1.6
	_viewport.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation = Vector3(deg_to_rad(-20), deg_to_rad(150), 0)
	rim.light_color = Color(0.5, 0.6, 1.0)
	rim.light_energy = 1.2
	_viewport.add_child(rim)

	var cam := Camera3D.new()
	cam.fov = 32.0
	cam.position = Vector3(0, 1.05, 4.0)
	cam.rotation.x = deg_to_rad(-4)
	_viewport.add_child(cam)

	_pivot = Node3D.new()
	_viewport.add_child(_pivot)
	rig = CharacterRig.new()
	_pivot.add_child(rig)
	rig.setup(HERO_MODEL)
	rig.setup_animations()
	_pivot.rotation.y = deg_to_rad(25)


func show_equipment(equipment: Dictionary) -> void:
	rig.set_equipment(equipment)


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_pivot.rotation.y += delta * 0.6
