extends CanvasLayer
## The inventory (Path of Exile style: docked on the right, the world stays visible) and the
## camp NPC panels (on the left, next to it): blacksmith (repair / jewel upgrades), river
## trader (buy / sell), healer, the vault (store / take) and the Tower Gate.
##
## Inventory: Diablo 3 style hero stats on the left of the paper doll (gear around the
## hero) and the bag below it, where every jewel kind is a stack in one square (the vault
## too). The game keeps running while it is open. Every item is a square with its icon:
##   tap = details (a card next to the panel; tap it again or anywhere else to close; an item
##   you could wear also shows the one you wear now on an EQUIPPED card, Diablo 3 style)
##   double-tap = equip / take off / take / buy
##   right-click = sell at the trader, store/take at the vault   drag = move, equip, sell,
##   store, drop on the ground (in the tower), or drop a jewel on an item to use it.
## Selecting an item shows how your stats would change wearing it.
## All rules live in GameState; this script only displays and calls it.

const GameData := preload("res://scripts/game_data.gd")
const Camp := preload("res://scripts/camp.gd")
const GameState := preload("res://scripts/game_state.gd")
const HeroPreview := preload("res://scripts/hero_preview.gd")
const UiTheme := preload("res://scripts/ui_theme.gd")
const Juice := preload("res://scripts/juice.gd")

## Mu Online style item squares: one item = one square with its icon.
const SLOT_PX := 64
const DOLL_SIZE := Vector2(344, 300)
const BAG_COLUMNS := 8
const VAULT_COLUMNS := 8
const STOCK_SLOTS := 16
## The inventory panel width (before scaling) and the screen margin.
const INV_W := 600.0
const MARGIN := 12.0
const STATS_W := 214.0
const TIP_W := 330.0
## Two taps on the same square within this time = a double-tap.
const DOUBLE_TAP_MS := 420

signal closed
signal enter_tower(floor_num: int)
signal heal_requested
signal toast(text: String, color: Color)
signal drop_item(item: Dictionary)

const PARCHMENT := Color(0.86, 0.8, 0.68)
const GOLD := Color(1.0, 0.82, 0.35)
const BAD := Color(1.0, 0.4, 0.35)
const GOOD := Color(0.5, 1.0, 0.5)
const DIM := Color(0.6, 0.55, 0.5)
const SECTION := Color(0.6, 0.5, 0.35)
const AFFIX := Color(0.55, 0.7, 1.0)

## NPCs that open next to the inventory (the others use the whole screen).
const WITH_INVENTORY := ["merchant", "vault", "blacksmith"]

var state
## Items the river trader is selling this visit.
var stock: Array = []
var floor_names := {}
var player_hp_full := true
## The hero node (for live stats).
var player
## The inventory was opened inside the tower (items can be dropped on the ground there).
var in_tower := false

var _root: ColorRect
## Left: the NPC panel (or a look at the vault from the inventory).
var _panel: PanelContainer
var _title: Label
var _subtitle: Label
var _gold: Label
var _content: VBoxContainer
var _scroll: ScrollContainer
var _result_label: Label
## Right: the inventory.
var _inv: PanelContainer
var _inv_box: VBoxContainer
var _inv_result: Label
## The selected item's card.
var _tip: PanelContainer
var _tip_box: VBoxContainer
## Diablo 3 style: the item you wear in that slot, shown next to the selected item's card.
var _tip_worn: PanelContainer
var _tip_worn_box: VBoxContainer
## Scales used to make everything fit (see _layout).
var fit_scale := 1.0
var inv_scale := 1.0
var _current := ""
## The inventory shows the vault on the left (look only).
var _vault_view := false
## Selected square: {} or {"where": "bag"|"vault"|"worn"|"stock"|"jewel"|"vjewel", "key": index, slot or
## jewel id}. "jewel" = a jewel stack in the bag, "vjewel" = one in the vault.
var _sel: Dictionary = {}
var _sel_cell: Control
var _last_tap := {"where": "", "key": null, "ms": -10000}
## The hero wearing his gear (kept between refreshes; re-parented into each new layout).
var _preview: HeroPreview
var _result_text := ""
var _result_color := PARCHMENT
var _craft_rng := RandomNumberGenerator.new()
## Online: online.act(op, args). Every action is then asked of the server, which owns the
## character; its answer comes back in server_result (and the new character in state).
var online_act := Callable()
## What we asked and are waiting for: op -> {text (shown on success), jewel}.
var _pending := {}
var _layout_serial := 0
## What is being dragged (to drop it on the ground when released outside the panels).
var _drag_data = null
## The "Life" value in the stats (kept up to date while you fight with the inventory open).
var _life_value: Label
var _life_t := 0.0
var _refresh_queued := false
var _refreshed_frame := -1
## When the panel last closed (so the same key press doesn't reopen it).
var closed_at_frame := -10


func _ready() -> void:
	layer = 3
	_root = ColorRect.new()
	_root.color = Color(0, 0, 0, 0)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	# dropping an item outside the panels = on the ground (in the tower)
	_root.set_drag_forwarding(Callable(), _can_drop_world, _drop_world)
	get_viewport().size_changed.connect(func(): _layout())
	if state:
		state.changed.connect(_on_state_changed)

	# ---- left: NPC panel
	_panel = _make_panel()
	_root.add_child(_panel)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	_panel.add_child(vb)
	var header := HBoxContainer.new()
	vb.add_child(header)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(titles)
	_title = _label("", 26, GOLD)
	_title.clip_text = true
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	titles.add_child(_title)
	_subtitle = _label("", 15, PARCHMENT)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(_subtitle)
	# the result of the last action, always visible (never pushed below the fold)
	_result_label = _label("", 17, PARCHMENT)
	_result_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(_result_label)
	_gold = _label("", 18, GOLD)
	header.add_child(_gold)
	var close := _button("CLOSE", close_panel)
	close.custom_minimum_size = Vector2(120, 48)
	header.add_child(close)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(_scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	_scroll.add_child(_content)
	# the trader buys whatever is dropped on his panel
	for c in [_panel, _scroll, _content]:
		c.set_drag_forwarding(Callable(), _can_drop_panel, _drop_panel)

	# ---- right: inventory
	_inv = _make_panel(Color(0.07, 0.055, 0.045, 1.0))
	_root.add_child(_inv)
	_inv_box = VBoxContainer.new()
	_inv_box.add_theme_constant_override("separation", 5)
	_inv.add_child(_inv_box)
	_inv.set_drag_forwarding(Callable(), _can_drop_inv, _drop_inv)

	# ---- the selected item's card
	_tip = _make_panel(Color(0.04, 0.03, 0.025, 0.97))
	_tip.custom_minimum_size.x = TIP_W
	_tip.visible = false
	_root.add_child(_tip)
	_tip_box = VBoxContainer.new()
	_tip_box.add_theme_constant_override("separation", 3)
	_tip.add_child(_tip_box)
	_tip_worn = _make_panel(Color(0.035, 0.03, 0.03, 0.97))
	_tip_worn.custom_minimum_size.x = TIP_W
	_tip_worn.visible = false
	_root.add_child(_tip_worn)
	_tip_worn_box = VBoxContainer.new()
	_tip_worn_box.add_theme_constant_override("separation", 3)
	_tip_worn.add_child(_tip_worn_box)


func _make_panel(bg := Color(0.07, 0.055, 0.045, 0.96)) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = Color(0.45, 0.33, 0.15)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	p.add_theme_stylebox_override("panel", sb)
	return p


func is_open() -> bool:
	return _root.visible


## The inventory doesn't stop the game (NPC screens do): you can walk and fight with it open.
func lets_play() -> bool:
	return _root.visible and _current == "inventory" and not _vault_view


## Loot picked up, gold, etc. while the inventory is open: redraw once at the end of the frame
## (not while an item is being dragged).
func _on_state_changed() -> void:
	if _root.visible and not _refresh_queued:
		_refresh_queued = true
		_deferred_refresh.call_deferred()


func _deferred_refresh() -> void:
	_refresh_queued = false
	if not _root.visible or _refreshed_frame == Engine.get_process_frames():
		return
	if get_viewport().gui_is_dragging():
		_refresh_queued = true
		return  # redone when the drag ends
	refresh()


func _notification(what: int) -> void:
	if what != NOTIFICATION_DRAG_END:
		return
	var data = _drag_data
	_drag_data = null
	if _refresh_queued:
		_refresh_queued = false
		_deferred_refresh.call_deferred()
	# released outside the panels (the inventory lets touches through, so nothing caught it)
	if data == null or not _root.visible or get_viewport().gui_is_drag_successful():
		return
	var at := get_viewport().get_mouse_position()
	for c in [_inv, _panel, _tip, _tip_worn]:
		if c.visible and c.get_global_rect().has_point(at):
			return
	if _can_drop_world(at, data):
		_drop_world(at, data)


func _process(delta: float) -> void:
	if _life_value == null or not _root.visible or player == null:
		return
	_life_t -= delta
	if _life_t <= 0.0:
		_life_t = 0.25
		_life_value.text = "%d/%d" % [int(ceil(player.hp)), int(player.full_max_hp())]


func open(id: String) -> void:
	_current = id
	_result_text = ""
	_vault_view = false
	_sel = {}
	_root.visible = true
	_panel.modulate.a = 0.0  # shown once fitted to the screen
	_inv.modulate.a = 0.0
	_tip.modulate.a = 0.0
	_tip_worn.modulate.a = 0.0
	refresh()


func close_panel() -> void:
	closed_at_frame = Engine.get_physics_frames()
	_root.visible = false
	_current = ""
	_sel = {}
	closed.emit()


## Which panels this screen shows.
func _shows_inventory() -> bool:
	return _current == "inventory" or _current in WITH_INVENTORY


func _shows_left() -> bool:
	return _current != "inventory" or _vault_view


func refresh() -> void:
	if not _root.visible:
		return
	if _preview and _preview.get_parent():
		_preview.get_parent().remove_child(_preview)
	_sel_cell = null
	if not _selected_valid():
		_sel = {}
	_refreshed_frame = Engine.get_process_frames()
	_life_value = null
	_inv.visible = _shows_inventory()
	# the inventory alone lets every touch through to the game (joystick, buttons): the game goes on
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE if lets_play() else Control.MOUSE_FILTER_STOP
	_panel.visible = _shows_left()
	# the world stays visible next to the inventory (Path of Exile); full NPC screens dim it
	_root.color = Color(0, 0, 0, 0.0 if _current == "inventory" else (0.3 if _inv.visible else 0.55))
	for c in _content.get_children():
		c.queue_free()
	if _panel.visible:
		_gold.text = "Gold %d   " % state.gold
		_gold.visible = not _inv.visible  # the inventory shows it
		if _current == "inventory":
			_title.text = "Baú dos Sobreviventes"
		else:
			var npc: Dictionary = Camp.NPCS[_current]
			_title.text = npc["name"] if npc["title"] == "" else "%s — %s" % [npc["name"], npc["title"]]
		match _current:
			"blacksmith": _build_blacksmith()
			"merchant": _build_merchant()
			"healer": _build_healer()
			"gate": _build_gate()
			"vault": _build_vault(false)
			"inventory": _build_vault(true)
	if _inv.visible:
		_build_inventory()
	_build_tip()
	if _preview and not _preview.get_parent():
		_preview.visible = false  # kept (not orphaned) while no doll is shown
		add_child(_preview)
	var show_here := _panel.visible and not _inv.visible
	_result_label.text = _result_text
	_result_label.add_theme_color_override("font_color", _result_color)
	_result_label.visible = show_here and _result_text != ""
	_layout()


func _set_result(text: String, color: Color) -> void:
	_result_text = text
	_result_color = color
	refresh()


func _save() -> void:
	state.save()


## Places and scales the panels once the containers have laid out: the inventory is docked on
## the right at full height, the NPC panel takes the rest of the width, the item card sits
## next to the selected square. Everything shrinks (uniformly) rather than scroll.
func _layout() -> void:
	if not _root.visible:
		return
	_layout_serial += 1
	var serial := _layout_serial
	await get_tree().process_frame
	if not _root.visible or serial != _layout_serial:
		return
	var vp := _root.size
	var avail_h := vp.y - MARGIN * 2.0
	var used_right := 0.0
	if _inv.visible:
		var need := _inv_box.get_combined_minimum_size().y + 28.0
		inv_scale = clampf(avail_h / need, 0.55, 1.0)
		_inv.scale = Vector2(inv_scale, inv_scale)
		_inv.size = Vector2(INV_W, avail_h / inv_scale)
		_inv.position = Vector2(vp.x - MARGIN - INV_W * inv_scale, MARGIN)
		used_right = INV_W * inv_scale + MARGIN
	if _panel.visible:
		var avail := Vector2(vp.x - MARGIN * 2.0 - used_right, avail_h)
		_panel.position = Vector2(MARGIN, MARGIN)
		var s := fit_scale
		for i in 4:  # text wraps change with the width, so settle in a few passes
			_panel.scale = Vector2(s, s)
			_panel.size = avail / s
			await get_tree().process_frame
			if not _root.visible or serial != _layout_serial:
				return
			var need := _content.get_combined_minimum_size().y
			var other := _panel.size.y - _scroll.size.y  # header, paddings
			var fit := minf(1.0, avail.y / (need + other + 4.0))
			if absf(fit - s) < 0.01:
				break
			s = maxf(0.6, fit)
		_panel.scale = Vector2(s, s)
		_panel.size = avail / s
		fit_scale = s
	_place_tip()
	_panel.modulate.a = 1.0
	_inv.modulate.a = 1.0


## The item card: left of the inventory for its squares, right of the square for the left panel.
func _place_tip() -> void:
	if not _tip.visible:
		return
	var s := inv_scale if _inv.visible else fit_scale
	_tip.scale = Vector2(s, s)
	_tip.size = Vector2.ZERO
	_tip_worn.scale = Vector2(s, s)
	_tip_worn.size = Vector2.ZERO
	await get_tree().process_frame
	if not _root.visible or not _tip.visible:
		return
	var vp := _root.size
	var left_of_inv: bool = _inv.visible and _sel.get("where", "") in ["bag", "worn", "jewel"]
	if _tip_worn.visible:
		# both cards side by side: shrink the pair if the room next to it is too narrow
		var room := (_inv.position.x if left_of_inv else vp.x) - MARGIN - 14.0
		var both := _tip.size.x + _tip_worn.size.x + 6.0
		s = minf(s, room / both)
		_tip.scale = Vector2(s, s)
		_tip_worn.scale = Vector2(s, s)
	var tsz := _tip.size * s
	var r := Rect2(_inv.position, Vector2.ZERO)
	if is_instance_valid(_sel_cell) and _sel_cell.is_inside_tree():
		r = _sel_cell.get_global_rect()
	var x: float
	if left_of_inv:
		x = _inv.position.x - tsz.x - 8.0
	else:
		x = r.end.x + 10.0
	x = clampf(x, MARGIN, vp.x - MARGIN - tsz.x)
	var y := clampf(r.position.y - 30.0, MARGIN, vp.y - MARGIN - tsz.y)
	if _tip_worn.visible:
		var wsz := _tip_worn.size * s
		var wx := x - wsz.x - 6.0
		if wx < MARGIN:  # no room on the left: the worn card goes first, the selected one after it
			wx = MARGIN
			x = wx + wsz.x + 6.0
		_tip_worn.position = Vector2(wx, clampf(y, MARGIN, vp.y - MARGIN - wsz.y))
		_tip_worn.modulate.a = 1.0
	_tip.position = Vector2(x, y)
	_tip.modulate.a = 1.0


## True when everything shows without scrolling or shrinking too much (tests).
func fits() -> bool:
	var ok := true
	if _panel.visible:
		ok = ok and _content.get_combined_minimum_size().y <= _scroll.size.y + 2.0
	if _inv.visible:
		var need := (_inv_box.get_combined_minimum_size().y + 28.0) * inv_scale
		ok = ok and need <= _root.size.y - MARGIN * 2.0 + 2.0 and _inv.get_global_rect().end.x <= _root.size.x + 1.0
	for c in [_tip, _tip_worn]:
		if c.visible:
			var tr: Rect2 = c.get_global_rect()
			ok = ok and tr.position.y >= 0.0 and tr.end.y <= _root.size.y + 1.0 and tr.position.x >= 0.0 \
				and tr.end.x <= _root.size.x + 1.0
	return ok


func _unhandled_input(event: InputEvent) -> void:
	if _root.visible and _current == "inventory" and event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		close_panel()


## The item card closes on a click anywhere else: the world, a panel's background, an empty
## spot. Clicks on the cards themselves or on any square / button keep it (those decide).
func _input(event: InputEvent) -> void:
	if not (_root.visible and not _sel.is_empty() and event is InputEventMouseButton
			and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	if not clicks_away(event.position):
		return
	_sel = {}
	_result_text = ""
	refresh()


## True when a click at `at` (screen) lands on nothing that keeps the card open.
func clicks_away(at: Vector2) -> bool:
	for c in [_tip, _tip_worn]:
		if c.visible and c.get_global_rect().has_point(at):
			return false
	for b in _root.find_children("*", "BaseButton", true, false):
		if b.is_visible_in_tree() and b.get_global_rect().has_point(at):
			return false
	return true


# ------------------------------------------------------------------ the inventory (right)

func _build_inventory() -> void:
	for c in _inv_box.get_children():
		_inv_box.remove_child(c)
		c.queue_free()
	# header
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_inv_box.add_child(header)
	var t := _label("INVENTORY", 24, GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(t)
	if _current == "inventory":
		var vb := _small_button("VAULT" if not _vault_view else "HIDE VAULT", _toggle_vault_view)
		vb.custom_minimum_size = Vector2(120, 40)
		header.add_child(vb)
	var x := _small_button("✕", close_panel)
	x.custom_minimum_size = Vector2(48, 40)
	header.add_child(x)

	# stats (left) + the hero with his gear (right)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	_inv_box.add_child(top)
	top.add_child(_stats_column())
	top.add_child(_doll())

	_inv_box.add_child(_label("BAG  %d/%d" % [state.bag_used(), GameState.BAG_SIZE], 15, SECTION))
	_inv_box.add_child(_grid(state.bag, GameState.BAG_SIZE, BAG_COLUMNS, "bag", state.jewels))

	var foot := _label("Gold %d    Potions %d/%d" % [state.gold, state.potions, GameState.MAX_POTIONS], 16, GOLD)
	_inv_box.add_child(foot)
	if state.has_corpse():
		var c := _label("Your remains on Floor %d: %d items, %d gold. Die again first and they are lost." % [
			state.corpse["floor"], state.corpse_item_count(), state.corpse.get("gold", 0)], 13, Color(0.6, 0.8, 1.0))
		_wrap(c, INV_W - 28.0)
		_inv_box.add_child(c)
	var hint := _label(_hint(), 13, DIM)
	_wrap(hint, INV_W - 28.0)
	_inv_box.add_child(hint)
	_inv_result = _label(_result_text, 16, _result_color)
	_wrap(_inv_result, INV_W - 28.0)
	_inv_result.visible = _result_text != ""
	_inv_box.add_child(_inv_result)


func _hint() -> String:
	match _current:
		"merchant":
			return "Double-tap or drag: equip / buy · Right-click: sell (or buy from the trader)"
		"vault":
			return "Double-tap or right-click: store / take · Drag between bag and vault"
	if in_tower:
		return "The fight goes on! Double-tap: equip · Drag out of the panel: drop it · Drag a jewel onto an item to use it"
	return "Double-tap: equip / take off · Drag to move · Drag a jewel onto an item to use it"


func _toggle_vault_view() -> void:
	_vault_view = not _vault_view
	_sel = {}
	_result_text = ""
	_panel.modulate.a = 0.0
	refresh()


## Diablo 3 style: the numbers that matter, with what the selected item would change.
func _stats_column() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(STATS_W, DOLL_SIZE.y)
	box.add_theme_constant_override("separation", 1)
	box.add_child(_label("Level %d" % state.level, 20, GOLD))
	box.add_child(_label("XP %d / %d" % [state.xp, state.xp_to_next], 13, DIM))
	var now := _hero_stats()
	var cand := _compare_item()
	var then := _hero_stats(cand) if not cand.is_empty() else {}
	if not now.is_empty():
		var hp_now := "%d/%d" % [int(ceil(player.hp)), int(now["life"])]
		_stat_line(box, "Life", hp_now, then, now, "life", "%+d")
		_stat_line(box, "Damage", "%d" % roundi(now["damage"]), then, now, "damage", "%+d")
		_stat_line(box, "Attacks/s", "%.2f" % now["aps"], then, now, "aps", "%+.2f")
		_stat_line(box, "Crit", "%d%%" % roundi(now["crit"]), then, now, "crit", "%+d%%")
		_stat_line(box, "Defense", "%d" % roundi(now["defense"]), then, now, "defense", "%+d")
		_stat_line(box, "Blocks", "%d%%" % roundi(now["block"]), then, now, "block", "%+d%%")
	var pts: int = state.points
	box.add_child(_label("ATTRIBUTES" + ("  · %d pts" % pts if pts > 0 else ""), 13, GOLD if pts > 0 else SECTION))
	for id in GameData.STATS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		var l := _label("%s %d" % [GameData.STATS[id]["name"], state.stats[id]], 15, PARCHMENT)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.tooltip_text = GameData.STATS[id]["desc"]
		l.mouse_filter = Control.MOUSE_FILTER_PASS
		row.add_child(l)
		if pts > 0:
			var b := _small_button("+", _do_stat.bind(id, 1))
			b.custom_minimum_size = Vector2(40, 30)
			row.add_child(b)
			if pts >= 5:
				var b5 := _small_button("+5", _do_stat.bind(id, 5))
				b5.custom_minimum_size = Vector2(44, 30)
				row.add_child(b5)
		box.add_child(row)
	return box


func _stat_line(box: VBoxContainer, title: String, value: String, then: Dictionary, now: Dictionary, key: String, fmt: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var n := _label(title, 15, DIM)
	n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(n)
	var v := _label(value, 15, PARCHMENT)
	if key == "life":
		_life_value = v
	row.add_child(v)
	var d := _label("", 15, GOOD)
	d.custom_minimum_size.x = 56
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if not then.is_empty():
		var diff: float = then[key] - now[key]
		var shown := fmt % (diff if fmt.contains(".") else roundi(diff))
		if absf(diff) >= (0.005 if fmt.contains(".") else 0.5):
			d.text = shown
			d.add_theme_color_override("font_color", GOOD if diff > 0.0 else BAD)
	row.add_child(d)
	box.add_child(row)


## The item the stats compare against: a selected item you don't wear.
func _compare_item() -> Dictionary:
	if _sel.get("where", "") in ["bag", "vault", "stock"]:
		return _selected_item()
	return {}


## Life, damage, attack speed, crit, defense and blocked damage, optionally wearing `swap`.
func _hero_stats(swap: Dictionary = {}) -> Dictionary:
	if player == null:
		return {}
	var slot := ""
	var had := false
	var old: Dictionary = {}
	if not swap.is_empty():
		slot = GameData.item_slot(swap)
		had = state.equipment.has(slot)
		old = state.equipment.get(slot, {})
		state.equipment[slot] = swap
	var r := {
		"life": player.full_max_hp(), "damage": player.damage(), "aps": 1.0 / player.attack_cooldown(),
		"crit": player.crit_chance() * 100.0, "defense": state.defense(),
		"block": GameData.defense_reduction(state.defense(), state.level) * 100.0}
	if not swap.is_empty():
		if had:
			state.equipment[slot] = old
		else:
			state.equipment.erase(slot)
	return r


## The hero (live 3D, wearing everything) with his equipment slots around him.
func _doll() -> Control:
	var doll := Panel.new()
	doll.custom_minimum_size = DOLL_SIZE
	doll.mouse_filter = Control.MOUSE_FILTER_PASS
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.025, 0.02)
	sb.border_color = Color(0.3, 0.22, 0.1)
	sb.set_border_width_all(2)
	doll.add_theme_stylebox_override("panel", sb)
	if _preview == null:
		_preview = HeroPreview.new()
	_preview.show_equipment(state.equipment)
	_preview.visible = true
	_preview.position = Vector2(SLOT_PX + 8, 8)
	_preview.size = DOLL_SIZE - Vector2(SLOT_PX * 2 + 16, 16)
	doll.add_child(_preview)
	for slot in GameData.SLOTS:
		var b := _cell(state.equipment.get(slot, {}), "worn", slot, GameData.SLOTS[slot]["name"])
		var at: Vector2 = GameData.SLOTS[slot]["ui"]
		b.position = Vector2(at.x * (DOLL_SIZE.x - SLOT_PX - 8) + 4, at.y * (DOLL_SIZE.y - SLOT_PX - 8) + 4)
		doll.add_child(b)
	return doll


## `count` squares (more if it overflows), `columns` wide: the items, then one stack per jewel
## kind in `jewels`, then empty squares.
func _grid(items: Array, count: int, columns: int, where: String, jewels: Dictionary = {}) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for i in items.size():
		g.add_child(_cell(items[i], where, i))
	var used := items.size()
	for id in GameData.JEWELS:
		if int(jewels.get(id, 0)) > 0:
			g.add_child(_jewel_cell(id, "vjewel" if where == "vault" else "jewel"))
			used += 1
	for i in range(used, maxi(count, used)):
		g.add_child(_cell({}, where, items.size() + (i - used)))
	return g


## One square: the item's icon on a frame in its rarity color, "+N" in the corner.
## Tap / double-tap / right-click / drag (see the top of the file).
func _cell(item: Dictionary, where: String, key, empty_text := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
	b.size = b.custom_minimum_size
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("cell", where)
	var selected: bool = not item.is_empty() and _sel.get("where", "") == where and _sel.get("key") == key
	if selected:
		_sel_cell = b
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.05, 0.045)
	sb.border_color = Color(0.22, 0.18, 0.13)
	sb.set_border_width_all(2)
	if not item.is_empty():
		var c: Color = GameData.RARITY_COLORS[item["rarity"]]
		sb.border_color = c.darkened(0.35)
		sb.bg_color = Color(c.r * 0.12, c.g * 0.12, c.b * 0.12) + Color(0.04, 0.035, 0.03)
		if item.get("durability", 1.0) <= 0.0:
			sb.bg_color = Color(0.25, 0.04, 0.03)
	if selected:
		sb.border_color = GOLD
		sb.set_border_width_all(4)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, sb)
	if where != "stock" or not item.is_empty():
		b.set_drag_forwarding(_drag_cell.bind(where, key), _can_drop_cell.bind(where, key), _drop_cell.bind(where, key))
	if item.is_empty():
		b.disabled = true
		if empty_text != "":
			b.text = empty_text
			b.add_theme_font_size_override("font_size", 12)
			b.add_theme_color_override("font_disabled_color", Color(0.4, 0.35, 0.28))
		return b
	b.button_down.connect(UiTheme._click)
	var icon := TextureRect.new()
	icon.texture = GameData.item_icon(item)
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	icon.offset_left = 4
	icon.offset_top = 4
	icon.offset_right = -4
	icon.offset_bottom = -4
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(icon)
	if int(item.get("plus", 0)) > 0:
		var l := _label("+%d" % item["plus"], 15, GOLD)
		l.position = Vector2(4, 2)
		b.add_child(l)
	b.pressed.connect(_tap.bind(where, key))
	b.gui_input.connect(_cell_input.bind(where, key))
	return b


## A stack of one jewel kind (bag: where "jewel", vault: "vjewel"): a cut gem in its color with
## the count, in a square like any item.
func _jewel_cell(id: String, where: String) -> Button:
	var j: Dictionary = GameData.JEWELS[id]
	var count: int = (state.jewels if where == "jewel" else state.vault_jewels).get(id, 0)
	var b := Button.new()
	b.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
	b.focus_mode = Control.FOCUS_NONE
	b.set_meta("cell", where)
	b.tooltip_text = "%s ×%d" % [j["name"], count]
	var selected: bool = _sel.get("where", "") == where and _sel.get("key") == id
	if selected:
		_sel_cell = b
	var col: Color = j["color"]
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(col.r * 0.1, col.g * 0.1, col.b * 0.1) + Color(0.04, 0.035, 0.03)
	sb.border_color = GOLD if selected else col.darkened(0.5)
	sb.set_border_width_all(4 if selected else 2)
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, sb)
	var gem := Control.new()
	gem.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	gem.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gem.draw.connect(func():
		var c := Vector2(SLOT_PX * 0.5, SLOT_PX * 0.44)
		var top := c + Vector2(0, -17)
		var right := c + Vector2(14, -3)
		var bottom := c + Vector2(0, 19)
		var left := c + Vector2(-14, -3)
		gem.draw_colored_polygon(PackedVector2Array([left, right, bottom]), col.darkened(0.25))
		gem.draw_colored_polygon(PackedVector2Array([top, right, left]), col.lightened(0.2))
		gem.draw_colored_polygon(PackedVector2Array([top, c + Vector2(5, -3), c + Vector2(-5, -3)]), col.lightened(0.6))
		gem.draw_polyline(PackedVector2Array([top, right, bottom, left, top]), col.lightened(0.45), 1.5, true))
	b.add_child(gem)
	var n := _label(str(count), 15, Color.WHITE if count > 0 else DIM)
	n.position = Vector2(SLOT_PX - 8 - 9 * str(count).length(), SLOT_PX - 24)
	b.add_child(n)
	var s := _label(j["short"], 11, col.lightened(0.3))
	s.position = Vector2(4, 1)
	s.size = Vector2(SLOT_PX - 8, 16)
	s.clip_text = true
	b.add_child(s)
	if count <= 0:
		gem.modulate.a = 0.3
	b.button_down.connect(UiTheme._click)
	b.pressed.connect(_tap.bind(where, id))
	b.gui_input.connect(_cell_input.bind(where, id))
	b.set_drag_forwarding(_drag_jewel.bind(id, where), _can_drop_on_stack.bind(where), _drop_on_stack.bind(where))
	return b


# ------------------------------------------------------------------ selection and the item card

func _select(where: String, key) -> void:
	_sel = {} if (_sel.get("where", "") == where and _sel.get("key") == key) else {"where": where, "key": key}
	_result_text = ""
	refresh()


## Tap = select (the card shows), a second tap on the same square soon after = its main action.
func _tap(where: String, key) -> void:
	var now := Time.get_ticks_msec()
	var double: bool = _last_tap["where"] == where and _last_tap["key"] == key and now - int(_last_tap["ms"]) <= DOUBLE_TAP_MS
	_last_tap = {"where": where, "key": key, "ms": now}
	if double:
		_last_tap["ms"] = -10000
		_activate(where, key)
		return
	if _sel.get("where", "") == where and _sel.get("key") == key:
		_last_tap["ms"] = -10000  # a slow second tap on the same item closes its card
		_sel = {}
	else:
		_sel = {"where": where, "key": key}
	_result_text = ""
	refresh()


func _cell_input(event: InputEvent, where: String, key) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		_context(where, key)


## Double-tap: the obvious thing for that square.
func _activate(where: String, key) -> void:
	match where:
		"bag":
			if _current == "vault":
				_do_store(key)
			else:
				_do_equip(key)
		"worn":
			_do_unequip(key)
		"vault":
			if _current == "vault":
				_do_take(key)
		"stock":
			_do_buy(key)
		"jewel":
			if _current == "vault":
				_do_move_jewel(key, true)
		"vjewel":
			if _current == "vault":
				_do_move_jewel(key, false)


## Right-click moves an item to the other side: sell it at the trader, bag <-> vault at the
## vault. It never changes your gear (that is double-click or drag).
func _context(where: String, key) -> void:
	match [_current, where]:
		["merchant", "bag"]:
			_do_sell(key)
		["merchant", "stock"]:
			_do_buy(key)
		["vault", "bag"]:
			_do_store(key)
		["vault", "worn"]:
			_do_store_worn(key)
		["vault", "vault"]:
			_do_take(key)
		["vault", "jewel"]:
			_do_move_jewel(key, true)
		["vault", "vjewel"]:
			_do_move_jewel(key, false)


func _selected_item() -> Dictionary:
	var k = _sel.get("key")
	match _sel.get("where", ""):
		"bag":
			return state.bag[k] if k < state.bag.size() else {}
		"vault":
			return state.vault[k] if k < state.vault.size() else {}
		"stock":
			return stock[k] if k < stock.size() else {}
		"worn":
			return state.equipment.get(k, {})
	return {}


func _selected_valid() -> bool:
	if _sel.is_empty():
		return true
	if _sel["where"] == "jewel":
		return state.jewels.get(_sel["key"], 0) > 0
	if _sel["where"] == "vjewel":
		return (_current == "vault" or _vault_view) and state.vault_jewels.get(_sel["key"], 0) > 0
	if _sel["where"] == "vault" and not (_current == "vault" or _vault_view):
		return false
	if _sel["where"] == "stock" and _current != "merchant":
		return false
	return not _selected_item().is_empty()


func _build_tip() -> void:
	for box in [_tip_box, _tip_worn_box]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_tip.visible = not _sel.is_empty()
	_tip_worn.visible = false
	if _sel.is_empty():
		return
	_tip.modulate.a = 0.0
	_tip_worn.modulate.a = 0.0
	if _sel["where"] in ["jewel", "vjewel"]:
		_jewel_tip(_sel["key"], _sel["where"])
		return
	var item := _selected_item()
	var where: String = _sel["where"]
	var key = _sel["key"]
	var worn_now: Dictionary = state.equipment.get(GameData.item_slot(item), {}) if where != "worn" else {}
	_card(_tip_box, item, worn_now)
	if where in ["bag", "worn"]:
		_upgrade_hint(item)
	if where != "worn":
		if worn_now.is_empty():
			_tip_box.add_child(_label("You wear nothing there", 13, DIM))
		else:
			# Diablo 3: what you wear now, on its own card next to this one
			_tip_worn.visible = true
			var head := _label("EQUIPPED", 14, SECTION)
			head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_tip_worn_box.add_child(head)
			_card(_tip_worn_box, worn_now)
		_wear_diff(item)
	if where == "stock":
		_tip_box.add_child(_label("Price %d gold" % state.buy_price(item), 15, GOLD))
	elif where == "bag" and _current == "merchant":
		_tip_box.add_child(_label("Sells for %d gold" % GameData.item_value(item), 15, GOLD))
	var buttons: Array = []
	match where:
		"bag":
			buttons.append(["EQUIP", _do_equip.bind(key), false])
			if _current == "merchant":
				buttons.append(["SELL", _do_sell.bind(key), false])
			elif _current == "vault":
				buttons.append(["STORE", _do_store.bind(key), state.vault_full()])
			elif in_tower:
				buttons.append(["DROP", _do_drop.bind(key), false])
		"worn":
			if key != "weapon":
				buttons.append(["TAKE OFF", _do_unequip.bind(key), state.bag_full()])
				if _current == "vault":
					buttons.append(["STORE", _do_store_worn.bind(key), state.vault_full()])
		"vault":
			if _current == "vault":
				buttons.append(["TAKE", _do_take.bind(key), state.bag_full()])
			else:
				_tip_box.add_child(_wrap(_label("Look only — open the vault in the camp to take it.", 13, DIM), TIP_W - 28.0))
		"stock":
			buttons.append(["BUY", _do_buy.bind(key), state.gold < state.buy_price(item) or state.bag_full()])
	if not buttons.is_empty():
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 6)
		for bt in buttons:
			var btn := _small_button(bt[0], bt[1])
			btn.disabled = bt[2]
			hb.add_child(btn)
		_tip_box.add_child(hb)


## An item's card: name, kind and base stat, durability, affixes, set. With `vs` (the item worn
## in that slot) the base stat shows the difference, Diablo 3 style.
func _card(box: VBoxContainer, item: Dictionary, vs: Dictionary = {}) -> void:
	var title := _label(item["name"] + (" +%d" % item["plus"] if item.get("plus", 0) > 0 else ""), 20, GameData.RARITY_COLORS[item["rarity"]])
	_wrap(title, TIP_W - 28.0)
	box.add_child(title)
	var kind := HBoxContainer.new()
	kind.add_theme_constant_override("separation", 6)
	kind.add_child(_label(GameData.item_kind_line(item), 14, PARCHMENT))
	if not vs.is_empty() and not GameData.is_jewelry(item):
		var weapon := GameData.item_slot(item) == "weapon"
		var diff: float = GameData.weapon_damage(item) - GameData.weapon_damage(vs) if weapon \
			else GameData.armor_value(item) - GameData.armor_value(vs)
		if absf(diff) >= 0.5:
			kind.add_child(_label("(%+d)" % roundi(diff), 14, GOOD if diff > 0.0 else BAD))
	box.add_child(kind)
	var dur_color := BAD if item["durability"] <= item["max_durability"] * 0.2 else PARCHMENT
	box.add_child(_label("Durability %d / %d%s" % [ceil(item["durability"]), item["max_durability"], "  BROKEN" if item["durability"] <= 0.0 else ""], 14, dur_color))
	for line in GameData.affix_lines(item):
		box.add_child(_label("  " + line, 15, AFFIX))
	var desc: String = GameData.ITEM_BASES.get(item.get("base", ""), {}).get("desc", "")
	if desc != "":
		box.add_child(_wrap(_label(desc, 13, DIM), TIP_W - 28.0))
	var set_id := GameData.item_set(item)
	if set_id != "":
		var aura := GameData.set_aura(state.equipment)
		var worn_n: int = aura["pieces"] if aura["set"] == set_id else 0
		box.add_child(_wrap(_label("%s set · you wear %d/%d · all at +11: aura" % [
			GameData.SETS[set_id]["name"], worn_n, GameData.SET_SLOTS.size()], 13, GameData.SETS[set_id]["color"]), TIP_W - 28.0))


## "If you wear it": how each hero stat would change (green up, red down), and the verdict.
func _wear_diff(item: Dictionary) -> void:
	var now := _hero_stats()
	if now.is_empty():
		return
	var then := _hero_stats(item)
	var rows := [["Life", "life", "%+d"], ["Damage", "damage", "%+d"], ["Attacks/s", "aps", "%+.2f"],
		["Crit", "crit", "%+d%%"], ["Defense", "defense", "%+d"], ["Blocks", "block", "%+d%%"]]
	var lines: Array = []
	for r in rows:
		var diff: float = then[r[1]] - now[r[1]]
		var dec: bool = r[2].contains(".")
		if absf(diff) >= (0.005 if dec else 0.5):
			lines.append(_label("  %s %s" % [r[2] % (diff if dec else roundi(diff)), r[0]], 15, GOOD if diff > 0.0 else BAD))
	_tip_box.add_child(_label("IF YOU WEAR IT", 13, SECTION))
	if lines.is_empty():
		_tip_box.add_child(_label("  no change", 14, DIM))
	for l in lines:
		_tip_box.add_child(l)


func _jewel_tip(id: String, where: String) -> void:
	var j: Dictionary = GameData.JEWELS[id]
	var count: int = (state.jewels if where == "jewel" else state.vault_jewels).get(id, 0)
	_tip_box.add_child(_label("%s  ×%d" % [j["name"], count], 20, j["color"]))
	var d := _label(j["desc"], 15, PARCHMENT)
	_wrap(d, TIP_W - 28.0)
	_tip_box.add_child(d)
	var how := "Drag it onto an item (bag or worn): one jewel per drop." if j["kind"] == "craft" \
		else "Drag it onto a weapon or armor piece (bag or worn) to upgrade it: one jewel per drop."
	var h := _label(how, 13, DIM)
	_wrap(h, TIP_W - 28.0)
	_tip_box.add_child(h)
	if _current == "vault":
		var b := _small_button("STORE" if where == "jewel" else "TAKE", _do_move_jewel.bind(id, where == "jewel"))
		_tip_box.add_child(b)


## The next upgrade of a weapon or armor piece: which jewel to drop on it, the chance and the risk.
func _upgrade_hint(item: Dictionary) -> void:
	var info: Dictionary = state.upgrade_info(item)
	if info.get("maxed", false):
		if not info.get("jewelry", false):
			_tip_box.add_child(_label("Upgraded to the maximum", 13, GOLD))
		return
	var j: Dictionary = GameData.JEWELS[info["jewel"]]
	var risk := "safe"
	if info["fail"] == "drop":
		risk = "may drop a level"
	elif info["fail"] == "destroy":
		risk = "may be DESTROYED"
	var l := _label("Upgrade +%d → +%d: drop a %s on it (%d%%, %d gold, %s) · you have %d" % [item["plus"], item["plus"] + 1,
		j["name"], roundi(info["chance"] * 100.0), info["fee"], risk, info["have"]], 13, j["color"])
	_tip_box.add_child(_wrap(l, TIP_W - 28.0))


# ------------------------------------------------------------------ drag and drop

func _drag_cell(_at: Vector2, where: String, key):
	var item: Dictionary = {}
	match where:
		"bag": item = state.bag[key] if key < state.bag.size() else {}
		"vault": item = state.vault[key] if key < state.vault.size() else {}
		"stock": item = stock[key] if key < stock.size() else {}
		"worn": item = state.equipment.get(key, {})
	if item.is_empty():
		return null
	if where == "vault" and _current != "vault":
		return null  # the vault seen from the tower is look-only
	_root.set_drag_preview(_drag_preview(GameData.item_icon(item), null))
	_drag_data = {"kind": "item", "where": where, "key": key}
	return _drag_data


func _drag_jewel(_at: Vector2, id: String, where: String):
	if where == "vjewel" and _current != "vault":
		return null  # the vault seen from the tower is look-only
	_root.set_drag_preview(_drag_preview(null, GameData.JEWELS[id]["color"]))
	_drag_data = {"kind": "jewel", "id": id, "from": where}
	return _drag_data


## Dropping on a jewel stack = dropping on that grid (bag or vault).
func _can_drop_on_stack(_at: Vector2, data, where: String) -> bool:
	return _drop_on_stack_action(data, where) != null


func _drop_on_stack(_at: Vector2, data, where: String) -> void:
	var act = _drop_on_stack_action(data, where)
	if act != null:
		act.call()


func _drop_on_stack_action(data, where: String):
	if where == "vjewel":
		return _drop_panel_action(data) if _current == "vault" else null
	return _drop_inv_action(data)


func _drag_preview(tex: Texture2D, gem_color) -> Control:
	var holder := Control.new()
	var r: Control
	if tex != null:
		var t := TextureRect.new()
		t.texture = tex
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		r = t
	else:
		var c := ColorRect.new()
		c.color = gem_color
		c.rotation = PI / 4.0
		c.pivot_offset = Vector2(SLOT_PX, SLOT_PX) * 0.25
		r = c
	var s := SLOT_PX * inv_scale
	r.size = Vector2(s, s) if tex != null else Vector2(s, s) * 0.5
	r.position = -r.size * 0.5
	r.modulate.a = 0.85
	holder.add_child(r)
	return holder


## What dropping `data` on the square (where, key) would do, as a callable; null = nothing.
func _drop_action(data, where: String, key):
	if not data is Dictionary:
		return null
	if data["kind"] == "jewel":
		var id: String = data["id"]
		if data["from"] == "jewel":
			if where in ["bag", "worn"] and GameData.JEWELS[id]["kind"] == "craft":
				var target: Dictionary = state.item_at(where, key)
				if not target.is_empty() and GameData.craft_problem(target, id) == "":
					return _do_craft.bind(where, key, id)
			if where in ["bag", "worn"] and GameData.JEWELS[id]["kind"] == "upgrade":
				if GameData.can_upgrade(state.item_at(where, key)):
					return _do_upgrade.bind(where, key, id)
			if where == "vault" and _current == "vault":
				return _do_move_jewel.bind(id, true)
		elif data["from"] == "vjewel" and where == "bag" and _current == "vault":
			if state.item_at("bag", key).is_empty():
				return _do_move_jewel.bind(id, false)
		return null
	var from: String = data["where"]
	var fk = data["key"]
	if from == where and fk == key:
		return null
	match where:
		"worn":
			if from == "bag" and GameData.item_slot(state.bag[fk]) == key:
				return _do_equip.bind(fk)
		"bag":
			match from:
				"bag":
					return _do_move.bind(fk, key)
				"worn":
					var target: Dictionary = state.item_at("bag", key)
					if not target.is_empty() and GameData.item_slot(target) == fk:
						return _do_equip.bind(key)  # swap with the one worn
					if fk != "weapon" and not state.bag_full():
						return _do_unequip.bind(fk)
				"vault":
					if not state.bag_full():
						return _do_take.bind(fk)
				"stock":
					if not state.bag_full() and state.gold >= state.buy_price(stock[fk]):
						return _do_buy.bind(fk)
		"vault":
			if _current != "vault" or state.vault_full():
				return null
			if from == "bag":
				return _do_store.bind(fk)
			if from == "worn" and fk != "weapon":
				return _do_store_worn.bind(fk)
		"stock":
			if from == "bag":
				return _do_sell.bind(fk)
	return null


func _can_drop_cell(_at: Vector2, data, where: String, key) -> bool:
	return _drop_action(data, where, key) != null


func _drop_cell(_at: Vector2, data, where: String, key) -> void:
	var act = _drop_action(data, where, key)
	if act != null:
		act.call()


## On the inventory panel (not on a square): into the bag.
func _can_drop_inv(_at: Vector2, data) -> bool:
	return _drop_inv_action(data) != null


func _drop_inv(_at: Vector2, data) -> void:
	var act = _drop_inv_action(data)
	if act != null:
		act.call()


func _drop_inv_action(data):
	if not data is Dictionary:
		return null
	if data["kind"] == "jewel":
		return _drop_action(data, "bag", state.bag.size()) if data["from"] == "vjewel" else null
	if data["where"] == "bag":
		return null
	return _drop_action(data, "bag", state.bag.size())


## On the trader's panel: sell. On the vault panel: store.
func _can_drop_panel(_at: Vector2, data) -> bool:
	return _drop_panel_action(data) != null


func _drop_panel(_at: Vector2, data) -> void:
	var act = _drop_panel_action(data)
	if act != null:
		act.call()


func _drop_panel_action(data):
	if not data is Dictionary:
		return null
	if data["kind"] == "jewel":
		return _drop_action(data, "vault", -1) if data["from"] == "jewel" else null
	if _current == "merchant":
		return _drop_action(data, "stock", -1)
	if _current == "vault":
		return _drop_action(data, "vault", -1)
	return null


## Out of the panels, in the tower: on the ground next to the hero.
func _can_drop_world(_at: Vector2, data) -> bool:
	return in_tower and data is Dictionary and data["kind"] == "item" \
		and (data["where"] == "bag" or (data["where"] == "worn" and data["key"] != "weapon"))


func _drop_world(_at: Vector2, data) -> void:
	if data["where"] == "bag":
		_do_drop(data["key"])
	else:
		_do_drop_worn(data["key"])


# ------------------------------------------------------------------ actions

## Online: sends the action to the server and returns true (the answer is server_result).
func _ask(op: String, args: Dictionary, ok_text := "", jewel := "") -> bool:
	if not online_act.is_valid():
		return false
	_pending[op] = {"text": ok_text, "jewel": jewel}
	online_act.call(op, args)
	return true


## The server's answer to an action: {op, ok, msg, result?}.
func server_result(res: Dictionary) -> void:
	var op := str(res.get("op", ""))
	var ask: Dictionary = _pending.get(op, {})
	_pending.erase(op)
	var ok := bool(res.get("ok", false))
	var msg := str(res.get("msg", ""))
	var text: String = msg if msg != "" else str(ask.get("text", ""))
	match op:
		"craft":
			var jewel: String = ask.get("jewel", "lapis")
			_set_result(text, GameData.JEWELS.get(jewel, {}).get("color", GOOD) if ok else BAD)
			if ok:
				Juice.sfx("jewel_apply", null, 0.0, 0.03)
		"upgrade":
			var result := str(res.get("result", "error"))
			var color := GOOD
			match result:
				"drop", "fail": color = GOLD
				"destroyed", "error": color = BAD
			if result == "destroyed":
				_sel = {}
			var sound: String = {"drop": "jewel_fail", "fail": "jewel_fail", "destroyed": "jewel_break"}.get(result, "jewel_apply")
			if result != "error":
				Juice.sfx(sound, null, 0.0, 0.03)
			_set_result(text, color)
			toast.emit(text, color)
		"sell", "gold":
			_set_result(text, GOLD if ok else BAD)
		"drop", "dropworn":
			_set_result(text, PARCHMENT if ok else BAD)
		"bagmove":
			_result_text = "" if ok else text
			refresh()
		_:
			_set_result(text, GOOD if ok else BAD)


func _done(err: String, ok_text: String) -> void:
	_set_result(ok_text if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_equip(i: int) -> void:
	if i < 0 or i >= state.bag.size():
		return
	_sel = {}
	var slot := GameData.item_slot(state.bag[i])
	if _ask("equip", {"i": i}, "Equipped " + GameData.item_label(state.bag[i])):
		return
	state.equip(i)
	_done("", "Equipped " + GameData.item_label(state.equipment[slot]))


func _do_unequip(slot: String) -> void:
	_sel = {}
	if _ask("unequip", {"slot": slot}, "Put away in your bag."):
		return
	_done(state.unequip(slot), "Put away in your bag.")


func _do_move(from: int, to: int) -> void:
	_sel = {}
	if _ask("bagmove", {"from": from, "to": to}):
		return
	state.move_in_bag(from, to)
	_result_text = ""
	refresh()
	_save()


func _do_sell(i: int) -> void:
	if i < 0 or i >= state.bag.size():
		return
	_sel = {}
	if _ask("sell", {"i": i}):
		return
	var value: int = state.sell(i)
	_set_result("Sold for %d gold." % value, GOLD)
	_save()


func _do_buy(i: int) -> void:
	_sel = {}
	if _ask("buy", {"i": i}, "\"Pleasure doing business.\""):
		return
	_done(state.buy(stock, i), "\"Pleasure doing business.\"")


func _do_store(i: int) -> void:
	_sel = {}
	if _ask("store", {"i": i}, "Stored in the vault."):
		return
	_done(state.store(i), "Stored in the vault.")


func _do_store_worn(slot: String) -> void:
	_sel = {}
	if _ask("storeworn", {"slot": slot}, "Stored in the vault."):
		return
	_done(state.store_worn(slot), "Stored in the vault.")


func _do_take(i: int) -> void:
	_sel = {}
	if _ask("take", {"i": i}, "Taken to your bag."):
		return
	_done(state.take(i), "Taken to your bag.")


func _do_drop(i: int) -> void:
	_sel = {}
	if _ask("drop", {"i": i}):
		return
	var item: Dictionary = state.take_from_bag(i)
	if item.is_empty():
		return
	drop_item.emit(item)
	_set_result("Dropped %s on the ground." % item["name"], PARCHMENT)


func _do_drop_worn(slot: String) -> void:
	if slot == "weapon" or state.equipment.get(slot, {}).is_empty():
		return
	_sel = {}
	if _ask("dropworn", {"slot": slot}):
		return
	var item: Dictionary = state.equipment[slot]
	state.equipment.erase(slot)
	state.notify()
	drop_item.emit(item)
	_set_result("Dropped %s on the ground." % item["name"], PARCHMENT)


func _do_craft(where: String, key, jewel: String) -> void:
	if _ask("craft", {"where": where, "key": key, "jewel": jewel}, "", jewel):
		_sel = {"where": where, "key": key}
		return
	_craft_rng.randomize()
	var r: Dictionary = state.use_jewel(where, key, jewel, _craft_rng)
	_sel = {"where": where, "key": key}  # show what it became
	_set_result(r["message"], GameData.JEWELS[jewel]["color"] if r["ok"] else BAD)
	if r["ok"]:
		Juice.sfx("jewel_apply", null, 0.0, 0.03)


func _do_stat(id: String, amount: int) -> void:
	if _ask("stat", {"id": id, "n": amount}, "%s +%d" % [GameData.STATS[id]["name"], amount]):
		return
	_done(state.add_stat(id, amount), "%s +%d" % [GameData.STATS[id]["name"], amount])


# ------------------------------------------------------------------ blacksmith

func _build_blacksmith() -> void:
	_subtitle.text = "\"Forty years digging for gold, and I end up fixing blades in a hole. Bring me jewels and I'll make that steel sing.\""
	var w: Dictionary = state.weapon
	var dur_color := BAD if w["durability"] <= w["max_durability"] * 0.2 else PARCHMENT
	var cost: int = state.repair_cost()
	_row("Your weapon: durability %d / %d" % [ceil(w["durability"]), w["max_durability"]], dur_color,
		[["REPAIR (%d gold)" % cost if cost > 0 else "REPAIRED", _do_repair, cost == 0 or state.gold < cost]])

	_section("UPGRADES")
	var how := _label("\"You don't need me for that: drag a Lapis, Carnelian or Obsidian from your bag onto the weapon " +
		"or armor piece itself. One jewel per drop.\"", 17, GOLD)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(how)
	_content.add_child(_label("Your upgrade jewels: " + GameData.jewel_summary(state.jewels, "upgrade"), 17, PARCHMENT))
	var looks := _label("+7 shines brighter · +11 polished, with a rim of light · +15 blazing.\n" +
		"A full Couro or Ferro set (helmet, armor, gloves, pants, boots) all at +11 gives an aura; at +15 a pillar of light.", 14, DIM)
	looks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(looks)


func _do_repair() -> void:
	if _ask("repair", {}, "Arumã hammers the blade back into shape."):
		return
	_done(state.repair(), "Arumã hammers the blade back into shape.")


## An upgrade jewel (Lapis / Carnelian / Obsidian) dropped on a weapon or armor piece: one try.
## The wrong jewel for the item's current + is refused with what it needs.
func _do_upgrade(where: String, key, jewel: String) -> void:
	var item: Dictionary = state.item_at(where, key)
	var info: Dictionary = state.upgrade_info(item)
	if info.get("maxed", false):
		_set_result("This can't be improved any further." if not info.get("jewelry", false) else "Amulets and rings can't be upgraded.", BAD)
		return
	if info["jewel"] != jewel:
		_set_result("+%d → +%d needs a %s (that was %s)." % [item["plus"], item["plus"] + 1,
			GameData.JEWELS[info["jewel"]]["name"], GameData.JEWELS[jewel]["name"]], BAD)
		return
	if _ask("upgrade", {"where": where, "key": key, "jewel": jewel}):
		_sel = {"where": where, "key": key}
		return
	var r: Dictionary = state.upgrade(where, key)
	_sel = {} if r["result"] == "destroyed" else {"where": where, "key": key}
	var color := GOOD
	match r["result"]:
		"drop", "fail": color = GOLD
		"destroyed", "error": color = BAD
	# the jewel's verdict, heard: it works, it fizzles, or the item shatters
	var sound: String = {"drop": "jewel_fail", "fail": "jewel_fail", "destroyed": "jewel_break"}.get(r["result"], "jewel_apply")
	if r["result"] != "error":
		Juice.sfx(sound, null, 0.0, 0.03)
	_set_result(r["message"], color)
	toast.emit(r["message"], color)
	_save()


# ------------------------------------------------------------------ merchant

func _build_merchant() -> void:
	_subtitle.text = "\"The river brought me here, the river will take me out. Until then... I buy, I sell.\""
	_section("FOR SALE")
	if stock.is_empty():
		_content.add_child(_label("\"Sold out. Come back after your next climb.\"", 20, PARCHMENT))
	_content.add_child(_grid(stock, maxi(STOCK_SLOTS, stock.size()), 8, "stock"))
	var h := _label("Tap to see the price · Double-tap or drag to your bag: buy\nRight-click your items, or drag them here: sell", 15, DIM)
	h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_content.add_child(h)


# ------------------------------------------------------------------ healer

func _build_healer() -> void:
	_subtitle.text = "\"Sit. The forest bites, but I know the prayers and the herbs that close its wounds.\""
	_row("Heal all wounds", PARCHMENT, [["HEALED" if player_hp_full else "HEAL (free)", _do_heal, player_hp_full]])
	_row("Healing potion (you have %d / %d)" % [state.potions, GameState.MAX_POTIONS], Color(1, 0.5, 0.5),
		[["BUY (%d)" % GameState.POTION_PRICE, _do_potion, state.gold < GameState.POTION_PRICE or state.potions >= GameState.MAX_POTIONS]])


func _do_heal() -> void:
	heal_requested.emit()
	player_hp_full = true
	_set_result("Potira whispers a prayer. Your wounds close.", GOOD)


func _do_potion() -> void:
	if _ask("potion", {}, "\"Drink it before it's too late, not after.\""):
		return
	_done(state.buy_potion(), "\"Drink it before it's too late, not after.\"")


# ------------------------------------------------------------------ tower gate

func _build_gate() -> void:
	_subtitle.text = "Cold air flows down the stairs. Somewhere above, the forest is waiting. Everyone in this cave came through here once."
	_section("CHOOSE WHERE TO BEGIN")
	# you can start on any floor you have already reached
	for f in range(1, state.best_floor + 1):
		if not floor_names.has(f):
			continue
		var label := "Floor %d — %s" % [f, floor_names[f]]
		var color := PARCHMENT
		if f == 5:
			label += " (Curupira)"
			color = Color(1, 0.55, 0.25)
			if state.curupira_defeated:
				label += "  — defeated, but he returns..."
		_row(label, color, [["CLIMB", func(): enter_tower.emit(f), false]])
	if state.best_floor < 5:
		_content.add_child(_label("Every floor you reach can be climbed again from here.", 18, DIM))


# ------------------------------------------------------------------ vault

## The survivors' chest. `look_only`: seen from the inventory (anywhere): nothing moves.
func _build_vault(look_only: bool) -> void:
	_subtitle.text = "What you leave here stays here, even if the tower takes you." + \
		("  (Look only — open it in the camp to move things.)" if look_only else "")
	if not look_only:
		_content.add_child(_label("Gold: purse %d · vault %d" % [state.gold, state.vault_gold], 17, GOLD))
		_content.add_child(_buttons([["DEPOSIT", _do_gold.bind(1), state.gold <= 0], ["WITHDRAW", _do_gold.bind(-1), state.vault_gold <= 0]]))
	else:
		_content.add_child(_label("Gold in the vault: %d" % state.vault_gold, 17, GOLD))
	if not look_only:
		_content.add_child(_buttons([["STORE ALL JEWELS", _do_jewels.bind(true), false], ["TAKE ALL JEWELS", _do_jewels.bind(false), false]]))
	_content.add_child(_label("VAULT  %d/%d  (safe from death)" % [state.vault_used(), GameState.VAULT_SIZE], 15, SECTION))
	_content.add_child(_grid(state.vault, GameState.VAULT_SIZE, VAULT_COLUMNS, "vault", state.vault_jewels))


func _do_gold(direction: int) -> void:
	if _ask("gold", {"dir": direction}):
		return
	var moved: int = state.move_gold(direction * 1000000000)
	_set_result("Deposited %d gold." % moved if moved > 0 else "Withdrew %d gold." % -moved, GOLD)
	_save()


func _do_move_jewel(id: String, deposit: bool) -> void:
	_sel = {}
	if _ask("jewel", {"id": id, "deposit": deposit}, "%s %s." % [GameData.JEWELS[id]["name"], "stored" if deposit else "taken"]):
		return
	state.move_jewel(id, deposit)
	_done("", "%s %s." % [GameData.JEWELS[id]["name"], "stored" if deposit else "taken"])


func _do_jewels(deposit: bool) -> void:
	if _ask("jewels", {"deposit": deposit}, "Jewels stored." if deposit else "Jewels taken."):
		return
	state.move_jewels(deposit)
	_done("", "Jewels stored." if deposit else "Jewels taken.")


# ------------------------------------------------------------------ helpers

## A row of small buttons: [[text, callable, disabled], ...]
func _buttons(list: Array) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	for b in list:
		var btn := _small_button(b[0], b[1])
		btn.custom_minimum_size = Vector2(150, 42)
		btn.disabled = b[2]
		hb.add_child(btn)
	return hb


func _section(text: String, box: Control = null) -> void:
	var l := _label(text, 16, SECTION)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	(box if box else _content).add_child(l)


func _row(text: String, color: Color, buttons: Array, box: Control = null, font := 18) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _label(text, font, color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(l)
	for b in buttons:
		var btn := _button(b[0], b[1])
		btn.disabled = b[2]
		hb.add_child(btn)
	(box if box else _content).add_child(hb)


## Word-wrapped at a fixed width (so its height is known before the first layout).
func _wrap(l: Label, width: float) -> Label:
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = width
	return l


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(140, 48)
	b.add_theme_font_size_override("font_size", 17)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	UiTheme.juicy(b)  # styles come from the shared theme (ui_theme.gd)
	return b


func _small_button(text: String, cb: Callable) -> Button:
	var b := _button(text, cb)
	b.custom_minimum_size = Vector2(90, 38)
	b.add_theme_font_size_override("font_size", 15)
	return b
