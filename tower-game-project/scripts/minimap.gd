extends Control
## Diablo-style map of the floor you are on.
##  - Small round minimap (top-left, under the life bar), turned 45 degrees like the camera,
##    so "up" on the map is "up" on the screen.
##  - Tap it (or press M) for the big see-through overlay of everything explored so far.
## Only ground you have been near is drawn (fog of war). Built from the forest nav grid, so
## the map shows exactly where you can walk.

const FX := preload("res://scripts/fx.gd")

signal toggled(full: bool)

const SIZE := 168.0            # minimap diameter (px)
const MINI_SCALE := 4.0        # minimap px per metre
const REVEAL_R := 11.0         # metres around the hero that get mapped
const ENEMY_SHOW_R := 14.0     # monsters show up on the map this close

## The big map is a see-through overlay (Path of Exile style): no dark backdrop, a faint map,
## so you keep playing with it open.
## Its own colors: a faint fill and bright outlines of the walls (Path of Exile overlay).
const BIG_ALPHA := 1.0
const B_GROUND := Color(0.75, 0.6, 0.4, 0.13)
const B_WATER := Color(0.35, 0.6, 0.8, 0.3)
const B_EDGE := Color(0.98, 0.86, 0.6, 0.75)
const C_GROUND := Color(0.62, 0.47, 0.3, 0.9)
const C_WATER := Color(0.25, 0.48, 0.62, 0.9)
const C_EDGE := Color(0.16, 0.26, 0.12, 0.95)

## main.gd: hero, door, altar, bosses (read only).
var world: Node
var full := false

var _forest
var _w := 0
var _h := 0
var _seen := PackedByteArray()
var _img: Image
var _tex: ImageTexture
var _img_big: Image
var _tex_big: ImageTexture
var _last_cell := Vector2i(-999, -999)
## Bounds of the explored cells in screen-rotated map space (the full map zooms to them).
var _rmin := Vector2(INF, INF)
var _rmax := Vector2(-INF, -INF)
var _map: Control  # clipped child: terrain + markers of the minimap, in map space
var _dots_t := 0.0
## Phones: the map scrolls by moving `_map` every frame (free); the markers (monsters, loot)
## are redrawn only this often. Redrawing the canvas every frame cost ~1.4 ms on a desktop.
const DOTS_EVERY := 0.1
var _big: Control  # full-screen overlay


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	custom_minimum_size = Vector2(SIZE, SIZE)
	size = custom_minimum_size
	clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW  # the round backdrop masks the map
	_map = Control.new()
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.size = Vector2(SIZE, SIZE)
	_map.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_map.draw.connect(func(): _draw_map(_map, Vector2.ZERO, MINI_SCALE, Vector3.ZERO, true))
	add_child(_map)
	var ring := Control.new()  # the frame and the hero arrow sit on top, unclipped
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ring.clip_children = CanvasItem.CLIP_CHILDREN_DISABLED
	ring.draw.connect(func(): _draw_ring(ring))
	add_child(ring)
	visible = false


## The full map lives in its own control so it can cover the screen.
func make_overlay(parent: Control) -> void:
	_big = Control.new()
	_big.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_big.mouse_filter = Control.MOUSE_FILTER_IGNORE  # you keep playing with the map open
	_big.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_big.visible = false
	_big.draw.connect(_draw_big)
	parent.add_child(_big)
	parent.move_child(_big, 0)  # under the HUD and the touch buttons


## Called when a floor is built (forest = null in the camp: the map hides).
func setup(forest) -> void:
	_forest = forest
	_last_cell = Vector2i(-999, -999)
	visible = forest != null
	set_full(false)
	if forest == null:
		return
	_w = forest._nav_w
	_h = forest._nav_h
	_seen = PackedByteArray()
	_seen.resize(_w * _h)
	_rmin = Vector2(INF, INF)
	_rmax = Vector2(-INF, -INF)
	_img = Image.create(_w, _h, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0, 0, 0, 0))
	_tex = ImageTexture.create_from_image(_img)
	_img_big = Image.create(_w, _h, false, Image.FORMAT_RGBA8)
	_img_big.fill(Color(0, 0, 0, 0))
	_tex_big = ImageTexture.create_from_image(_img_big)


func set_full(on: bool) -> void:
	full = on and _forest != null
	if _big:
		_big.visible = full
		_big.queue_redraw()
	toggled.emit(full)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
		set_full(not full)
		accept_event()


## How much of the floor has been mapped (0..1 of the walkable cells), for tests.
func explored() -> float:
	if _forest == null:
		return 0.0
	var walk := 0
	var seen := 0
	for i in _w * _h:
		if _forest._blocked[i] == 0:
			walk += 1
			if _seen[i] == 1:
				seen += 1
	return float(seen) / maxf(1.0, float(walk))


func is_seen(p: Vector3) -> bool:
	var x := int(p.x)
	var y := int(p.z)
	return _forest != null and x >= 0 and y >= 0 and x < _w and y < _h and _seen[y * _w + x] == 1


func _process(delta: float) -> void:
	if _forest == null or world == null or world.player == null:
		return
	var p: Vector3 = world.player.global_position
	var cell := Vector2i(int(p.x), int(p.z))
	if cell != _last_cell:
		_last_cell = cell
		_reveal(p)
	# the hero stays in the middle: slide the whole drawn map under him
	_map.position = size * 0.5 - Vector2(p.x, p.z).rotated(FX.CAM_YAW) * MINI_SCALE
	_dots_t -= delta
	if _dots_t <= 0.0:
		_dots_t = DOTS_EVERY
		_map.queue_redraw()
		if full:
			_big.queue_redraw()
	if Input.is_action_just_pressed("map"):
		set_full(not full)


func _hero_pos() -> Vector3:
	return world.player.global_position if world and world.player else Vector3.ZERO


## Map the ground within REVEAL_R of the hero (and the edge of the forest around it).
func _reveal(p: Vector3) -> void:
	var r := REVEAL_R
	var changed := false
	for y in range(maxi(0, int(p.z - r)), mini(_h, int(p.z + r) + 1)):
		for x in range(maxi(0, int(p.x - r)), mini(_w, int(p.x + r) + 1)):
			var i := y * _w + x
			if _seen[i] == 1:
				continue
			if Vector2(x + 0.5 - p.x, y + 0.5 - p.z).length() > r:
				continue
			_seen[i] = 1
			changed = true
			var col := _cell_color(x, y)
			_img.set_pixel(x, y, col)
			_img_big.set_pixel(x, y, B_GROUND if col == C_GROUND else (B_WATER if col == C_WATER else (B_EDGE if col == C_EDGE else col)))
			if col.a > 0.0:
				var rp := Vector2(x + 0.5, y + 0.5).rotated(FX.CAM_YAW)
				_rmin = _rmin.min(rp)
				_rmax = _rmax.max(rp)
	if changed:
		_tex.update(_img)
		_tex_big.update(_img_big)


func _cell_color(x: int, y: int) -> Color:
	if _forest._blocked[y * _w + x] == 0:
		var c := Vector3(x + 0.5, 0, y + 0.5)
		return C_WATER if _forest.in_water(c) else C_GROUND
	# blocked: draw it as forest edge only when it borders open ground
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var n: Vector2i = Vector2i(x, y) + d
		if n.x >= 0 and n.y >= 0 and n.x < _w and n.y < _h and _forest._blocked[n.y * _w + n.x] == 0:
			return C_EDGE
	return Color(0, 0, 0, 0)


# ------------------------------------------------------------------ drawing

func _draw_ring(c: Control) -> void:
	var center := c.size * 0.5
	var r := SIZE * 0.5
	c.draw_arc(center, r - 1.5, 0, TAU, 64, Color(0.05, 0.03, 0.02, 0.9), 4.0, true)
	c.draw_arc(center, r - 3.5, 0, TAU, 64, Color(0.72, 0.58, 0.32, 0.9), 2.0, true)
	_draw_hero(c, center, 1.0)
	# little "M" hint so people know it opens
	var font := get_theme_default_font()
	c.draw_string_outline(font, Vector2(center.x + r * 0.5, center.y + r * 0.92), "MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 4, Color.BLACK)
	c.draw_string(font, Vector2(center.x + r * 0.5, center.y + r * 0.92), "MAP", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.86, 0.8, 0.68))


func _draw() -> void:
	# round backdrop (also the clip mask for the map)
	draw_circle(size * 0.5, SIZE * 0.5, Color(0.03, 0.025, 0.02, 0.72), true, -1.0, true)


func _draw_big() -> void:
	if _forest == null:
		return
	var s := _big.size
	if _rmax.x < _rmin.x:
		return
	# zoom to what has been explored (already turned like the camera), leaving room for the HUD
	var ext := (_rmax - _rmin) + Vector2(8, 8)
	var view := Rect2(Vector2(s.x * 0.2, s.y * 0.2), Vector2(s.x * 0.6, s.y * 0.66))
	var scale := minf(minf(view.size.x / ext.x, view.size.y / ext.y), 9.0)
	var origin := view.get_center() - (_rmin + _rmax) * 0.5 * scale
	_draw_map(_big, origin, scale, Vector3.ZERO, false)
	var font := get_theme_default_font()
	var hint := "MAP  ·  tap the small map or press M to close"
	_big.draw_string_outline(font, Vector2(0, s.y - 22), hint, HORIZONTAL_ALIGNMENT_CENTER, s.x, 16, 6, Color.BLACK)
	_big.draw_string(font, Vector2(0, s.y - 22), hint, HORIZONTAL_ALIGNMENT_CENTER, s.x, 16, Color(0.86, 0.8, 0.68))


## Map space -> screen: rotate by the camera yaw so the map matches what you see.
func _to_screen(origin: Vector2, scale: float, focus: Vector3, p: Vector3) -> Vector2:
	return origin + Vector2(p.x - focus.x, p.z - focus.z).rotated(FX.CAM_YAW) * scale


func _draw_map(c: Control, origin: Vector2, scale: float, focus: Vector3, mini: bool) -> void:
	if _forest == null or _tex == null:
		return
	c.draw_set_transform(origin, FX.CAM_YAW, Vector2(scale, scale))
	c.draw_texture(_tex if mini else _tex_big, Vector2(-focus.x, -focus.z), Color(1, 1, 1, 1.0 if mini else BIG_ALPHA))
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	var dot := 3.0 if mini else 4.0
	var hero := _hero_pos()
	# stairs up and the altar, once found
	if world._door and is_instance_valid(world._door) and is_seen(world._door.global_position):
		var d := _to_screen(origin, scale, focus, world._door.global_position)
		var col := Color(0.45, 0.75, 1.0) if world.has_key else Color(1.0, 0.5, 0.15)
		_diamond(c, d, dot * 2.0, col)
	if world._altar and is_instance_valid(world._altar) and not world._altar_used and is_seen(world._altar.global_position):
		_diamond(c, _to_screen(origin, scale, focus, world._altar.global_position), dot * 1.6, Color(0.75, 0.5, 1.0))
	# landmark clearings you have found
	for l in world.landmarks:
		if l["found"]:
			_star(c, _to_screen(origin, scale, focus, l["pos"]), dot * 2.2, Color(0.95, 0.8, 0.45))
	# loot you can see on the ground
	for p in get_tree().get_nodes_in_group("pickups"):
		if not is_instance_valid(p) or not is_seen(p.global_position):
			continue
		var col := Color(1, 0.85, 0.3)
		var r := dot * 0.6
		match p.kind:
			"key":
				col = Color(1, 0.95, 0.4)
				r = dot * 1.6
			"corpse":
				col = Color(0.95, 0.95, 0.95)
				r = dot * 1.4
			"item":
				col = FX_rarity(p)
				r = dot * 0.9
			"chest":
				col = Color(0.8, 0.55, 0.25)
				r = dot * 1.1
		c.draw_circle(_to_screen(origin, scale, focus, p.global_position), r, col, true, -1.0, true)
	# monsters near you (the bosses always once you met them)
	for e in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(e) or e.dead:
			continue
		var boss: bool = e == world._guardian or e == world._elite
		var near: bool = Vector2(e.global_position.x - hero.x, e.global_position.z - hero.z).length() < ENEMY_SHOW_R
		if near or (boss and e._aggro):
			var pos := _to_screen(origin, scale, focus, e.global_position)
			c.draw_circle(pos, dot * (1.7 if boss else 0.8), Color(0.0, 0.0, 0.0, 0.7), true, -1.0, true)
			c.draw_circle(pos, dot * (1.4 if boss else 0.6), Color(1.0, 0.55, 0.15) if boss else Color(0.95, 0.15, 0.1), true, -1.0, true)
	if not mini:
		_draw_hero(c, _to_screen(origin, scale, focus, hero), 1.3)


static func FX_rarity(p) -> Color:
	const GameData := preload("res://scripts/game_data.gd")
	var item: Dictionary = p.data.get("item", {})
	return GameData.RARITY_COLORS.get(item.get("rarity", "normal"), Color.WHITE)


func _star(c: Control, at: Vector2, r: float, col: Color) -> void:
	var outer := PackedVector2Array()
	var inner := PackedVector2Array()
	for k in 10:
		var a := -PI * 0.5 + PI * k / 5.0
		var rr := r if k % 2 == 0 else r * 0.45
		outer.append(at + Vector2(cos(a), sin(a)) * (rr + 1.5))
		inner.append(at + Vector2(cos(a), sin(a)) * rr)
	c.draw_colored_polygon(outer, Color(0, 0, 0, 0.8))
	c.draw_colored_polygon(inner, col)


func _diamond(c: Control, at: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array([at + Vector2(0, -r), at + Vector2(r, 0), at + Vector2(0, r), at + Vector2(-r, 0)])
	c.draw_colored_polygon(pts, Color(0, 0, 0, 0.8))
	var k := 0.7
	c.draw_colored_polygon(PackedVector2Array([at + Vector2(0, -r * k), at + Vector2(r * k, 0), at + Vector2(0, r * k), at + Vector2(-r * k, 0)]), col)


## The hero: an arrow pointing where he faces.
func _draw_hero(c: Control, at: Vector2, k: float) -> void:
	var ang := 0.0
	if world and world.player and world.player._visual:
		var f: Vector3 = world.player._visual.global_transform.basis.z  # the hero model faces +Z
		ang = Vector2(f.x, f.z).rotated(FX.CAM_YAW).angle() + PI * 0.5
	var pts := PackedVector2Array([Vector2(0, -8), Vector2(6, 6), Vector2(0, 3), Vector2(-6, 6)])
	var out := PackedVector2Array()
	var inner := PackedVector2Array()
	for p in pts:
		out.append(at + (p * 1.35 * k).rotated(ang))
		inner.append(at + (p * k).rotated(ang))
	c.draw_colored_polygon(out, Color(0, 0, 0, 0.85))
	c.draw_colored_polygon(inner, Color(1.0, 0.95, 0.75))
