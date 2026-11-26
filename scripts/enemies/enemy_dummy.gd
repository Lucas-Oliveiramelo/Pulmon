extends StaticBody2D

@export var hp: float = 60.0
@onready var color_rect: ColorRect = $ColorRect


func take_damage(amount: float, _attacker_dir: int = 1) -> void:
	hp -= amount
	print("EnemyDummy recebeu ", amount, " de dano! HP restante: ", hp)
	
	# Pisca em branco ao levar dano (hit flash)
	if color_rect:
		color_rect.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and color_rect:
			color_rect.color = Color("#a83232")
	
	if hp <= 0.0:
		print("EnemyDummy derrotado!")
		queue_free()
