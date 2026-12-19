## The title screen: play online (server, name, password) or offline (the save on this phone).
## The camp runs behind it. Emits play_offline, or asks main.online to log in.
extends CanvasLayer

const UiTheme := preload("res://scripts/ui_theme.gd")
const CONFIG := "user://online.cfg"
const DEFAULT_HOST := "127.0.0.1"

signal play_offline
signal login_requested(host: String, username: String, password: String, register: bool)

var _host: LineEdit
var _user: LineEdit
var _pass: LineEdit
var _status: Label
var _buttons: Array = []


func _ready() -> void:
	layer = 50
	process_mode = Node.PROCESS_MODE_ALWAYS
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.55)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.LEATHER, UiTheme.BRONZE, 2, 4, 10))
	center.add_child(panel)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 26)
	panel.add_child(pad)
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(460, 0)
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	var title := Label.new()
	title.text = "THE TOWER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 40)
	title.add_theme_color_override("font_color", UiTheme.BRONZE_LIGHT)
	col.add_child(title)
	var sub := Label.new()
	sub.text = "Play online with others in the camp"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", UiTheme.PARCHMENT)
	col.add_child(sub)

	var cfg := ConfigFile.new()
	cfg.load(CONFIG)
	_host = _field(col, "Server", cfg.get_value("online", "host", DEFAULT_HOST))
	_user = _field(col, "Name", cfg.get_value("online", "username", ""))
	_pass = _field(col, "Password", "")
	_pass.secret = true
	_pass.text_submitted.connect(func(_t): _submit(false))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	_buttons.append(_button(row, "ENTER", func(): _submit(false)))
	_buttons.append(_button(row, "NEW HERO", func(): _submit(true)))
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.custom_minimum_size = Vector2(0, 48)
	col.add_child(_status)
	_buttons.append(_button(col, "PLAY OFFLINE", func(): play_offline.emit()))


func _field(parent: Control, label: String, value: String) -> LineEdit:
	var l := Label.new()
	l.text = label
	l.add_theme_color_override("font_color", UiTheme.BRONZE_LIGHT)
	parent.add_child(l)
	var e := LineEdit.new()
	e.text = value
	e.custom_minimum_size = Vector2(0, 52)
	parent.add_child(e)
	return e


func _button(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 60)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _submit(register: bool) -> void:
	if _user.text.strip_edges().length() < 3 or _pass.text.length() < 6:
		show_status("Name: at least 3 letters. Password: at least 6.", true)
		return
	var cfg := ConfigFile.new()
	cfg.set_value("online", "host", _host.text.strip_edges())
	cfg.set_value("online", "username", _user.text.strip_edges())
	cfg.save(CONFIG)  # never the password
	set_busy(true)
	show_status("Creating your hero..." if register else "Connecting...", false)
	login_requested.emit(_host.text, _user.text, _pass.text, register)


func set_busy(busy: bool) -> void:
	for b in _buttons:
		b.disabled = busy


func show_status(text: String, bad: bool) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", Color(1, 0.45, 0.35) if bad else UiTheme.PARCHMENT)
