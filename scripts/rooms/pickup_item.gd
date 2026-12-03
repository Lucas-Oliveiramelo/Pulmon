extends Area2D

@export_enum("tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral", "key_amoxicilina")
var item_type: String = "tome_anatomia"

var visual: ColorRect = null
var anim_sprite: AnimatedSprite2D = null
var base_y: float = 0.0
var time_passed: float = 0.0


func _ready() -> void:
	base_y = position.y
	collision_layer = 0
	collision_mask = 0
	set_collision_mask_value(1, true)
	
	_ensure_collision()
	_setup_visual()
	
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	time_passed += delta * 4.0
	position.y = base_y + sin(time_passed) * 2.5


func _ensure_collision() -> void:
	for child in get_children():
		if child is CollisionShape2D:
			return
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(20.0, 20.0)
	col.shape = rect
	add_child(col)


func _setup_visual() -> void:
	# Procura o AnimatedSprite2D adicionado na cena pickup_item.tscn
	for child in get_children():
		if child is AnimatedSprite2D:
			anim_sprite = child
			break
	
	visual = get_node_or_null("Visual")
	
	if anim_sprite:
		# Oculta o quadrado colorido (placeholder) se ele existir na cena
		if visual:
			visual.visible = false
		anim_sprite.visible = true
		_play_item_animation()
	else:
		# Fallback para o quadrado apenas se não houver AnimatedSprite2D
		if not visual:
			visual = ColorRect.new()
			visual.name = "Visual"
			visual.size = Vector2(14.0, 14.0)
			visual.position = Vector2(-7.0, -7.0)
			add_child(visual)
		visual.visible = true
		_update_visual_color()
	
	if item_type == "key_amoxicilina" and not get_node_or_null("ItemLabel"):
		var lbl := Label.new()
		lbl.name = "ItemLabel"
		lbl.text = "AMOXICILINA"
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.scale = Vector2(0.5, 0.5)
		lbl.position = Vector2(-28.0, -24.0)
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color("#5bc0be"))
		lbl.add_theme_color_override("font_outline_color", Color("#14110f"))
		lbl.add_theme_constant_override("outline_size", 3)
		add_child(lbl)


func _play_item_animation() -> void:
	if not anim_sprite or not anim_sprite.sprite_frames:
		return
	
	var sf := anim_sprite.sprite_frames
	var candidates: Array[String] = []
	
	if item_type == "key_amoxicilina":
		candidates = ["key_amoxicilina", "amoxicilina", "capsule", "capsula", "default"]
	else:
		candidates = [item_type, "tome", "tomo", "book", "livro", "default"]
	
	for anim_name in candidates:
		if sf.has_animation(anim_name):
			anim_sprite.play(anim_name)
			return
	
	# Se nenhuma das opções acima existir, toca a primeira animação disponível
	var all_anims := sf.get_animation_names()
	if all_anims.size() > 0:
		anim_sprite.play(all_anims[0])


func _update_visual_color() -> void:
	if not visual:
		return
	match item_type:
		"tome_anatomia":
			visual.color = Color("#b54848")
		"tome_fisiologia":
			visual.color = Color("#d9c29c")
		"tome_farmacologia":
			visual.color = Color("#c99e32")
		"tome_clinica_geral":
			visual.color = Color("#8a7968")
		"key_amoxicilina":
			visual.color = Color("#5bc0be")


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
