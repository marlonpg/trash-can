extends Control
## Multi-touch controls drawn on screen:
##  - Floating joystick: touch anywhere on the left side of the screen.
##  - Attack (hold to keep attacking), Skill and Potion buttons on the right.
## Uses raw InputEventScreenTouch so you can move and attack at the same time.
## On desktop, the mouse emulates touch (project setting) and WASD/J/K/Q also work.

signal skill_pressed
signal potion_pressed

const JOY_RADIUS := 90.0

var move_vector := Vector2.ZERO
var attack_held := false
## 0..1, how much of the skill cooldown is left (drawn as a dark overlay).
var skill_cooldown_ratio := 0.0
var potion_count := 0
## In the camp: no skill button, and the attack button becomes "TALK"/"CLIMB" (or hides).
var camp_mode := false
var action_label := ""

var _joy_index := -1
var _joy_center := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _attack_index := -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _buttons() -> Dictionary:
	var s := size
	var r := minf(s.y * 0.13, 95.0)
	return {
		"attack": {"pos": Vector2(s.x - r * 1.5, s.y - r * 1.5), "r": r, "label": "ATTACK", "color": Color(0.85, 0.25, 0.2)},
		"skill": {"pos": Vector2(s.x - r * 3.4, s.y - r * 0.95), "r": r * 0.68, "label": "SPIN", "color": Color(0.25, 0.55, 0.95)},
		"potion": {"pos": Vector2(s.x - r * 1.0, s.y - r * 3.4), "r": r * 0.6, "label": "POTION", "color": Color(0.75, 0.15, 0.35)},
	}


func _hit_button(pos: Vector2) -> String:
	var btns := _buttons()
	for key in btns:
		if not _button_visible(key):
			continue
		var b: Dictionary = btns[key]
		if pos.distance_to(b["pos"]) <= b["r"] * 1.15:
			return key
	return ""


func _button_visible(key: String) -> bool:
	if not camp_mode:
		return true
	if key == "skill":
		return false
	if key == "attack":
		return action_label != ""
	return true


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			var btn := _hit_button(t.position)
			if btn == "attack":
				_attack_index = t.index
				attack_held = true
			elif btn == "skill":
				skill_pressed.emit()
			elif btn == "potion":
				potion_pressed.emit()
			elif t.position.x < size.x * 0.5 and _joy_index == -1:
				_joy_index = t.index
				_joy_center = t.position
				_joy_knob = t.position
				move_vector = Vector2.ZERO
		else:
			if t.index == _joy_index:
				_joy_index = -1
				move_vector = Vector2.ZERO
			if t.index == _attack_index:
				_attack_index = -1
				attack_held = false
		queue_redraw()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == _joy_index:
			var off := d.position - _joy_center
			if off.length() > JOY_RADIUS:
				off = off.normalized() * JOY_RADIUS
			_joy_knob = _joy_center + off
			move_vector = off / JOY_RADIUS
			queue_redraw()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if size.y < 100.0:
		return  # not laid out yet
	var font := ThemeDB.fallback_font
	# joystick
	if _joy_index != -1:
		draw_circle(_joy_center, JOY_RADIUS, Color(1, 1, 1, 0.12))
		draw_arc(_joy_center, JOY_RADIUS, 0, TAU, 48, Color(1, 1, 1, 0.35), 3.0)
		draw_circle(_joy_knob, 38, Color(1, 1, 1, 0.45))
	else:
		var hint := Vector2(size.x * 0.16, size.y * 0.75)
		draw_arc(hint, JOY_RADIUS * 0.8, 0, TAU, 48, Color(1, 1, 1, 0.15), 2.0)
		draw_string(font, hint + Vector2(-40, 6), "MOVE", HORIZONTAL_ALIGNMENT_CENTER, 80, 18, Color(1, 1, 1, 0.3))
	# buttons
	var btns := _buttons()
	for key in btns:
		if not _button_visible(key):
			continue
		var b: Dictionary = btns[key]
		var c: Color = b["color"]
		if key == "attack" and camp_mode:
			b["label"] = action_label
			c = Color(0.75, 0.55, 0.2)
		var pressed: bool = key == "attack" and attack_held
		draw_circle(b["pos"], b["r"], Color(c.r, c.g, c.b, 0.75 if pressed else 0.45))
		draw_arc(b["pos"], b["r"], 0, TAU, 48, Color(1, 1, 1, 0.6), 3.0)
		if key == "skill" and skill_cooldown_ratio > 0.0:
			draw_circle(b["pos"], b["r"] * skill_cooldown_ratio, Color(0, 0, 0, 0.55))
		var label: String = b["label"]
		if key == "potion":
			label = "POTION\n%d" % potion_count
		var fs := int(b["r"] * 0.28)
		var lines := label.split("\n")
		for i in lines.size():
			var y: float = b["pos"].y + fs * 0.35 + (i - (lines.size() - 1) * 0.5) * fs * 1.1
			draw_string(font, Vector2(b["pos"].x - b["r"], y), lines[i], HORIZONTAL_ALIGNMENT_CENTER, b["r"] * 2.0, fs, Color.WHITE)
