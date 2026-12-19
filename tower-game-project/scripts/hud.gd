extends CanvasLayer
## On-screen interface: health/XP bars, loot counters, floor info, boss bar,
## toast messages, the touch controls and the death/victory overlay.

const TouchControls := preload("res://scripts/touch_controls.gd")
const UiBar := preload("res://scripts/ui_bar.gd")
const UiTheme := preload("res://scripts/ui_theme.gd")
const Minimap := preload("res://scripts/minimap.gd")
const GameData := preload("res://scripts/game_data.gd")

signal overlay_button_pressed
signal camp_button_pressed
signal bag_button_pressed
signal pick_button_pressed

var touch: TouchControls
var _safe: Control
var _hp_bar: UiBar
var _xp_bar: UiBar
var _emblem: Emblem
var _vitals: Control
var _vitals_home := Vector2.ZERO
var _last_hp := -1.0
var _effects_label: Label
var _level_label: Label
var _floor_label: Label
var _key_label: Label
var _inv_label: Label
var _weapon_label: Label
var _weapon_detail: Label
var _jewel_label: Label
const TR_WIDTH := 300.0
var _boss_box: VBoxContainer
var _boss_name: Label
var _boss_bar: UiBar
var _toast: Label
var _toast_tween: Tween
var _overlay: ColorRect
var _overlay_title: Label
var _overlay_sub: Label
var _overlay_btn: Button
var _camp_btn: Button
var _bag_btn: Button
var _pick_btn: Button
var minimap: Minimap
var fps: FpsMeter


func _ready() -> void:
	# everything sits inside the screen's safe area (notches, rounded corners, gesture bars)
	_safe = Control.new()
	_safe.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_safe)
	get_viewport().size_changed.connect(_apply_safe_area)
	_apply_safe_area.call_deferred()
	touch = TouchControls.new()
	_safe.add_child(touch)

	# --- top-left: level medallion + life / XP ---
	var tl := HBoxContainer.new()
	tl.position = Vector2(16, 12)
	tl.add_theme_constant_override("separation", -10)
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(tl)
	_vitals = tl
	_vitals_home = tl.position
	_emblem = Emblem.new()
	_emblem.custom_minimum_size = Vector2(76, 76)
	tl.add_child(_emblem)
	var bars := VBoxContainer.new()
	bars.add_theme_constant_override("separation", 3)
	bars.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_child(bars)
	_level_label = _label("Lv 1", 15)  # kept for screens/tests; the medallion shows the number
	_level_label.visible = false
	bars.add_child(_level_label)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 14)
	bars.add_child(spacer)
	_hp_bar = _bar(Color(0.72, 0.07, 0.06), Vector2(310, 28))
	_hp_bar.low_warning = 0.3
	_hp_bar.font_size = 17
	bars.add_child(_hp_bar)
	_xp_bar = _bar(Color(0.55, 0.36, 0.92), Vector2(290, 9))
	_xp_bar.thin = true
	bars.add_child(_xp_bar)
	_effects_label = _label("", 16)
	_effects_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4))
	bars.add_child(_effects_label)

	# --- minimap under the life bar (tap / M: full map overlay) ---
	minimap = Minimap.new()
	minimap.position = Vector2(20, 112)
	_safe.add_child(minimap)
	minimap.make_overlay(_safe)
	touch.no_joystick.append(minimap)

	# --- top-center: floor / key / boss ---
	var tc := VBoxContainer.new()
	tc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc.offset_left = -220
	tc.offset_right = 220
	tc.offset_top = 12
	tc.custom_minimum_size = Vector2(440, 0)
	tc.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tc.alignment = BoxContainer.ALIGNMENT_BEGIN
	_safe.add_child(tc)
	_floor_label = _label("", 24)
	_floor_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_floor_label.add_theme_font_override("font", UiTheme.font(700))
	_floor_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc.add_child(_floor_label)
	_key_label = _label("", 16)
	_key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_key_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_key_label.custom_minimum_size = Vector2(420, 0)
	_key_label.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tc.add_child(_key_label)
	_boss_box = VBoxContainer.new()
	_boss_box.visible = false
	tc.add_child(_boss_box)
	_boss_name = _label("", 24)
	_boss_name.add_theme_font_override("font", UiTheme.font(700))
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name.add_theme_color_override("font_color", Color(1, 0.55, 0.2))
	_boss_box.add_child(_boss_name)
	_boss_bar = _bar(Color(0.85, 0.3, 0.04), Vector2(440, 22))
	_boss_box.add_child(_boss_bar)

	# --- top-right: inventory (fixed width, anchored to the right edge: long names are cut with "...") ---
	var tr := VBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -TR_WIDTH - 16
	tr.offset_right = -16
	tr.offset_top = 12
	tr.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr.add_theme_constant_override("separation", 2)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe.add_child(tr)
	_inv_label = _tr_label(17)
	tr.add_child(_inv_label)
	_jewel_label = _tr_label(15)
	tr.add_child(_jewel_label)
	_weapon_label = _tr_label(17)
	tr.add_child(_weapon_label)
	_weapon_detail = _tr_label(14)
	tr.add_child(_weapon_detail)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 4)
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tr.add_child(gap)
	_camp_btn = Button.new()
	_camp_btn.text = "RETURN TO CAMP"
	_camp_btn.custom_minimum_size = Vector2(200, 48)
	_camp_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_camp_btn.add_theme_font_size_override("font_size", 16)
	_camp_btn.pressed.connect(func(): camp_button_pressed.emit())
	UiTheme.juicy(_camp_btn)
	tr.add_child(_camp_btn)
	_bag_btn = Button.new()
	_bag_btn.text = "CHARACTER / BAG  (I)"
	_bag_btn.custom_minimum_size = Vector2(200, 48)
	_bag_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_bag_btn.add_theme_font_size_override("font_size", 16)
	_bag_btn.pressed.connect(func(): bag_button_pressed.emit())
	UiTheme.juicy(_bag_btn)
	tr.add_child(_bag_btn)

	# --- PICK UP (dropped items stay on the ground until you take them back) ---
	_pick_btn = Button.new()
	_pick_btn.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_pick_btn.offset_left = -170
	_pick_btn.offset_right = 170
	_pick_btn.offset_top = -190
	_pick_btn.offset_bottom = -130
	_pick_btn.add_theme_font_size_override("font_size", 18)
	_pick_btn.visible = false
	_pick_btn.pressed.connect(func(): pick_button_pressed.emit())
	UiTheme.juicy(_pick_btn)
	_safe.add_child(_pick_btn)

	# --- FPS meter under the minimap (F3 toggles it) ---
	fps = FpsMeter.new()
	fps.position = Vector2(22, 290)
	_safe.add_child(fps)

	# --- toast ---
	_toast = _label("", 26)
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -400
	_toast.offset_right = 400
	_toast.offset_top = 150
	_toast.custom_minimum_size = Vector2(800, 0)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.modulate.a = 0.0
	_safe.add_child(_toast)

	# --- overlay (death / victory) ---
	_overlay = ColorRect.new()
	_overlay.color = Color(0.02, 0.0, 0.0, 0.78)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 18)
	center.add_child(ov)
	_overlay_title = _label("", 72)
	_overlay_title.add_theme_font_override("font", UiTheme.font(800))
	_overlay_title.add_theme_constant_override("outline_size", 12)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(_overlay_title)
	_overlay_sub = _label("", 22)
	_overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(_overlay_sub)
	_overlay_btn = Button.new()
	_overlay_btn.custom_minimum_size = Vector2(260, 70)
	_overlay_btn.add_theme_font_size_override("font_size", 26)
	_overlay_btn.pressed.connect(func(): overlay_button_pressed.emit())
	UiTheme.juicy(_overlay_btn)
	ov.add_child(_overlay_btn)


func _label(text: String, font_size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", Color(0.86, 0.8, 0.68))  # old parchment
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _tr_label(font_size: int) -> Label:
	var l := _label("", font_size)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	l.custom_minimum_size = Vector2(TR_WIDTH, 0)
	l.clip_text = true
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _bar(color: Color, min_size: Vector2) -> UiBar:
	var b := UiBar.new()
	b.custom_minimum_size = min_size
	b.color = color
	return b


func set_hp(hp: float, max_hp: float) -> void:
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_bar.text = "%d / %d" % [int(ceil(hp)), int(max_hp)]
	if _last_hp >= 0.0 and hp < _last_hp - 0.5 and _vitals:
		# the life plate jolts with the blow, harder for bigger chunks
		var kick: float = clampf((_last_hp - hp) / max_hp * 60.0, 3.0, 12.0)
		var tw := create_tween()
		tw.tween_property(_vitals, "position", _vitals_home + Vector2(kick, kick * 0.4), 0.04)
		tw.tween_property(_vitals, "position", _vitals_home + Vector2(-kick * 0.5, 0), 0.05)
		tw.tween_property(_vitals, "position", _vitals_home, 0.12)
	_emblem.hp_ratio = hp / maxf(max_hp, 1.0)
	_last_hp = hp


## Poison, stun... shown under the life bar.
func set_effects(text: String) -> void:
	if _effects_label.text != text:
		_effects_label.text = text


func set_xp(xp: int, xp_to_next: int, level: int) -> void:
	_xp_bar.max_value = xp_to_next
	_xp_bar.value = xp
	_level_label.text = "Lv %d" % level
	if _emblem.level != level and _emblem.level > 0:
		_emblem.flash = 1.0
	_emblem.level = level
	_emblem.xp_ratio = float(xp) / maxf(float(xp_to_next), 1.0)
	_emblem.queue_redraw()


func set_inventory(gold: int, jewels: Dictionary, potions: int, bag: int, bag_size: int) -> void:
	_inv_label.text = "Gold %d    Bag %d/%d" % [gold, bag, bag_size]
	# compact: upgrade jewels Lapis / Carnelian / Obsidian, then all crafting jewels together
	var craft := 0
	for id in GameData.jewels_of("craft"):
		craft += int(jewels.get(id, 0))
	_jewel_label.text = "Jewels %d/%d/%d  ·  craft %d" % [jewels.get("lapis", 0), jewels.get("carnelian", 0), jewels.get("obsidian", 0), craft]
	touch.potion_count = potions


## "" hides the button.
func set_pick(text: String, color := Color.WHITE) -> void:
	_pick_btn.visible = text != ""
	if text != "" and _pick_btn.text != text:
		_pick_btn.text = text
		_pick_btn.add_theme_color_override("font_color", color)


func set_camp_mode(on: bool) -> void:
	touch.camp_mode = on
	_camp_btn.visible = not on
	_key_label.visible = not on
	if on:
		hide_boss()


func set_weapon(text: String, color: Color, detail := "", detail_color := Color(0.7, 0.66, 0.58)) -> void:
	_weapon_label.text = text
	_weapon_label.tooltip_text = text
	_weapon_label.add_theme_color_override("font_color", color)
	_weapon_detail.text = detail
	_weapon_detail.visible = detail != ""
	_weapon_detail.add_theme_color_override("font_color", detail_color)


func set_floor(text: String) -> void:
	_floor_label.text = text


func set_key_text(text: String) -> void:
	_key_label.text = text


func show_boss(boss_name: String) -> void:
	_boss_name.text = boss_name
	_boss_box.visible = true


func set_boss_hp(hp: float, max_hp: float) -> void:
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp


func hide_boss() -> void:
	_boss_box.visible = false


func toast(text: String, color := Color.WHITE, duration := 2.5) -> void:
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(duration)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.6)


func show_overlay(title: String, subtitle: String, button_text: String, title_color := Color(0.86, 0.8, 0.68)) -> void:
	_overlay_title.text = title
	_overlay_title.add_theme_color_override("font_color", title_color)
	_overlay_sub.text = subtitle
	_overlay_btn.text = button_text
	_overlay.visible = true
	touch.visible = false
	touch.move_vector = Vector2.ZERO
	touch.attack_held = false


func hide_overlay() -> void:
	_overlay.visible = false
	touch.visible = true


## Frame-rate meter: FPS, average frame time and the worst frame of the last half second,
## measured in real time (hitstop slows the game clock, not this). Green = smooth,
## yellow = some frames over 33 ms, red = under 30 FPS.
class FpsMeter extends Label:
	const WINDOW := 0.5
	var note := ""  # phones: the 3D resolution and GPU time (main._adapt_resolution)
	var _last_us := 0
	var _acc_us := 0
	var _frames := 0
	var _worst_us := 0
	var _spikes := 0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_theme_font_size_override("font_size", 15)
		add_theme_color_override("font_outline_color", Color.BLACK)
		add_theme_constant_override("outline_size", 5)
		text = "-- fps"

	func _process(_delta: float) -> void:
		var now := Time.get_ticks_usec()
		if _last_us == 0:
			_last_us = now
			return
		var dt := now - _last_us
		_last_us = now
		_acc_us += dt
		_frames += 1
		_worst_us = maxi(_worst_us, dt)
		if dt > 33000:
			_spikes += 1
		if _acc_us >= WINDOW * 1000000.0:
			var avg_ms := _acc_us / 1000.0 / _frames
			var fps_v := 1000.0 / avg_ms
			text = "%d fps  %.1f ms  worst %d ms" % [roundi(fps_v), avg_ms, roundi(_worst_us / 1000.0)]
			if note != "":
				text += "\n" + note
			var c := Color(0.45, 1.0, 0.45)
			if fps_v < 30.0:
				c = Color(1.0, 0.35, 0.3)
			elif _spikes > 0 or fps_v < 50.0:
				c = Color(1.0, 0.85, 0.3)
			add_theme_color_override("font_color", c)
			_acc_us = 0
			_frames = 0
			_worst_us = 0
			_spikes = 0


## Bronze medallion with the hero level, an XP ring around it and a red glow
## that throbs when life is low. Flashes gold on level up.
class Emblem extends Control:
	var level := 0
	var xp_ratio := 0.0
	var hp_ratio := 1.0
	var flash := 0.0
	var _t := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	var _drawn := []

	func _process(delta: float) -> void:
		_t += delta
		var animating := flash > 0.0 or hp_ratio < 0.3  # level-up flash, low-life throb
		flash = maxf(0.0, flash - delta * 0.8)
		var now := [level, xp_ratio, hp_ratio < 0.3, size]
		if animating or now != _drawn:  # redraw only when something shows a change
			_drawn = now
			queue_redraw()

	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.5 - 3.0
		if hp_ratio < 0.3:
			var a := 0.25 + 0.25 * sin(_t * 7.0)
			draw_circle(c, r + 6.0, Color(0.9, 0.05, 0.02, a))
		if flash > 0.0:
			draw_circle(c, r + 10.0 * flash, Color(1.0, 0.8, 0.3, 0.5 * flash))
		draw_circle(c, r + 2.0, Color(0, 0, 0, 0.9))
		draw_circle(c, r, Color(0.36, 0.26, 0.13))
		draw_circle(c, r - 3.0, Color(0.1, 0.07, 0.05))
		# XP ring
		draw_arc(c, r - 6.5, 0, TAU, 48, Color(0.2, 0.13, 0.3, 0.9), 4.0)
		if xp_ratio > 0.0:
			draw_arc(c, r - 6.5, -PI * 0.5, -PI * 0.5 + TAU * clampf(xp_ratio, 0.0, 1.0), 48, Color(0.65, 0.45, 1.0), 4.0)
		draw_circle(c, r - 10.0, Color(0.06, 0.04, 0.03))
		draw_arc(c, r - 10.0, 0, TAU, 40, Color(0.78, 0.62, 0.36, 0.7), 1.5)
		var font := get_theme_default_font()
		var txt := str(level)
		var fs := 30 if level < 100 else 24
		var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var pos := c + Vector2(-ts.x * 0.5, (font.get_ascent(fs) - font.get_descent(fs)) * 0.5)
		draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color.BLACK)
		draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1.0, 0.86, 0.55).lerp(Color.WHITE, flash))


## Insets of the device's safe area, converted to UI units (0 on desktop).
func _apply_safe_area() -> void:
	var win := Vector2(DisplayServer.window_get_size())
	var vp := get_viewport().get_visible_rect().size
	if win.x <= 0 or win.y <= 0:
		return
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var screen := Vector2(DisplayServer.screen_get_size())
	if safe.size.x <= 0 or screen.x <= 0 or not OS.has_feature("mobile"):
		return
	var k := vp / win
	_safe.offset_left = safe.position.x * k.x
	_safe.offset_top = safe.position.y * k.y
	_safe.offset_right = -(screen.x - safe.end.x) * k.x
	_safe.offset_bottom = -(screen.y - safe.end.y) * k.y
