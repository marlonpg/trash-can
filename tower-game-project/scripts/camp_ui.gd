extends CanvasLayer
## Touch-friendly panels: blacksmith (repair / jewel upgrades), trader
## (buy / sell / equip), healer (heal / potions), the vault (store / take), the Tower Gate
## (choose floor) and the character panel ("inventory": stats, attributes, gear, bag and a
## read-only look at the vault), which opens anywhere.
## All rules live in GameState; this script only displays and calls it.

const GameData := preload("res://scripts/game_data.gd")
const Camp := preload("res://scripts/camp.gd")
const GameState := preload("res://scripts/game_state.gd")
const HeroPreview := preload("res://scripts/hero_preview.gd")
const UiTheme := preload("res://scripts/ui_theme.gd")

## Mu Online style item slots: one item = one square with its icon.
const SLOT_PX := 60
const DOLL_SIZE := Vector2(270, 340)
const BAG_COLUMNS := 4
const VAULT_COLUMNS := 8

signal closed
signal enter_tower(floor_num: int)
signal heal_requested
signal toast(text: String, color: Color)
signal drop_item(item: Dictionary)

const PARCHMENT := Color(0.86, 0.8, 0.68)
const GOLD := Color(1.0, 0.82, 0.35)
const BAD := Color(1.0, 0.4, 0.35)
const GOOD := Color(0.5, 1.0, 0.5)

var state
## Weapons the river trader is selling this visit.
var stock: Array = []
var floor_names := {}
var player_hp_full := true
## The hero node (for live stats in the character panel).
var player
## The character panel was opened inside the tower (items can be dropped there).
var in_tower := false
## Panels that are not camp NPCs.
const PANELS := {"inventory": {"name": "Character", "title": "stats · gear · bag · vault"}}

var _root: Control
var _title: Label
var _subtitle: Label
var _gold: Label
var _content: VBoxContainer
var _panel: PanelContainer
var _scroll: ScrollContainer
var _result_label: Label
## Screen margins around the panel, and the scale used to make everything fit (see _fit).
const MARGIN := Vector2(36, 16)
var fit_scale := 1.0
var _current := ""
var _merchant_tab := "buy"
var _inv_tab := "character"
## Selected item slot: {} or {"where": "bag"|"vault"|"worn", "key": index or slot name}.
var _sel: Dictionary = {}
## The hero wearing his gear (kept between refreshes; re-parented into each new layout).
var _preview: HeroPreview
var _result_text := ""
var _craft_rng := RandomNumberGenerator.new()
var _result_color := PARCHMENT


func _ready() -> void:
	layer = 3
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0, 0, 0, 0.55)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	var panel := PanelContainer.new()
	_panel = panel
	panel.position = MARGIN
	panel.size = get_viewport().get_visible_rect().size - MARGIN * 2.0
	get_viewport().size_changed.connect(func(): _fit())
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.055, 0.045, 0.97)
	sb.border_color = Color(0.45, 0.33, 0.15)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	_root.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	panel.add_child(vb)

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
	close.custom_minimum_size = Vector2(130, 50)
	header.add_child(close)

	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(scroll)
	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 8)
	scroll.add_child(_content)


func is_open() -> bool:
	return _root.visible


func open(id: String) -> void:
	_current = id
	_result_text = ""
	_merchant_tab = "buy"
	_inv_tab = "character"
	_sel = {}
	_root.visible = true
	_panel.modulate.a = 0.0  # shown once it has been fitted to the screen
	refresh()


## Shrink the whole panel (uniformly) when its content would not fit the screen, so nothing
## ever hides below the fold. Runs after the containers have laid out.
func _fit() -> void:
	if not _root.visible:
		return
	await get_tree().process_frame
	if not _root.visible:
		return
	var vp := _root.size
	var avail := vp - MARGIN * 2.0
	var s := fit_scale
	for i in 4:  # text wraps change with the width, so settle in a few passes
		_panel.scale = Vector2(s, s)
		_panel.size = avail / s
		await get_tree().process_frame
		if not _root.visible:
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
	_panel.modulate.a = 1.0


## True when the current panel shows all its content without scrolling (tests).
func fits() -> bool:
	return _content.get_combined_minimum_size().y <= _scroll.size.y + 2.0


## When the panel last closed (so the same key press doesn't reopen it).
var closed_at_frame := -10


func close_panel() -> void:
	closed_at_frame = Engine.get_physics_frames()
	_root.visible = false
	_current = ""
	closed.emit()


func refresh() -> void:
	if not _root.visible:
		return
	if _preview and _preview.get_parent():
		_preview.get_parent().remove_child(_preview)
	for c in _content.get_children():
		c.queue_free()
	_gold.text = "Gold %d   " % state.gold
	var npc: Dictionary = Camp.NPCS[_current] if Camp.NPCS.has(_current) else PANELS[_current]
	_title.text = npc["name"] if npc["title"] == "" else "%s — %s" % [npc["name"], npc["title"]]
	match _current:
		"blacksmith": _build_blacksmith()
		"merchant": _build_merchant()
		"healer": _build_healer()
		"gate": _build_gate()
		"vault": _build_vault()
		"inventory": _build_inventory()
	_result_label.text = _result_text
	_result_label.add_theme_color_override("font_color", _result_color)
	_result_label.visible = _result_text != ""
	_fit()


func _set_result(text: String, color: Color) -> void:
	_result_text = text
	_result_color = color
	refresh()


# ------------------------------------------------------------------ blacksmith

func _build_blacksmith() -> void:
	_subtitle.text = "\"Forty years digging for gold, and I end up fixing blades in a hole. Bring me jewels and I'll make that steel sing.\""
	var w: Dictionary = state.weapon
	_section("YOUR WEAPON")
	_content.add_child(_label(GameData.weapon_label(w), 24, GameData.RARITY_COLORS[w["rarity"]]))
	_affixes(w)
	var dur_color := BAD if w["durability"] <= w["max_durability"] * 0.2 else PARCHMENT
	var cost: int = state.repair_cost()
	_row("Durability %d / %d" % [ceil(w["durability"]), w["max_durability"]], dur_color,
		[["REPAIR (%d gold)" % cost if cost > 0 else "REPAIRED", _do_repair, cost == 0 or state.gold < cost]])

	_section("UPGRADE WITH JEWELS")
	_content.add_child(_label("Your upgrade jewels: " + GameData.jewel_summary(state.jewels, "upgrade"), 18, PARCHMENT))
	var info: Dictionary = state.upgrade_info()
	if info.get("maxed", false):
		_content.add_child(_label("This weapon is at its maximum: +%d." % GameData.MAX_PLUS, 20, GOLD))
		return
	var jewel: Dictionary = GameData.JEWELS[info["jewel"]]
	var risk := "Safe: cannot fail."
	var risk_color := GOOD
	if info["fail"] == "drop":
		risk = "On failure: the weapon DROPS one level."
		risk_color = GOLD
	elif info["fail"] == "destroy":
		risk = "On failure: the weapon is DESTROYED!"
		risk_color = BAD
	_content.add_child(_label("+%d  →  +%d      Needs 1 %s (you have %d) + %d gold" % [
		w["plus"], w["plus"] + 1, jewel["name"], info["have"], info["fee"]], 20, jewel["color"]))
	_row("Chance: %d%%.  %s" % [roundi(info["chance"] * 100.0), risk], risk_color,
		[["UPGRADE", _do_upgrade, not info["can"]]])


func _do_repair() -> void:
	var err: String = state.repair()
	_set_result("Arumã hammers the blade back into shape." if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_upgrade() -> void:
	var r: Dictionary = state.upgrade()
	var color := GOOD
	match r["result"]:
		"drop", "fail": color = GOLD
		"destroyed", "error": color = BAD
	_set_result(r["message"], color)
	toast.emit(r["message"], color)
	_save()


# ------------------------------------------------------------------ merchant

func _build_merchant() -> void:
	_subtitle.text = "\"The river brought me here, the river will take me out. Until then... I buy, I sell.\""
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	_content.add_child(tabs)
	var buy_btn := _button("BUY", _set_tab.bind("buy"))
	var bag_btn := _button("YOUR BAG (%d/%d)" % [state.bag.size(), GameState.BAG_SIZE], _set_tab.bind("bag"))
	buy_btn.disabled = _merchant_tab == "buy"
	bag_btn.disabled = _merchant_tab == "bag"
	tabs.add_child(buy_btn)
	tabs.add_child(bag_btn)

	if _merchant_tab == "buy":
		if stock.is_empty():
			_content.add_child(_label("\"Sold out. Come back after your next climb.\"", 20, PARCHMENT))
		for i in stock.size():
			var w: Dictionary = stock[i]
			var price: int = state.buy_price(w)
			_row(_item_text(w), GameData.RARITY_COLORS[w["rarity"]],
				[["BUY (%d)" % price, _do_buy.bind(i), state.gold < price or state.bag_full()]])
	else:
		_gear_area(true)


func _set_tab(tab: String) -> void:
	_merchant_tab = tab
	_result_text = ""
	_sel = {}
	refresh()


func _do_buy(i: int) -> void:
	var err: String = state.buy(stock, i)
	_set_result("\"Pleasure doing business.\"" if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_sell(i: int) -> void:
	_sel = {}
	var value: int = state.sell(i)
	_set_result("Sold for %d gold." % value, GOLD)
	_save()


func _do_equip(i: int) -> void:
	_sel = {}
	var slot := GameData.item_slot(state.bag[i])
	state.equip(i)
	_set_result("Equipped " + GameData.item_label(state.equipment[slot]), GOOD)
	_save()


func _do_unequip(slot: String) -> void:
	_sel = {}
	var err: String = state.unequip(slot)
	_set_result("Put away in your bag." if err == "" else err, GOOD if err == "" else BAD)
	_save()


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
	var err: String = state.buy_potion()
	_set_result("\"Drink it before it's too late, not after.\"" if err == "" else err, GOOD if err == "" else BAD)
	_save()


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
		_content.add_child(_label("Every floor you reach can be climbed again from here.", 18, Color(0.6, 0.55, 0.5)))


# ------------------------------------------------------------------ vault

func _build_vault() -> void:
	_subtitle.text = "An old chest the survivors keep under a lantern. What you leave here stays here, even if the tower takes you."
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	_content.add_child(hb)
	# left: gold and jewels, then the selected item
	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 270
	left.add_theme_constant_override("separation", 4)
	hb.add_child(left)
	left.add_child(_label("Gold: purse %d · vault %d" % [state.gold, state.vault_gold], 16, GOLD))
	left.add_child(_buttons([["DEPOSIT", _do_gold.bind(1), state.gold <= 0], ["WITHDRAW", _do_gold.bind(-1), state.vault_gold <= 0]]))
	var vj: Dictionary = state.vault_jewels
	var jl := _label("Jewels: %s\nVault: %s" % [GameData.jewel_summary(state.jewels), GameData.jewel_summary(vj)], 15, Color(0.55, 0.7, 1.0))
	jl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	jl.custom_minimum_size.x = 300
	left.add_child(jl)
	left.add_child(_buttons([["STORE ALL", _do_jewels.bind(true), false], ["TAKE ALL", _do_jewels.bind(false), false]]))
	left.add_child(HSeparator.new())
	_detail(left)
	# middle: your bag and what you wear
	var mid := VBoxContainer.new()
	hb.add_child(mid)
	mid.add_child(_label("YOUR BAG  %d/%d" % [state.bag.size(), GameState.BAG_SIZE], 16, Color(0.6, 0.5, 0.35)))
	mid.add_child(_grid(state.bag, GameState.BAG_SIZE, BAG_COLUMNS, "bag"))
	var worn_row := HBoxContainer.new()
	for slot in GameData.SLOTS:
		if slot != "weapon":
			worn_row.add_child(_slot_button(state.equipment.get(slot, {}), "worn", slot, GameData.SLOTS[slot]["name"]))
	mid.add_child(_label("WORN", 16, Color(0.6, 0.5, 0.35)))
	mid.add_child(worn_row)
	# right: the vault
	var right := VBoxContainer.new()
	hb.add_child(right)
	right.add_child(_label("VAULT  %d/%d  (safe from death)" % [state.vault.size(), GameState.VAULT_SIZE], 16, Color(0.6, 0.5, 0.35)))
	right.add_child(_grid(state.vault, GameState.VAULT_SIZE, VAULT_COLUMNS, "vault"))


## A row of small buttons: [[text, callable, disabled], ...]
func _buttons(list: Array) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	for b in list:
		var btn := _button(b[0], b[1])
		btn.custom_minimum_size = Vector2(118, 42)
		btn.add_theme_font_size_override("font_size", 15)
		btn.disabled = b[2]
		hb.add_child(btn)
	return hb


func _do_gold(direction: int) -> void:
	var moved: int = state.move_gold(direction * 1000000000)
	_set_result("Deposited %d gold." % moved if moved > 0 else "Withdrew %d gold." % -moved, GOLD)
	_save()


func _do_jewels(deposit: bool) -> void:
	state.move_jewels(deposit)
	_set_result("Jewels stored." if deposit else "Jewels taken.", GOOD)
	_save()


func _do_store(i: int) -> void:
	_sel = {}
	var err: String = state.store(i)
	_set_result("Stored in the vault." if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_store_worn(slot: String) -> void:
	_sel = {}
	var err: String = state.store_worn(slot)
	_set_result("Stored in the vault." if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_take(i: int) -> void:
	_sel = {}
	var err: String = state.take(i)
	_set_result("Taken to your bag." if err == "" else err, GOOD if err == "" else BAD)
	_save()


# ------------------------------------------------------------------ character / inventory

func _build_inventory() -> void:
	_subtitle.text = "Press I (or CLOSE) to go back." + ("  The tower waits while you look." if in_tower else "")
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 10)
	_content.add_child(tabs)
	var a := _button("CHARACTER & BAG", _set_inv_tab.bind("character"))
	var b := _button("VAULT (%d/%d)" % [state.vault.size(), GameState.VAULT_SIZE], _set_inv_tab.bind("vault"))
	a.disabled = _inv_tab == "character"
	b.disabled = _inv_tab == "vault"
	tabs.add_child(a)
	tabs.add_child(b)
	if _inv_tab == "vault":
		_build_vault_view()
	else:
		_build_character()


func _set_inv_tab(tab: String) -> void:
	_inv_tab = tab
	_result_text = ""
	_sel = {}
	refresh()


func _build_character() -> void:
	# hero + gear | bag | details, stats and attributes: everything on one screen
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	_content.add_child(hb)
	hb.add_child(_doll())
	var bag := VBoxContainer.new()
	bag.add_child(_label("BAG  %d/%d" % [state.bag.size(), GameState.BAG_SIZE], 16, Color(0.6, 0.5, 0.35)))
	bag.add_child(_grid(state.bag, GameState.BAG_SIZE, BAG_COLUMNS, "bag"))
	hb.add_child(bag)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 4)
	hb.add_child(right)
	_detail(right)
	right.add_child(HSeparator.new())
	right.add_child(_label("LEVEL %d  ·  XP %d / %d  (%d to go)" % [state.level, state.xp, state.xp_to_next, state.xp_to_next - state.xp], 16, Color(0.6, 0.5, 0.35)))
	if player != null:
		var red: float = GameData.defense_reduction(state.defense(), state.level)
		var l := _label("Life %d/%d   Damage %d   Attacks/s %.2f   Crit %d%%   Defense %d (blocks %d%%)" % [
			int(ceil(player.hp)), int(player.max_hp), roundi(player.damage()), 1.0 / player.attack_cooldown(),
			roundi(player.crit_chance() * 100.0), int(state.defense()), roundi(red * 100.0)], 16, PARCHMENT)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(l)
	right.add_child(_label("Gold %d   Potions %d   Jewels: %s" % [state.gold, state.potions, GameData.jewel_summary(state.jewels)], 16, GOLD))
	_section("ATTRIBUTES  —  %d point%s to spend" % [state.points, "" if state.points == 1 else "s"], right)
	for id in GameData.STATS:
		var st: Dictionary = GameData.STATS[id]
		_row("%s %d  · %s" % [st["name"], state.stats[id], st["desc"]], GOLD if state.points > 0 else PARCHMENT,
			[["+1", _do_stat.bind(id, 1), state.points <= 0], ["+5", _do_stat.bind(id, 5), state.points < 5]], right, 15, true)
	if state.has_corpse():
		var c := _label("YOUR REMAINS on Floor %d: %d items, %d gold. Die again first and they are lost." % [
			state.corpse["floor"], state.corpse_item_count(), state.corpse.get("gold", 0)], 15, Color(0.6, 0.8, 1.0))
		c.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		right.add_child(c)


func _build_vault_view() -> void:
	var vj: Dictionary = state.vault_jewels
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 16)
	_content.add_child(hb)
	var left := VBoxContainer.new()
	hb.add_child(left)
	var vl := _label("Gold %d     Jewels: %s" % [state.vault_gold, GameData.jewel_summary(vj)], 18, GOLD)
	vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vl.custom_minimum_size.x = 300
	left.add_child(vl)
	left.add_child(_grid(state.vault, GameState.VAULT_SIZE, VAULT_COLUMNS, "vault"))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(right)
	var hint := _label("Look only — open the Baú dos Sobreviventes in the camp to move things.", 15, Color(0.6, 0.55, 0.5))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(hint)
	_detail(right)


func _do_stat(id: String, amount: int) -> void:
	var err: String = state.add_stat(id, amount)
	_set_result("%s +%d" % [GameData.STATS[id]["name"], amount] if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_drop(i: int) -> void:
	_sel = {}
	var item: Dictionary = state.take_from_bag(i)
	if item.is_empty():
		return
	drop_item.emit(item)
	_set_result("Dropped %s on the ground." % item["name"], PARCHMENT)


func _unhandled_input(event: InputEvent) -> void:
	if _root.visible and _current == "inventory" and event.is_action_pressed("inventory"):
		get_viewport().set_input_as_handled()
		close_panel()


# ------------------------------------------------------------------ item slots (Mu style)

## Equipment around the hero + the bag grid + the selected item's details, side by side.
func _gear_area(_shop: bool) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 20)
	_content.add_child(hb)
	hb.add_child(_doll())
	var bag := VBoxContainer.new()
	bag.add_child(_label("BAG  %d/%d" % [state.bag.size(), GameState.BAG_SIZE], 18, Color(0.6, 0.5, 0.35)))
	bag.add_child(_grid(state.bag, GameState.BAG_SIZE, BAG_COLUMNS, "bag"))
	hb.add_child(bag)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(info)
	_detail(info)


## The hero (live 3D, wearing everything) with his equipment slots around him.
func _doll() -> Control:
	var doll := Panel.new()
	doll.custom_minimum_size = DOLL_SIZE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.025, 0.02)
	sb.border_color = Color(0.3, 0.22, 0.1)
	sb.set_border_width_all(2)
	doll.add_theme_stylebox_override("panel", sb)
	if _preview == null:
		_preview = HeroPreview.new()
	_preview.show_equipment(state.equipment)
	_preview.position = Vector2(50, 20)
	_preview.size = DOLL_SIZE - Vector2(100, 30)
	doll.add_child(_preview)
	for slot in GameData.SLOTS:
		var b := _slot_button(state.equipment.get(slot, {}), "worn", slot, GameData.SLOTS[slot]["name"])
		var at: Vector2 = GameData.SLOTS[slot]["ui"]
		b.position = Vector2(at.x * (DOLL_SIZE.x - SLOT_PX - 8) + 4, at.y * (DOLL_SIZE.y - SLOT_PX - 8) + 4)
		doll.add_child(b)
	return doll


## `count` squares, `columns` wide; the first ones hold `items`.
func _grid(items: Array, count: int, columns: int, where: String) -> GridContainer:
	var g := GridContainer.new()
	g.columns = columns
	g.add_theme_constant_override("h_separation", 4)
	g.add_theme_constant_override("v_separation", 4)
	for i in count:
		g.add_child(_slot_button(items[i] if i < items.size() else {}, where, i))
	return g


## One square: the item's icon on a frame in its rarity color, "+N" in the corner.
func _slot_button(item: Dictionary, where: String, key, empty_text := "") -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(SLOT_PX, SLOT_PX)
	b.size = b.custom_minimum_size
	b.focus_mode = Control.FOCUS_NONE
	var selected: bool = not item.is_empty() and _sel.get("where", "") == where and _sel.get("key") == key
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
	if not item.is_empty():
		b.button_down.connect(UiTheme._click)
	if item.is_empty():
		b.disabled = true
		if empty_text != "":
			b.text = empty_text
			b.add_theme_font_size_override("font_size", 13)
			b.add_theme_color_override("font_disabled_color", Color(0.4, 0.35, 0.28))
		return b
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
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(l)
	b.tooltip_text = GameData.item_label(item)
	b.pressed.connect(_select.bind(where, key))
	return b


func _select(where: String, key) -> void:
	_sel = {} if (_sel.get("where", "") == where and _sel.get("key") == key) else {"where": where, "key": key}
	_result_text = ""
	refresh()


func _selected_item() -> Dictionary:
	match _sel.get("where", ""):
		"bag":
			return state.bag[_sel["key"]] if _sel["key"] < state.bag.size() else {}
		"vault":
			return state.vault[_sel["key"]] if _sel["key"] < state.vault.size() else {}
		"worn":
			return state.equipment.get(_sel["key"], {})
	return {}


## Details of the selected item and what you can do with it here.
func _detail(box: VBoxContainer = null) -> void:
	if box == null:
		box = VBoxContainer.new()
		_content.add_child(box)
	var item := _selected_item()
	if item.is_empty():
		box.add_child(_label("Tap an item to see it.", 16, Color(0.6, 0.55, 0.5)))
		return
	var where: String = _sel["where"]
	box.add_child(_label(item["name"] + (" +%d" % item["plus"] if item["plus"] > 0 else ""), 20, GameData.RARITY_COLORS[item["rarity"]]))
	box.add_child(_label(GameData.item_kind_line(item), 15, PARCHMENT))
	var dur_color := BAD if item["durability"] <= item["max_durability"] * 0.2 else PARCHMENT
	box.add_child(_label("Durability %d / %d%s" % [ceil(item["durability"]), item["max_durability"], "  BROKEN" if item["durability"] <= 0.0 else ""], 16, dur_color))
	for line in GameData.affix_lines(item):
		box.add_child(_label("  " + line, 17, Color(0.55, 0.7, 1.0)))
	if where != "worn":
		var worn_now: Dictionary = state.equipment.get(GameData.item_slot(item), {})
		if GameData.item_power(item) > GameData.item_power(worn_now):
			box.add_child(_label("▲ better than what you wear", 17, GOOD))
	var buttons: Array = []
	match [_current, where]:
		["merchant", "bag"]:
			buttons = [["EQUIP", _do_equip.bind(_sel["key"]), false], ["SELL (%d)" % GameData.item_value(item), _do_sell.bind(_sel["key"]), false]]
		["inventory", "bag"]:
			buttons = [["EQUIP", _do_equip.bind(_sel["key"]), false]]
			if in_tower:
				buttons.append(["DROP", _do_drop.bind(_sel["key"]), false])
		["merchant", "worn"], ["inventory", "worn"]:
			if _sel["key"] != "weapon":
				buttons = [["TAKE OFF", _do_unequip.bind(_sel["key"]), state.bag_full()]]
		["vault", "bag"]:
			buttons = [["STORE", _do_store.bind(_sel["key"]), state.vault_full()]]
		["vault", "worn"]:
			if _sel["key"] != "weapon":
				buttons = [["STORE", _do_store_worn.bind(_sel["key"]), state.vault_full()]]
		["vault", "vault"]:
			buttons = [["TAKE", _do_take.bind(_sel["key"]), state.bag_full()]]
	if not buttons.is_empty():
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 8)
		for bt in buttons:
			var btn := _button(bt[0], bt[1])
			btn.disabled = bt[2]
			hb.add_child(btn)
		box.add_child(hb)
	if _current == "inventory" and where in ["bag", "worn"]:
		_craft_row(box, item, where, _sel["key"])


## Crafting jewels (Path of Exile orbs / Mu's Jewel of Life) owned, as buttons that use one on the
## selected item. A jewel that can't work on it is greyed out; one help line per jewel.
func _craft_row(box: VBoxContainer, item: Dictionary, where: String, key) -> void:
	var owned: Array = GameData.jewels_of("craft").filter(func(id): return state.jewels.get(id, 0) > 0)
	if owned.is_empty():
		return
	box.add_child(_label("USE A JEWEL ON IT", 14, Color(0.6, 0.5, 0.35)))
	var flow := HFlowContainer.new()
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	box.add_child(flow)
	for id in owned:
		var j: Dictionary = GameData.JEWELS[id]
		var btn := _button("%s ×%d" % [j["short"], state.jewels[id]], _do_craft.bind(where, key, id))
		btn.add_theme_color_override("font_color", j["color"])
		btn.add_theme_font_size_override("font_size", 15)
		var problem := GameData.craft_problem(item, id)
		btn.disabled = problem != ""
		btn.tooltip_text = j["desc"] if problem == "" else problem
		flow.add_child(btn)
	for id in owned:
		var h := _label("%s: %s" % [GameData.JEWELS[id]["short"], GameData.JEWELS[id]["desc"]], 13, Color(0.62, 0.58, 0.5))
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(h)


func _do_craft(where: String, key, jewel: String) -> void:
	_craft_rng.randomize()
	var r: Dictionary = state.use_jewel(where, key, jewel, _craft_rng)
	_set_result(r["message"], GameData.JEWELS[jewel]["color"] if r["ok"] else BAD)


# ------------------------------------------------------------------ helpers

func _save() -> void:
	state.save()


## Item name plus its affixes on one line: "Facão Cruel (14)  · +18% damage".
func _item_text(w: Dictionary) -> String:
	var lines := GameData.affix_lines(w)
	if lines.is_empty():
		return GameData.item_label(w)
	return "%s   · %s" % [GameData.item_label(w), "  · ".join(lines)]


func _affixes(w: Dictionary) -> void:
	for line in GameData.affix_lines(w):
		_content.add_child(_label("   " + line, 18, Color(0.55, 0.7, 1.0)))


func _section(text: String, box: Control = null) -> void:
	var l := _label(text, 16, Color(0.6, 0.5, 0.35))
	(box if box else _content).add_child(l)


func _row(text: String, color: Color, buttons: Array, box: Control = null, font := 18, small := false) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	var l := _label(text, font, color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(l)
	for b in buttons:
		var btn := _button(b[0], b[1])
		if small:
			btn.custom_minimum_size = Vector2(56, 40)
			btn.add_theme_font_size_override("font_size", 15)
		btn.disabled = b[2]
		hb.add_child(btn)
	(box if box else _content).add_child(hb)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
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
