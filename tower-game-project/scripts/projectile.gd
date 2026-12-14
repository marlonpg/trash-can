extends Area3D
## Simple thrown projectile (e.g. the howler monkey's fruit). Hurts the player, breaks on walls.

const FX := preload("res://scripts/fx.gd")

var velocity := Vector3.ZERO
var damage := 5.0
## Level of the monster that threw it (stronger monsters pierce more defense).
var level := 1
var life := 2.5


func _ready() -> void:
	collision_layer = 0
	collision_mask = FX.LAYER_WORLD | FX.LAYER_PLAYER
	var shape := CollisionShape3D.new()
	var s := SphereShape3D.new()
	s.radius = 0.25
	shape.shape = s
	add_child(shape)
	add_child(FX.mesh_instance(FX.sphere(0.22), FX.mat(Color(0.6, 0.35, 0.1))))
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	position += velocity * delta
	life -= delta
	if life <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		body.take_damage(damage, null, level)
	queue_free()
