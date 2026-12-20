extends RefCounted
## Turns the maze of a floor into a forest (no walls in a jungle):
##  - every maze wall becomes a THICKET: a wobbly line of round colliders dressed with
##    saplings, undergrowth, buttressed kapok trunks and boulders, so the edges of the
##    paths are irregular instead of straight concrete
##  - big trees / boulder piles stand as ISLANDS where open areas meet, breaking the grid
##  - a TRAIL mask paints winding beaten-earth paths between connected clearings
##  - a WATER mask gives the flooded cells organic pond shapes (also used for gameplay)
##  - tall props between the camera and the hero fade out (update_fade)
## The maze logic (cells, distances, spawns) is unchanged: only the look and the collision shape.

const FloorGenerator := preload("res://scripts/floor_generator.gd")
const FX := preload("res://scripts/fx.gd")

const PPM := 4.0          # mask pixels per metre
const BLOB_STEP := 6      # collider blobs per wall segment
const MAX_OFFSET := 0.6   # how far a blob may wander off the wall line (m)
## Wilds floors: the blocking ring sits EDGE_IN..EDGE_OUT metres outside the walkable area.
## A collider of COLLIDER_R centred there pokes at most COLLIDER_R - EDGE_IN into the path.
const EDGE_IN := 0.55
const EDGE_OUT := 1.15
const COLLIDER_R := 0.75
const COLLIDER_GAP := 0.6

## The current floor's forest (null in the camp): monsters ask it for a way around.
static var current = null

const NAV_PPM := 1.0          # flow-field cells per metre
const FLOW_MAX_STEPS := 90    # how far (cells) the chase field reaches from the hero

var level: Node3D
var rng: RandomNumberGenerator
## Callable(id: String, pos: Vector3, scale_range: Vector2) -> Node3D (main._prop)
var prop: Callable

var area := Vector2.ZERO
var trail_img: Image
var trail_tex: ImageTexture
var water_img: Image
var water_tex: ImageTexture
## Tall things that fade when they hide the hero: [{node, meshes, alpha}]
var occluders: Array = []
## Collider blobs: [Vector3 pos, float radius] (tests and spawners can query them)
var blobs: Array = []
## Where visible props stand (tests: no invisible blockers)
var props_at: Array = []
## [node, position] of every placed plant/rock (so a spot can be cleared later, e.g. the stairs).
var _placed: Array = []

var _nav_w := 0
var _nav_h := 0
var _blocked := PackedByteArray()
var _flow := PackedInt32Array()
var _flow_cell := Vector2i(-999, -999)
var _walls := {}  # Vector2i half-cell key -> true (see _key)
## Wilds floors: walkable mask (wilds_generator.gd) and the distance (m) from it per pixel.
var walk_img: Image
var walk_tex: ImageTexture
var _walk_ppm := 2.0
var _field: PackedFloat32Array
var _noise := FastNoiseLite.new()
var _body: StaticBody3D


func _init(p_level: Node3D, p_rng: RandomNumberGenerator, p_prop: Callable) -> void:
	level = p_level
	rng = p_rng
	prop = p_prop
	_noise.seed = rng.randi()
	_noise.frequency = 0.18


## boxes: FloorGenerator wall boxes. water: {Vector2i cell: true}.
## reserved: cells kept clear of bulges (start, key, door).
func build(boxes: Array, cols: int, rows: int, theme: Dictionary, water: Dictionary, islands := true, reserved: Array = []) -> void:
	var s := FloorGenerator.CELL_SIZE
	area = Vector2(cols * s, rows * s)
	_body = StaticBody3D.new()
	_body.collision_layer = FX.LAYER_WORLD
	_body.collision_mask = 0
	level.add_child(_body)
	for b in boxes:
		var c: Vector3 = b["center"]
		_walls[_key(c)] = true
	var done := {}
	for b in boxes:
		_barrier(b, theme, done)
	if islands:
		for x in cols:
			for y in rows:
				var cell := Vector2i(x, y)
				if not (cell in reserved or water.has(cell)):
					_shape_cell(cell, theme)
		for i in range(1, cols):
			for j in range(1, rows):
				var p := Vector3(i * s, 0, j * s)
				var touching := 0
				for d in [Vector3(s * 0.5, 0, 0), Vector3(-s * 0.5, 0, 0), Vector3(0, 0, s * 0.5), Vector3(0, 0, -s * 0.5)]:
					if _walls.has(_key(p + d)):
						touching += 1
				if touching == 0 and rng.randf() < 0.55:
					_island(p + _wobble(p) * 0.6, theme)
	_paint_trails(cols, rows, water)
	_paint_water(water)
	_build_nav()


## Online floors: the server grew the forest (server/.../Maze.java, the same rules as build()),
## so what blocks the hero here is exactly what the server checks. plan: [[x, z, r, kind], ...]
## kind: 0 wall, 1 wall corner, 2 bulge, 3 big island, 4 small island; +8 on the map border.
func build_plan(plan: Array, boxes: Array, cols: int, rows: int, theme: Dictionary, water: Dictionary) -> void:
	var s := FloorGenerator.CELL_SIZE
	area = Vector2(cols * s, rows * s)
	_body = StaticBody3D.new()
	_body.collision_layer = FX.LAYER_WORLD
	_body.collision_mask = 0
	level.add_child(_body)
	for b in boxes:
		_walls[_key(b["center"])] = true
	for e in plan:
		var p := Vector3(float(e[0]), 0, float(e[1]))
		var r := float(e[2])
		var kind := int(e[3])
		var border := kind >= 8
		kind = kind % 8
		match kind:
			0, 1:
				_collider(p, r)
				_dress(p, r, kind == 1, theme)
				if border and rng.randf() < 0.7:
					# a second dressing row outside the map fakes endless forest
					var out := Vector3.ZERO
					var dx := minf(p.x, area.x - p.x)
					var dz := minf(p.z, area.y - p.z)
					if dx < dz:
						out = Vector3(-1 if p.x < area.x * 0.5 else 1, 0, 0)
					else:
						out = Vector3(0, 0, -1 if p.z < area.y * 0.5 else 1)
					var along := Vector3(absf(out.z), 0, absf(out.x))
					_place(_pick(theme, rng.randf() < 0.35), p + out * rng.randf_range(2.2, 3.4) + along * rng.randf_range(-0.6, 0.6), 1.0, true)
			2:
				_blob(p, r, theme)
			3, 4:
				_island(p, theme, 1 if kind == 3 else 0)
	_paint_trails(cols, rows, water)
	_paint_water(water)
	_build_nav()


## Organic floors (wilds_generator.gd): the forest is everything that is not clearing or path.
##  - a band of colliders + undergrowth/trees along the edge of the walkable area
##  - visual-only trees further in, thinning out into the dark
##  - boulders or a big tree inside the large glades
func build_wilds(layout: Dictionary, theme: Dictionary, water: Dictionary) -> void:
	area = layout["size"]
	walk_img = layout["walk"]
	_walk_ppm = walk_img.get_width() / area.x
	_body = StaticBody3D.new()
	_body.collision_layer = FX.LAYER_WORLD
	_body.collision_mask = 0
	level.add_child(_body)
	_distance_field()
	var smooth := walk_img.duplicate()
	smooth.resize(walk_img.get_width() * 2, walk_img.get_height() * 2, Image.INTERPOLATE_CUBIC)
	walk_tex = ImageTexture.create_from_image(smooth)
	# The edge: collision and plants come from the SAME thin ring just outside the walkable
	# area, so what blocks you is always something you can see (and nothing else blocks you).
	var ring: Array = []
	var mid: Array = []
	var deep_ring: Array = []
	var w := walk_img.get_width()
	for i in _field.size():
		var d := _field[i]
		if d <= 0.0 or d > 7.5:
			continue
		var p := Vector3(((i % w) + 0.5) / _walk_ppm, 0, ((i / w) + 0.5) / _walk_ppm)
		if d >= EDGE_IN and d <= EDGE_OUT:
			ring.append(p)
		elif d <= 2.6:
			mid.append(p)
		elif d >= 3.0:
			deep_ring.append(p)
	_shuffle(ring)
	_shuffle(mid)
	_shuffle(deep_ring)
	# colliders: every ring point is within COLLIDER_GAP of a centre -> no hole the hero fits through
	for p in _thin(ring, COLLIDER_GAP):
		_collider(p, COLLIDER_R)
	# plants on the ring, dense enough that their leaves touch: the visible edge = the real edge
	for p in _thin(ring, 1.0):
		var x := rng.randf()
		if x < theme.get("rocks", 0.1) * 0.8:
			_place("boulders", p, rng.randf_range(0.75, 0.95), false)
		elif x < 0.55:
			_place("bush", p, rng.randf_range(0.8, 1.0), false)
		else:
			_place("thicket", p, rng.randf_range(0.65, 0.8), true)
	# behind it: a thick wall of undergrowth and trunks (visual only, it can't be reached)
	for p in _thin(mid, 1.5):
		_place(_pick(theme, rng.randf() < 0.3), p, rng.randf_range(0.85, 1.15), true, false)  # in the dark: no shadow
	for p in _thin(deep_ring, 2.6):
		if rng.randf() < 0.8:
			_place(_pick(theme, rng.randf() < 0.45), p, rng.randf_range(0.9, 1.25), true, false)
	# large glades get a landmark: a giant tree or a boulder pile, off-centre
	var centers: Dictionary = layout["centers"]
	var radius: Dictionary = layout["radius"]
	for c in centers:
		var r: float = radius[c]
		if r >= 5.0 and not water.has(c) and c != layout["start"] and c != layout["key"] and c != layout["door"] and rng.randf() < 0.6:
			var p: Vector3 = centers[c] + _rand_flat(r * 0.5)
			_island(p, theme)
	_paint_wild_trails(layout)
	_paint_wild_water(layout, water)
	_build_nav()


## Open floors run by the server (wilds and hand-made maps from the map editor): the ground comes
## as a terrain grid, run-length encoded row by row ("F12G40W3T7...": Forest, Ground, Water,
## Trail), and the colliders as a flat list [x, z, r, kind, ...] in centimetres (kind 5 = the
## forest edge, 3 / 4 = a big tree / boulder island, 6 = a totem). The plants grow along the same
## edge here (visual only), so what blocks you is what you see, exactly where the server says.
func build_mask(layout: Dictionary, theme: Dictionary) -> void:
	var ppm := float(layout.get("ppm", 2.0))
	area = Vector2(float(layout["w"]), float(layout["h"]))
	var gw := int(round(area.x * ppm))
	var gh := int(round(area.y * ppm))
	var walk := PackedByteArray()
	walk.resize(gw * gh)
	var wet := PackedByteArray()
	wet.resize(gw * gh)
	var trail := PackedByteArray()
	trail.resize(gw * gh)
	var grid: String = layout.get("grid", "")
	var pos := 0
	var i := 0
	while i < grid.length():
		var code := grid[i]
		i += 1
		var j := i
		while j < grid.length() and grid.unicode_at(j) >= 48 and grid.unicode_at(j) <= 57:
			j += 1
		var n := grid.substr(i, j - i).to_int()
		i = j
		if code != "F":
			for k in range(pos, mini(pos + n, walk.size())):
				walk[k] = 255
				if code == "W":
					wet[k] = 255
				elif code == "T":
					trail[k] = 255
		pos += n
	walk_img = Image.create_from_data(gw, gh, false, Image.FORMAT_L8, walk)
	_water_sharp = Image.create_from_data(gw, gh, false, Image.FORMAT_L8, wet)
	_walk_ppm = ppm
	_body = StaticBody3D.new()
	_body.collision_layer = FX.LAYER_WORLD
	_body.collision_mask = 0
	level.add_child(_body)
	_distance_field()
	var smooth := walk_img.duplicate()
	smooth.resize(gw * 2, gh * 2, Image.INTERPOLATE_CUBIC)
	walk_tex = ImageTexture.create_from_image(smooth)
	# the server's colliders: the forest edge, islands, totems
	var col: Array = layout.get("col", [])
	for k in range(0, col.size() - 3, 4):
		var p := Vector3(float(col[k]) / 100.0, 0, float(col[k + 1]) / 100.0)
		var r := float(col[k + 2]) / 100.0
		match int(col[k + 3]):
			3, 4:
				_island_at(p, r, int(col[k + 3]) == 3, theme)
			_:
				_collider(p, r)
	_grow_edge(theme)
	# ground textures: beaten-earth trails and ponds, soft at the edges
	trail_img = Image.create_from_data(gw, gh, false, Image.FORMAT_L8, trail)
	trail_img.resize(int(area.x * PPM), int(area.y * PPM), Image.INTERPOLATE_BILINEAR)
	_blur(trail_img)
	trail_tex = ImageTexture.create_from_image(trail_img)
	water_img = _water_sharp.duplicate()
	water_img.resize(int(area.x * PPM), int(area.y * PPM), Image.INTERPOLATE_BILINEAR)
	_blur(water_img)
	water_tex = ImageTexture.create_from_image(water_img)
	_build_nav()


## The water as the server sees it (open floors from the server): what slows you, pixel-exact.
var _water_sharp: Image


## Plants along the edge of the walkable ground (build_wilds without the colliders: the server sent them).
func _grow_edge(theme: Dictionary) -> void:
	var ring: Array = []
	var mid: Array = []
	var deep_ring: Array = []
	var w := walk_img.get_width()
	for k in _field.size():
		var d := _field[k]
		if d <= 0.0 or d > 7.5:
			continue
		var p := Vector3(((k % w) + 0.5) / _walk_ppm, 0, ((k / w) + 0.5) / _walk_ppm)
		if d >= EDGE_IN and d <= EDGE_OUT:
			ring.append(p)
		elif d <= 2.6:
			mid.append(p)
		elif d >= 3.0:
			deep_ring.append(p)
	_shuffle(ring)
	_shuffle(mid)
	_shuffle(deep_ring)
	for p in _thin(ring, 1.0):
		var x := rng.randf()
		if x < theme.get("rocks", 0.1) * 0.8:
			_place("boulders", p, rng.randf_range(0.75, 0.95), false)
		elif x < 0.55:
			_place("bush", p, rng.randf_range(0.8, 1.0), false)
		else:
			_place("thicket", p, rng.randf_range(0.65, 0.8), true)
	for p in _thin(mid, 1.5):
		_place(_pick(theme, rng.randf() < 0.3), p, rng.randf_range(0.85, 1.15), true, false)
	for p in _thin(deep_ring, 2.6):
		if rng.randf() < 0.8:
			_place(_pick(theme, rng.randf() < 0.45), p, rng.randf_range(0.9, 1.25), true, false)


## An island where the server put it (its collider radius), dressed like _island.
func _island_at(p: Vector3, r: float, big: bool, theme: Dictionary) -> void:
	_collider(p, r)
	if big:
		_place("kapok", p, 1.0, true)
		_place("roots", p, 1.4, false)
	else:
		_place("boulders", p, 1.2, false)
	for k in rng.randi_range(2, 4):
		_place("fern" if rng.randf() < 0.6 else "bush", p + _rand_flat(r + 0.3), rng.randf_range(0.6, 1.0), false)


func _shuffle(a: Array) -> void:
	for i in range(a.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t = a[i]
		a[i] = a[j]
		a[j] = t


## Greedy thinning: keep points at least `gap` apart (spatial hash). Every input point ends up
## within `gap` of a kept one.
func _thin(points: Array, gap: float) -> Array:
	var kept: Array = []
	var grid := {}
	for p in points:
		var k := Vector2i(floori(p.x / gap), floori(p.z / gap))
		var ok := true
		for dx in range(-1, 2):
			for dz in range(-1, 2):
				for q in grid.get(k + Vector2i(dx, dz), []):
					if Vector2(q.x - p.x, q.z - p.z).length() < gap:
						ok = false
						break
				if not ok:
					break
			if not ok:
				break
		if ok:
			kept.append(p)
			if not grid.has(k):
				grid[k] = []
			grid[k].append(p)
	return kept


## Two-pass chamfer distance (m) from the walkable area, per mask pixel (0 = walkable).
func _distance_field() -> void:
	var w := walk_img.get_width()
	var h := walk_img.get_height()
	_field = PackedFloat32Array()
	_field.resize(w * h)
	var big := 1e6
	for i in w * h:
		_field[i] = 0.0 if walk_img.get_pixel(i % w, i / w).r > 0.5 else big
	var a := 1.0 / _walk_ppm
	var b := a * 1.4142
	for yy in h:
		for xx in w:
			var i := yy * w + xx
			var v := _field[i]
			if xx > 0: v = minf(v, _field[i - 1] + a)
			if yy > 0:
				v = minf(v, _field[i - w] + a)
				if xx > 0: v = minf(v, _field[i - w - 1] + b)
				if xx < w - 1: v = minf(v, _field[i - w + 1] + b)
			_field[i] = v
	for yy in range(h - 1, -1, -1):
		for xx in range(w - 1, -1, -1):
			var i := yy * w + xx
			var v := _field[i]
			if xx < w - 1: v = minf(v, _field[i + 1] + a)
			if yy < h - 1:
				v = minf(v, _field[i + w] + a)
				if xx < w - 1: v = minf(v, _field[i + w + 1] + b)
				if xx > 0: v = minf(v, _field[i + w - 1] + b)
			_field[i] = v


## Metres from the nearest walkable ground (0 = on it; large outside the map).
func _dist_at(p: Vector3) -> float:
	var w := walk_img.get_width()
	var x := int(p.x * _walk_ppm)
	var y := int(p.z * _walk_ppm)
	if x < 0 or y < 0 or x >= w or y >= walk_img.get_height():
		return 99.0
	return _field[y * w + x]


func is_walkable(p: Vector3) -> bool:
	return walk_img != null and _dist_at(p) == 0.0


## Flood fill over the walkable mask from `a`: the set of mask pixels you can walk to (tests).
func reachable(a: Vector3) -> Dictionary:
	var w := walk_img.get_width()
	var h := walk_img.get_height()
	var sa := Vector2i(int(a.x * _walk_ppm), int(a.z * _walk_ppm))
	var seen := {sa: true}
	var queue: Array[Vector2i] = [sa]
	while not queue.is_empty():
		var c: Vector2i = queue.pop_back()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var n: Vector2i = c + d
			if n.x >= 0 and n.y >= 0 and n.x < w and n.y < h and not seen.has(n) and _field[n.y * w + n.x] == 0.0:
				seen[n] = true
				queue.append(n)
	return seen


func pixel(p: Vector3) -> Vector2i:
	return Vector2i(int(p.x * _walk_ppm), int(p.z * _walk_ppm))


func _paint_wild_trails(layout: Dictionary) -> void:
	trail_img = _new_mask()
	var centers: Dictionary = layout["centers"]
	var radius: Dictionary = layout["radius"]
	for c in centers:
		_disc(trail_img, centers[c] + _rand_flat(radius[c] * 0.2), radius[c] * rng.randf_range(0.35, 0.55))
	var paths: Array = layout["paths"]
	for i in paths.size():
		var w: float = layout["widths"][i] * 0.6
		var pts: Array = paths[i]
		for k in pts.size():
			_disc(trail_img, pts[k], w * (0.8 + 0.4 * sin(k * 1.3)))
	_blur(trail_img)
	trail_tex = ImageTexture.create_from_image(trail_img)


func _paint_wild_water(layout: Dictionary, water: Dictionary) -> void:
	water_img = _new_mask()
	var centers: Dictionary = layout["centers"]
	var radius: Dictionary = layout["radius"]
	for c in water:
		var r: float = radius[c]
		var p: Vector3 = centers[c]
		_disc(water_img, p, r * 0.75)
		for k in 4:
			_disc(water_img, p + _rand_flat(r * rng.randf_range(0.3, 0.7)), r * rng.randf_range(0.35, 0.6))
	_blur(water_img)
	water_tex = ImageTexture.create_from_image(water_img)


## Half-cell grid key of a wall's centre: vertical walls (2c, 2r+1), horizontal (2c+1, 2r).
func _key(p: Vector3) -> Vector2i:
	var s := FloorGenerator.CELL_SIZE
	return Vector2i(roundi(p.x * 2.0 / s), roundi(p.z * 2.0 / s))


func _wobble(p: Vector3) -> Vector3:
	return Vector3(_noise.get_noise_2d(p.x, p.z), 0, _noise.get_noise_2d(p.x + 91.0, p.z - 37.0))


func _barrier(b: Dictionary, theme: Dictionary, done: Dictionary) -> void:
	var s := FloorGenerator.CELL_SIZE
	var size: Vector3 = b["size"]
	var c: Vector3 = b["center"]
	c.y = 0
	var along := Vector3(1, 0, 0) if size.x > size.z else Vector3(0, 0, 1)
	# map border: blobs only lean outward, and a second dressing row fakes endless forest
	var out := Vector3.ZERO
	if along.x == 0 and (c.x < 0.1 or c.x > area.x - 0.1):
		out = Vector3(-1 if c.x < 0.1 else 1, 0, 0)
	elif along.z == 0 and (c.z < 0.1 or c.z > area.y - 0.1):
		out = Vector3(0, 0, -1 if c.z < 0.1 else 1)
	for i in BLOB_STEP + 1:
		var t := -s * 0.5 + s * i / float(BLOB_STEP)
		var base := c + along * t
		var k := Vector2i(roundi(base.x * 4.0), roundi(base.z * 4.0))
		if done.has(k):
			continue
		done[k] = true
		var corner := i == 0 or i == BLOB_STEP
		var off := _wobble(base) * MAX_OFFSET / 0.5  # noise is ~[-0.5, 0.5]
		off = off.limit_length(MAX_OFFSET)
		if out != Vector3.ZERO:
			off = out * absf(off.length())
		var p := base + off
		var r := 0.72 + 0.28 * (0.5 + _noise.get_noise_2d(p.x * 3.0, p.z * 3.0))
		_collider(p, r)
		_dress(p, r, corner, theme)
		if out != Vector3.ZERO and rng.randf() < 0.7:
			var back := p + out * rng.randf_range(2.2, 3.4) + along * rng.randf_range(-0.6, 0.6)
			_place(_pick(theme, rng.randf() < 0.35), back, 1.0, true)


## Breaks the square cell: round off the inside of turns and push undergrowth into the path
## so corridors wind. Never closer than ~0.65 m to the cell centre (spawns, chests, the altar).
func _shape_cell(cell: Vector2i, theme: Dictionary) -> void:
	var s := FloorGenerator.CELL_SIZE
	var c := FloorGenerator.cell_center(cell)
	var sides := {
		Vector3(0, 0, -1): _walls.has(_key(c + Vector3(0, 0, -s * 0.5))),
		Vector3(1, 0, 0): _walls.has(_key(c + Vector3(s * 0.5, 0, 0))),
		Vector3(0, 0, 1): _walls.has(_key(c + Vector3(0, 0, s * 0.5))),
		Vector3(-1, 0, 0): _walls.has(_key(c + Vector3(-s * 0.5, 0, 0))),
	}
	var dirs: Array = sides.keys()
	for i in 4:
		var a: Vector3 = dirs[i]
		var b: Vector3 = dirs[(i + 1) % 4]
		if sides[a] and sides[b] and rng.randf() < 0.85:
			# inner corner of a turn / dead end: fill it so the path curves
			var corner := c + (a + b) * s * 0.5
			var p := corner - (a + b).normalized() * rng.randf_range(1.2, 1.6)
			_blob(p, rng.randf_range(0.85, 1.05), theme)
	for d in dirs:
		if sides[d] and rng.randf() < 0.45:
			var along := Vector3(d.z, 0, d.x)
			var p: Vector3 = c + d * (s * 0.5 - rng.randf_range(1.0, 1.4)) + along * rng.randf_range(-1.6, 1.6)
			_blob(p, rng.randf_range(0.75, 0.95), theme)


func _blob(p: Vector3, r: float, theme: Dictionary) -> void:
	_collider(p, r)
	var x := rng.randf()
	var id := "bush" if x < 0.45 else ("thicket" if x < 0.85 else "boulders")
	if id == "boulders" and rng.randf() > theme.get("rocks", 0.1) * 3.0:
		id = "bush"
	_place(id, p, r, id == "thicket")
	if rng.randf() < 0.5:
		_place("fern", p + _rand_flat(r + 0.2), rng.randf_range(0.8, 1.2), false)


## A spot near `center` at least `need` metres from any barrier (for altars and such).
## Where the forest wall is closest to `center`: {"pos": a doorway spot on walkable ground
## right against the wall, "facing": unit vector from the wall back toward `center`}.
## The stairs up are set into the forest edge there, like a door in a wall.
func edge_spot(center: Vector3, prefer := Vector3.ZERO, max_r := 16.0) -> Dictionary:
	var best_score := INF
	var best_d := 0.0
	var best_dir := Vector3.FORWARD
	var dirs := 32
	for k in dirs:
		var a := TAU * k / dirs
		var dir := Vector3(cos(a), 0, sin(a))
		var d := 0.5
		while d < max_r:
			if _nav_blocked(center + dir * d):
				break
			d += 0.25
		if d >= max_r:
			continue
		var score := d
		# the doorway needs ~3 m of wall: both sides must be blocked a little further out too
		var side := Vector3(-dir.z, 0, dir.x)
		if not (_nav_blocked(center + dir * (d + 1.0) + side * 1.4) and _nav_blocked(center + dir * (d + 1.0) - side * 1.4)):
			score += 3.0
		if prefer != Vector3.ZERO:
			score += maxf(0.0, 0.5 - dir.dot(prefer)) * 10.0  # walls facing the camera hide the doorway
		if score < best_score:
			best_score = score
			best_d = d
			best_dir = dir
	if best_score == INF:
		return {"pos": center, "facing": Vector3.BACK}
	var pos := center + best_dir * maxf(best_d - 0.45, 0.0)
	# step back until the spot is open ground the hero can stand on
	var guard := 0
	while _nav_blocked(pos) and guard < 12:
		pos -= best_dir * 0.25
		guard += 1
	return {"pos": pos, "facing": -best_dir}


func _nav_blocked(p: Vector3) -> bool:
	var x := int(p.x * NAV_PPM)
	var y := int(p.z * NAV_PPM)
	if x < 0 or y < 0 or x >= _nav_w or y >= _nav_h:
		return true
	return _blocked[y * _nav_w + x] == 1


## Remove plants in front of a doorway (half-disc of radius r on the `facing` side) and those
## standing where its rock mass goes.
func clear_props(pos: Vector3, facing: Vector3, r: float) -> void:
	var keep: Array = []
	for e in _placed:
		var n: Node3D = e[0]
		var p: Vector3 = e[1]
		var off := Vector3(p.x - pos.x, 0, p.z - pos.z)
		var front := off.dot(facing)
		var side := absf(off.dot(Vector3(-facing.z, 0, facing.x)))
		var in_front := front > -0.3 and off.length() < r
		var in_rock := front <= -0.3 and front > -4.0 and side < 3.6
		if is_instance_valid(n) and (in_front or in_rock):
			n.queue_free()
		else:
			keep.append(e)
	_placed = keep
	occluders = occluders.filter(func(o): return is_instance_valid(o["node"]) and not o["node"].is_queued_for_deletion())


func free_spot(center: Vector3, need := 1.2) -> Vector3:
	for off in [Vector3(1.5, 0, 1.5), Vector3(-1.5, 0, 1.5), Vector3(1.5, 0, -1.5), Vector3(-1.5, 0, -1.5), Vector3(1.2, 0, 0), Vector3(0, 0, 1.2)]:
		if is_clear(center + off, need):
			return center + off
	return center


func is_clear(p: Vector3, need: float) -> bool:
	for bl in blobs:
		var q: Vector3 = bl[0]
		if Vector2(q.x - p.x, q.z - p.z).length() < bl[1] + need:
			return false
	return true


func _collider(p: Vector3, r: float) -> void:
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = r
	cyl.height = 3.0
	shape.shape = cyl
	shape.position = p + Vector3(0, 1.5, 0)
	_body.add_child(shape)
	blobs.append([p, r])


func _pick(theme: Dictionary, big: bool) -> String:
	if big:
		var x := rng.randf()
		if x < theme.get("kapok", 0.3) + 0.15:
			return "kapok"
		if x < 0.75:
			return "dead_tree" if rng.randf() < 0.4 else "thicket"
		return "boulders"
	var y := rng.randf()
	if y < theme.get("rocks", 0.1):
		return "boulders"
	return "thicket" if y < 0.62 else "bush"


## One blob of barrier: a main prop sized to the collider, plus dressing at its feet.
func _dress(p: Vector3, r: float, corner: bool, theme: Dictionary) -> void:
	var id := _pick(theme, corner)
	_place(id, p, r, id != "bush" and id != "boulders")
	if id == "kapok" or id == "dead_tree":
		_place("thicket" if rng.randf() < 0.6 else "bush", p + _rand_flat(0.6), r * 0.8, true)
	# soften the edge toward the path: ferns, roots, an extra bush
	if rng.randf() < 0.55:
		_place("fern", p + _rand_flat(r + 0.25), rng.randf_range(0.8, 1.3), false)
	if rng.randf() < 0.3:
		_place("bush", p + _rand_flat(r * 0.7), r * 0.75, false)
	if rng.randf() < theme.get("roots", 0.3) * 0.4:
		_place("roots", p + _rand_flat(r), 1.0, false)


## `kind`: 1 big (kapok), 0 small (boulders), -1 roll it.
func _island(p: Vector3, theme: Dictionary, kind := -1) -> void:
	var big := rng.randf() < 0.65 if kind < 0 else kind == 1
	var r := 1.35 if big else 0.95  # as wide as the buttress roots / the boulder pile
	_collider(p, r)
	if big:
		_place("kapok", p, 1.0, true)
		_place("roots", p, 1.4, false)
	else:
		_place("boulders", p, 1.2, false)
	for k in rng.randi_range(2, 4):
		_place("fern" if rng.randf() < 0.6 else "bush", p + _rand_flat(r + 0.3), rng.randf_range(0.6, 1.0), false)


func _rand_flat(dist: float) -> Vector3:
	var a := rng.randf_range(0, TAU)
	return Vector3(cos(a), 0, sin(a)) * dist


func _place(id: String, p: Vector3, scale: float, tall: bool, shadow := true) -> void:
	var n: Node3D = prop.call(id, p, Vector2(scale * 0.9, scale * 1.15), shadow)
	if n:
		_placed.append([n, p])
	if n and id != "fern" and id != "roots":
		props_at.append(p)
	if n and tall:
		occluders.append({"node": n, "meshes": n.find_children("*", "GeometryInstance3D", true, false), "alpha": 0.0})


# ------------------------------------------------------------------ masks

func _new_mask() -> Image:
	return Image.create(int(area.x * PPM), int(area.y * PPM), false, Image.FORMAT_L8)


## Max-blend a soft disc (world units) into the mask.
func _disc(img: Image, center: Vector3, radius: float) -> void:
	var cx := center.x * PPM
	var cy := center.z * PPM
	var rp := radius * PPM
	var w := img.get_width()
	var h := img.get_height()
	for y in range(maxi(0, int(cy - rp)), mini(h, int(cy + rp) + 1)):
		for x in range(maxi(0, int(cx - rp)), mini(w, int(cx + rp) + 1)):
			var d := Vector2(x - cx, y - cy).length() / rp
			if d < 1.0:
				var v := clampf((1.0 - d) * 2.2, 0.0, 1.0)
				if v > img.get_pixel(x, y).r:
					img.set_pixel(x, y, Color(v, v, v))


func _blur(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	img.resize(maxi(1, w / 4), maxi(1, h / 4), Image.INTERPOLATE_BILINEAR)
	img.resize(w, h, Image.INTERPOLATE_CUBIC)


## Winding beaten-earth paths: a clearing in every cell, curved trails through open edges.
func _paint_trails(cols: int, rows: int, water: Dictionary) -> void:
	trail_img = _new_mask()
	var s := FloorGenerator.CELL_SIZE
	for x in cols:
		for y in rows:
			var cell := Vector2i(x, y)
			var a := FloorGenerator.cell_center(cell)
			_disc(trail_img, a + _rand_flat(0.5), rng.randf_range(1.2, 1.8))
			for d in [Vector2i(1, 0), Vector2i(0, 1)]:
				var nb: Vector2i = cell + d
				if nb.x >= cols or nb.y >= rows:
					continue
				var b := FloorGenerator.cell_center(nb)
				if _walls.has(_key((a + b) * 0.5)):
					continue
				var side := Vector3(-(b - a).z, 0, (b - a).x).normalized()
				var ctrl := (a + b) * 0.5 + side * rng.randf_range(-1.4, 1.4)
				var width := rng.randf_range(0.8, 1.15)
				for i in 17:
					var t := i / 16.0
					var p := a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t)  # quadratic bezier
					_disc(trail_img, p, width)
	_blur(trail_img)
	trail_tex = ImageTexture.create_from_image(trail_img)


## Ponds: blobby discs in every flooded cell, joined across neighbouring wet cells.
func _paint_water(water: Dictionary) -> void:
	water_img = _new_mask()
	if water.is_empty():
		water_tex = ImageTexture.create_from_image(water_img)
		return
	for cell in water:
		var c := FloorGenerator.cell_center(cell)
		_disc(water_img, c, 2.6)
		for k in 4:
			_disc(water_img, c + _rand_flat(rng.randf_range(0.8, 1.6)), rng.randf_range(1.3, 2.0))
		for d in [Vector2i(1, 0), Vector2i(0, 1)]:
			if water.has(cell + d) and not _walls.has(_key((c + FloorGenerator.cell_center(cell + d)) * 0.5)):
				var b := FloorGenerator.cell_center(cell + d)
				for i in 7:
					_disc(water_img, c.lerp(b, i / 6.0), 2.0)
	_blur(water_img)
	water_tex = ImageTexture.create_from_image(water_img)


## 0..1 at a world position (0 outside the map).
func mask_at(img: Image, pos: Vector3) -> float:
	if img == null:
		return 0.0
	var x := int(pos.x * PPM)
	var y := int(pos.z * PPM)
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return 0.0
	return img.get_pixel(x, y).r


func in_water(pos: Vector3) -> bool:
	if _water_sharp != null:
		var x := int(pos.x * _walk_ppm)
		var y := int(pos.z * _walk_ppm)
		return x >= 0 and y >= 0 and x < _water_sharp.get_width() and y < _water_sharp.get_height() and _water_sharp.get_pixel(x, y).r > 0.5
	return mask_at(water_img, pos) > 0.5


# ------------------------------------------------------------------ chasing around the forest

## Coarse grid of where a monster can stand (1 m cells).
func _build_nav() -> void:
	_nav_w = int(ceil(area.x * NAV_PPM))
	_nav_h = int(ceil(area.y * NAV_PPM))
	_blocked = PackedByteArray()
	_blocked.resize(_nav_w * _nav_h)
	for y in _nav_h:
		for x in _nav_w:
			var c := Vector3((x + 0.5) / NAV_PPM, 0, (y + 0.5) / NAV_PPM)
			if walk_img != null and _dist_at(c) > 0.35:
				_blocked[y * _nav_w + x] = 1
	for bl in blobs:
		var p: Vector3 = bl[0]
		var r: float = bl[1] + 0.25
		for y in range(maxi(0, int((p.z - r) * NAV_PPM)), mini(_nav_h, int((p.z + r) * NAV_PPM) + 1)):
			for x in range(maxi(0, int((p.x - r) * NAV_PPM)), mini(_nav_w, int((p.x + r) * NAV_PPM) + 1)):
				if Vector2((x + 0.5) / NAV_PPM - p.x, (y + 0.5) / NAV_PPM - p.z).length() < r:
					_blocked[y * _nav_w + x] = 1
	_flow = PackedInt32Array()
	_flow.resize(_nav_w * _nav_h)
	_flow.fill(-1)
	_flow_cell = Vector2i(-999, -999)


func _nav_cell(p: Vector3) -> Vector2i:
	return Vector2i(clampi(int(p.x * NAV_PPM), 0, _nav_w - 1), clampi(int(p.z * NAV_PPM), 0, _nav_h - 1))


## Breadth-first "distance to the hero" over the nav grid (only when the hero changes cell).
func update_flow(target: Vector3) -> void:
	if _nav_w == 0:
		return
	var start := _nav_cell(target)
	if start == _flow_cell:
		return
	_flow_cell = start
	_flow.fill(-1)
	var queue := PackedInt32Array([start.y * _nav_w + start.x])
	_flow[queue[0]] = 0
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		var d := _flow[i]
		if d >= FLOW_MAX_STEPS:
			continue
		var x := i % _nav_w
		var y := i / _nav_w
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: int = x + o.x
			var ny: int = y + o.y
			if nx < 0 or ny < 0 or nx >= _nav_w or ny >= _nav_h:
				continue
			var j := ny * _nav_w + nx
			if _flow[j] == -1 and _blocked[j] == 0:
				_flow[j] = d + 1
				queue.append(j)


## Direction to walk to get closer to the hero around obstacles (ZERO if unknown).
func flow_dir(pos: Vector3) -> Vector3:
	if _nav_w == 0:
		return Vector3.ZERO
	var c := _nav_cell(pos)
	var here := _flow[c.y * _nav_w + c.x]
	var best := here if here >= 0 else 1 << 30
	var best_c := c
	for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
		var n: Vector2i = c + o
		if n.x < 0 or n.y < 0 or n.x >= _nav_w or n.y >= _nav_h:
			continue
		if here >= 0 and o.x != 0 and o.y != 0 and (_blocked[c.y * _nav_w + n.x] == 1 or _blocked[n.y * _nav_w + c.x] == 1):
			continue  # don't cut corners through a thicket (unless already squeezed into its margin)
		var f := _flow[n.y * _nav_w + n.x]
		if f >= 0 and f < best:
			best = f
			best_c = n
	if best_c == c and here < 0:
		# pushed into a thicket's margin: head for the nearest mapped cell two steps out
		for oy in range(-2, 3):
			for ox in range(-2, 3):
				var n := c + Vector2i(ox, oy)
				if n.x < 0 or n.y < 0 or n.x >= _nav_w or n.y >= _nav_h:
					continue
				var f := _flow[n.y * _nav_w + n.x]
				if f >= 0 and f < best:
					best = f
					best_c = n
	if best_c == c:
		return Vector3.ZERO
	var to := Vector3((best_c.x + 0.5) / NAV_PPM, 0, (best_c.y + 0.5) / NAV_PPM) - Vector3(pos.x, 0, pos.z)
	return to.normalized() if to.length() > 0.01 else Vector3.ZERO


## Walking distance (m) to the hero along the field, or -1 when out of reach.
func flow_meters(pos: Vector3) -> float:
	if _nav_w == 0:
		return -1.0
	var c := _nav_cell(pos)
	var f := _flow[c.y * _nav_w + c.x]
	if f < 0:  # standing right at the edge of a thicket: use the best free neighbour
		for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1)]:
			var n: Vector2i = c + o
			if n.x >= 0 and n.y >= 0 and n.x < _nav_w and n.y < _nav_h:
				var g := _flow[n.y * _nav_w + n.x]
				if g >= 0 and (f < 0 or g + 1 < f):
					f = g + 1
	return f / NAV_PPM if f >= 0 else -1.0


# ------------------------------------------------------------------ camera fade

## Tall props standing between the camera and the hero become see-through.
func update_fade(hero: Vector3, cam: Vector3, delta: float) -> void:
	var to_cam := Vector3(cam.x - hero.x, 0, cam.z - hero.z)
	var reach := to_cam.length()
	if reach < 0.01:
		return
	to_cam /= reach
	for o in occluders:
		var n: Node3D = o["node"]
		if not is_instance_valid(n):
			continue
		var v := Vector3(n.position.x - hero.x, 0, n.position.z - hero.z)
		var target := 0.0
		if v.length_squared() < 64.0:
			var along := v.dot(to_cam)
			var perp := (v - to_cam * along).length()
			if along > -0.6 and along < 6.0 and perp < 2.2:
				target = 0.72
		var a: float = o["alpha"]
		if absf(a - target) < 0.01:
			continue
		a = move_toward(a, target, delta * 4.0)
		o["alpha"] = a
		for m in o["meshes"]:
			(m as GeometryInstance3D).transparency = a
