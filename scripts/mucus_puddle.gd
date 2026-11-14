extends Area2D

@export var lifetime: float = 6.0
@export var slow_multiplier: float = 0.45 # Reduz velocidade do médico para 45%

var affected_player: CharacterBody2D = null
var original_speed: float = 140.0


func _ready() -> void:
	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)


func _process(delta: float) -> void:
	lifetime -= delta
	if lifetime <= 0.0:
		_restore_player_speed()
		queue_free()


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player") and "move_speed" in body:
		affected_player = body
		original_speed = body.move_speed
		body.move_speed = original_speed * slow_multiplier


func _on_body_exited(body: Node) -> void:
	if body == affected_player:
		_restore_player_speed()


func _restore_player_speed() -> void:
	if affected_player and is_instance_valid(affected_player):
		affected_player.move_speed = original_speed
		affected_player = null
