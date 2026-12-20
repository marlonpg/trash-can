extends RefCounted
## Organic floor layout (Path of Exile / Diablo 2 outdoor style) for the open-forest floors.
## Instead of a grid: CLEARINGS of different sizes scattered over the map, joined by
## WANDERING PATHS (a spanning tree plus a few loops). Long paths get a small clearing
## half-way, so packs have somewhere to wait.
##
## The result has the same keys the game uses for the maze (FloorGenerator), so spawns,
## the key, the door, water and the hardcore corpse all work the same way:
##   cells            Array[Vector2i]   one per clearing: Vector2i(index, 0)
##   centers          {cell: Vector3}   where the clearing is
##   radius           {cell: float}     how big it is (m)
##   start/key/door   cells (key = farthest from the start, door = deep in, away from the key:
##                                     FloorGenerator.pick_door)
##   dist_from_start  {cell: hops}
##   size             Vector2           map size (m)
##   walk             Image (L8)        walkable mask, WALK_PPM pixels per metre
##   paths            Array of [Vector3, Vector3, ...] centre lines, with "widths"
## Params (FLOORS entry, "wilds" dictionary): size, glades, glade_radius [min, max],
## path_width [min, max] (half width, m), loops (0..1).

const FloorGenerator := preload("res://scripts/floor_generator.gd")
const WALK_PPM := 2.0
const MARGIN := 7.0  # forest all around the edge of the map
const MIN_PATH := 1.1  # the narrowest a path gets (half width, m); WildsGen.MIN_PATH on the server

var _rng: RandomNumberGenerator


func generate(params: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	_rng = rng
	var size: Vector2 = params.get("size", Vector2(64, 64))
	var want: int = params.get("glades", 12)
	var rr: Vector2 = params.get("glade_radius", Vector2(3.5, 6.0))
	var pw: Vector2 = params.get("path_width", Vector2(1.3, 1.9))
	var loops: float = params.get("loops", 0.2)

	# 1. clearings, spread out (rejection sampling)
	var pos: Array = []
	var rad: Array = []
	var tries := 0
	while pos.size() < want and tries < 4000:
		tries += 1
		var r := rng.randf_range(rr.x, rr.y)
		var p := Vector3(rng.randf_range(MARGIN + r, size.x - MARGIN - r), 0, rng.randf_range(MARGIN + r, size.y - MARGIN - r))
		var ok := true
		for i in pos.size():
			if p.distance_to(pos[i]) < r + rad[i] + 3.5:
				ok = false
				break
		if ok:
			pos.append(p)
			rad.append(r)

	# 2. links: minimum spanning tree over the nearby pairs, then a few loops
	var pairs: Array = []
	for i in pos.size():
		for j in range(i + 1, pos.size()):
			var d: float = pos[i].distance_to(pos[j])
			if d < 30.0 and _clear_line(pos, rad, i, j):
				pairs.append([d, i, j])
	pairs.sort_custom(func(a, b): return a[0] < b[0])
	var parent: Array = range(pos.size())
	var links: Array = []
	var spare: Array = []
	for pr in pairs:
		var a: int = _root(parent, pr[1])
		var b: int = _root(parent, pr[2])
		if a != b:
			parent[a] = b
			links.append([pr[1], pr[2]])
		else:
			spare.append(pr)
	for pr in spare:
		if pr[0] < 22.0 and rng.randf() < loops:
			links.append([pr[1], pr[2]])
	# a pair too far apart for any link (rare): join it to its nearest clearing anyway
	for i in pos.size():
		var best := -1
		var best_d := INF
		for j in pos.size():
			if i != j and _root(parent, i) != _root(parent, j) and pos[i].distance_to(pos[j]) < best_d:
				best_d = pos[i].distance_to(pos[j])
				best = j
		if best >= 0:
			parent[_root(parent, i)] = _root(parent, best)
			links.append([i, best])

	# 3. paths: curved, wobbly; long ones get a small clearing in the middle
	var paths: Array = []
	var widths: Array = []
	var adj := {}
	for i in pos.size():
		adj[i] = []
	for l in links:
		var a: Vector3 = pos[l[0]]
		var b: Vector3 = pos[l[1]]
		var seg_len := a.distance_to(b)
		var side := Vector3(-(b - a).z, 0, (b - a).x).normalized()
		var ctrl := (a + b) * 0.5 + side * seg_len * rng.randf_range(-0.3, 0.3)
		var pts: Array = []
		var n := maxi(4, int(seg_len / 1.0))
		var phase := rng.randf_range(0, TAU)
		for k in n + 1:
			var t := k / float(n)
			var p := a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t)
			p += side * sin(t * PI * 3.0 + phase) * 0.9 * sin(t * PI)  # meander
			pts.append(p)
		var w := rng.randf_range(pw.x, pw.y)
		paths.append(pts)
		widths.append(w)
		if seg_len > 15.0:
			var mid: Vector3 = pts[n / 2]
			pos.append(mid)
			rad.append(rng.randf_range(2.4, 3.0))
			var m := pos.size() - 1
			adj[m] = [l[0], l[1]]
			adj[l[0]].append(m)
			adj[l[1]].append(m)
		else:
			adj[l[0]].append(l[1])
			adj[l[1]].append(l[0])

	# 4. start near a corner of the map, key at the far end, stairs deep in and away from the key
	var start := 0
	for i in pos.size():
		if rad[i] >= 3.2 and pos[i].x + pos[i].z < pos[start].x + pos[start].z:
			start = i
	var dist := _hops(adj, start)
	var key := _farthest(dist, [start])
	var where := {}
	for i in pos.size():
		where[i] = pos[i]
	var door: int = FloorGenerator.pick_door(dist, _hops(adj, key), [start, key], where)

	# 5. walkable mask
	var walk := Image.create(int(size.x * WALK_PPM), int(size.y * WALK_PPM), false, Image.FORMAT_L8)
	for i in pos.size():
		_disc(walk, pos[i], rad[i])
		for k in 4:  # lumpy, never round
			var a := rng.randf_range(0, TAU)
			_disc(walk, pos[i] + Vector3(cos(a), 0, sin(a)) * rad[i] * rng.randf_range(0.3, 0.6), rad[i] * rng.randf_range(0.45, 0.75))
	for pidx in paths.size():
		var pts: Array = paths[pidx]
		for k in pts.size():
			# never narrower than MIN_PATH: the forest edge pokes ~0.45 m in from each side, the hero is 0.9 m wide
			var w: float = maxf(MIN_PATH, widths[pidx] * (0.85 + 0.3 * sin(k * 0.7 + pidx)))
			_disc(walk, pts[k], w)

	var cells: Array = []
	var centers := {}
	var radius := {}
	var dist_cells := {}
	for i in pos.size():
		var c := Vector2i(i, 0)
		cells.append(c)
		centers[c] = pos[i]
		radius[c] = rad[i]
		dist_cells[c] = dist.get(i, 0)
	return {
		"cells": cells, "centers": centers, "radius": radius,
		"start": Vector2i(start, 0), "key": Vector2i(key, 0), "door": Vector2i(door, 0),
		"dist_from_start": dist_cells, "size": size, "walk": walk,
		"paths": paths, "widths": widths,
	}


func _root(parent: Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


## A link must not cut through another clearing.
func _clear_line(pos: Array, rad: Array, i: int, j: int) -> bool:
	for k in pos.size():
		if k == i or k == j:
			continue
		var q := Geometry3D.get_closest_point_to_segment(pos[k], pos[i], pos[j])
		if q.distance_to(pos[k]) < rad[k] + 2.5:
			return false
	return true


func _hops(adj: Dictionary, from: int) -> Dictionary:
	var dist := {from: 0}
	var queue: Array = [from]
	while not queue.is_empty():
		var cur: int = queue.pop_front()
		for n in adj[cur]:
			if not dist.has(n):
				dist[n] = dist[cur] + 1
				queue.append(n)
	return dist


func _farthest(dist: Dictionary, exclude: Array) -> int:
	var best := 0
	var best_d := -1
	for i in dist:
		if i in exclude:
			continue
		if dist[i] > best_d:
			best_d = dist[i]
			best = i
	return best


func _disc(img: Image, center: Vector3, radius: float) -> void:
	var cx := center.x * WALK_PPM
	var cy := center.z * WALK_PPM
	var rp := radius * WALK_PPM
	for y in range(maxi(0, int(cy - rp)), mini(img.get_height(), int(cy + rp) + 1)):
		for x in range(maxi(0, int(cx - rp)), mini(img.get_width(), int(cx + rp) + 1)):
			if Vector2(x - cx, y - cy).length() <= rp:
				img.set_pixel(x, y, Color.WHITE)
