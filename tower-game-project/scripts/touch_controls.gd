extends Control
## Multi-touch controls drawn on screen:
##  - Floating joystick: touch anywhere on the left side of the screen.
##  - Attack (hold to keep attacking), Skill and Potion buttons on the right.
## Uses raw InputEventScreenTouch so you can move and attack at the same time.
## On desktop, the mouse emulates touch (project setting) and WASD/J/K/Q also work.

const UiTheme := preload("res://scripts/ui_theme.gd")
const Juice := preload("res://scripts/juice.gd")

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

## Controls (e.g. the minimap) where a touch must not start the joystick.
## Controls (panels drawn above, like the inventory) where touches never reach the game.
var blockers: Array = []
var no_joystick: Array = []

var _joy_index := -1
var _joy_center := Vector2.ZERO
var _joy_knob := Vector2.ZERO
var _attack_index := -1
## Per-button press animation (1 = just pressed, decays to 0) and tap ripples.
var _press := {}
var _ripples: Array = []  # [pos, radius, age, color]
var _was_cooling := false
var _ready_flash := 0.0
var _time := 0.0
var _was_animating := false
var _drawn := []  # state of the last redraw: redraw only when it changes or something animates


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
	event = make_input_local(event)  # we may sit inside the safe-area margins
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			if _over(blockers, event.position):
				return  # a touch on a panel (the inventory) is the panel's, not the game's
			var btn := _hit_button(t.position)
			if btn != "":
				_feedback(btn)
			if btn == "attack":
				_attack_index = t.index
				attack_held = true
			elif btn == "skill":
				skill_pressed.emit()
			elif btn == "potion":
				potion_pressed.emit()
			elif t.position.x < size.x * 0.5 and _joy_index == -1 and not _over_no_joystick(event.position):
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


## A screen position the game must not treat as a tap on the world: a game button, the
## minimap, or a panel above (main.gd: tapping loot on the ground).
func blocks_tap(screen_pos: Vector2) -> bool:
	if not is_visible_in_tree():
		return false
	var local := get_global_transform().affine_inverse() * screen_pos
	return _hit_button(local) != "" or _over(blockers, local) or _over(no_joystick, local)


func _over_no_joystick(local: Vector2) -> bool:
	return _over(no_joystick, local)


func _over(list: Array, local: Vector2) -> bool:
	var g := get_global_transform() * local
	for c in list:
		if is_instance_valid(c) and c.is_visible_in_tree() and c.get_global_rect().has_point(g):
			return true
	return false


func _feedback(key: String) -> void:
	_press[key] = 1.0
	var b: Dictionary = _buttons()[key]
	var c: Color = b["color"]
	if key == "skill" and skill_cooldown_ratio > 0.0:
		c = Color(0.5, 0.5, 0.5)  # tapped while cooling: dull ripple, no reward
	elif key == "potion" and potion_count <= 0 and not camp_mode:
		c = Color(0.5, 0.5, 0.5)
	_ripples.append([b["pos"], b["r"], 0.0, c])
	if key != "attack":
		UiTheme._click()
	else:
		Juice.vibrate(10)


func _process(delta: float) -> void:
	_time += delta
	for k in _press.keys():
		_press[k] = maxf(0.0, _press[k] - delta * 5.0)
	for r in _ripples:
		r[2] += delta
	_ripples = _ripples.filter(func(r): return r[2] < 0.35)
	var cooling := skill_cooldown_ratio > 0.0
	if _was_cooling and not cooling:
		_ready_flash = 1.0  # the skill is back: make it pop
	_was_cooling = cooling
	_ready_flash = maxf(0.0, _ready_flash - delta * 2.0)
	var animating := attack_held or _ready_flash > 0.0 or not _ripples.is_empty() or _press.values().any(func(v): return v > 0.0)
	var now := [move_vector, skill_cooldown_ratio, potion_count, camp_mode, action_label, _joy_index, _joy_center, _joy_knob, _attack_index, size]
	if animating or _was_animating or now != _drawn:  # one more frame after an effect ends, to clear it
		_drawn = now
		queue_redraw()
	_was_animating = animating


func _draw() -> void:
	if size.y < 100.0:
		return  # not laid out yet
	var font := get_theme_default_font()
	# joystick
	if _joy_index != -1:
		draw_circle(_joy_center, JOY_RADIUS, Color(0.05, 0.035, 0.02, 0.35))
		draw_arc(_joy_center, JOY_RADIUS, 0, TAU, 64, Color(0, 0, 0, 0.6), 6.0)
		draw_arc(_joy_center, JOY_RADIUS, 0, TAU, 64, Color(0.78, 0.62, 0.36, 0.55), 2.5)
		if move_vector.length() > 0.15:
			# a glowing wedge of the rim shows where you are heading
			var ang := move_vector.angle()
			draw_arc(_joy_center, JOY_RADIUS - 4.0, ang - 0.5, ang + 0.5, 16, Color(1.0, 0.8, 0.45, 0.35 + 0.4 * move_vector.length()), 7.0)
		draw_circle(_joy_knob, 40, Color(0, 0, 0, 0.5))
		draw_circle(_joy_knob, 36, Color(0.3, 0.22, 0.12, 0.85))
		draw_circle(_joy_knob - Vector2(6, 8), 22, Color(0.55, 0.42, 0.24, 0.6))
		draw_arc(_joy_knob, 36, 0, TAU, 40, Color(0.85, 0.68, 0.4, 0.9), 2.0)
	else:
		var hint := Vector2(size.x * 0.16, size.y * 0.75)
		draw_arc(hint, JOY_RADIUS * 0.8, 0, TAU, 48, Color(0.78, 0.62, 0.36, 0.18), 2.0)
		_text(font, hint, "MOVE", 17, Color(0.9, 0.8, 0.6, 0.3))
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
		var held: bool = key == "attack" and attack_held
		var press: float = _press.get(key, 0.0)
		var empty: bool = key == "potion" and potion_count <= 0
		var cooling: bool = key == "skill" and skill_cooldown_ratio > 0.0
		if empty or cooling:
			c = c.lerp(Color(0.3, 0.3, 0.3), 0.6)
		var pos: Vector2 = b["pos"]
		var r: float = b["r"] * (1.0 - 0.09 * press - (0.04 if held else 0.0))
		# drop shadow, dark stone disc, coloured core that brightens when pressed
		draw_circle(pos + Vector2(0, 5), r + 3.0, Color(0, 0, 0, 0.45))
		draw_circle(pos, r + 2.0, Color(0.03, 0.02, 0.015, 0.85))
		var glow := 0.35 + 0.35 * press + (0.25 + 0.1 * sin(_time * 14.0) if held else 0.0)
		draw_circle(pos, r * 0.92, Color(c.r * 0.35, c.g * 0.35, c.b * 0.35, 0.8))
		draw_circle(pos, r * 0.78, Color(c.r, c.g, c.b, glow))
		draw_circle(pos - Vector2(r * 0.18, r * 0.24), r * 0.42, Color(1, 1, 1, 0.06 + 0.1 * press))
		if cooling:
			_draw_sector(pos, r * 0.92, skill_cooldown_ratio, Color(0, 0, 0, 0.62))
		# bronze rim
		draw_arc(pos, r, 0, TAU, 56, Color(0, 0, 0, 0.8), 5.0)
		draw_arc(pos, r, 0, TAU, 56, Color(0.78, 0.62, 0.36, 0.85 if not (empty or cooling) else 0.4), 2.5)
		if key == "skill" and _ready_flash > 0.0:
			draw_arc(pos, r + 14.0 * (1.0 - _ready_flash), 0, TAU, 48, Color(0.6, 0.85, 1.0, _ready_flash), 4.0)
		var label: String = b["label"]
		if key == "potion":
			label = "POTION\n%d" % potion_count
		var fs := int(b["r"] * 0.27)
		var lines := label.split("\n")
		for i in lines.size():
			var y: float = pos.y + (i - (lines.size() - 1) * 0.5) * fs * 1.15
			_text(font, Vector2(pos.x, y), lines[i], fs, Color(1, 0.95, 0.85, 0.5 if (empty or cooling) else 1.0))
	# tap ripples
	for rp in _ripples:
		var k: float = rp[2] / 0.35
		var col: Color = rp[3]
		draw_arc(rp[0], rp[1] * (1.0 + 0.45 * k), 0, TAU, 48, Color(col.r, col.g, col.b, 0.7 * (1.0 - k)).lightened(0.3), 4.0 * (1.0 - k) + 1.0)


## Centred, outlined text.
func _text(font: Font, center: Vector2, txt: String, fs: int, col: Color) -> void:
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var p := Vector2(center.x - w * 0.5, center.y + (font.get_ascent(fs) - font.get_descent(fs)) * 0.5)
	draw_string_outline(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 4, Color(0, 0, 0, col.a))
	draw_string(font, p, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


## Clock-style pie (from 12 o'clock, clockwise) covering `share` of the circle.
func _draw_sector(center: Vector2, radius: float, share: float, col: Color) -> void:
	var pts := PackedVector2Array([center])
	var steps := maxi(3, int(48 * share))
	for i in steps + 1:
		var a := -PI * 0.5 + TAU * share * i / steps
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	draw_colored_polygon(pts, col)
