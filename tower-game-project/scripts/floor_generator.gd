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
	var dist_from_key := _distances(key_cell)
	var door_cell := _farthest(dist_from_key, [start])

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
