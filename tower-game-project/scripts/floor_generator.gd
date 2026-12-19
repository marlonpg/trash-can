extends RefCounted
## Procedural tower-floor generator.
## Builds a grid maze (recursive backtracker), then removes some extra walls
## ("braiding") so the floor has loops and open fights instead of only corridors.

const CELL_SIZE := 6.0
const WALL_THICKNESS := 0.8
const WALL_HEIGHT := 1.3

var cols := 0
var rows := 0
## v_walls[r][c]: wall on the WEST edge of cell (c, r). c goes 0..cols (cols = east border).
var v_walls: Array = []
## h_walls[r][c]: wall on the NORTH edge of cell (c, r). r goes 0..rows (rows = south border).
var h_walls: Array = []


func generate(p_cols: int, p_rows: int, rng: RandomNumberGenerator, braid_chance := 0.2) -> Dictionary:
	cols = p_cols
	rows = p_rows
	v_walls = []
	for r in rows:
		var row := []
		row.resize(cols + 1)
		row.fill(true)
		v_walls.append(row)
	h_walls = []
	for r in rows + 1:
		var row := []
		row.resize(cols)
		row.fill(true)
		h_walls.append(row)

	_carve(rng)
	_braid(rng, braid_chance)

	var start := Vector2i(0, 0)
	var dist_from_start := _distances(start)
	var key_cell := _farthest(dist_from_start, [])
	var centers := {}
	for c in dist_from_start:
		centers[c] = Vector2(c)
	var door_cell: Vector2i = pick_door(dist_from_start, _distances(key_cell), [start, key_cell], centers)

	var cells: Array = []
	for r in rows:
		for c in cols:
			cells.append(Vector2i(c, r))

	return {
		"walls": _wall_boxes(),
		"start": start,
		"key": key_cell,
		"door": door_cell,
		"cells": cells,
		"dist_from_start": dist_from_start,
		"size": Vector2(cols * CELL_SIZE, rows * CELL_SIZE),
	}


## The same dictionary as generate(), from a floor the server made (online, see
## server/.../Maze.java): walls as rows of "0"/"1", start / key / door cells.
func from_layout(d: Dictionary) -> Dictionary:
	cols = int(d["cols"])
	rows = int(d["rows"])
	v_walls = []
	for line in d["v"]:
		var row := []
		for ch in str(line):
			row.append(ch == "1")
		v_walls.append(row)
	h_walls = []
	for line in d["h"]:
		var row := []
		for ch in str(line):
			row.append(ch == "1")
		h_walls.append(row)
	var start := Vector2i(int(d["start"][0]), int(d["start"][1]))
	var cells: Array = []
	for r in rows:
		for c in cols:
			cells.append(Vector2i(c, r))
	return {
		"walls": _wall_boxes(),
		"start": start,
		"key": Vector2i(int(d["key"][0]), int(d["key"][1])),
		"door": Vector2i(int(d["door"][0]), int(d["door"][1])),
		"cells": cells,
		"dist_from_start": _distances(start),
		"size": Vector2(cols * CELL_SIZE, rows * CELL_SIZE),
	}


static func cell_center(cell: Vector2i) -> Vector3:
	return Vector3((cell.x + 0.5) * CELL_SIZE, 0.0, (cell.y + 0.5) * CELL_SIZE)


func _carve(rng: RandomNumberGenerator) -> void:
	var visited := {}
	var stack: Array[Vector2i] = [Vector2i(0, 0)]
	visited[Vector2i(0, 0)] = true
	while not stack.is_empty():
		var cur: Vector2i = stack.back()
		var options: Array[Vector2i] = []
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			var n: Vector2i = cur + d
			if n.x >= 0 and n.x < cols and n.y >= 0 and n.y < rows and not visited.has(n):
				options.append(n)
		if options.is_empty():
			stack.pop_back()
			continue
		var nxt: Vector2i = options[rng.randi() % options.size()]
		_remove_wall_between(cur, nxt)
		visited[nxt] = true
		stack.append(nxt)


func _braid(rng: RandomNumberGenerator, chance: float) -> void:
	for r in rows:
		for c in range(1, cols):
			if v_walls[r][c] and rng.randf() < chance:
				v_walls[r][c] = false
	for r in range(1, rows):
		for c in cols:
			if h_walls[r][c] and rng.randf() < chance:
				h_walls[r][c] = false


func _remove_wall_between(a: Vector2i, b: Vector2i) -> void:
	if a.y == b.y:
		v_walls[a.y][max(a.x, b.x)] = false
	else:
		h_walls[max(a.y, b.y)][a.x] = false


func _open(cell: Vector2i, d: Vector2i) -> bool:
	var n := cell + d
	if n.x < 0 or n.x >= cols or n.y < 0 or n.y >= rows:
		return false
	if d == Vector2i.LEFT:
		return not v_walls[cell.y][cell.x]
	if d == Vector2i.RIGHT:
		return not v_walls[cell.y][cell.x + 1]
	if d == Vector2i.UP:
		return not h_walls[cell.y][cell.x]
	return not h_walls[cell.y + 1][cell.x]


## Breadth-first search distances (in cells) from `from` to every reachable cell.
func _distances(from: Vector2i) -> Dictionary:
	var dist := {from: 0}
	var queue: Array[Vector2i] = [from]
	while not queue.is_empty():
		var cur: Vector2i = queue.pop_front()
		for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			if _open(cur, d):
				var n: Vector2i = cur + d
				if not dist.has(n):
					dist[n] = dist[cur] + 1
					queue.append(n)
	return dist


## The stairs up: deep in the floor, never near where the hero arrives. A cell qualifies when it
## is at least DOOR_DEPTH of the deepest walk from the start AND (with `pos`) at least DOOR_DEPTH of
## the farthest straight-line distance: a winding maze can put a "deep" cell right behind the
## start's wall. Of those, the one farthest from the key, so the climb is start -> key -> back
## across to the stairs. Works on maze cells (Vector2i) and wilds clearings (int) alike.
## `exclude[0]` is the start.
const DOOR_DEPTH := 0.6


static func pick_door(dist_start: Dictionary, dist_key: Dictionary, exclude: Array, pos: Dictionary = {}) -> Variant:
	var start = exclude[0]
	var deepest := 0
	var farthest := 0.0
	for c in dist_start:
		deepest = maxi(deepest, int(dist_start[c]))
		if pos.has(c) and pos.has(start):
			farthest = maxf(farthest, pos[c].distance_to(pos[start]))
	var need := ceili(deepest * DOOR_DEPTH)
	var best: Variant = null
	var best_score := -1
	for c in dist_start:
		if c in exclude or int(dist_start[c]) < need:
			continue
		if pos.has(c) and pos.has(start) and pos[c].distance_to(pos[start]) < farthest * DOOR_DEPTH:
			continue
		# farthest from the key first, then deeper from the start
		var score: int = int(dist_key.get(c, 0)) * 1000 + int(dist_start[c])
		if score > best_score:
			best_score = score
			best = c
	if best == null:  # tiny floor: the deepest cell but the start
		for c in dist_start:
			if c != start and int(dist_start[c]) > best_score:
				best_score = int(dist_start[c])
				best = c
	return best


func _farthest(dist: Dictionary, exclude: Array) -> Vector2i:
	var best := Vector2i.ZERO
	var best_d := -1
	for cell in dist:
		if cell in exclude:
			continue
		if dist[cell] > best_d:
			best_d = dist[cell]
			best = cell
	return best


## Converts wall flags into box descriptions: [{center: Vector3, size: Vector3}].
func _wall_boxes() -> Array:
	var boxes: Array = []
	var s := CELL_SIZE
	var t := WALL_THICKNESS
	var h := WALL_HEIGHT
	for r in rows:
		for c in cols + 1:
			if v_walls[r][c]:
				boxes.append({"center": Vector3(c * s, h * 0.5, (r + 0.5) * s), "size": Vector3(t, h, s + t)})
	for r in rows + 1:
		for c in cols:
			if h_walls[r][c]:
				boxes.append({"center": Vector3((c + 0.5) * s, h * 0.5, r * s), "size": Vector3(s + t, h, t)})
	return boxes
