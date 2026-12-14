extends Control
## Ornate resource bar for the HUD (life, XP, boss).
##  - dark recessed trough with a bronze frame and corner studs
##  - gradient fill with a glossy top edge
##  - a pale "ghost" that lags behind when the value drops, so you SEE the damage
##  - a white flash on heals and a red pulse on the frame when the bar is low
## Drop-in for ProgressBar: set `max_value` and `value`.

var color := Color(0.8, 0.12, 0.12)
var max_value := 100.0:
	set(v):
		max_value = maxf(v, 0.001)
		queue_redraw()
var value := 100.0:
	set(v):
		var old := value
		value = clampf(v, 0.0, max_value)
		if value < old:
			_ghost_hold = 0.45  # keep the lost chunk visible a moment
			_ghost = maxf(_ghost, old)
		elif value > old:
			_ghost = value
			_heal_flash = 1.0
		queue_redraw()
## Text drawn centred on the bar ("" = none).
var text := "":
	set(v):
		text = v
		queue_redraw()
var font_size := 16
## Pulse the frame red under this share (0 = never).
var low_warning := 0.0
## Thin bars (XP) skip the studs and the gloss.
var thin := false

var _ghost := 100.0
var _ghost_hold := 0.0
var _heal_flash := 0.0
var _time := 0.0

const FRAME := Color(0.46, 0.34, 0.18)
const FRAME_LIGHT := Color(0.78, 0.62, 0.36)
const TROUGH := Color(0.03, 0.025, 0.02, 0.88)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func ratio() -> float:
	return value / max_value


func _process(delta: float) -> void:
	_time += delta
	var dirty := low_warning > 0.0 and ratio() < low_warning
	if _ghost > value:
		if _ghost_hold > 0.0:
			_ghost_hold -= delta
		else:
			_ghost = maxf(value, _ghost - max_value * delta * 0.9)
		dirty = true
	if _heal_flash > 0.0:
		_heal_flash = maxf(0.0, _heal_flash - delta * 2.5)
		dirty = true
	if dirty:
		queue_redraw()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var pad := 2.0 if thin else 3.0
	var inner := r.grow(-pad)
	# trough
	draw_rect(r, TROUGH)
	# ghost (recent damage)
	var gw := inner.size.x * clampf(_ghost / max_value, 0.0, 1.0)
	var fw := inner.size.x * ratio()
	if gw > fw:
		draw_rect(Rect2(inner.position + Vector2(fw, 0), Vector2(gw - fw, inner.size.y)), Color(1.0, 0.85, 0.55, 0.75))
	# fill: vertical gradient, darker at the bottom
	if fw > 0.5:
		var top := color.lightened(0.25)
		var bottom := color.darkened(0.45)
		var p := inner.position
		var h := inner.size.y
		draw_polygon(
			PackedVector2Array([p, p + Vector2(fw, 0), p + Vector2(fw, h), p + Vector2(0, h)]),
			PackedColorArray([top, top, bottom, bottom]))
		if not thin:
			# gloss line and a bright leading edge
			draw_rect(Rect2(p + Vector2(0, 1), Vector2(fw, maxf(1.0, h * 0.18))), Color(1, 1, 1, 0.16))
			draw_rect(Rect2(p + Vector2(fw - 2.0, 0), Vector2(2.0, h)), Color(1, 0.95, 0.8, 0.35))
		if _heal_flash > 0.0:
			draw_rect(Rect2(p, Vector2(fw, h)), Color(1, 1, 1, 0.35 * _heal_flash))
	# notches every 10% on the big bars
	if not thin:
		for i in range(1, 10):
			var x := inner.position.x + inner.size.x * i / 10.0
			draw_line(Vector2(x, inner.position.y + inner.size.y * 0.6), Vector2(x, inner.end.y), Color(0, 0, 0, 0.35), 1.0)
	# frame
	var frame := FRAME
	if low_warning > 0.0 and ratio() < low_warning and value > 0.0:
		frame = frame.lerp(Color(0.95, 0.1, 0.05), 0.5 + 0.5 * sin(_time * 7.0))
	draw_rect(r, Color(0, 0, 0, 0.9), false, 3.0)
	draw_rect(r.grow(-1.0), frame, false, 2.0 if not thin else 1.0)
	draw_line(r.position + Vector2(2, 1.5), Vector2(r.end.x - 2, r.position.y + 1.5), FRAME_LIGHT * Color(1, 1, 1, 0.6), 1.0)
	if not thin:
		for c in [r.position, Vector2(r.end.x, r.position.y), Vector2(r.position.x, r.end.y), r.end]:
			_stud(c)
	# label
	if text != "":
		var font := get_theme_default_font()
		var ts := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var pos := Vector2((size.x - ts.x) * 0.5, (size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
		draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 5, Color.BLACK)
		draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0.95, 0.9, 0.8))


func _stud(c: Vector2) -> void:
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -5), c + Vector2(5, 0), c + Vector2(0, 5), c + Vector2(-5, 0)]), Color(0.08, 0.06, 0.04))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -3.5), c + Vector2(3.5, 0), c + Vector2(0, 3.5), c + Vector2(-3.5, 0)]), FRAME_LIGHT)
