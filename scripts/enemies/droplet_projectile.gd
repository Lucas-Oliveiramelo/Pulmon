extends Area2D

@export var speed: float = 185.0
@export var damage: float = 10.0
var direction: Vector2 = Vector2.LEFT
var lifetime: float = 4.0
var pulse_clock: float = 0.0
var base_scale: Vector2 = Vector2.ONE


func _ready() -> void:
	collision_layer = 0
	collision_mask = 0
	set_collision_mask_value(1, true)
	set_collision_mask_value(2, true)
	
	if not body_entered.is_connected(_on_body_entered):
		body_entered.connect(_on_body_entered)
	
	_setup_rubber_hose_visual()


func _setup_rubber_hose_visual() -> void:
	# Oculta qualquer ColorRect ou Polygon2D provisório da cena
	for child in get_children():
		if child is ColorRect or child is Polygon2D:
			child.visible = false
	
	var tex: Texture2D = null
	for path in [
		"res://pulmon/assets/tiles/droplet_projectile.png",
		"res://pulmon/assets/tiles/droplet_projectile.jpg",
		"res://assets/sprites/droplet_projectile.png",
		"res://assets/sprites/droplet_projectile.jpg",
		"res://assets/tiles/droplet_projectile.png",
		"res://assets/tiles/droplet_projectile.jpg"
	]:
		if ResourceLoader.exists(path):
			tex = load(path)
			break
	
	if not tex:
		return
	
	var spr := Sprite2D.new()
	spr.name = "DropletSprite"
	spr.texture = tex
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	
	# Remove o fundo magenta (#FF00FF) e limpa eventuais bordas rosadas
	var sh := Shader.new()
	sh.code = """
shader_type canvas_item;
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
	COLOR = vec4(clean_rgb, c.a * alpha_mag);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	spr.material = mat
	
	var t_size: Vector2 = tex.get_size()
	if t_size.x > 0.0 and t_size.y > 0.0:
		# Escala proporcional ao Boss e ao Médico (~16x16 pixels)
		var target_size: float = 16.0
		base_scale = Vector2(target_size / t_size.x, target_size / t_size.y)
		spr.scale = base_scale
	
	add_child(spr)


func _physics_process(delta: float) -> void:
	position += direction.normalized() * speed * delta
	
	# Orienta a gota para apontar sempre na direção do movimento
	if direction.length_squared() > 0.001:
		rotation = direction.angle()
	
	# Efeito elástico sutil (rubber hose) enquanto voa
	pulse_clock += delta * 18.0
	var spr := get_node_or_null("DropletSprite") as Sprite2D
	if spr:
		var stretch: float = sin(pulse_clock) * 0.12
		spr.scale = Vector2(base_scale.x * (1.0 + stretch), base_scale.y * (1.0 - stretch))
	
	lifetime -= delta
	if lifetime <= 0.0:
		queue_free()


func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player") and body.has_method("take_damage"):
		var push_dir: int = 1 if direction.x >= 0.0 else -1
		body.take_damage(damage, push_dir)
		queue_free()
	elif not body.is_in_group("enemies"):
		queue_free()
