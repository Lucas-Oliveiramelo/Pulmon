extends Node2D

# ==============================================================================
# ENUMERAÇÕES E CONSTANTES DE CENA
# ==============================================================================
enum SegmentType {
	FLAT_GROUND,
	PIT,
	STAIRS,
	FLOATING_PLATFORMS,
	PILLARS
}

const SEGMENT_NAMES := {
	SegmentType.FLAT_GROUND: "Chao Reto",
	SegmentType.PIT: "Buraco",
	SegmentType.STAIRS: "Degraus",
	SegmentType.FLOATING_PLATFORMS: "Plataformas Flutuantes",
	SegmentType.PILLARS: "Pilares"
}
const MINIMAP_SCRIPT := preload("res://scripts/ui/zone_minimap.gd")
const ROOM_HEIGHT: float = 420.0
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")
const PICKUP_SCENE := preload("res://scenes/rooms/pickup_item.tscn")
const BARRIER_SCENE := preload("res://scenes/rooms/mucus_barrier.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/resfriado_boss.tscn")
const DRAWER_SCRIPT := preload("res://scripts/rubber_hose_character_drawer.gd")
const FILM_SHADER := preload("res://assets/shaders/vintage_film.gdshader")

const ENEMY_SCENES := [
	preload("res://scenes/enemies/tossinho.tscn"),
	preload("res://scenes/enemies/febrao.tscn"),
	preload("res://scenes/enemies/espirrao.tscn"),
	preload("res://scenes/enemies/catarrento.tscn"),
	preload("res://scenes/enemies/dispneu.tscn")
]
const ENEMY_KINDS := ["tossinho", "febrao", "espirrao", "catarrento", "dispneu"]

# ==============================================================================
# PARÂMETROS CONFIGURÁVEIS NO INSPETOR DO GODOT
# ==============================================================================
@export_group("Estrutura da Fase")
@export_range(2, 30, 1) var segment_count: int = 8
@export var start_zone_length: float = 240.0
@export var end_zone_length: float = 240.0
@export var safe_connector_length: float = 110.0
@export var rest_zone_length: float = 230.0
@export var fall_kill_damage: float = 25.0
@export var kill_player_on_fall: bool = false

@export_group("Limites de Pulo do Jogador")
@export var max_jump_distance_x: float = 115.0
@export var max_jump_height_y: float = 68.0

@export_group("Dimensões do Chão")
@export var min_ground_y: float = 250.0
@export var max_ground_y: float = 395.0
@export var ground_thickness: float = 24.0

@export_group("Aleatoriedade (Seed)")
## Deixe em 0 para gerar uma seed aleatória a cada sala ou digite um número fixo para reproduzir a fase.
@export var custom_seed: int = 0

# ==============================================================================
# VARIÁVEIS DE CONTROLE INTERNO
# ==============================================================================
var rng := RandomNumberGenerator.new()
var active_seed: int = 0
var current_room_width: float = 960.0
var current_ground_y: float = 385.0
var last_safe_respawn_pos: Vector2 = Vector2(92.0, 360.0)

var player: CharacterBody2D = null
var hud_layer: CanvasLayer = null
var spawned_doors: Array[Node] = []
var branch_door: Node = null
var enemy_spawn_points: Array[Vector2] = []
var safe_item_spawn_points: Array[Vector2] = []
var room_data: Dictionary = {}
var room_banner: Label
var tex_tileset: Texture2D = null

var active_mini_boss: Node2D = null
var mini_boss_ui_layer: CanvasLayer = null
var mini_boss_hp_bar: ProgressBar = null

var left_door_pos: Vector2 = Vector2(52.0, 385.0)
var right_door_pos: Vector2 = Vector2(908.0, 385.0)
var branch_door_pos: Vector2 = Vector2(480.0, 220.0)
var has_branch_spawned: bool = false

var tex_ground: Texture2D = null
var tex_plat_mid: Texture2D = null
var tex_plat_small: Texture2D = null
var tex_pillar: Texture2D = null
var tex_door_normal: Texture2D = null
var tex_door_branch: Texture2D = null
var magenta_key_mat: ShaderMaterial = null


func _ready() -> void:
	if RunManager.dungeon_rooms.is_empty():
		RunManager.start_new_run()
	
	_ensure_compact_dungeon_layout()
	
	if not RunManager.dungeon_rooms.has(RunManager.current_room_id):
		RunManager.current_room_id = 0
	
	room_data = RunManager.dungeon_rooms[RunManager.current_room_id]
	
	_initialize_seed()
	_load_individual_tile_textures()
	_setup_room_background()
	_ensure_player_and_hud()
	_build_room_geometry()
	_setup_room_camera()
	_spawn_doors()
	_position_player_at_entry()
	_restore_player_state()
	_populate_room_contents()
	_create_room_header_ui()
	_create_vintage_film_overlay()
	call_deferred("_snap_camera_to_room")


func _ensure_compact_dungeon_layout() -> void:
	# Evita recriar o mapa ao trocar de sala dentro da mesma run
	if RunManager.dungeon_rooms.has(0) and RunManager.dungeon_rooms[0].get("compact_layout", false):
		return
		
	if RunManager.current_zone == 1:
		AudioManager.play_music("zone1_theme", -6.0)
	
	
	var compact_rooms: Dictionary = {
		0: {
			"type": "START",
			"cleared": true,
			"compact_layout": true,
			"doors": {"right": 1}
		},
		1: {
			"type": "COMBAT",
			"cleared": false,
			"doors": {"left": 0, "right": 2}
		},
		2: {
			"type": "COMBAT",
			"cleared": false,
			"doors": {"left": 1, "right": 3, "branch": 5}
		},
		3: {
			"type": "GATE",
			"cleared": true,
			"barrier_opened": false,
			"doors": {"left": 2, "right": 4}
		},
		4: {
			"type": "BOSS",
			"cleared": false,
			"doors": {"left": 3}
		},
		5: {
			"type": "KEY_ITEM",
			"cleared": false,
			"item_taken": false,
			"doors": {"left": 2}
		}
	}
	
	RunManager.dungeon_rooms.clear()
	for room_id in compact_rooms.keys():
		RunManager.dungeon_rooms[room_id] = compact_rooms[room_id]


# ==============================================================================
# INICIALIZAÇÃO DE SEED E TEXTURAS
# ==============================================================================
func _initialize_seed() -> void:
	if custom_seed != 0:
		active_seed = custom_seed
	elif room_data.has("procedural_seed"):
		active_seed = int(room_data["procedural_seed"])
	else:
		rng.randomize()
		active_seed = rng.randi_range(100000, 99999999)
		room_data["procedural_seed"] = active_seed
	
	rng.seed = active_seed
	print("[ProceduralRoom] Sala %d | Seed utilizada: %d" % [RunManager.current_room_id, active_seed])


func _find_tile_tex(base_name: String) -> Texture2D:
	var folders := [
		"res://pulmon/assets/tiles/",
		"res://assets/tiles/",
		"res://assets/sprites/"
	]
	var exts := [".png", ".jpg", ".jpeg"]
	for folder in folders:
		for ext in exts:
			var p: String = folder + base_name + ext
			if ResourceLoader.exists(p):
				return load(p)
	return null


func _load_individual_tile_textures() -> void:
	tex_tileset = _find_tile_tex("lung_tileset")
	tex_ground = _find_tile_tex("lung_ground")
	tex_plat_mid = _find_tile_tex("lung_platform_mid")
	tex_plat_small = _find_tile_tex("lung_platform_small")
	tex_pillar = _find_tile_tex("lung_pillar")
	tex_door_normal = _find_tile_tex("lung_door_normal")
	tex_door_branch = _find_tile_tex("lung_door_branch")
	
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


func _is_starting_room() -> bool:
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	if RunManager.current_room_id == 0 or r_type == "START" or r_type == "INITIAL":
		return true
	var doors_dict: Dictionary = room_data.get("doors", {})
	if not doors_dict.has("left") and RunManager.current_room_id <= 1:
		return true
	return false


func _ensure_end_of_branch_return_room() -> void:
	var doors_dict: Dictionary = room_data.get("doors", {})
	if doors_dict.has("right") or doors_dict.has("branch") or _is_starting_room():
		return
	
	if str(room_data.get("type", "")).to_upper() == "BRANCH_RETURN":
		return
	
	var curr_id: int = RunManager.current_room_id
	var branch_depth: int = 0
	var first_branch_host_id: int = -1
	var safety: int = 0
	
	while safety < 25:
		safety += 1
		var host_id: int = -1
		var via_branch: bool = false
		
		for r_id in RunManager.dungeon_rooms.keys():
			var d: Dictionary = RunManager.dungeon_rooms[r_id].get("doors", {})
			if d.get("branch", -1) == curr_id:
				host_id = int(r_id)
				via_branch = true
				break
			elif d.get("right", -1) == curr_id:
				host_id = int(r_id)
				via_branch = false
		
		if host_id != -1:
			if via_branch:
				branch_depth += 1
				first_branch_host_id = host_id
			curr_id = host_id
		else:
			break
	
	if branch_depth >= 1 and first_branch_host_id != -1:
		var new_room_id: int = 100 + RunManager.current_room_id
		while RunManager.dungeon_rooms.has(new_room_id):
			new_room_id += 1
		
		doors_dict["right"] = new_room_id
		room_data["doors"] = doors_dict
		
		# Retorna diretamente para a sala que abriu a ramificação (ex: Sala 2)
		RunManager.dungeon_rooms[new_room_id] = {
			"type": "BRANCH_RETURN",
			"cleared": true,
			"return_target_id": first_branch_host_id,
			"doors": {
				"left": RunManager.current_room_id
			}
		}


# ==============================================================================
# GERADOR PRINCIPAL DA FASE (ZONA INICIAL -> SEGMENTOS -> DESCANSOS -> ZONA FINAL)
# ==============================================================================
func _build_room_geometry() -> void:
	enemy_spawn_points.clear()
	safe_item_spawn_points.clear()
	has_branch_spawned = false
	
	var safe_min_y: float = clampf(minf(min_ground_y, max_ground_y), 150.0, ROOM_HEIGHT - 60.0)
	var safe_max_y: float = clampf(maxf(min_ground_y, max_ground_y), safe_min_y, ROOM_HEIGHT - 20.0)
	
	_ensure_end_of_branch_return_room()
	
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	var doors_dict: Dictionary = room_data.get("doors", {})
	var has_branch: bool = doors_dict.has("branch")
	
	# Sala dedicada ao final da última ramificação para retorno seguro
	if r_type == "BRANCH_RETURN":
		current_ground_y = safe_max_y
		current_room_width = 560.0
		_create_ground_block(0.0, current_room_width, current_ground_y, ground_thickness)
		left_door_pos = Vector2(52.0, current_ground_y - 16.0)
		right_door_pos = Vector2(current_room_width - 52.0, current_ground_y - 16.0)
		last_safe_respawn_pos = Vector2(92.0, current_ground_y - 24.0)
		_build_outer_enclosure()
		return
	
	# 1. SALA INICIAL (Totalmente plana, segura e curta)
	if _is_starting_room():
		current_ground_y = safe_max_y
		var total_w: float = maxf(start_zone_length + end_zone_length, 480.0)
		_create_ground_block(0.0, total_w, current_ground_y, ground_thickness)
		current_room_width = total_w
		left_door_pos = Vector2(52.0, current_ground_y - 16.0)
		right_door_pos = Vector2(current_room_width - 52.0, current_ground_y - 16.0)
		branch_door_pos = Vector2(current_room_width * 0.5, current_ground_y - 16.0)
		safe_item_spawn_points.append(Vector2(current_room_width * 0.5, current_ground_y - 22.0))
		has_branch_spawned = has_branch
		last_safe_respawn_pos = Vector2(92.0, current_ground_y - 24.0)
		_build_outer_enclosure()
		return
	
	# 2. SALA DE BOSS (Arena ampla com apenas 1 plataforma alta para o Boss não ficar preso)
	if r_type == "BOSS":
		current_ground_y = safe_max_y
		current_room_width = 960.0
		_create_ground_block(0.0, current_room_width, current_ground_y, ground_thickness)
		left_door_pos = Vector2(52.0, current_ground_y - 16.0)
		right_door_pos = Vector2(current_room_width - 52.0, current_ground_y - 16.0)
		safe_item_spawn_points.append(Vector2(current_room_width * 0.5, current_ground_y - 22.0))
		last_safe_respawn_pos = Vector2(92.0, current_ground_y - 24.0)
		
		_create_floating_platform(Vector2(480.0, current_ground_y - 78.0), 86.0)
		_build_outer_enclosure()
		return
	
	# 3. SALA DE PORTÃO (GATE)
	if r_type == "GATE":
		current_ground_y = safe_max_y
		current_room_width = 960.0
		_create_ground_block(0.0, current_room_width, current_ground_y, ground_thickness)
		left_door_pos = Vector2(52.0, current_ground_y - 16.0)
		right_door_pos = Vector2(current_room_width - 52.0, current_ground_y - 16.0)
		safe_item_spawn_points.append(Vector2(current_room_width * 0.5, current_ground_y - 22.0))
		last_safe_respawn_pos = Vector2(92.0, current_ground_y - 24.0)
		
		_create_floating_platform(Vector2(280.0, current_ground_y - 58.0), 76.0)
		_create_floating_platform(Vector2(540.0, current_ground_y - 84.0), 88.0)
		_build_outer_enclosure()
		return
	
	# 4. FASE SIDE-SCROLLER PROCEDURAL POR SEGMENTOS
	var cursor_x: float = 0.0
	current_ground_y = clampf(safe_max_y - 12.0, safe_min_y, safe_max_y)
	
	# ZONA INICIAL SEGURA E PLANA
	var init_len: float = maxf(start_zone_length, 150.0)
	_create_ground_block(cursor_x, init_len, current_ground_y, ground_thickness)
	left_door_pos = Vector2(52.0, current_ground_y - 16.0)
	last_safe_respawn_pos = Vector2(92.0, current_ground_y - 24.0)
	cursor_x += init_len
	
	var total_segments: int = maxi(segment_count, 2)
	var last_segment_type: int = -1
	var branch_target_index: int = total_segments / 2
	
	for i in range(total_segments):
		var difficulty: float = clampf(float(i) / float(maxi(total_segments - 1, 1)), 0.0, 1.0)
		var seg_type: SegmentType = _pick_next_segment_type(last_segment_type)
		last_segment_type = seg_type
		
		match seg_type:
			SegmentType.FLAT_GROUND:
				cursor_x = _generate_segment_flat_ground(cursor_x, difficulty, safe_min_y, safe_max_y)
			SegmentType.PIT:
				cursor_x = _generate_segment_pit(cursor_x, difficulty, safe_min_y, safe_max_y)
			SegmentType.STAIRS:
				cursor_x = _generate_segment_stairs(cursor_x, difficulty, safe_min_y, safe_max_y)
			SegmentType.FLOATING_PLATFORMS:
				cursor_x = _generate_segment_floating_platforms(cursor_x, difficulty, safe_min_y, safe_max_y)
			SegmentType.PILLARS:
				cursor_x = _generate_segment_pillars(cursor_x, difficulty, safe_min_y, safe_max_y)
		
		# Trecho de chão seguro ligando os segmentos em sequência
		var connector_len: float = maxf(safe_connector_length, 85.0)
		_create_ground_block(cursor_x, connector_len, current_ground_y, ground_thickness)
		
		var connector_mid := Vector2(cursor_x + connector_len * 0.5, current_ground_y - 22.0)
		enemy_spawn_points.append(Vector2(cursor_x + connector_len * 0.35, current_ground_y - 18.0))
		enemy_spawn_points.append(Vector2(cursor_x + connector_len * 0.72, current_ground_y - 18.0))
		safe_item_spawn_points.append(connector_mid)
		cursor_x += connector_len
		
		if has_branch and not has_branch_spawned and i >= branch_target_index:
			var branch_x: float = cursor_x - connector_len * 0.5
			# Folga mínima de 62px acima do chão e plataforma atravessável de baixo para cima
			var clearance_h: float = clampf(max_jump_height_y * 0.92, 62.0, 66.0)
			var plat_y: float = clampf(current_ground_y - clearance_h, 95.0, current_ground_y - 62.0)
			_create_floating_platform(Vector2(branch_x, plat_y), 76.0, true)
			branch_door_pos = Vector2(branch_x, plat_y - 16.0)
			has_branch_spawned = true
		
		# DESCANSO: A cada 4 segmentos, gera um trecho longo de chão plano
		if (i + 1) % 4 == 0 and (i + 1) < total_segments:
			var rest_len: float = maxf(rest_zone_length, 180.0)
			_create_ground_block(cursor_x, rest_len, current_ground_y, ground_thickness)
			enemy_spawn_points.append(Vector2(cursor_x + rest_len * 0.5, current_ground_y - 18.0))
			safe_item_spawn_points.append(Vector2(cursor_x + rest_len * 0.5, current_ground_y - 22.0))
			cursor_x += rest_len
	
	# ZONA FINAL PLANA
	var final_len: float = maxf(end_zone_length, 150.0)
	_create_ground_block(cursor_x, final_len, current_ground_y, ground_thickness)
	right_door_pos = Vector2(cursor_x + final_len - 52.0, current_ground_y - 16.0)
	safe_item_spawn_points.append(Vector2(cursor_x + final_len * 0.4, current_ground_y - 22.0))
	
	if has_branch and not has_branch_spawned:
		var fallback_x: float = cursor_x + final_len * 0.45
		var clearance_h: float = clampf(max_jump_height_y * 0.92, 62.0, 66.0)
		var plat_y: float = clampf(current_ground_y - clearance_h, 95.0, current_ground_y - 62.0)
		_create_floating_platform(Vector2(fallback_x, plat_y), 76.0, true)
		branch_door_pos = Vector2(fallback_x, plat_y - 16.0)
		has_branch_spawned = true
	
	cursor_x += final_len
	current_room_width = maxf(cursor_x, 480.0)
	
	_build_outer_enclosure()


func _pick_next_segment_type(previous_type: int) -> SegmentType:
	var all_types: Array[SegmentType] = [
		SegmentType.FLAT_GROUND,
		SegmentType.PIT,
		SegmentType.STAIRS,
		SegmentType.FLOATING_PLATFORMS,
		SegmentType.PILLARS
	]
	var candidates: Array[SegmentType] = []
	for t in all_types:
		if int(t) != previous_type:
			candidates.append(t)
	return candidates[rng.randi_range(0, candidates.size() - 1)]


# ==============================================================================
# 1. SEGMENTO: CHÃO RETO
# ==============================================================================
func _generate_segment_flat_ground(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var length: float = rng.randf_range(120.0, 220.0) * lerpf(1.15, 0.85, difficulty)
	var max_step: float = max_jump_height_y * 0.75
	var delta_y: float = rng.randf_range(-max_step, max_step)
	current_ground_y = clampf(current_ground_y + delta_y, min_y, max_y)
	
	_create_ground_block(start_x, length, current_ground_y, ground_thickness)
	enemy_spawn_points.append(Vector2(start_x + length * 0.30, current_ground_y - 18.0))
	enemy_spawn_points.append(Vector2(start_x + length * 0.72, current_ground_y - 18.0))
	safe_item_spawn_points.append(Vector2(start_x + length * 0.5, current_ground_y - 22.0))
	return start_x + length


# ==============================================================================
# 2. SEGMENTO: BURACO
# ==============================================================================
func _generate_segment_pit(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var min_gap: float = max_jump_distance_x * lerpf(0.32, 0.55, difficulty)
	var max_gap: float = max_jump_distance_x * lerpf(0.50, 0.80, difficulty)
	var gap_width: float = clampf(rng.randf_range(min_gap, max_gap), 32.0, max_jump_distance_x * 0.80)
	
	var max_climb: float = max_jump_height_y * 0.65
	var next_y: float = clampf(current_ground_y + rng.randf_range(-max_climb, max_climb), min_y, max_y)
	if next_y < current_ground_y:
		var climb_ratio: float = (current_ground_y - next_y) / maxf(max_jump_height_y, 1.0)
		gap_width = minf(gap_width, max_jump_distance_x * (0.80 - climb_ratio * 0.25))
	
	current_ground_y = next_y
	return start_x + gap_width


# ==============================================================================
# 3. SEGMENTO: DEGRAUS
# ==============================================================================
func _generate_segment_stairs(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var steps: int = rng.randi_range(3, 5)
	var step_width: float = lerpf(78.0, 56.0, difficulty)
	var max_valid_step_h: float = max_jump_height_y * 0.72
	var step_height: float = clampf(rng.randf_range(22.0, max_valid_step_h), 18.0, max_valid_step_h)
	
	var going_up: bool = rng.randf() > 0.5
	if current_ground_y - (step_height * steps) < min_y:
		going_up = false
	elif current_ground_y + (step_height * steps) > max_y:
		going_up = true
	
	var dir_sign: float = -1.0 if going_up else 1.0
	var x_cursor: float = start_x
	
	for s in range(steps):
		current_ground_y = clampf(current_ground_y + dir_sign * step_height, min_y, max_y)
		_create_ground_block(x_cursor, step_width + 10.0, current_ground_y, ground_thickness)
		if s == 1 or s == steps - 1:
			enemy_spawn_points.append(Vector2(x_cursor + step_width * 0.5, current_ground_y - 18.0))
		if s == steps / 2:
			safe_item_spawn_points.append(Vector2(x_cursor + step_width * 0.5, current_ground_y - 22.0))
		x_cursor += step_width
	
	return x_cursor


# ==============================================================================
# 4. SEGMENTO: PLATAFORMAS FLUTUANTES
# ==============================================================================
func _generate_segment_floating_platforms(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var count: int = rng.randi_range(2, 4) if difficulty < 0.5 else rng.randi_range(3, 5)
	var x_cursor: float = start_x
	var prev_y: float = current_ground_y
	
	for p in range(count):
		var plat_w: float = lerpf(84.0, 56.0, difficulty)
		var min_gap: float = max_jump_distance_x * lerpf(0.28, 0.48, difficulty)
		var max_gap: float = max_jump_distance_x * lerpf(0.45, 0.78, difficulty)
		var gap: float = clampf(rng.randf_range(min_gap, max_gap), 28.0, max_jump_distance_x * 0.80)
		
		var max_dy: float = max_jump_height_y * 0.72
		var plat_y: float = clampf(prev_y + rng.randf_range(-max_dy, max_dy * 0.8), min_y - 35.0, max_y - 10.0)
		
		var center_x: float = x_cursor + gap + plat_w * 0.5
		_create_floating_platform(Vector2(center_x, plat_y), plat_w)
		
		if p >= 1:
			enemy_spawn_points.append(Vector2(center_x, plat_y - 16.0))
		
		x_cursor += gap + plat_w
		prev_y = plat_y
	
	var exit_gap: float = clampf(max_jump_distance_x * lerpf(0.35, 0.72, difficulty), 30.0, max_jump_distance_x * 0.80)
	current_ground_y = clampf(prev_y + rng.randf_range(-max_jump_height_y * 0.5, max_jump_height_y * 0.7), min_y, max_y)
	return x_cursor + exit_gap


# ==============================================================================
# 5. SEGMENTO: PILARES
# ==============================================================================
func _generate_segment_pillars(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var pillar_count: int = rng.randi_range(3, 4) if difficulty < 0.5 else rng.randi_range(4, 6)
	var pillar_w: float = lerpf(32.0, 22.0, difficulty)
	var x_cursor: float = start_x
	var prev_top_y: float = current_ground_y
	
	for k in range(pillar_count):
		var min_gap: float = max_jump_distance_x * lerpf(0.30, 0.50, difficulty)
		var max_gap: float = max_jump_distance_x * lerpf(0.48, 0.78, difficulty)
		var gap: float = clampf(rng.randf_range(min_gap, max_gap), 30.0, max_jump_distance_x * 0.80)
		
		var max_dy: float = max_jump_height_y * 0.72
		var top_y: float = clampf(prev_top_y + rng.randf_range(-max_dy, max_dy), min_y - 20.0, max_y - 18.0)
		var bottom_y: float = ROOM_HEIGHT + 24.0
		var pillar_h: float = maxf(bottom_y - top_y, 40.0)
		
		var center_x: float = x_cursor + gap + pillar_w * 0.5
		var center_y: float = top_y + pillar_h * 0.5
		_create_pillar_column(Vector2(center_x, center_y), Vector2(pillar_w, pillar_h))
		
		x_cursor += gap + pillar_w
		prev_top_y = top_y
	
	var exit_gap: float = clampf(max_jump_distance_x * lerpf(0.35, 0.72, difficulty), 30.0, max_jump_distance_x * 0.80)
	current_ground_y = clampf(prev_top_y + rng.randf_range(-max_jump_height_y * 0.5, max_jump_height_y * 0.7), min_y, max_y)
	return x_cursor + exit_gap


# ==============================================================================
# CONSTRUTORES DE BLOCOS FÍSICOS, VISUAIS E ZONA DE QUEDA
# ==============================================================================
func _create_ground_block(start_x: float, width: float, top_y: float, thickness: float) -> void:
	if width <= 1.0:
		return
	
	var col_h: float = maxf(thickness, 16.0)
	var center_pos := Vector2(start_x + width * 0.5, top_y + col_h * 0.5)
	var sz := Vector2(width, col_h)
	
	var body := _make_static_body(center_pos, sz)
	
	if tex_ground:
		var t_size: Vector2 = tex_ground.get_size()
		var aspect: float = t_size.y / maxf(t_size.x, 1.0)
		
		var seg_w: float = 125.0
		var count_x: int = maxi(int(round(width / seg_w)), 1)
		var step_w: float = width / float(count_x)
		var overlap: float = 18.0
		var piece_w: float = step_w + overlap
		
		var visual_h: float = clampf(piece_w * aspect, maxf(col_h + 28.0, 56.0), 92.0)
		var left_x: float = -sz.x * 0.5
		var top_margin_offset: float = visual_h * 0.1
		
		for i in range(count_x):
			var spr := Sprite2D.new()
			spr.texture = tex_ground
			spr.centered = false
			spr.material = magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2(piece_w / t_size.x, visual_h / t_size.y)
			spr.position = Vector2(left_x + i * step_w - (overlap * 0.5), -sz.y * 0.5 - top_margin_offset)
			body.add_child(spr)
	else:
		var rect := ColorRect.new()
		rect.size = sz
		rect.position = -sz * 0.5
		rect.color = Color("#4a3f37")
		body.add_child(rect)
	
	add_child(body)


func _create_floating_platform(center_pos: Vector2, width: float, one_way: bool = false) -> void:
	var sz := Vector2(width, 10.0)
	var body := _make_static_body(center_pos, sz)
	
	if one_way:
		for child in body.get_children():
			if child is CollisionShape2D:
				child.one_way_collision = true
				child.one_way_collision_margin = 4.0
	
	var use_tex: Texture2D = tex_plat_mid if (width >= 70.0 and tex_plat_mid != null) else (tex_plat_small if tex_plat_small != null else tex_plat_mid)
	if use_tex:
		var spr := Sprite2D.new()
		spr.texture = use_tex
		spr.centered = false
		spr.material = magenta_key_mat
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var t_size: Vector2 = use_tex.get_size()
		var visual_w: float = width + 14.0
		var visual_h: float = 28.0 if width >= 70.0 else 26.0
		spr.scale = Vector2(visual_w / t_size.x, visual_h / t_size.y)
		spr.position = Vector2(-visual_w * 0.5, -sz.y * 0.5 - 4.0)
		body.add_child(spr)
	else:
		var rect := ColorRect.new()
		rect.size = sz
		rect.position = -sz * 0.5
		rect.color = Color("#6b5a4c")
		body.add_child(rect)
	
	add_child(body)


func _create_pillar_column(center_pos: Vector2, sz: Vector2) -> void:
	var body := _make_static_body(center_pos, sz)
	
	if tex_pillar:
		var seg_h: float = 95.0
		var count_y: int = int(ceil(sz.y / seg_h))
		var start_y: float = -sz.y * 0.5
		var t_size: Vector2 = tex_pillar.get_size()
		var visual_w: float = sz.x + 12.0
		for i in range(count_y):
			var piece_h: float = minf(seg_h, sz.y - i * seg_h)
			var spr := Sprite2D.new()
			spr.texture = tex_pillar
			spr.centered = false
			spr.flip_v = (i % 2 == 1)
			spr.material = magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2(visual_w / t_size.x, (piece_h + 4.0) / t_size.y)
			spr.position = Vector2(-visual_w * 0.5, start_y + i * seg_h - 2.0)
			body.add_child(spr)
	else:
		var rect := ColorRect.new()
		rect.size = sz
		rect.position = -sz * 0.5
		rect.color = Color("#3d322b")
		body.add_child(rect)
	
	add_child(body)


func _make_static_body(center_pos: Vector2, sz: Vector2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = center_pos
	body.collision_layer = 0
	body.set_collision_layer_value(2, true)
	
	var shape := CollisionShape2D.new()
	var rect_shape := RectangleShape2D.new()
	rect_shape.size = sz
	shape.shape = rect_shape
	body.add_child(shape)
	return body


func _build_outer_enclosure() -> void:
	var ceil_body := _make_static_body(Vector2(current_room_width * 0.5, 6.0), Vector2(current_room_width, 12.0))
	if tex_ground:
		var seg_w: float = 130.0
		var count_x: int = int(ceil(current_room_width / seg_w)) + 1
		var start_x: float = -current_room_width * 0.5 - 8.0
		var t_size: Vector2 = tex_ground.get_size()
		for i in range(count_x):
			var spr := Sprite2D.new()
			spr.texture = tex_ground
			spr.centered = false
			spr.flip_v = true
			spr.flip_h = (i % 2 == 1)
			spr.material = magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2((seg_w + 14.0) / t_size.x, 28.0 / t_size.y)
			spr.position = Vector2(start_x + i * seg_w, -8.0)
			ceil_body.add_child(spr)
	add_child(ceil_body)
	
	_create_pillar_column(Vector2(4.0, ROOM_HEIGHT * 0.5), Vector2(12.0, ROOM_HEIGHT))
	_create_pillar_column(Vector2(current_room_width - 4.0, ROOM_HEIGHT * 0.5), Vector2(12.0, ROOM_HEIGHT))
	
	var fall_zone := Area2D.new()
	fall_zone.name = "FallHazardZone"
	fall_zone.position = Vector2(current_room_width * 0.5, ROOM_HEIGHT + 36.0)
	fall_zone.collision_layer = 0
	fall_zone.collision_mask = 0
	fall_zone.set_collision_mask_value(1, true)
	fall_zone.set_collision_mask_value(3, true)
	
	var fall_shape := CollisionShape2D.new()
	var fall_rect := RectangleShape2D.new()
	fall_rect.size = Vector2(current_room_width + 400.0, 48.0)
	fall_shape.shape = fall_rect
	fall_zone.add_child(fall_shape)
	fall_zone.body_entered.connect(_on_fall_zone_body_entered)
	add_child(fall_zone)


func _on_fall_zone_body_entered(body: Node) -> void:
	if body.is_in_group("enemies"):
		body.queue_free()
		return
	
	if body.is_in_group("player") and is_instance_valid(player):
		if kill_player_on_fall:
			if player.has_method("take_damage"):
				player.take_damage(9999.0, 0)
			else:
				RunManager.start_new_run()
				get_tree().call_deferred("reload_current_scene")
		else:
			player.velocity = Vector2.ZERO
			player.global_position = last_safe_respawn_pos
			if player.has_method("take_damage"):
				player.take_damage(fall_kill_damage, 0)


# ==============================================================================
# PORTAS, RAMIFICAÇÕES, JOGADOR, INIMIGOS E INTERFACE
# ==============================================================================
func _instantiate_door(pos: Vector2, target_id: int, arrival: String, label_txt: String) -> void:
	var door: Area2D = DOOR_SCENE.instantiate()
	if door.get_script() == null:
		door.set_script(load("res://scripts/room_door.gd"))
	door.position = pos
	add_child(door)
	door.setup_door(target_id, arrival, label_txt)
	door.set_locked(false)
	_stylize_door_with_individual_tex(door, arrival)
	spawned_doors.append(door)


func _stylize_door_with_individual_tex(door: Node2D, arrival: String) -> void:
	for child in door.get_children():
		if child is ColorRect:
			child.visible = false
		elif child is Label:
			child.z_index = 5
			child.position.y = -50.0
			child.add_theme_color_override("font_color", Color("#e6d2b5"))
			child.add_theme_color_override("font_outline_color", Color("#14110f"))
			child.add_theme_constant_override("outline_size", 3)
	
	var is_branch_style: bool = arrival in ["branch", "shortcut_return"] or str(room_data.get("type", "")).to_upper() == "BRANCH_RETURN"
	var use_tex: Texture2D = tex_door_branch if (is_branch_style and tex_door_branch != null) else tex_door_normal
	if not use_tex:
		return
	
	var spr := Sprite2D.new()
	spr.name = "OrganicDoorSprite"
	spr.texture = use_tex
	spr.material = magenta_key_mat
	spr.z_index = -1
	spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	
	var t_size: Vector2 = use_tex.get_size()
	var target_w: float = 46.0
	var target_h: float = 62.0
	spr.scale = Vector2(target_w / t_size.x, target_h / t_size.y)
	spr.position = Vector2(0.0, -22.0)
	door.add_child(spr)


func _set_main_doors_locked(locked: bool) -> void:
	for d in spawned_doors:
		if is_instance_valid(d):
			if d == branch_door:
				d.set_locked(false)
			else:
				d.set_locked(locked)


func _spawn_doors() -> void:
	branch_door = null
	var doors_dict: Dictionary = room_data.get("doors", {})
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	
	if doors_dict.has("left"):
		var target_left: int = int(doors_dict["left"])
		var return_side: String = "right"
		if RunManager.dungeon_rooms.has(target_left):
			var target_doors: Dictionary = RunManager.dungeon_rooms[target_left].get("doors", {})
			if target_doors.get("branch", -1) == RunManager.current_room_id:
				return_side = "branch"
		_instantiate_door(left_door_pos, target_left, return_side, "< S" + str(target_left))
	
	if r_type == "BRANCH_RETURN":
		var return_id: int = int(room_data.get("return_target_id", 0))
		# Envia "branch" como arrival para o jogador nascer exatamente na porta de ramificação da sala de origem
		_instantiate_door(right_door_pos, return_id, "branch", "RETORNO S" + str(return_id) + " >")
	elif doors_dict.has("right"):
		var target_right: int = int(doors_dict["right"])
		_instantiate_door(right_door_pos, target_right, "left", "S" + str(target_right) + " >")
	
	if doors_dict.has("branch"):
		var target_branch: int = int(doors_dict["branch"])
		_instantiate_door(branch_door_pos, target_branch, "left", "^ RAMO S" + str(target_branch))
		branch_door = spawned_doors.back()
		if is_instance_valid(branch_door):
			branch_door.set_locked(false)


func _position_player_at_entry() -> void:
	if not player:
		return
	player.velocity = Vector2.ZERO
	match RunManager.spawn_entry_side:
		"left":
			player.global_position = left_door_pos + Vector2(36.0, -14.0)
		"right":
			player.global_position = right_door_pos + Vector2(-36.0, -14.0)
		"branch":
			if has_branch_spawned and room_data.get("doors", {}).has("branch"):
				player.global_position = branch_door_pos + Vector2(0.0, -14.0)
			else:
				player.global_position = left_door_pos + Vector2(36.0, -14.0)
		_:
			player.global_position = left_door_pos + Vector2(36.0, -14.0)
	
	last_safe_respawn_pos = player.global_position


func _ensure_player_and_hud() -> void:
	var existing_players := get_tree().get_nodes_in_group("player")
	
	if existing_players.size() > 0:
		player = existing_players[0]
		for i in range(1, existing_players.size()):
			existing_players[i].queue_free()
	else:
		player = PLAYER_SCENE.instantiate()
		player.name = "Player"
		add_child(player)
	
	_attach_rubber_hose_art(player, "doctor")
	_configure_character_physics(player, true)
	
	hud_layer = get_node_or_null("HUD")
	if not hud_layer:
		for child in get_children():
			if child is CanvasLayer and not (child is ParallaxBackground):
				hud_layer = child
				break
	if not hud_layer:
		hud_layer = HUD_SCENE.instantiate()
		hud_layer.name = "HUD"
		add_child(hud_layer)


func _configure_character_physics(body: CharacterBody2D, is_player: bool) -> void:
	if not body:
		return
	body.collision_layer = 0
	body.collision_mask = 0
	if is_player:
		body.set_collision_layer_value(1, true)
	else:
		body.set_collision_layer_value(3, true)
	body.set_collision_mask_value(2, true)


func _attach_rubber_hose_art(target: Node, kind: String) -> void:
	if not target:
		return
	for child in target.get_children():
		if child is AnimatedSprite2D or child is Sprite2D:
			return
	if target.get_node_or_null("RubberHoseArt"):
		return
	var drawer := Node2D.new()
	drawer.name = "RubberHoseArt"
	drawer.set_script(DRAWER_SCRIPT)
	drawer.set("character_kind", kind)
	target.add_child(drawer)


func _setup_room_camera() -> void:
	if not player:
		return
	var cam := player.get_node_or_null("RoomCamera") as Camera2D
	if not cam:
		cam = Camera2D.new()
		cam.name = "RoomCamera"
		player.add_child(cam)
	
	cam.enabled = true
	cam.limit_left = 0
	cam.limit_top = 0
	cam.limit_right = int(current_room_width)
	cam.limit_bottom = int(ROOM_HEIGHT)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0


func _process(_delta: float) -> void:
	if is_instance_valid(active_mini_boss) and is_instance_valid(mini_boss_hp_bar):
		var curr_hp = active_mini_boss.get("hp")
		if curr_hp != null:
			mini_boss_hp_bar.value = float(curr_hp)
	elif is_instance_valid(mini_boss_ui_layer):
		mini_boss_ui_layer.queue_free()
		mini_boss_ui_layer = null
	
	if not room_data.get("cleared", false):
		var remaining_enemies: int = get_tree().get_nodes_in_group("enemies").size()
		if remaining_enemies == 0:
			room_data["cleared"] = true
			RunManager.rooms_cleared_in_run += 1
			var is_branch: bool = _is_branched_room()
			var base_reward: int = RunManager.get_room_capsule_reward()
			var reward: int = int(round(float(base_reward) * 2.0)) if is_branch else base_reward
			RunManager.add_capsules(reward)
			if is_branch and is_instance_valid(player) and player.has_method("refill_healing_charges"):
				player.refill_healing_charges()
			_set_main_doors_locked(false)
			


func _physics_process(_delta: float) -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is CharacterBody2D:
			_configure_character_physics(enemy, false)
	
	if is_instance_valid(player):
		player.global_position.x = clampf(player.global_position.x, 18.0, current_room_width - 18.0)


func _restore_player_state() -> void:
	if not player:
		return
	player.refresh_stats_from_run_manager(false)
	if RunManager.player_current_hp > 0.0:
		player.hp = RunManager.player_current_hp
		player.breath = RunManager.player_current_breath
		player.special = RunManager.player_current_special
		player.hp_changed.emit(player.hp, player.max_hp)
		player.breath_changed.emit(player.breath, player.get_effective_max_breath(), player.is_exhausted)
		player.special_changed.emit(player.special, player.max_special)


func _get_best_item_spawn_pos() -> Vector2:
	if safe_item_spawn_points.is_empty():
		return Vector2(current_room_width * 0.5, current_ground_y - 22.0)
	
	var target_x: float = current_room_width * 0.5
	var best_pos: Vector2 = safe_item_spawn_points[0]
	var best_dist: float = absf(best_pos.x - target_x)
	
	for pt in safe_item_spawn_points:
		var d: float = absf(pt.x - target_x)
		if d < best_dist:
			best_dist = d
			best_pos = pt
	
	return best_pos


func _is_branched_room() -> bool:
	var curr_id: int = RunManager.current_room_id
	for r_id in RunManager.dungeon_rooms.keys():
		var d: Dictionary = RunManager.dungeon_rooms[r_id].get("doors", {})
		if int(d.get("branch", -1)) == curr_id:
			return true
	return false


func _populate_room_contents() -> void:
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	var center_pos: Vector2 = _get_best_item_spawn_pos()
	var is_branch: bool = _is_branched_room()
	
	if _is_starting_room() or r_type == "BRANCH_RETURN":
		room_data["cleared"] = true
		_set_main_doors_locked(false)
		return
	
	# Se for uma sala ramificada (e não for BOSS principal), gera o Mini-Boss mutante + recompensa da sala
	if is_branch and r_type != "BOSS":
		if not room_data.get("cleared", false):
			_spawn_branch_mini_boss()
			_set_main_doors_locked(true)
		else:
			_set_main_doors_locked(false)
		
		if r_type == "TOME" and not room_data.get("item_taken", false):
			var tome := PICKUP_SCENE.instantiate()
			var tomes := ["tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral"]
			tome.item_type = tomes[RunManager.current_room_id % tomes.size()]
			tome.position = center_pos
			tome.tree_exited.connect(_mark_room_item_taken)
			add_child(tome)
		elif r_type == "KEY_ITEM" and not room_data.get("item_taken", false):
			var key_item := PICKUP_SCENE.instantiate()
			key_item.item_type = "key_amoxicilina"
			key_item.position = center_pos
			key_item.z_index = 5
			key_item.tree_exited.connect(_mark_room_item_taken)
			add_child(key_item)
			print("[ProceduralRoom] Amoxicilina spawnada na Sala %d em %s" % [RunManager.current_room_id, str(center_pos)])
		return
	
	match r_type:
		"COMBAT":
			if not room_data.get("cleared", false):
				var count: int = clampi(enemy_spawn_points.size(), 6, 14)
				_spawn_random_enemies(count)
				_set_main_doors_locked(true)
			else:
				_set_main_doors_locked(false)
		
		"TOME":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				var tome := PICKUP_SCENE.instantiate()
				var tomes := ["tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral"]
				tome.item_type = tomes[RunManager.current_room_id % tomes.size()]
				tome.position = center_pos
				tome.tree_exited.connect(_mark_room_item_taken)
				add_child(tome)
		
		"KEY_ITEM":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				var key_item := PICKUP_SCENE.instantiate()
				key_item.item_type = "key_amoxicilina"
				key_item.position = center_pos
				key_item.tree_exited.connect(_mark_room_item_taken)
				add_child(key_item)
		
		"GATE":
			room_data["cleared"] = true
			if not room_data.get("barrier_opened", false):
				var barrier := BARRIER_SCENE.instantiate()
				var ceiling_y: float = 0.0
				var floor_y: float = current_ground_y + 16.0
				var full_height: float = maxf(floor_y - ceiling_y, 80.0)
				barrier.position = Vector2(right_door_pos.x - 115.0, ceiling_y + full_height * 0.5)
				barrier.z_index = -1
				barrier.tree_exited.connect(_mark_room_barrier_opened)
				add_child(barrier)
				_stretch_mucus_barrier(barrier, full_height)
		
		"BOSS":
			if not room_data.get("cleared", false):
				_set_main_doors_locked(true)
				var boss := BOSS_SCENE.instantiate()
				if boss.get_script() == null:
					boss.set_script(load("res://scripts/resfriado_boss.gd"))
				boss.position = Vector2(current_room_width * 0.72, current_ground_y - 10.0)
				boss.boss_defeated.connect(_on_boss_defeated)
				boss.position = Vector2(current_room_width * 0.72, current_ground_y - 10.0)
				_apply_enemy_balance_scaling(boss)
				boss.boss_defeated.connect(_on_boss_defeated)
				add_child(boss)
				_attach_rubber_hose_art(boss, "boss")
				_configure_character_physics(boss, false)
			else:
				_spawn_pharmacy_exit()
		
		_:
			room_data["cleared"] = true
			_set_main_doors_locked(false)


func _spawn_branch_mini_boss() -> void:
	var idx: int = rng.randi_range(0, ENEMY_SCENES.size() - 1)
	var kind: String = ENEMY_KINDS[idx]
	var boss_enemy: CharacterBody2D = ENEMY_SCENES[idx].instantiate()
	
	var spawn_pos: Vector2 = _get_best_item_spawn_pos()
	if spawn_pos.x < current_room_width * 0.45:
		spawn_pos = Vector2(current_room_width * 0.65, current_ground_y - 26.0)
	else:
		spawn_pos.y -= 10.0
	
	boss_enemy.position = spawn_pos
	
	var scale_mult: float = 1.85
	boss_enemy.scale = Vector2(scale_mult, scale_mult)
	
	_apply_enemy_balance_scaling(boss_enemy, 4.5, 1.6)
	var boosted_hp: float = float(boss_enemy.get("max_hp")) if boss_enemy.get("max_hp") != null else 180.0
	
	for spd_prop in ["move_speed", "chase_speed", "lunge_speed"]:
		var spd = boss_enemy.get(spd_prop)
		if spd != null:
			boss_enemy.set(spd_prop, float(spd) * 1.15)
	
	for spd_prop in ["move_speed", "chase_speed", "lunge_speed"]:
		var spd = boss_enemy.get(spd_prop)
		if spd != null:
			boss_enemy.set(spd_prop, float(spd) * 1.15)
			
	
	add_child(boss_enemy)
	_attach_rubber_hose_art(boss_enemy, kind)
	_configure_character_physics(boss_enemy, false)
	
	boss_enemy.modulate = Color(1.18, 0.85, 0.85, 1.0)
	
	active_mini_boss = boss_enemy
	_create_mini_boss_ui(kind.to_upper() + " ALFA (MUTAÇÃO)", boosted_hp)


func _create_mini_boss_ui(title_text: String, max_boss_hp: float) -> void:
	mini_boss_ui_layer = CanvasLayer.new()
	add_child(mini_boss_ui_layer)
	
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#e6d6b8"))
	title.scale = Vector2(0.5, 0.5)
	title.position = Vector2(140, 236)
	title.size = Vector2(400, 20)
	mini_boss_ui_layer.add_child(title)
	
	mini_boss_hp_bar = ProgressBar.new()
	mini_boss_hp_bar.show_percentage = false
	mini_boss_hp_bar.max_value = max_boss_hp
	mini_boss_hp_bar.value = max_boss_hp
	mini_boss_hp_bar.position = Vector2(120, 248)
	mini_boss_hp_bar.size = Vector2(240, 8)
	
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1f1a17")
	bg.border_width_left = 1
	bg.border_width_top = 1
	bg.border_width_right = 1
	bg.border_width_bottom = 1
	bg.border_color = Color("#d9c29c")
	
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#b5482a")
	
	mini_boss_hp_bar.add_theme_stylebox_override("background", bg)
	mini_boss_hp_bar.add_theme_stylebox_override("fill", fill)
	mini_boss_ui_layer.add_child(mini_boss_hp_bar)


func _stretch_mucus_barrier(barrier: Node2D, target_height: float) -> void:
	for child in barrier.get_children():
		if child is CollisionShape2D and child.shape is RectangleShape2D:
			var rect := child.shape.duplicate() as RectangleShape2D
			rect.size.y = target_height
			child.shape = rect
			child.position.y = 0.0
		elif child is ColorRect:
			child.size.y = target_height
			child.position.y = -target_height * 0.5
		elif child is Sprite2D and child.texture:
			var tex_h: float = child.texture.get_size().y
			if tex_h > 0.0:
				child.scale.y = target_height / tex_h
				child.position.y = 0.0


func _mark_room_item_taken() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	room_data["item_taken"] = true


func _mark_room_barrier_opened() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	room_data["barrier_opened"] = true
	
func _apply_enemy_balance_scaling(enemy: Node, extra_hp_mult: float = 1.0, extra_dmg_mult: float = 1.0) -> void:
	var hp_mult: float = RunManager.get_enemy_hp_multiplier() * extra_hp_mult
	var dmg_mult: float = RunManager.get_enemy_damage_multiplier() * extra_dmg_mult
	
	var base_hp = enemy.get("max_hp")
	if base_hp != null:
		var scaled_hp: float = round(float(base_hp) * hp_mult)
		enemy.set("max_hp", scaled_hp)
		enemy.set("hp", scaled_hp)
	
	for dmg_prop in ["contact_damage", "ground_slam_damage", "projectile_damage", "attack_damage"]:
		var val = enemy.get(dmg_prop)
		if val != null:
			enemy.set(dmg_prop, float(val) * dmg_mult)


func _spawn_random_enemies(count: int) -> void:
	if enemy_spawn_points.is_empty():
		enemy_spawn_points = [Vector2(current_room_width * 0.5, current_ground_y - 18.0)]
	
	var available_points := enemy_spawn_points.duplicate()
	available_points.shuffle()
	
	var actual_count: int = min(count, available_points.size())
	for i in range(actual_count):
		var idx: int = rng.randi_range(0, ENEMY_SCENES.size() - 1)
		var enemy_scene: PackedScene = ENEMY_SCENES[idx]
		var enemy := enemy_scene.instantiate()
		enemy.position = available_points[i]
		_apply_enemy_balance_scaling(enemy)
		add_child(enemy)
		_attach_rubber_hose_art(enemy, ENEMY_KINDS[idx])
		_configure_character_physics(enemy, false)


func _get_friendly_room_name(r_type: String) -> String:
	match r_type.to_upper():
		"START":
			return "ENTRADA DOS BRÔNQUIOS"
		"KEY_ITEM":
			return "SALA DO ANTIBIÓTICO"
		"TOME":
			return "ARQUIVO MÉDICO"
		"GATE":
			return "BARREIRA DE MUCO"
		"BRANCH_RETURN":
			return "ATALHO CLÍNICO"
		"BOSS":
			return "FOCO DA INFECÇÃO"
		"PHARMACY", "SHOP":
			return "FARMÁCIA DE PLANTÃO"
		_:
			return "CORREDOR BRONQUIAL"


func _create_room_header_ui() -> void:
	room_banner = Label.new()
	var r_type: String = str(room_data.get("type", "COMBAT"))
	var room_title: String = _get_friendly_room_name(r_type)
	room_banner.text = "ZONA %d  —  %s" % [RunManager.current_zone, room_title]
	room_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	room_banner.add_theme_font_size_override("font_size", 16)
	room_banner.add_theme_color_override("font_color", Color("#eadbc0"))
	room_banner.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	room_banner.add_theme_constant_override("outline_size", 4)
	room_banner.scale = Vector2(0.5, 0.5)
	room_banner.size = Vector2(480.0, 24.0)
	room_banner.position = Vector2(120.0, 8.0)
	if hud_layer:
		hud_layer.add_child(room_banner)
	else:
		add_child(room_banner)


func _create_vintage_film_overlay() -> void:
	var film_layer := CanvasLayer.new()
	film_layer.layer = 50
	add_child(film_layer)
	
	var film_rect := ColorRect.new()
	film_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	film_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var mat := ShaderMaterial.new()
	mat.shader = FILM_SHADER
	film_rect.material = mat
	film_layer.add_child(film_rect)


func _on_boss_defeated() -> void:
	room_data["cleared"] = true
	if is_instance_valid(player) and player.has_method("refill_healing_charges"):
		player.refill_healing_charges()
	_set_main_doors_locked(false)
	_spawn_pharmacy_exit()


func _spawn_pharmacy_exit() -> void:
	var pharm_door: Area2D = DOOR_SCENE.instantiate()
	if pharm_door.get_script() == null:
		pharm_door.set_script(load("res://scripts/room_door.gd"))
	pharm_door.position = right_door_pos
	add_child(pharm_door)
	pharm_door.setup_door(-1, "left", "FARMACIA >")
	_stylize_door_with_individual_tex(pharm_door, "left")
	pharm_door.body_entered.connect(_on_pharmacy_door_entered)


func _on_pharmacy_door_entered(body: Node) -> void:
	if body.is_in_group("player"):
		if player:
			RunManager.player_current_hp = player.hp
			RunManager.player_current_breath = player.breath
			RunManager.player_current_special = player.special
		get_tree().call_deferred("change_scene_to_file", "res://scenes/rooms/pharmacy_room.tscn")


func _setup_room_background() -> void:
	if get_node_or_null("RoomBackgroundLayer"):
		return
	
	var bg_tex: Texture2D = _find_tile_tex("lung_background")
	if not bg_tex:
		return
	
	var tex_size: Vector2 = bg_tex.get_size()
	if tex_size.x <= 0 or tex_size.y <= 0:
		return
	
	var view_h: float = get_viewport_rect().size.y
	if view_h <= 0.0:
		view_h = 270.0
	
	var scale_factor: float = view_h / tex_size.y
	var single_w: float = tex_size.x * scale_factor
	
	var parallax_bg := ParallaxBackground.new()
	parallax_bg.name = "RoomBackgroundLayer"
	parallax_bg.layer = -20
	add_child(parallax_bg)
	
	var back_fill := ColorRect.new()
	back_fill.color = Color("#16120f")
	back_fill.size = Vector2(2400, 1200)
	back_fill.position = Vector2(-200, -200)
	
	var parallax_layer := ParallaxLayer.new()
	parallax_layer.motion_scale = Vector2(0.18, 0.0)
	parallax_layer.motion_mirroring = Vector2(single_w * 2.0, 0.0)
	parallax_bg.add_child(parallax_layer)
	parallax_layer.add_child(back_fill)
	
	for ix in range(2):
		var spr := Sprite2D.new()
		spr.texture = bg_tex
		spr.centered = false
		spr.flip_h = (ix == 1)
		spr.position = Vector2(ix * single_w, 0.0)
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		spr.scale = Vector2(scale_factor, scale_factor)
		spr.modulate = Color(0.62, 0.57, 0.52, 1.0)
		parallax_layer.add_child(spr)
		
func _snap_camera_to_room() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	
	var cam: Camera2D = get_viewport().get_camera_2d()
	if not cam:
		var players: Array[Node] = get_tree().get_nodes_in_group("player")
		if not players.is_empty():
			cam = players[0].find_child("*", true, false) as Camera2D
	
	if is_instance_valid(cam):
		cam.anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
		cam.offset = Vector2.ZERO
		cam.make_current()
		cam.force_update_scroll()
		cam.reset_smoothing()
