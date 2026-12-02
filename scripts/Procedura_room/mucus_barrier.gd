extends StaticBody2D

@export var required_item: String = "amoxicilina"
@export var barrier_size: Vector2 = Vector2(28.0, 96.0)

var is_dissolving: bool = false
var barrier_sprite: Sprite2D = null
var fallback_rect: ColorRect = null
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
	var base_scale: Vector2 = barrier_sprite.get_meta("base_scale", barrier_sprite.scale)
	if absf(barrier_sprite.scale.y - base_scale.y) > 0.15:
		base_scale.y = barrier_sprite.scale.y
		barrier_sprite.set_meta("base_scale", base_scale)
	
	var wobble_x: float = 1.0 + sin(pulse_time) * 0.025
	barrier_sprite.scale = Vector2(base_scale.x * wobble_x, base_scale.y)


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
	var tex: Texture2D = null
	for path in [
		"res://pulmon/assets/tiles/mucus_barrier.png",
		"res://pulmon/assets/tiles/mucus_barrier.jpg",
		"res://pulmon/assets/tiles/mucus_barrier.jpeg",
		"res://assets/tiles/mucus_barrier.png",
		"res://assets/tiles/mucus_barrier.jpg",
		"res://assets/tiles/mucus_barrier.jpeg",
		"res://assets/sprites/mucus_barrier.png",
		"res://assets/sprites/mucus_barrier.jpg",
		"res://assets/sprites/mucus_barrier.jpeg"
	]:
		if ResourceLoader.exists(path):
			tex = load(path)
			break
	
	if tex:
		# Só oculta placeholders antigos se a textura realmente foi encontrada
		for child in get_children():
			if child is ColorRect:
				child.visible = false
		
		barrier_sprite = Sprite2D.new()
		barrier_sprite.name = "MucusSprite"
		barrier_sprite.texture = tex
		barrier_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		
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
	else:
		# Fallback visível caso a textura ainda não esteja na pasta
		for child in get_children():
			if child is ColorRect:
				fallback_rect = child
				fallback_rect.visible = true
				break
		if not fallback_rect:
			fallback_rect = ColorRect.new()
			fallback_rect.name = "MucusFallback"
			fallback_rect.size = barrier_size
			fallback_rect.position = -barrier_size * 0.5
			fallback_rect.color = Color("#6a7d3a")
			add_child(fallback_rect)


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
	var aliases := [required_item, "amoxicilina", "key_amoxicilina"]
	for item_name in aliases:
		if RunManager.get("collected_items") is Array and item_name in RunManager.collected_items:
			return true
		if RunManager.get("key_items") is Array and item_name in RunManager.key_items:
			return true
		if RunManager.has_method("has_item") and RunManager.has_item(item_name):
			return true
		if RunManager.has_method("has_key_item") and RunManager.has_key_item(item_name):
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
