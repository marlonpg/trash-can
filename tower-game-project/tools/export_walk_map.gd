## Writes the camp's colliders, seen from above, for the Java server to check movement:
##   godot --headless --path . -s res://tools/export_walk_map.gd
## Output: server/src/main/resources/maps/camp.json. Re-run it whenever camp.gd changes.
## Format: {"bound_radius", "spawn": [x, z], "circles": [[x, z, r]], "boxes": [[x, z, hx, hz, ax, az, bx, bz]]}
## (a box: centre, half sizes along its own two ground axes a and b, and those unit axes).
extends SceneTree

const Camp := preload("res://scripts/camp.gd")
const FX := preload("res://scripts/fx.gd")
const OUT := "res://server/src/main/resources/maps/camp.json"
## The hero's capsule spans this height; a sphere counts with its widest slice inside it.
const HERO_BOTTOM := 0.0
const HERO_TOP := 1.8


var _root: Node3D


func _initialize() -> void:
	_root = Node3D.new()
	get_root().add_child(_root)
	var rng := RandomNumberGenerator.new()
	rng.seed = Camp.SEED
	Camp.build(_root, rng)


func _process(_delta: float) -> bool:  # first frame: everything is in the tree now
	var root := _root
	var data := walk_map(root, Camp.RADIUS + 1.0, Vector2(Camp.SPAWN.x, Camp.SPAWN.z))
	var f := FileAccess.open(OUT, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "", false))
	f.close()
	print("walk map: %d circles, %d boxes -> %s" % [data["circles"].size(), data["boxes"].size(), OUT])
	return true  # quit


static func walk_map(root: Node, bound: float, spawn: Vector2) -> Dictionary:
	var circles: Array = []
	var boxes: Array = []
	for body in root.find_children("*", "StaticBody3D", true, false):
		if not (body.collision_layer & FX.LAYER_WORLD):
			continue
		for cs in body.find_children("*", "CollisionShape3D", true, false):
			if cs.disabled or cs.shape == null:
				continue
			var t: Transform3D = cs.global_transform
			var c := t.origin
			var s: Shape3D = cs.shape
			if s is SphereShape3D:
				var r: float = s.radius * t.basis.get_scale().x
				var d := absf(c.y - clampf(c.y, HERO_BOTTOM, HERO_TOP))
				if d < r:
					circles.append([_r(c.x), _r(c.z), _r(sqrt(r * r - d * d))])
			elif s is CylinderShape3D or s is CapsuleShape3D:
				circles.append([_r(c.x), _r(c.z), _r(s.radius * t.basis.get_scale().x)])
			elif s is BoxShape3D:
				var a := Vector2(t.basis.x.x, t.basis.x.z)
				var b := Vector2(t.basis.z.x, t.basis.z.z)
				var half: Vector3 = s.size * 0.5
				boxes.append([_r(c.x), _r(c.z), _r(half.x * a.length()), _r(half.z * b.length()),
					_r(a.normalized().x), _r(a.normalized().y), _r(b.normalized().x), _r(b.normalized().y)])
			else:
				push_warning("walk map: shape %s not exported" % s.get_class())
	return {"bound_radius": bound, "spawn": [spawn.x, spawn.y], "circles": circles, "boxes": boxes}


static func _r(v: float) -> float:
	return snappedf(v, 0.001)
