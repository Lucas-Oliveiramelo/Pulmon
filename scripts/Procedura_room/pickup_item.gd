extends Area2D

@export_enum("tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral", "key_amoxicilina")
var item_type: String = "tome_anatomia"

var visual: ColorRect
var base_y: float = 0.0
var time_passed: float = 0.0


func _ready() -> void:
	base_y = position.y
	visual = get_node_or_null("Visual")
	_update_visual_color()
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	# Leve flutuação estilo cartoon
	time_passed += delta * 4.0
	position.y = base_y + sin(time_passed) * 2.5


func _update_visual_color() -> void:
	if not visual:
		return
	match item_type:
		"tome_anatomia":
			visual.color = Color("#b54848") # Livro Vermelho (+10 HP)
		"tome_fisiologia":
			visual.color = Color("#d9c29c") # Livro Creme (+10 Fôlego)
		"tome_farmacologia":
			visual.color = Color("#c99e32") # Livro Dourado (+10 Especial)
		"tome_clinica_geral":
			visual.color = Color("#8a7968") # Livro Sépia (+5 Tudo)
		"key_amoxicilina":
			visual.color = Color("#5bc0be") # Cápsula Azul/Verde (Antibiótico Amoxicilina)


func _on_body_entered(body: Node) -> void:
	if not body.is_in_group("player"):
		return
	
	match item_type:
		"tome_anatomia":
			RunManager.apply_tome("anatomia")
		"tome_fisiologia":
			RunManager.apply_tome("fisiologia")
		"tome_farmacologia":
			RunManager.apply_tome("farmacologia")
		"tome_clinica_geral":
			RunManager.apply_tome("clinica_geral")
		"key_amoxicilina":
			RunManager.add_key_item("amoxicilina")
	
	queue_free()
