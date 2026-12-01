extends StaticBody2D

@export var required_item: String = "key_amoxicilina"
@export var barrier_size: Vector2 = Vector2(28.0, 96.0)

var is_dissolving: bool = false
var barrier_sprite: Sprite2D = null
var prompt_label: Label = null
var interact_area: Area2D = null
var pulse_time: float = 0.0


func _ready() -> void:
	set_collision_layer_value(1, false)
	set_collision_layer_value(2, true)
	
	_ensure_collision()
	_setup_visual()
	_setup_interaction_zone()


func _process(delta: float) -> void:
	if is_dissolving or not barrier_sprite:
		return
	pulse_time += delta * 2.8
	# Pulsação viscosa sutil estilo animação 1930
	var base_scale: Vector2 = barrier_sprite.get_meta("base_scale", Vector2.ONE)
	var wobble_x: float = 1.0 + sin(pulse_time) * 0.035
	var wobble_y: float = 1.0 + cos(pulse_time * 0.8) * 0.02
	barrier_sprite.scale = Vector2(base_scale.x * wobble_x, base_scale.y * wobble_y)


func _ensure_collision() -> void:
	var has_shape := false
	for child in get_children():
		if child is CollisionShape2D:
			has_shape = true
			break
	if not has_shape:
		var col := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = barrier_size
		col.shape = rect
		add_child(col)


func _setup_visual() -> void:
	# Oculta placeholders antigos (ColorRect)
	for child in get_children():
		if child is ColorRect:
			child.visible = false
	
	var tex: Texture2D = null
	for path in [
		"res://pulmon/assets/tiles/mucus_barrier.png",
		"res://pulmon/assets/tiles/mucus_barrier.jpg",
		"res://assets/tiles/mucus_barrier.png",
		"res://assets/tiles/mucus_barrier.jpg",
		"res://assets/sprites/mucus_barrier.png",
		"res://assets/sprites/mucus_barrier.jpg"
	]:
		if ResourceLoader.exists(path):
			tex = load(path)
			break
	
	if tex:
		barrier_sprite = Sprite2D.new()
		barrier_sprite.name = "MucusSprite"
		barrier_sprite.texture = tex
		barrier_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		
		var sh := Shader.new()
		sh.code = """
shader_type canvas_item;
uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	float d_mag = distance(c.rgb, vec3(1.0, 0.0, 1.0));
	float is_pink = (c.r > 0.65 && c.b > 0.65 && c.g < 0.45) ? 0.0 : 1.0;
	float alpha_mag = smoothstep(0.18, 0.42, d_mag) * is_pink;
	
	vec3 clean_rgb = c.rgb;
	if (clean_rgb.r > clean_rgb.g && clean_rgb.b > clean_rgb.g) {
		float rb_avg = (clean_rgb.r + clean_rgb.b) * 0.5;
		if (rb_avg - clean_rgb.g > 0.12) {
			clean_rgb.r = mix(clean_rgb.r, clean_rgb.g, 0.5);
			clean_rgb.b = mix(clean_rgb.b, clean_rgb.g, 0.5);
		}
	}
	
	// Efeito de dissolução de cima para baixo ao aplicar Amoxicilina
	float wipe = smoothstep(dissolve_amount - 0.15, dissolve_amount + 0.05, UV.y + sin(UV.x * 18.0) * 0.06);
	COLOR = vec4(clean_rgb, c.a * alpha_mag * wipe);
}
"""
		var mat := ShaderMaterial.new()
		mat.shader = sh
		barrier_sprite.material = mat
		
		var t_size: Vector2 = tex.get_size()
		var sc := Vector2((barrier_size.x + 14.0) / t_size.x, (barrier_size.y + 8.0) / t_size.y)
		barrier_sprite.scale = sc
		barrier_sprite.set_meta("base_scale", sc)
		add_child(barrier_sprite)


func _setup_interaction_zone() -> void:
	interact_area = Area2D.new()
	interact_area.set_collision_layer_value(1, false)
	interact_area.set_collision_mask_value(1, true)
	
	var col := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(barrier_size.x + 44.0, barrier_size.y + 12.0)
	col.shape = rect
	interact_area.add_child(col)
	add_child(interact_area)
	
	prompt_label = Label.new()
	prompt_label.visible = false
	prompt_label.position = Vector2(-65, -barrier_size.y * 0.5 - 24.0)
	prompt_label.scale = Vector2(0.5, 0.5)
	prompt_label.add_theme_font_size_override("font_size", 14)
	prompt_label.add_theme_color_override("font_color", Color("#e6d2b5"))
	prompt_label.add_theme_color_override("font_outline_color", Color("#14110f"))
	prompt_label.add_theme_constant_override("outline_size", 3)
	add_child(prompt_label)
	
	interact_area.body_entered.connect(_on_body_entered)
	interact_area.body_exited.connect(_on_body_exited)


func _has_required_item() -> bool:
	if RunManager.get("collected_items") is Array and required_item in RunManager.collected_items:
		return true
	if RunManager.get("key_items") is Array and required_item in RunManager.key_items:
		return true
	if RunManager.has_method("has_item") and RunManager.has_item(required_item):
		return true
	return false


func _on_body_entered(body: Node) -> void:
	if is_dissolving or not body.is_in_group("player"):
		return
	
	if _has_required_item():
		prompt_label.text = "[E] DISSOLVER COM AMOXICILINA"
		prompt_label.visible = true
	else:
		prompt_label.text = "BLOQUEADO: REQUER AMOXICILINA"
		prompt_label.visible = true


func _on_body_exited(body: Node) -> void:
	if body.is_in_group("player") and prompt_label:
		prompt_label.visible = false


func _unhandled_input(event: InputEvent) -> void:
	if is_dissolving or not prompt_label or not prompt_label.visible:
		return
	if event.is_action_pressed("interact") or (event is InputEventKey and event.pressed and event.keycode == KEY_E):
		if _has_required_item():
			dissolve_mucus()


func dissolve_mucus() -> void:
	if is_dissolving:
		return
	is_dissolving = true
	if prompt_label:
		prompt_label.visible = false
	
	# Desativa colisão imediatamente para liberar a passagem
	for child in get_children():
		if child is CollisionShape2D:
			child.set_deferred("disabled", true)
	
	if barrier_sprite and barrier_sprite.material is ShaderMaterial:
		var tw := create_tween()
		tw.tween_method(func(val: float) -> void:
			barrier_sprite.material.set_shader_parameter("dissolve_amount", val)
		, 0.0, 1.15, 0.85)
		tw.tween_callback(queue_free)
	else:
		queue_free()
