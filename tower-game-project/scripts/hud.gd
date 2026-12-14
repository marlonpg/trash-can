extends CanvasLayer
## On-screen interface: health/XP bars, loot counters, floor info, boss bar,
## toast messages, the touch controls and the death/victory overlay.

const TouchControls := preload("res://scripts/touch_controls.gd")

signal overlay_button_pressed
signal camp_button_pressed
signal bag_button_pressed

var touch: TouchControls
var _hp_bar: ProgressBar
var _hp_label: Label
var _xp_bar: ProgressBar
var _effects_label: Label
var _level_label: Label
var _floor_label: Label
var _key_label: Label
var _inv_label: Label
var _weapon_label: Label
var _boss_box: VBoxContainer
var _boss_name: Label
var _boss_bar: ProgressBar
var _toast: Label
var _toast_tween: Tween
var _overlay: ColorRect
var _overlay_title: Label
var _overlay_sub: Label
var _overlay_btn: Button
var _camp_btn: Button
var _bag_btn: Button


func _ready() -> void:
	touch = TouchControls.new()
	add_child(touch)

	# --- top-left: HP / XP ---
	var tl := VBoxContainer.new()
	tl.position = Vector2(20, 16)
	tl.custom_minimum_size = Vector2(300, 0)
	add_child(tl)
	_level_label = _label("Lv 1", 20)
	tl.add_child(_level_label)
	_hp_bar = _bar(Color(0.8, 0.12, 0.12), Vector2(300, 26))
	tl.add_child(_hp_bar)
	_hp_label = _label("", 16)
	_hp_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_bar.add_child(_hp_label)
	_xp_bar = _bar(Color(0.55, 0.35, 0.9), Vector2(300, 8))
	tl.add_child(_xp_bar)
	_effects_label = _label("", 17)
	_effects_label.add_theme_color_override("font_color", Color(0.55, 1.0, 0.4))
	tl.add_child(_effects_label)

	# --- top-center: floor / key / boss ---
	var tc := VBoxContainer.new()
	tc.set_anchors_preset(Control.PRESET_CENTER_TOP)
	tc.offset_left = -260
	tc.offset_right = 260
	tc.offset_top = 12
	tc.custom_minimum_size = Vector2(520, 0)
	tc.alignment = BoxContainer.ALIGNMENT_BEGIN
	add_child(tc)
	_floor_label = _label("", 24)
	_floor_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc.add_child(_floor_label)
	_key_label = _label("", 18)
	_key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tc.add_child(_key_label)
	_boss_box = VBoxContainer.new()
	_boss_box.visible = false
	tc.add_child(_boss_box)
	_boss_name = _label("", 20)
	_boss_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_boss_name.add_theme_color_override("font_color", Color(1, 0.55, 0.2))
	_boss_box.add_child(_boss_name)
	_boss_bar = _bar(Color(0.9, 0.35, 0.05), Vector2(520, 20))
	_boss_box.add_child(_boss_bar)

	# --- top-right: inventory ---
	var tr := VBoxContainer.new()
	tr.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr.offset_left = -380
	tr.offset_right = -20
	tr.offset_top = 16
	tr.custom_minimum_size = Vector2(360, 0)
	add_child(tr)
	_inv_label = _label("", 18)
	_inv_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr.add_child(_inv_label)
	_weapon_label = _label("", 18)
	_weapon_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	tr.add_child(_weapon_label)
	_camp_btn = Button.new()
	_camp_btn.text = "RETURN TO CAMP"
	_camp_btn.custom_minimum_size = Vector2(200, 48)
	_camp_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_camp_btn.add_theme_font_size_override("font_size", 16)
	_camp_btn.pressed.connect(func(): camp_button_pressed.emit())
	tr.add_child(_camp_btn)
	_bag_btn = Button.new()
	_bag_btn.text = "CHARACTER / BAG  (I)"
	_bag_btn.custom_minimum_size = Vector2(200, 48)
	_bag_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_bag_btn.add_theme_font_size_override("font_size", 16)
	_bag_btn.pressed.connect(func(): bag_button_pressed.emit())
	tr.add_child(_bag_btn)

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
	add_child(_toast)

	# --- overlay (death / victory) ---
	_overlay = ColorRect.new()
	_overlay.color = Color(0, 0, 0, 0.7)
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(center)
	var ov := VBoxContainer.new()
	ov.add_theme_constant_override("separation", 18)
	center.add_child(ov)
	_overlay_title = _label("", 64)
	_overlay_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(_overlay_title)
	_overlay_sub = _label("", 22)
	_overlay_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ov.add_child(_overlay_sub)
	_overlay_btn = Button.new()
	_overlay_btn.custom_minimum_size = Vector2(260, 70)
	_overlay_btn.add_theme_font_size_override("font_size", 26)
	_overlay_btn.pressed.connect(func(): overlay_button_pressed.emit())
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


func _bar(color: Color, min_size: Vector2) -> ProgressBar:
	var b := ProgressBar.new()
	b.custom_minimum_size = min_size
	b.show_percentage = false
	b.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.6)
	bg.set_corner_radius_all(4)
	var fg := StyleBoxFlat.new()
	fg.bg_color = color
	fg.set_corner_radius_all(4)
	b.add_theme_stylebox_override("background", bg)
	b.add_theme_stylebox_override("fill", fg)
	return b


func set_hp(hp: float, max_hp: float) -> void:
	_hp_bar.max_value = max_hp
	_hp_bar.value = hp
	_hp_label.text = "%d / %d" % [int(ceil(hp)), int(max_hp)]


## Poison, stun... shown under the life bar.
func set_effects(text: String) -> void:
	if _effects_label.text != text:
		_effects_label.text = text


func set_xp(xp: int, xp_to_next: int, level: int) -> void:
	_xp_bar.max_value = xp_to_next
	_xp_bar.value = xp
	_level_label.text = "Lv %d" % level


func set_inventory(gold: int, jewels: Dictionary, potions: int, bag: int, bag_size: int) -> void:
	_inv_label.text = "Gold %d    Jewels %d/%d/%d    Bag %d/%d" % [gold, jewels["lapis"], jewels["carnelian"], jewels["obsidian"], bag, bag_size]
	touch.potion_count = potions


func set_camp_mode(on: bool) -> void:
	touch.camp_mode = on
	_camp_btn.visible = not on
	_key_label.visible = not on
	if on:
		hide_boss()


func set_weapon(text: String, color: Color) -> void:
	_weapon_label.text = text
	_weapon_label.add_theme_color_override("font_color", color)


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
