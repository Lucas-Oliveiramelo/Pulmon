class_name RoomVisualsFactory
extends RefCounted

const FILM_SHADER := preload("res://assets/shaders/vintage_film.gdshader")

var tex_ground: Texture2D
var tex_plat_mid: Texture2D
var tex_plat_small: Texture2D
var tex_pillar: Texture2D
var tex_door_normal: Texture2D
var tex_door_branch: Texture2D
var tex_background: Texture2D
var magenta_key_mat: ShaderMaterial


func _init() -> void:
	_load_textures()
	_create_magenta_key_material()


func _load_textures() -> void:
	tex_ground = _find_texture("lung_ground")
	tex_plat_mid = _find_texture("lung_platform_mid")
	tex_plat_small = _find_texture("lung_platform_small")
	tex_pillar = _find_texture("lung_pillar")
	tex_door_normal = _find_texture("lung_door_normal")
	tex_door_branch = _find_texture("lung_door_branch")
	tex_background = _find_texture("lung_background")


func _find_texture(base_name: String) -> Texture2D:
	var folders := ["res://pulmon/assets/tiles/", "res://assets/tiles/", "res://assets/sprites/"]
	var exts := [".png", ".jpg", ".jpeg"]
	for folder in folders:
		for ext in exts:
			var path: String = folder + base_name + ext
			if ResourceLoader.exists(path):
				return load(path)
	return null


# Cria o material de chroma-key magenta compartilhado por todos os sprites da sala.
func _create_magenta_key_material() -> void:
	var shader := Shader.new()
	shader.code = """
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
	magenta_key_mat = ShaderMaterial.new()
	magenta_key_mat.shader = shader


func create_parallax_background(viewport_height: float) -> ParallaxBackground:
	if not tex_background:
		return null
	
	var tex_size: Vector2 = tex_background.get_size()
	if tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return null
	
	var view_h: float = viewport_height if viewport_height > 0.0 else 270.0
	var scale_factor: float = view_h / tex_size.y
	var single_w: float = tex_size.x * scale_factor
	
	var parallax_bg := ParallaxBackground.new()
	parallax_bg.name = "RoomBackgroundLayer"
	parallax_bg.layer = -20
	
	var parallax_layer := ParallaxLayer.new()
	parallax_layer.motion_scale = Vector2(0.18, 0.0)
	parallax_layer.motion_mirroring = Vector2(single_w * 2.0, 0.0)
	parallax_bg.add_child(parallax_layer)
	
	var back_fill := ColorRect.new()
	back_fill.color = Color("#16120f")
	back_fill.size = Vector2(2400.0, 1200.0)
	back_fill.position = Vector2(-200.0, -200.0)
	parallax_layer.add_child(back_fill)
	
	for ix in range(2):
		var spr := Sprite2D.new()
		spr.texture = tex_background
		spr.centered = false
		spr.flip_h = (ix == 1)
		spr.position = Vector2(ix * single_w, 0.0)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		spr.scale = Vector2(scale_factor, scale_factor)
		spr.modulate = Color(0.62, 0.57, 0.52, 1.0)
		parallax_layer.add_child(spr)
	
	return parallax_bg


func stylize_door(door: Node2D, is_branch_style: bool) -> void:
	for child in door.get_children():
		if child is ColorRect:
			child.visible = false
		elif child is Label:
			child.z_index = 5
			child.position.y = -50.0
			child.add_theme_color_override("font_color", Color("#e6d2b5"))
			child.add_theme_color_override("font_outline_color", Color("#14110f"))
			child.add_theme_constant_override("outline_size", 3)
	
	var use_tex: Texture2D = tex_door_branch if (is_branch_style and tex_door_branch) else tex_door_normal
	if not use_tex:
		return
	
	var spr := Sprite2D.new()
	spr.name = "OrganicDoorSprite"
	spr.texture = use_tex
	spr.material = magenta_key_mat
	spr.z_index = -1
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	
	var t_size: Vector2 = use_tex.get_size()
	spr.scale = Vector2(46.0 / t_size.x, 62.0 / t_size.y)
	spr.position = Vector2(0.0, -22.0)
	door.add_child(spr)


func create_room_header(zone: int, room_type: String) -> Label:
	var banner := Label.new()
	banner.text = "ZONA %d  —  %s" % [zone, _get_friendly_room_name(room_type)]
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 16)
	banner.add_theme_color_override("font_color", Color("#eadbc0"))
	banner.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	banner.add_theme_constant_override("outline_size", 4)
	banner.scale = Vector2(0.5, 0.5)
	banner.size = Vector2(480.0, 24.0)
	banner.position = Vector2(120.0, 8.0)
	return banner


func create_vintage_film_overlay() -> CanvasLayer:
	var film_layer := CanvasLayer.new()
	film_layer.layer = 50
	
	var film_rect := ColorRect.new()
	film_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	film_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var mat := ShaderMaterial.new()
	mat.shader = FILM_SHADER
	film_rect.material = mat
	film_layer.add_child(film_rect)
	return film_layer


func _get_friendly_room_name(room_type: String) -> String:
	match room_type.to_upper():
		"START": return "ENTRADA DOS BRÔNQUIOS"
		"KEY_ITEM": return "SALA DO ANTIBIÓTICO"
		"TOME": return "ARQUIVO MÉDICO"
		"GATE": return "BARREIRA DE MUCO"
		"BRANCH_RETURN": return "ATALHO CLÍNICO"
		"BOSS": return "FOCO DA INFECÇÃO"
		"PHARMACY", "SHOP": return "FARMÁCIA DE PLANTÃO"
		_: return "CORREDOR BRONQUIAL"
