extends CanvasLayer
## Touch-friendly NPC panels: blacksmith (repair / jewel upgrades), river trader
## (buy / sell / equip), healer (heal / potions) and the Tower Gate (choose floor).
## All rules live in GameState; this script only displays and calls it.

const GameData := preload("res://scripts/game_data.gd")
const Camp := preload("res://scripts/camp.gd")
const GameState := preload("res://scripts/game_state.gd")

signal closed
signal enter_tower(floor_num: int)
signal heal_requested
signal toast(text: String, color: Color)

const PARCHMENT := Color(0.86, 0.8, 0.68)
const GOLD := Color(1.0, 0.82, 0.35)
const BAD := Color(1.0, 0.4, 0.35)
const GOOD := Color(0.5, 1.0, 0.5)

var state
## Weapons the river trader is selling this visit.
var stock: Array = []
var floor_names := {}
var player_hp_full := true

var _root: Control
var _title: Label
var _subtitle: Label
var _gold: Label
var _content: VBoxContainer
var _current := ""
var _merchant_tab := "buy"
var _result_text := ""
var _result_color := PARCHMENT


func _ready() -> void:
	layer = 3
	_root = ColorRect.new()
	(_root as ColorRect).color = Color(0, 0, 0, 0.55)
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.visible = false
	add_child(_root)

	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 60
	panel.offset_right = -60
	panel.offset_top = 30
	panel.offset_bottom = -30
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.055, 0.045, 0.97)
	sb.border_color = Color(0.45, 0.33, 0.15)
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(18)
	panel.add_theme_stylebox_override("panel", sb)
	_root.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	panel.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(titles)
	_title = _label("", 30, GOLD)
	titles.add_child(_title)
	_subtitle = _label("", 18, PARCHMENT)
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	titles.add_child(_subtitle)
	_gold = _label("", 20, GOLD)
	header.add_child(_gold)
	var close := _button("CLOSE", close_panel)
	close.custom_minimum_size = Vector2(150, 60)
	header.add_child(close)

	var scroll := ScrollContainer.new()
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
	_root.visible = true
	refresh()


func close_panel() -> void:
	_root.visible = false
	_current = ""
	closed.emit()


func refresh() -> void:
	if not _root.visible:
		return
	for c in _content.get_children():
		c.queue_free()
	_gold.text = "Gold %d   " % state.gold
	var npc: Dictionary = Camp.NPCS[_current]
	_title.text = npc["name"] if npc["title"] == "" else "%s — %s" % [npc["name"], npc["title"]]
	match _current:
		"blacksmith": _build_blacksmith()
		"merchant": _build_merchant()
		"healer": _build_healer()
		"gate": _build_gate()
	if _result_text != "":
		_content.add_child(_label(_result_text, 22, _result_color))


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
	_content.add_child(_label("Lapis of Dawn: %d     Carnelian of Fate: %d     Obsidian of the Abyss: %d" % [
		state.jewels["lapis"], state.jewels["carnelian"], state.jewels["obsidian"]], 18, PARCHMENT))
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
	_set_result("Raimundo hammers the blade back into shape." if err == "" else err, GOOD if err == "" else BAD)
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
		_section("WEARING")
		for slot in GameData.SLOTS:
			var worn: Dictionary = state.equipment.get(slot, {})
			if worn.is_empty():
				_content.add_child(_label("%s: —" % GameData.SLOTS[slot]["name"], 18, Color(0.6, 0.55, 0.5)))
			elif slot == "weapon":
				_content.add_child(_label("%s: %s" % [GameData.SLOTS[slot]["name"], _item_text(worn)], 20, GameData.RARITY_COLORS[worn["rarity"]]))
			else:
				_row("%s: %s" % [GameData.SLOTS[slot]["name"], _item_text(worn)], GameData.RARITY_COLORS[worn["rarity"]],
					[["TAKE OFF", _do_unequip.bind(slot), state.bag_full()]])
		_section("BAG")
		if state.bag.is_empty():
			_content.add_child(_label("Your bag is empty. Weapons and helmets you find in the tower go here.", 18, PARCHMENT))
		for i in state.bag.size():
			var w: Dictionary = state.bag[i]
			var worn_now: Dictionary = state.equipment.get(GameData.item_slot(w), {})
			var better: bool = GameData.item_power(w) > GameData.item_power(worn_now)
			_row(_item_text(w) + ("  ▲ better" if better else ""), GameData.RARITY_COLORS[w["rarity"]],
				[["EQUIP", _do_equip.bind(i), false], ["SELL (%d)" % GameData.item_value(w), _do_sell.bind(i), false]])


func _set_tab(tab: String) -> void:
	_merchant_tab = tab
	_result_text = ""
	refresh()


func _do_buy(i: int) -> void:
	var err: String = state.buy(stock, i)
	_set_result("\"Pleasure doing business.\"" if err == "" else err, GOOD if err == "" else BAD)
	_save()


func _do_sell(i: int) -> void:
	var value: int = state.sell(i)
	_set_result("Sold for %d gold." % value, GOLD)
	_save()


func _do_equip(i: int) -> void:
	var slot := GameData.item_slot(state.bag[i])
	state.equip(i)
	_set_result("Equipped " + GameData.item_label(state.equipment[slot]), GOOD)
	_save()


func _do_unequip(slot: String) -> void:
	var err: String = state.unequip(slot)
	_set_result("Put away in your bag." if err == "" else err, GOOD if err == "" else BAD)
	_save()


# ------------------------------------------------------------------ healer

func _build_healer() -> void:
	_subtitle.text = "\"Sit, child. The forest bites, but these old hands still know the prayers and the herbs.\""
	_row("Heal all wounds", PARCHMENT, [["HEALED" if player_hp_full else "HEAL (free)", _do_heal, player_hp_full]])
	_row("Healing potion (you have %d / %d)" % [state.potions, GameState.MAX_POTIONS], Color(1, 0.5, 0.5),
		[["BUY (%d)" % GameState.POTION_PRICE, _do_potion, state.gold < GameState.POTION_PRICE or state.potions >= GameState.MAX_POTIONS]])


func _do_heal() -> void:
	heal_requested.emit()
	player_hp_full = true
	_set_result("Vó Benedita whispers a prayer. Your wounds close.", GOOD)


func _do_potion() -> void:
	var err: String = state.buy_potion()
	_set_result("\"Drink it before it's too late, not after.\"" if err == "" else err, GOOD if err == "" else BAD)
	_save()


# ------------------------------------------------------------------ tower gate

func _build_gate() -> void:
	_subtitle.text = "Cold air flows down the stairs. Somewhere above, the forest is waiting. Everyone in this cave came through here once."
	_section("CHOOSE WHERE TO BEGIN")
	_row("Floor 1 — %s" % floor_names.get(1, ""), PARCHMENT, [["CLIMB", func(): enter_tower.emit(1), false]])
	if state.best_floor >= 3:
		var label := "Floor 3 — %s (checkpoint)" % floor_names.get(3, "")
		if state.curupira_defeated:
			label += "  — defeated, but he returns..."
		_row(label, Color(1, 0.55, 0.25), [["CLIMB", func(): enter_tower.emit(3), false]])
	else:
		_content.add_child(_label("Defeat the jungle floors to unlock the checkpoint at Floor 3.", 18, Color(0.6, 0.55, 0.5)))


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


func _section(text: String) -> void:
	var l := _label(text, 18, Color(0.6, 0.5, 0.35))
	_content.add_child(l)


func _row(text: String, color: Color, buttons: Array) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	var l := _label(text, 20, color)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hb.add_child(l)
	for b in buttons:
		var btn := _button(b[0], b[1])
		btn.disabled = b[2]
		hb.add_child(btn)
	_content.add_child(hb)


func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(170, 58)
	b.add_theme_font_size_override("font_size", 20)
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.25, 0.15, 0.08)
	normal.border_color = Color(0.55, 0.4, 0.2)
	normal.set_border_width_all(2)
	normal.set_corner_radius_all(4)
	var hover := normal.duplicate()
	hover.bg_color = Color(0.35, 0.21, 0.1)
	var disabled := normal.duplicate()
	disabled.bg_color = Color(0.12, 0.1, 0.08)
	disabled.border_color = Color(0.25, 0.2, 0.15)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("disabled", disabled)
	b.add_theme_color_override("font_color", PARCHMENT)
	b.add_theme_color_override("font_disabled_color", Color(0.45, 0.4, 0.35))
	b.pressed.connect(cb)
	return b
