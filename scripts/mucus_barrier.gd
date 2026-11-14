extends StaticBody2D

var visual: ColorRect
var banner_panel: PanelContainer
var hide_timer: float = 0.0


func _ready() -> void:
	visual = get_node_or_null("Visual")
	
	set_collision_layer_value(2, true)
	set_collision_layer_value(3, true)
	
	_create_vintage_banner()
	
	add_to_group("key_obstacle") # Impede que o Player escale este obstáculo
	visual = get_node_or_null("Visual")
	
	set_collision_layer_value(2, true)
	set_collision_layer_value(3, true)
	
	_create_vintage_banner()


func _process(delta: float) -> void:
	if hide_timer > 0.0:
		hide_timer -= delta
		if hide_timer <= 0.0 and banner_panel:
			banner_panel.visible = false


func _create_vintage_banner() -> void:
	# Cria uma plaquinha estilo cartaz anos 1930 acima da barreira
	banner_panel = PanelContainer.new()
	banner_panel.z_index = 20 # Garante que fique na frente de tudo
	
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1f1a17ee") # Fundo escuro sépia
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color("#d9c29c") # Moldura creme
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	banner_panel.add_theme_stylebox_override("panel", style)
	
	var message_label := Label.new()
	message_label.text = "REQUER: AMOXICILINA"
	message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	
	# Truque de nitidez: Fonte tamanho 16 reduzida na escala 0.5 sem outline borrado
	message_label.add_theme_font_size_override("font_size", 16)
	message_label.add_theme_color_override("font_color", Color("#fff3b0"))
	
	banner_panel.add_child(message_label)
	banner_panel.scale = Vector2(0.5, 0.5)
	banner_panel.position = Vector2(-52, -84)
	banner_panel.visible = false
	
	add_child(banner_panel)


func take_damage(_amount: float, _dir: int = 1) -> void:
	if RunManager.has_key_item("amoxicilina"):
		dissolve_mucus()
	else:
		if banner_panel:
			banner_panel.visible = true
			hide_timer = 2.0
		
		if visual:
			visual.color = Color("#a3b18a")
			await get_tree().create_timer(0.1).timeout
			if is_inside_tree() and visual:
				visual.color = Color("#588157")


func dissolve_mucus() -> void:
	queue_free()
