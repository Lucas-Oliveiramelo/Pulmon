extends Node2D

# ==============================================================================
# CENAS, SHADERS E AJUSTES PELO INSPECTOR
# ==============================================================================
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")
const FILM_SHADER_PATH := "res://assets/shaders/vintage_film.gdshader"

@export_group("Texturas da Farmácia")
@export var background_texture: Texture2D = null
@export var spritesheet_texture: Texture2D = null
@export var furniture_texture: Texture2D = null

@export_group("Ajuste Fino da Farmácia")
## Altura da boticária em relação à tela (0.28 deixa ela mais destacada atrás do balcão).
@export_range(0.18, 0.45, 0.01) var pharmacist_height_ratio: float = 0.28
## Centro horizontal da boticária (0.561 = centro exato do nicho; 0.500 = centro da tela).
@export_range(0.40, 0.65, 0.005) var alcove_center_x_ratio: float = 0.561
## Deslocamento vertical da boticária em pixels (negativo sobe, positivo desce).
@export_range(-40.0, 40.0, 1.0) var pharmacist_offset_y: float = -20.0
## Altura do chão físico em relação ao fundo (aumentar desce o chão até encostar nos pés do Médico).
@export_range(0.88, 0.97, 0.005) var floor_y_ratio: float = 0.98
## Altura do balcão em relação à altura da boticária (0.48 a 0.54 sobe o tampo até as mãos dela).
@export_range(0.25, 0.75, 0.01) var counter_height_ratio: float = 0.52
# ==============================================================================
# VARIÁVEIS DE CONTROLE DA SALA E INTERFACE
# ==============================================================================
var room_width: float = 480.0
var room_height: float = 270.0
var ground_y: float = 243.0
var bg_rect: Rect2 = Rect2(0, 0, 480, 270)

var player: CharacterBody2D = null
var hud_layer: CanvasLayer = null
var shop_panel: PanelContainer = null
var prompt_panel: PanelContainer = null
var capsules_label: Label = null
var feedback_label: Label = null
var first_shop_button: Button = null

var pharmacist_sprite: Sprite2D = null
var pharmacist_frames: Array[AtlasTexture] = []
var pharmacist_anim_timer: float = 0.0
var pharmacist_state: String = "idle"

var tex_spritesheet: Texture2D = null
var tex_background: Texture2D = null
var tex_furniture: Texture2D = null
var tex_door_normal: Texture2D = null
var magenta_key_mat: ShaderMaterial = null

var icon_tome: Texture2D = null
var icon_capsule: Texture2D = null
var icon_potion: Texture2D = null

var player_in_range: bool = false
var shop_open: bool = false


func _ready() -> void:
	position = Vector2.ZERO
	scale = Vector2.ONE
	
	var vp_size: Vector2 = get_viewport().get_visible_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = Vector2(480.0, 270.0)
	room_width = vp_size.x
	room_height = vp_size.y
	ground_y = room_height * floor_y_ratio
	bg_rect = Rect2(Vector2.ZERO, Vector2(room_width, room_height))
	
	_load_assets_and_shaders()
	_build_pharmacy_environment()
	_spawn_pharmacist_npc()
	_spawn_exit_door()
	_ensure_player_and_hud()
	_setup_fixed_pharmacy_camera()
	_create_room_header_ui()
	_create_shop_ui()
	_create_vintage_film_overlay()


func _process(delta: float) -> void:
	if pharmacist_anim_timer > 0.0:
		pharmacist_anim_timer -= delta
		if pharmacist_anim_timer <= 0.0:
			if shop_open:
				_set_pharmacist_state("offer")
			else:
				_set_pharmacist_state("idle")


func _physics_process(_delta: float) -> void:
	if is_instance_valid(player):
		player.global_position.x = clampf(player.global_position.x, 18.0, room_width - 18.0)


func _unhandled_input(event: InputEvent) -> void:
	var is_interact := false
	var is_cancel := false
	
	if event is InputEventKey and event.pressed and not event.echo:
		is_interact = event.keycode in [KEY_E, KEY_W, KEY_UP, KEY_ENTER]
		is_cancel = event.keycode == KEY_ESCAPE
	elif event is InputEventJoypadButton and event.pressed:
		is_interact = event.button_index in [JOY_BUTTON_Y, JOY_BUTTON_A]
		is_cancel = event.button_index == JOY_BUTTON_B
	
	if not shop_open and player_in_range and is_interact:
		_set_shop_open(true)
		get_viewport().set_input_as_handled()
	elif shop_open and is_cancel:
		_set_shop_open(false)
		get_viewport().set_input_as_handled()


# ==============================================================================
# CARREGAMENTO DE TEXTURAS E CHROMA KEY MAGENTA
# ==============================================================================
func _find_asset_tex(base_name: String) -> Texture2D:
	var folders := [
		"res://pulmon/assets/tiles/",
		"res://pulmon/assets/sprites/",
		"res://pulmon/assets/backgrounds/",
		"res://assets/tiles/",
		"res://assets/sprites/",
		"res://assets/backgrounds/",
		"res://assets/",
		"res://"
	]
	var exts := [".png", ".jpg", ".jpeg", ".webp"]
	for folder in folders:
		for ext in exts:
			var p: String = folder + base_name + ext
			if ResourceLoader.exists(p):
				return load(p)
	return null


func _load_assets_and_shaders() -> void:
	tex_spritesheet = spritesheet_texture if spritesheet_texture else _find_asset_tex("pharmacy_and_items_spritesheets")
	tex_background = background_texture if background_texture else _find_asset_tex("pharmacy_background")
	tex_furniture = furniture_texture if furniture_texture else _find_asset_tex("pharmacy_furniture")
	tex_door_normal = _find_asset_tex("lung_door_normal")
	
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
	magenta_key_mat = ShaderMaterial.new()
	magenta_key_mat.shader = sh
	
	if tex_spritesheet:
		_slice_pharmacist_frames()
		icon_tome = _extract_clean_ui_icon(Rect2(0.015, 0.415, 0.150, 0.160), 20)
		icon_capsule = _extract_clean_ui_icon(Rect2(0.025, 0.620, 0.135, 0.155), 18)
		icon_potion = _extract_clean_ui_icon(Rect2(0.020, 0.805, 0.135, 0.185), 20)


func _slice_pharmacist_frames() -> void:
	pharmacist_frames.clear()
	var sz: Vector2 = tex_spritesheet.get_size()
	
	var x_ranges := [
		Vector2(0.002, 0.244),
		Vector2(0.253, 0.495),
		Vector2(0.503, 0.745),
		Vector2(0.753, 0.996)
	]
	var y_top: float = 0.055
	var y_bot: float = 0.308
	
	for xr in x_ranges:
		var atlas := AtlasTexture.new()
		atlas.atlas = tex_spritesheet
		atlas.region = Rect2(
			xr.x * sz.x,
			y_top * sz.y,
			(xr.y - xr.x) * sz.x,
			(y_bot - y_top) * sz.y
		)
		pharmacist_frames.append(atlas)


func _extract_clean_ui_icon(norm_rect: Rect2, target_px: int) -> Texture2D:
	var src_img: Image = tex_spritesheet.get_image()
	if not src_img:
		return null
	
	var w: int = src_img.get_width()
	var h: int = src_img.get_height()
	var region := Rect2i(
		int(norm_rect.position.x * w),
		int(norm_rect.position.y * h),
		int(norm_rect.size.x * w),
		int(norm_rect.size.y * h)
	)
	
	var sub: Image = src_img.get_region(region)
	sub.convert(Image.FORMAT_RGBA8)
	
	var aspect: float = float(sub.get_width()) / maxf(float(sub.get_height()), 1.0)
	var out_w: int = target_px if aspect >= 1.0 else maxi(int(round(target_px * aspect)), 8)
	var out_h: int = target_px if aspect < 1.0 else maxi(int(round(target_px / aspect)), 8)
	sub.resize(out_w, out_h, Image.INTERPOLATE_LANCZOS)
	
	for py in range(sub.get_height()):
		for px in range(sub.get_width()):
			var c: Color = sub.get_pixel(px, py)
			var is_magenta: bool = (c.r > 0.62 and c.b > 0.62 and c.g < 0.48)
			var dist_mag: float = Vector3(c.r - 1.0, c.g, c.b - 1.0).length()
			if is_magenta or dist_mag < 0.36:
				sub.set_pixel(px, py, Color(0, 0, 0, 0))
			elif c.r > c.g and c.b > c.g and ((c.r + c.b) * 0.5 - c.g) > 0.12:
				sub.set_pixel(px, py, Color(lerpf(c.r, c.g, 0.5), c.g, lerpf(c.b, c.g, 0.5), c.a))
	
	return ImageTexture.create_from_image(sub)


# ==============================================================================
# AMBIENTE DA FARMÁCIA (CAMADA DE SEGURANÇA E COLISÕES)
# ==============================================================================
func _build_pharmacy_environment() -> void:
	var back_fill := ColorRect.new()
	back_fill.color = Color("#16110d")
	back_fill.position = Vector2(-60.0, -60.0)
	back_fill.size = Vector2(room_width + 120.0, room_height + 120.0)
	back_fill.z_index = -20
	add_child(back_fill)
	
	var has_art_bg: bool = tex_background != null
	
	if has_art_bg:
		
		var bg_spr := Sprite2D.new()
		bg_spr.name = "PharmacyBackground"
		bg_spr.texture = tex_background
		bg_spr.centered = false
		bg_spr.z_index = -10
		bg_spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		bg_spr.modulate = Color(0.90, 0.86, 0.82, 1.0)
		ground_y = bg_rect.position.y + bg_rect.size.y * floor_y_ratio
		
		var t_sz: Vector2 = tex_background.get_size()
		var scale_x: float = room_width / maxf(t_sz.x, 1.0)
		var scale_y: float = room_height / maxf(t_sz.y, 1.0)
		var fit_scale: float = maxf(scale_x, scale_y)
		var final_sz := t_sz * fit_scale
		var final_pos := Vector2((room_width - final_sz.x) * 0.5, (room_height - final_sz.y) * 0.5)
		
		bg_spr.scale = Vector2(fit_scale, fit_scale)
		bg_spr.position = final_pos
		bg_rect = Rect2(final_pos, final_sz)
		ground_y = bg_rect.position.y + bg_rect.size.y * 0.900
		add_child(bg_spr)
	else:
		var fallback_bg := ColorRect.new()
		fallback_bg.color = Color("#241c17")
		fallback_bg.size = Vector2(room_width, room_height)
		fallback_bg.z_index = -10
		add_child(fallback_bg)
	
	var floor_h: float = maxf(room_height - ground_y, 20.0)
	_create_wall(Vector2(room_width * 0.5, ground_y + floor_h * 0.5), Vector2(room_width, floor_h), Color("#241a13"), not has_art_bg)
	_create_wall(Vector2(room_width * 0.5, 4.0), Vector2(room_width, 8.0), Color("#17110d"), not has_art_bg)
	_create_wall(Vector2(4.0, room_height * 0.5), Vector2(8.0, room_height), Color("#17110d"), not has_art_bg)
	_create_wall(Vector2(room_width - 4.0, room_height * 0.5), Vector2(8.0, room_height), Color("#17110d"), not has_art_bg)


func _create_wall(pos: Vector2, sz: Vector2, col: Color, draw_rect: bool) -> void:
	var b := StaticBody2D.new()
	b.position = pos
	b.collision_layer = 0
	b.set_collision_layer_value(2, true)
	
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = sz
	cs.shape = rs
	b.add_child(cs)
	
	if draw_rect:
		var cr := ColorRect.new()
		cr.size = sz
		cr.position = -sz * 0.5
		cr.color = col
		b.add_child(cr)
	
	add_child(b)


# ==============================================================================
# NPC BOTICÁRIA, ESTANTE DE MEDICAMENTO E BALCÃO (COMPACTAÇÃO 2.5D)
# ==============================================================================
func _spawn_pharmacist_npc() -> void:
	var has_art_bg: bool = tex_background != null
	var has_furniture: bool = tex_furniture != null
	
	# Coordenadas internas exatas do nicho central da imagem de fundo
	var alcove_left_x: float = bg_rect.position.x + bg_rect.size.x * 0.428
	var alcove_right_x: float = bg_rect.position.x + bg_rect.size.x * 0.694
	var alcove_top_y: float = bg_rect.position.y + bg_rect.size.y * 0.534
	var alcove_w: float = alcove_right_x - alcove_left_x
	var alcove_h: float = ground_y - alcove_top_y
	var booth_center_x: float = bg_rect.position.x + bg_rect.size.x * (alcove_center_x_ratio if has_art_bg else 0.50)
	
	var display_h: float = bg_rect.size.y * pharmacist_height_ratio
	
	if has_furniture:
		var f_size: Vector2 = tex_furniture.get_size()
		
		# ==========================================================
		# CAMADA 1 (z_index = -6): Estante de medicamentos (Fundo)
		# ==========================================================
		var shelves_atlas := AtlasTexture.new()
		shelves_atlas.atlas = tex_furniture
		# Recorta a metade superior (Y: 0% a 55%, X: 8% a 92%)
		shelves_atlas.region = Rect2(0.08 * f_size.x, 0.0, 0.84 * f_size.x, 0.55 * f_size.y)
		
		var back_shelves := Sprite2D.new()
		back_shelves.name = "BackShelves"
		back_shelves.texture = shelves_atlas
		back_shelves.material = magenta_key_mat
		back_shelves.centered = false
		back_shelves.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		back_shelves.z_index = -6
		
		# Ajusta para cobrir exatamente a área interna do nicho central
		var sh_scale_x: float = alcove_w / shelves_atlas.get_size().x
		var sh_scale_y: float = alcove_h / shelves_atlas.get_size().y
		back_shelves.scale = Vector2(sh_scale_x, sh_scale_y)
		back_shelves.position = Vector2(alcove_left_x, alcove_top_y)
		add_child(back_shelves)
	else:
		# Fallback se o novo sprite não for encontrado
		var booth_back := ColorRect.new()
		booth_back.color = Color("#201711")
		booth_back.position = Vector2(alcove_left_x, alcove_top_y)
		booth_back.size = Vector2(alcove_w, alcove_h)
		booth_back.z_index = -6
		add_child(booth_back)
	
	# ==========================================================
	# CAMADA 2 (z_index = -5): Boticária
	# ==========================================================
	if not pharmacist_frames.is_empty():
		var frame_sz: Vector2 = pharmacist_frames[0].get_size()
		var scale_f: float = display_h / maxf(frame_sz.y, 1.0)
		var cnt_h: float = display_h * counter_height_ratio
		
		pharmacist_sprite = Sprite2D.new()
		pharmacist_sprite.name = "PharmacistSprite"
		pharmacist_sprite.texture = pharmacist_frames[0]
		pharmacist_sprite.material = magenta_key_mat
		pharmacist_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		pharmacist_sprite.scale = Vector2(scale_f, scale_f)
		# Posiciona a boticária centralizada no balcão, com a cintura coberta pelo tampo
		pharmacist_sprite.position = Vector2(
			booth_center_x,
			ground_y - display_h * 0.5 + pharmacist_offset_y
		)
		pharmacist_sprite.z_index = -5
		add_child(pharmacist_sprite)
		
		# ==========================================================
		# CAMADA 3 (z_index = -4): Balcão frontal de madeira
		# ==========================================================
		if has_furniture:
			var f_size: Vector2 = tex_furniture.get_size()
			var counter_atlas := AtlasTexture.new()
			counter_atlas.atlas = tex_furniture
			counter_atlas.region = Rect2(0.05 * f_size.x, 0.58 * f_size.y, 0.90 * f_size.x, 0.40 * f_size.y)
			
			var front_counter := Sprite2D.new()
			front_counter.name = "FrontCounter"
			front_counter.texture = counter_atlas
			front_counter.material = magenta_key_mat
			front_counter.centered = false
			front_counter.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			front_counter.z_index = -4
			
			var cnt_scale_x: float = (alcove_w + 14.0) / counter_atlas.get_size().x
			var cnt_scale_y: float = cnt_h / counter_atlas.get_size().y
			
			front_counter.scale = Vector2(cnt_scale_x, cnt_scale_y)
			front_counter.position = Vector2(alcove_left_x - 7.0, ground_y - cnt_h)
			add_child(front_counter)
	
	# Área de interação em frente ao balcão
	var interact_area := Area2D.new()
	interact_area.position = Vector2(booth_center_x, ground_y - 24.0)
	interact_area.collision_layer = 0
	interact_area.collision_mask = 0
	interact_area.set_collision_mask_value(1, true)
	
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(alcove_w, 56.0)
	shape.shape = rect
	interact_area.add_child(shape)
	
	interact_area.body_entered.connect(_on_npc_area_entered)
	interact_area.body_exited.connect(_on_npc_area_exited)
	add_child(interact_area)
	
	# Plaquinha de interação centralizada acima da boticária
	prompt_panel = PanelContainer.new()
	prompt_panel.z_index = 15
	prompt_panel.scale = Vector2(0.5, 0.5)
	prompt_panel.visible = false
	
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color("#1a1410eb")
	p_style.border_width_left = 2
	p_style.border_width_top = 2
	p_style.border_width_right = 2
	p_style.border_width_bottom = 2
	p_style.border_color = Color("#d9c29c")
	p_style.corner_radius_top_left = 3
	p_style.corner_radius_top_right = 3
	p_style.corner_radius_bottom_left = 3
	p_style.corner_radius_bottom_right = 3
	p_style.content_margin_left = 10
	p_style.content_margin_right = 10
	p_style.content_margin_top = 4
	p_style.content_margin_bottom = 4
	prompt_panel.add_theme_stylebox_override("panel", p_style)
	
	var prompt_lbl := Label.new()
	prompt_lbl.text = "[E] ou [W] FALAR COM BOTICARIA"
	prompt_lbl.add_theme_font_size_override("font_size", 16)
	prompt_lbl.add_theme_color_override("font_color", Color("#f4e4c1"))
	prompt_panel.add_child(prompt_lbl)
	add_child(prompt_panel)
	
	call_deferred("_center_prompt_panel", booth_center_x, ground_y - display_h - 18.0)


func _center_prompt_panel(center_x: float, target_y: float) -> void:
	if is_instance_valid(prompt_panel):
		var scaled_w: float = prompt_panel.size.x * prompt_panel.scale.x
		prompt_panel.position = Vector2(center_x - scaled_w * 0.5, target_y)


func _set_pharmacist_state(new_state: String, duration: float = 0.0) -> void:
	pharmacist_state = new_state
	pharmacist_anim_timer = duration
	if not is_instance_valid(pharmacist_sprite) or pharmacist_frames.size() < 4:
		return
	
	match new_state:
		"idle":
			pharmacist_sprite.texture = pharmacist_frames[0]
		"greet":
			pharmacist_sprite.texture = pharmacist_frames[1]
		"offer":
			pharmacist_sprite.texture = pharmacist_frames[2]
		"serve":
			pharmacist_sprite.texture = pharmacist_frames[3]


func _on_npc_area_entered(body: Node) -> void:
	if body.is_in_group("player"):
		player_in_range = true
		if prompt_panel and not shop_open:
			prompt_panel.visible = true
		if not shop_open:
			_set_pharmacist_state("greet", 0.75)


func _on_npc_area_exited(body: Node) -> void:
	if body.is_in_group("player"):
		player_in_range = false
		if prompt_panel:
			prompt_panel.visible = false
		if shop_open:
			_set_shop_open(false)
		else:
			_set_pharmacist_state("idle")


# ==============================================================================
# PORTA DE SAÍDA (ESTILIZADA COMO AS DEMAIS PORTAS DO JOGO)
# ==============================================================================
func _spawn_exit_door() -> void:
	var exit_door: Area2D = DOOR_SCENE.instantiate()
	if exit_door.get_script() == null:
		exit_door.set_script(load("res://scripts/room_door.gd"))
	exit_door.position = Vector2(room_width - 38.0, ground_y - 16.0)
	add_child(exit_door)
	exit_door.setup_door(-1, "left", "NOVA RUN >")
	exit_door.set_locked(false)
	_stylize_exit_door(exit_door)
	exit_door.body_entered.connect(_on_exit_door_entered)


func _stylize_exit_door(door: Node2D) -> void:
	for child in door.get_children():
		if child is ColorRect:
			child.visible = false
		elif child is Label:
			child.z_index = 5
			child.position.y = -50.0
			child.add_theme_color_override("font_color", Color("#e6d2b5"))
			child.add_theme_color_override("font_outline_color", Color("#14110f"))
			child.add_theme_constant_override("outline_size", 3)
	
	if not tex_door_normal:
		return
	
	var spr := Sprite2D.new()
	spr.name = "OrganicDoorSprite"
	spr.texture = tex_door_normal
	spr.material = magenta_key_mat
	spr.z_index = -1
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	
	var t_size: Vector2 = tex_door_normal.get_size()
	spr.scale = Vector2(46.0 / maxf(t_size.x, 1.0), 62.0 / maxf(t_size.y, 1.0))
	spr.position = Vector2(0.0, -22.0)
	door.add_child(spr)


func _on_exit_door_entered(body: Node) -> void:
	if body.is_in_group("player") and not shop_open:
		_start_next_run()


# ==============================================================================
# JOGADOR (SEM DUPLICATAS), CÂMERA FIXA, HUD E FILTRO VINTAGE
# ==============================================================================
func _ensure_player_and_hud() -> void:
	# Reúne qualquer jogador existente (por grupo ou por nó CharacterBody2D na cena)
	var found_players: Array[CharacterBody2D] = []
	for node in get_tree().get_nodes_in_group("player"):
		if node is CharacterBody2D and not (node in found_players):
			found_players.append(node)
	for child in get_children():
		if child is CharacterBody2D and not (child in found_players):
			found_players.append(child)
	
	if found_players.size() > 0:
		player = found_players[0]
		for i in range(1, found_players.size()):
			found_players[i].visible = false
			found_players[i].set_physics_process(false)
			found_players[i].queue_free()
	else:
		player = PLAYER_SCENE.instantiate()
		player.name = "Player"
		add_child(player)
	
	player.z_index = 2
	player.position = Vector2(68.0, ground_y - 24.0)
	player.velocity = Vector2.ZERO
	
	player.refresh_stats_from_run_manager(false)
	if RunManager.player_current_hp > 0.0:
		player.hp = RunManager.player_current_hp
		player.breath = RunManager.player_current_breath
		player.special = RunManager.player_current_special
		player.hp_changed.emit(player.hp, player.max_hp)
		player.breath_changed.emit(player.breath, player.get_effective_max_breath(), player.is_exhausted)
		player.special_changed.emit(player.special, player.max_special)
	
	hud_layer = get_node_or_null("HUD")
	if not hud_layer:
		hud_layer = HUD_SCENE.instantiate()
		hud_layer.name = "HUD"
		add_child(hud_layer)
	
	print("[PharmacyRoom] script=", get_script().resource_path, " | bg=", tex_background != null, " | furn=", tex_furniture != null, " | players_encontrados=", found_players.size())


func _setup_fixed_pharmacy_camera() -> void:
	for cam_node in get_tree().current_scene.find_children("*", "Camera2D", true, false):
		if cam_node is Camera2D:
			cam_node.enabled = false
	if is_instance_valid(player):
		for cam_node in player.find_children("*", "Camera2D", true, false):
			if cam_node is Camera2D:
				cam_node.enabled = false
	
	var cam := Camera2D.new()
	cam.name = "PharmacyCamera"
	cam.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	cam.position = Vector2.ZERO
	cam.zoom = Vector2.ONE
	cam.enabled = true
	add_child(cam)
	cam.make_current()


func _create_room_header_ui() -> void:
	var header := Label.new()
	header.text = "FARMACIA HOSPITALAR - ZONA SEGURA"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.set_anchors_preset(Control.PRESET_TOP_WIDE)
	header.offset_top = 8.0
	header.add_theme_font_size_override("font_size", 9)
	header.add_theme_color_override("font_color", Color("#d9c29c"))
	header.add_theme_color_override("font_outline_color", Color("#14110f"))
	header.add_theme_constant_override("outline_size", 2)
	if hud_layer:
		hud_layer.add_child(header)
	else:
		add_child(header)


func _create_vintage_film_overlay() -> void:
	if not ResourceLoader.exists(FILM_SHADER_PATH):
		return
	
	var film_layer := CanvasLayer.new()
	film_layer.layer = 50
	add_child(film_layer)
	
	var film_rect := ColorRect.new()
	film_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	film_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var mat := ShaderMaterial.new()
	mat.shader = load(FILM_SHADER_PATH)
	film_rect.material = mat
	film_layer.add_child(film_rect)


# ==============================================================================
# INTERFACE DA LOJA (ESTILO 1930 COM ÍCONES DA SPRITESHEET)
# ==============================================================================
func _create_shop_ui() -> void:
	var ui := CanvasLayer.new()
	ui.layer = 20
	add_child(ui)
	
	var root_ctrl := Control.new()
	root_ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root_ctrl)
	
	shop_panel = PanelContainer.new()
	shop_panel.set_anchors_preset(Control.PRESET_CENTER)
	shop_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	shop_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	shop_panel.custom_minimum_size = Vector2(280, 178)
	shop_panel.visible = false
	
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1b1511f4")
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color("#d9c29c")
	style.corner_radius_top_left = 4
	style.corner_radius_top_right = 4
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	shop_panel.add_theme_stylebox_override("panel", style)
	root_ctrl.add_child(shop_panel)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	shop_panel.add_child(vbox)
	
	vbox.add_child(_make_label("BOTICARIA HOSPITALAR (1930)", Color("#f4e4c1"), 9))
	
	var caps_row := HBoxContainer.new()
	caps_row.alignment = BoxContainer.ALIGNMENT_CENTER
	caps_row.add_theme_constant_override("separation", 4)
	if icon_capsule:
		var caps_icon := TextureRect.new()
		caps_icon.texture = icon_capsule
		caps_icon.custom_minimum_size = Vector2(14, 14)
		caps_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		caps_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		caps_row.add_child(caps_icon)
	capsules_label = _make_label("CAPSULAS DISPONIVEIS: " + str(RunManager.capsules), Color("#e3c178"), 8)
	caps_row.add_child(capsules_label)
	vbox.add_child(caps_row)
	
	first_shop_button = _make_shop_button("Xarope Restaurador (+50 HP)  |  15 Caps", 15, _buy_heal, icon_potion)
	vbox.add_child(first_shop_button)
	vbox.add_child(_make_shop_button("Tomo de Anatomia (+10 HP Max)  |  20 Caps", 20, _buy_tome_hp, icon_tome))
	vbox.add_child(_make_shop_button("Tomo de Fisiologia (+10 Folego)  |  20 Caps", 20, _buy_tome_breath, icon_tome))
	vbox.add_child(_make_shop_button("Tomo de Farmacologia (+10 Esp)  |  20 Caps", 20, _buy_tome_special, icon_tome))
	vbox.add_child(_make_shop_button("Fechar Balcao [ESC / B]", 0, _close_shop_button, null))
	
	feedback_label = _make_label("Bom trabalho no pulmao, Doutor! O que deseja?", Color("#d9c29c"), 7)
	vbox.add_child(feedback_label)


func _set_shop_open(open: bool) -> void:
	shop_open = open
	if shop_panel:
		shop_panel.visible = open
	if prompt_panel:
		prompt_panel.visible = player_in_range and not open
	
	if open:
		capsules_label.text = "CAPSULAS DISPONIVEIS: " + str(RunManager.capsules)
		_set_pharmacist_state("offer")
		if is_instance_valid(first_shop_button):
			first_shop_button.grab_focus()
	else:
		_set_pharmacist_state("idle")
	
	if player:
		player.velocity = Vector2.ZERO
		player.set_physics_process(not open)


func _close_shop_button() -> void:
	_set_shop_open(false)


func _make_label(txt: String, col: Color, f_size: int = 8) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", f_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_shop_button(txt: String, cost: int, callback: Callable, item_icon: Texture2D) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT if item_icon else HORIZONTAL_ALIGNMENT_CENTER
	btn.add_theme_font_size_override("font_size", 8)
	btn.add_theme_color_override("font_color", Color("#f2e5ce"))
	btn.add_theme_color_override("font_hover_color", Color("#fff5d6"))
	btn.add_theme_color_override("font_focus_color", Color("#fff5d6"))
	
	if item_icon:
		btn.icon = item_icon
		btn.expand_icon = false
	
	var sb_normal := StyleBoxFlat.new()
	sb_normal.bg_color = Color("#2a2019")
	sb_normal.border_width_left = 1
	sb_normal.border_width_top = 1
	sb_normal.border_width_right = 1
	sb_normal.border_width_bottom = 1
	sb_normal.border_color = Color("#7a6652")
	sb_normal.corner_radius_top_left = 2
	sb_normal.corner_radius_top_right = 2
	sb_normal.corner_radius_bottom_left = 2
	sb_normal.corner_radius_bottom_right = 2
	sb_normal.content_margin_left = 6
	sb_normal.content_margin_right = 6
	sb_normal.content_margin_top = 3
	sb_normal.content_margin_bottom = 3
	
	var sb_hover := sb_normal.duplicate() as StyleBoxFlat
	sb_hover.bg_color = Color("#453325")
	sb_hover.border_color = Color("#e6d2b5")
	
	var sb_pressed := sb_normal.duplicate() as StyleBoxFlat
	sb_pressed.bg_color = Color("#17110d")
	sb_pressed.border_color = Color("#e3c178")
	
	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("focus", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_pressed)
	
	btn.pressed.connect(func():
		if cost == 0:
			callback.call()
		elif RunManager.capsules >= cost:
			RunManager.add_capsules(-cost)
			capsules_label.text = "CAPSULAS DISPONIVEIS: " + str(RunManager.capsules)
			_set_pharmacist_state("serve", 0.85)
			callback.call()
		else:
			feedback_label.text = "Capsulas insuficientes, Doutor!"
	)
	return btn


# ==============================================================================
# AÇÕES DE COMPRA E TRANSIÇÃO PARA NOVA RUN
# ==============================================================================
func _buy_heal() -> void:
	if player:
		player.hp = minf(player.hp + 50.0, player.max_hp)
		player.hp_changed.emit(player.hp, player.max_hp)
		RunManager.player_current_hp = player.hp
		feedback_label.text = "HP recuperado em +50!"


func _buy_tome_hp() -> void:
	RunManager.apply_tome("anatomia")
	if player:
		player.refresh_stats_from_run_manager(true)
	feedback_label.text = "Tomo de Anatomia adquirido (+10 HP Max)!"


func _buy_tome_breath() -> void:
	RunManager.apply_tome("fisiologia")
	if player:
		player.refresh_stats_from_run_manager(true)
	feedback_label.text = "Tomo de Fisiologia adquirido (+10 Folego Max)!"


func _buy_tome_special() -> void:
	RunManager.apply_tome("farmacologia")
	if player:
		player.refresh_stats_from_run_manager(true)
	feedback_label.text = "Tomo de Farmacologia adquirido (+10 Especial)!"


func _start_next_run() -> void:
	RunManager.start_new_run()
	get_tree().change_scene_to_file("res://scenes/rooms/procedural_room.tscn")
	
	RunManager.get_pharmacy_price(preco_base)
