
extends Area2D

var direction: Vector2 = Vector2.RIGHT
var speed: float = 190.0
var damage: float = 8.0
var lifetime: float = 2.5


func _ready() -> void:
	body_entered.connect(_on_body_entered)


func _physics_process(delta: float) -> void:
	position += direction * speed * delta
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player") and body.has_method("take_damage"):
		var hit_dir: int = 1 if direction.x >= 0 else -1
		body.take_damage(damage, hit_dir)
		queue_free()
	elif not body.is_in_group("enemies"):
		# Bateu no chão ou parede
		queue_free()
