
extends Node

# ==============================================================================
# PARÂMETROS DO TÔNICO DE CURA
# ==============================================================================
@export_group("Consumível de Cura (Tônico)")
@export var max_heal_charges: int = 3
@export var heal_amount: float = 25.0

var heal_charges: int = 3
var heal_cooldown_timer: float = 0.0

var player: CharacterBody2D = null
var heal_hud_layer: CanvasLayer = null
var heal_count_label: Label = null
var heal_icon_rect: TextureRect = null


## Vincula o componente ao jogador, recupera cargas persistentes do RunManager e cria a HUD no canto superior direito.
func setup(p_player: CharacterBody2D) -> void:
	player = p_player
	
	if RunManager.current_room_id == 0 and RunManager.player_current_hp <= 0.0:
		heal_charges = max_heal_charges
		RunManager.set_meta("player_heal_charges", heal_charges)
	elif RunManager.has_meta("player_heal_charges"):
		heal_charges = clampi(int(RunManager.get_meta("player_heal_charges")), 0, max_heal_charges)
	else:
		heal_charges = max_heal_charges
		RunManager.set_meta("player_heal_charges", heal_charges)
	
	_create_heal_counter_ui()


## Decrementa o intervalo mínimo entre usos consecutivos do item de cura.
func update_timers(delta: float) -> void:
	if heal_cooldown_timer > 0.0:
		heal_cooldown_timer = max(heal_cooldown_timer - delta, 0.0)


## Verifica entrada de teclado (Q, H, 1), botão LB do controle Xbox ou ação "heal" para acionar a cura.
func check_heal_input() -> bool:
	if heal_cooldown_timer > 0.0 or player.current_state in [player.State.DEAD, player.State.HURT, player.State.KNOCKBACK]:
		return false
	
	var pressed: bool = (
		Input.is_key_pressed(KEY_Q)
		or Input.is_key_pressed(KEY_H)
		or Input.is_key_pressed(KEY_1)
		or Input.is_joy_button_pressed(0, JOY_BUTTON_LEFT_SHOULDER)
	)
	if InputMap.has_action("heal") and Input.is_action_just_pressed("heal"):
		pressed = true
	
	if pressed:
		heal_cooldown_timer = 0.45
		use_heal_consumable()
		return true
	return false


## Consome uma carga do tônico, restaura vida, atualiza a HUD e aciona o flash visual curativo.
func use_heal_consumable() -> bool:
	if heal_charges <= 0 or player.stats.hp >= player.stats.max_hp or player.current_state == player.State.DEAD:
		return false
	
	heal_charges -= 1
	RunManager.set_meta("player_heal_charges", heal_charges)
	
	player.stats.heal(heal_amount)
	player.heal_charges_changed.emit(heal_charges, max_heal_charges)
	_update_heal_counter_ui()
	player.visuals.trigger_heal_flash(0.18)
	return true


## Reabastece o tônico para o máximo de cargas e atualiza a interface (chamado após derrotar bosses).
func refill_healing_charges() -> void:
	heal_charges = max_heal_charges
	RunManager.set_meta("player_heal_charges", heal_charges)
	player.heal_charges_changed.emit(heal_charges, max_heal_charges)
	_update_heal_counter_ui()


## Reseta as cargas salvas no RunManager ao morrer para iniciar a próxima run cheio.
func reset_charges_on_death() -> void:
	RunManager.set_meta("player_heal_charges", max_heal_charges)


## Localiza a textura do frasco curativo nos diretórios do projeto ou gera um ícone procedural de fallback.
func _find_heal_icon_texture() -> Texture2D:
	var candidates := [
		"res://pulmon/assets/tiles/healing_tonic_icon.png",
		"res://pulmon/assets/tiles/healing_tonic_icon.jpg",
		"res://pulmon/assets/tiles/healing_tonic_icon.jpeg",
		"res://assets/tiles/healing_tonic_icon.png",
		"res://assets/tiles/healing_tonic_icon.jpg",
		"res://assets/sprites/healing_tonic_icon.png",
		"res://assets/sprites/healing_tonic_icon.jpg"
	]
	for path in candidates:
		if ResourceLoader.exists(path):
			return load(path)
	
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in range(5, 15):
		for x in range(4, 12):
			img.set_pixel(x, y, Color("#c92a2a"))
	for y in range(2, 5):
		for x in range(6, 10):
			img.set_pixel(x, y, Color("#d9a066"))
	return ImageTexture.create_from_image(img)


## Monta o contador minimalista (ícone com chroma key magenta + contagem) no canto superior direito da tela.
func _create_heal_counter_ui() -> void:
	if is_instance_valid(heal_hud_layer):
		return
	
	heal_hud_layer = CanvasLayer.new()
	heal_hud_layer.name = "HealConsumableHUD"
	heal_hud_layer.layer = 15
	player.add_child(heal_hud_layer)
	
	var root_ctrl := Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heal_hud_layer.add_child(root_ctrl)
	
	var hbox := HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	hbox.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	hbox.offset_left = -56.0
	hbox.offset_top = 8.0
	hbox.offset_right = -10.0
	hbox.offset_bottom = 28.0
	hbox.alignment = BoxContainer.ALIGNMENT_END
	hbox.add_theme_constant_override("separation", 4)
	root_ctrl.add_child(hbox)
	
	heal_icon_rect = TextureRect.new()
	heal_icon_rect.texture = _find_heal_icon_texture()
	heal_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	heal_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	heal_icon_rect.custom_minimum_size = Vector2(18, 18)
	
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float d_mag = distance(c.rgb, vec3(1.0, 0.0, 1.0));
	float is_pink = (c.r > 0.65 && c.b > 0.65 && c.g < 0.45) ? 0.0 : 1.0;
	float alpha_mag = smoothstep(0.18, 0.42, d_mag) * is_pink;
	COLOR = vec4(c.rgb, c.a * alpha_mag);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	heal_icon_rect.material = mat
	hbox.add_child(heal_icon_rect)
	
	heal_count_label = Label.new()
	heal_count_label.add_theme_font_size_override("font_size", 11)
	heal_count_label.add_theme_color_override("font_color", Color("#f4e8d1"))
	heal_count_label.add_theme_color_override("font_outline_color", Color("#14110f"))
	heal_count_label.add_theme_constant_override("outline_size", 2)
	hbox.add_child(heal_count_label)
	
	_update_heal_counter_ui()


## Atualiza o texto numérico e a opacidade do ícone do contador conforme as cargas disponíveis.
func _update_heal_counter_ui() -> void:
	if is_instance_valid(heal_count_label):
		heal_count_label.text = "%d/%d" % [heal_charges, max_heal_charges]
		heal_count_label.modulate = Color("#8f8479") if heal_charges <= 0 else Color.WHITE
	if is_instance_valid(heal_icon_rect):
		heal_icon_rect.modulate = Color(0.45, 0.45, 0.45, 0.8) if heal_charges <= 0 else Color.WHITE
