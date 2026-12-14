extends RefCounted
## Game-wide UI look: Cinzel (engraved Roman capitals, OFL) as the default font,
## dark leather panels with bronze borders, buttons that sink and brighten when
## pressed. Applied once to the engine default theme so every screen (HUD, camp,
## bag, shops) shares it; per-control overrides still win.

const FONT_PATH := "res://assets/fonts/Cinzel.ttf"

const PARCHMENT := Color(0.88, 0.82, 0.68)
const BRONZE := Color(0.5, 0.37, 0.19)
const BRONZE_LIGHT := Color(0.82, 0.64, 0.34)
const LEATHER := Color(0.085, 0.06, 0.045, 0.94)

static var applied := false


static func font(weight := 500) -> Font:
	var base: FontFile = load(FONT_PATH)
	if weight == 400:
		return base
	var v := FontVariation.new()
	v.base_font = base
	v.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return v


static func box(bg: Color, border: Color, border_w := 2, radius := 3, shadow := 6) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.shadow_color = Color(0, 0, 0, 0.55)
	sb.shadow_size = shadow
	sb.set_content_margin_all(10)
	sb.anti_aliasing = true
	return sb


static func apply() -> void:
	if applied:
		return
	applied = true
	var t := ThemeDB.get_default_theme()
	var f := font(500)
	t.default_font = f
	ThemeDB.fallback_font = f

	var normal := box(Color(0.12, 0.085, 0.06, 0.95), BRONZE)
	normal.border_width_top = 1
	normal.border_width_bottom = 3  # a lip: reads as a raised plate
	var hover := box(Color(0.17, 0.12, 0.08, 0.97), BRONZE_LIGHT)
	hover.border_width_bottom = 3
	var pressed := box(Color(0.24, 0.16, 0.08, 1.0), BRONZE_LIGHT, 2, 3, 2)
	pressed.border_width_top = 3  # sinks in
	pressed.border_width_bottom = 1
	pressed.content_margin_top = 12
	pressed.content_margin_bottom = 8
	var disabled := box(Color(0.07, 0.06, 0.05, 0.85), Color(0.25, 0.2, 0.15), 1, 3, 0)
	var focus := StyleBoxEmpty.new()
	for kind in ["Button", "OptionButton", "MenuButton"]:
		t.set_stylebox("normal", kind, normal)
		t.set_stylebox("hover", kind, hover)
		t.set_stylebox("pressed", kind, pressed)
		t.set_stylebox("hover_pressed", kind, pressed)
		t.set_stylebox("disabled", kind, disabled)
		t.set_stylebox("focus", kind, focus)
		t.set_color("font_color", kind, PARCHMENT)
		t.set_color("font_hover_color", kind, Color(1.0, 0.92, 0.72))
		t.set_color("font_pressed_color", kind, Color(1.0, 0.85, 0.5))
		t.set_color("font_hover_pressed_color", kind, Color(1.0, 0.85, 0.5))
		t.set_color("font_disabled_color", kind, Color(0.45, 0.4, 0.33))
		t.set_color("font_outline_color", kind, Color.BLACK)
		t.set_constant("outline_size", kind, 4)

	var panel := box(LEATHER, BRONZE, 2, 4, 10)
	t.set_stylebox("panel", "Panel", panel)
	t.set_stylebox("panel", "PanelContainer", panel)
	t.set_color("font_color", "Label", PARCHMENT)
	t.set_color("font_outline_color", "Label", Color.BLACK)

	var trough := box(Color(0.03, 0.025, 0.02, 0.88), BRONZE, 1, 2, 0)
	t.set_stylebox("background", "ProgressBar", trough)
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.05, 0.04, 0.03, 0.96), BRONZE_LIGHT, 1, 3, 6))
	t.set_stylebox("scroll", "VScrollBar", box(Color(0, 0, 0, 0.4), Color(0, 0, 0, 0), 0, 3, 0))
	t.set_stylebox("grabber", "VScrollBar", box(BRONZE, BRONZE_LIGHT, 1, 3, 0))


## Press feedback for a Button: a quick squash, a tick, and a light buzz.
static func juicy(b: BaseButton) -> void:
	b.button_down.connect(func():
		b.pivot_offset = b.size * 0.5
		var tw := b.create_tween()
		tw.tween_property(b, "scale", Vector2(0.94, 0.94), 0.05)
		tw.tween_property(b, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_click())


static func _click() -> void:
	var juice: GDScript = load("res://scripts/juice.gd")
	juice.sfx("click", null, -6.0, 0.08)
	juice.vibrate(12)
