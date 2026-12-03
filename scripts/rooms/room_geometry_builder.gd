class_name RoomGeometryBuilder
extends RefCounted

enum SegmentType {
	FLAT_GROUND,
	PIT,
	STAIRS,
	FLOATING_PLATFORMS,
	PILLARS
}

var room: Node2D
var visuals: RoomVisualsFactory
var rng: RandomNumberGenerator
var cfg: Dictionary

var room_width: float = 960.0
var ground_y: float = 385.0
var left_door_pos: Vector2 = Vector2(52.0, 385.0)
var right_door_pos: Vector2 = Vector2(908.0, 385.0)
var branch_door_pos: Vector2 = Vector2(480.0, 220.0)
var last_safe_respawn_pos: Vector2 = Vector2(92.0, 360.0)
var has_branch_spawned: bool = false
var enemy_spawn_points: Array[Vector2] = []
var safe_item_spawn_points: Array[Vector2] = []


func _init(target_room: Node2D, visuals_factory: RoomVisualsFactory, random_gen: RandomNumberGenerator, config: Dictionary) -> void:
	room = target_room
	visuals = visuals_factory
	rng = random_gen
	cfg = config


# Constrói a geometria da sala de acordo com o tipo (fixa ou procedural por segmentos).
func build_room(room_type: String, is_start: bool, has_branch: bool, fall_callback: Callable) -> void:
	enemy_spawn_points.clear()
	safe_item_spawn_points.clear()
	has_branch_spawned = false
	
	var room_h: float = cfg["room_height"]
	var safe_min_y: float = clampf(minf(cfg["min_ground_y"], cfg["max_ground_y"]), 150.0, room_h - 60.0)
	var safe_max_y: float = clampf(maxf(cfg["min_ground_y"], cfg["max_ground_y"]), safe_min_y, room_h - 20.0)
	
	if room_type == "BRANCH_RETURN":
		_build_flat_preset_room(560.0, safe_max_y)
	elif is_start:
		var total_w: float = maxf(cfg["start_zone_length"] + cfg["end_zone_length"], 480.0)
		_build_flat_preset_room(total_w, safe_max_y)
		branch_door_pos = Vector2(room_width * 0.5, ground_y - 16.0)
		has_branch_spawned = has_branch
	elif room_type == "BOSS":
		_build_flat_preset_room(960.0, safe_max_y)
		create_floating_platform(Vector2(480.0, ground_y - 78.0), 86.0)
	elif room_type == "GATE":
		_build_flat_preset_room(960.0, safe_max_y)
		create_floating_platform(Vector2(280.0, ground_y - 58.0), 76.0)
		create_floating_platform(Vector2(540.0, ground_y - 84.0), 88.0)
	else:
		_build_procedural_segments(safe_min_y, safe_max_y, has_branch)
	
	_build_outer_enclosure(fall_callback)


func _build_flat_preset_room(width: float, floor_y: float) -> void:
	ground_y = floor_y
	room_width = width
	create_ground_block(0.0, room_width, ground_y, cfg["ground_thickness"])
	left_door_pos = Vector2(52.0, ground_y - 16.0)
	right_door_pos = Vector2(room_width - 52.0, ground_y - 16.0)
	last_safe_respawn_pos = Vector2(92.0, ground_y - 24.0)
	safe_item_spawn_points.append(Vector2(room_width * 0.5, ground_y - 22.0))


func _build_procedural_segments(min_y: float, max_y: float, has_branch: bool) -> void:
	var cursor_x: float = 0.0
	ground_y = clampf(max_y - 12.0, min_y, max_y)
	
	var init_len: float = maxf(cfg["start_zone_length"], 150.0)
	create_ground_block(cursor_x, init_len, ground_y, cfg["ground_thickness"])
	left_door_pos = Vector2(52.0, ground_y - 16.0)
	last_safe_respawn_pos = Vector2(92.0, ground_y - 24.0)
	cursor_x += init_len
	
	var total_segments: int = maxi(cfg["segment_count"], 2)
	var last_type: int = -1
	var branch_target_idx: int = total_segments / 2
	
	for i in range(total_segments):
		var difficulty: float = clampf(float(i) / float(maxi(total_segments - 1, 1)), 0.0, 1.0)
		var seg_type: SegmentType = _pick_next_segment_type(last_type)
		last_type = seg_type
		
		cursor_x = _append_segment(seg_type, cursor_x, difficulty, min_y, max_y)
		cursor_x = _append_safe_connector(cursor_x)
		
		if has_branch and not has_branch_spawned and i >= branch_target_idx:
			var connector_len: float = maxf(cfg["safe_connector_length"], 85.0)
			_place_branch_platform(cursor_x - connector_len * 0.5)
		
		if (i + 1) % 4 == 0 and (i + 1) < total_segments:
			cursor_x = _append_rest_zone(cursor_x)
	
	var final_len: float = maxf(cfg["end_zone_length"], 150.0)
	create_ground_block(cursor_x, final_len, ground_y, cfg["ground_thickness"])
	right_door_pos = Vector2(cursor_x + final_len - 52.0, ground_y - 16.0)
	safe_item_spawn_points.append(Vector2(cursor_x + final_len * 0.4, ground_y - 22.0))
	
	if has_branch and not has_branch_spawned:
		_place_branch_platform(cursor_x + final_len * 0.45)
	
	room_width = maxf(cursor_x + final_len, 480.0)


func _append_segment(seg_type: SegmentType, start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	match seg_type:
		SegmentType.FLAT_GROUND: return _generate_flat_ground(start_x, difficulty, min_y, max_y)
		SegmentType.PIT: return _generate_pit(start_x, difficulty, min_y, max_y)
		SegmentType.STAIRS: return _generate_stairs(start_x, difficulty, min_y, max_y)
		SegmentType.FLOATING_PLATFORMS: return _generate_floating_platforms(start_x, difficulty, min_y, max_y)
		SegmentType.PILLARS: return _generate_pillars(start_x, difficulty, min_y, max_y)
	return start_x


func _append_safe_connector(start_x: float) -> float:
	var length: float = maxf(cfg["safe_connector_length"], 85.0)
	create_ground_block(start_x, length, ground_y, cfg["ground_thickness"])
	enemy_spawn_points.append(Vector2(start_x + length * 0.35, ground_y - 18.0))
	enemy_spawn_points.append(Vector2(start_x + length * 0.72, ground_y - 18.0))
	safe_item_spawn_points.append(Vector2(start_x + length * 0.5, ground_y - 22.0))
	return start_x + length


func _append_rest_zone(start_x: float) -> float:
	var length: float = maxf(cfg["rest_zone_length"], 180.0)
	create_ground_block(start_x, length, ground_y, cfg["ground_thickness"])
	enemy_spawn_points.append(Vector2(start_x + length * 0.5, ground_y - 18.0))
	safe_item_spawn_points.append(Vector2(start_x + length * 0.5, ground_y - 22.0))
	return start_x + length


func _place_branch_platform(center_x: float) -> void:
	var clearance_h: float = clampf(cfg["max_jump_height_y"] * 0.92, 62.0, 66.0)
	var plat_y: float = clampf(ground_y - clearance_h, 95.0, ground_y - 62.0)
	create_floating_platform(Vector2(center_x, plat_y), 76.0, true)
	branch_door_pos = Vector2(center_x, plat_y - 16.0)
	has_branch_spawned = true


func _pick_next_segment_type(previous_type: int) -> SegmentType:
	var candidates: Array[SegmentType] = []
	for t in [SegmentType.FLAT_GROUND, SegmentType.PIT, SegmentType.STAIRS, SegmentType.FLOATING_PLATFORMS, SegmentType.PILLARS]:
		if int(t) != previous_type:
			candidates.append(t)
	return candidates[rng.randi_range(0, candidates.size() - 1)]


func _generate_flat_ground(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var length: float = rng.randf_range(120.0, 220.0) * lerpf(1.15, 0.85, difficulty)
	var max_step: float = cfg["max_jump_height_y"] * 0.75
	ground_y = clampf(ground_y + rng.randf_range(-max_step, max_step), min_y, max_y)
	
	create_ground_block(start_x, length, ground_y, cfg["ground_thickness"])
	enemy_spawn_points.append(Vector2(start_x + length * 0.30, ground_y - 18.0))
	enemy_spawn_points.append(Vector2(start_x + length * 0.72, ground_y - 18.0))
	safe_item_spawn_points.append(Vector2(start_x + length * 0.5, ground_y - 22.0))
	return start_x + length


func _generate_pit(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var max_dist: float = cfg["max_jump_distance_x"]
	var max_h: float = cfg["max_jump_height_y"]
	var gap_width: float = clampf(rng.randf_range(max_dist * lerpf(0.32, 0.55, difficulty), max_dist * lerpf(0.50, 0.80, difficulty)), 32.0, max_dist * 0.80)
	
	var next_y: float = clampf(ground_y + rng.randf_range(-max_h * 0.65, max_h * 0.65), min_y, max_y)
	if next_y < ground_y:
		var climb_ratio: float = (ground_y - next_y) / maxf(max_h, 1.0)
		gap_width = minf(gap_width, max_dist * (0.80 - climb_ratio * 0.25))
	
	ground_y = next_y
	return start_x + gap_width


func _generate_stairs(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var steps: int = rng.randi_range(3, 5)
	var step_w: float = lerpf(78.0, 56.0, difficulty)
	var max_step_h: float = cfg["max_jump_height_y"] * 0.72
	var step_h: float = clampf(rng.randf_range(22.0, max_step_h), 18.0, max_step_h)
	
	var going_up: bool = rng.randf() > 0.5
	if ground_y - (step_h * steps) < min_y:
		going_up = false
	elif ground_y + (step_h * steps) > max_y:
		going_up = true
	
	var dir_sign: float = -1.0 if going_up else 1.0
	var cursor_x: float = start_x
	
	for s in range(steps):
		ground_y = clampf(ground_y + dir_sign * step_h, min_y, max_y)
		create_ground_block(cursor_x, step_w + 10.0, ground_y, cfg["ground_thickness"])
		if s == 1 or s == steps - 1:
			enemy_spawn_points.append(Vector2(cursor_x + step_w * 0.5, ground_y - 18.0))
		if s == steps / 2:
			safe_item_spawn_points.append(Vector2(cursor_x + step_w * 0.5, ground_y - 22.0))
		cursor_x += step_w
	
	return cursor_x


func _generate_floating_platforms(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var count: int = rng.randi_range(2, 4) if difficulty < 0.5 else rng.randi_range(3, 5)
	var max_dist: float = cfg["max_jump_distance_x"]
	var max_h: float = cfg["max_jump_height_y"]
	var cursor_x: float = start_x
	var prev_y: float = ground_y
	
	for p in range(count):
		var plat_w: float = lerpf(84.0, 56.0, difficulty)
		var gap: float = clampf(rng.randf_range(max_dist * lerpf(0.28, 0.48, difficulty), max_dist * lerpf(0.45, 0.78, difficulty)), 28.0, max_dist * 0.80)
		var plat_y: float = clampf(prev_y + rng.randf_range(-max_h * 0.72, max_h * 0.58), min_y - 35.0, max_y - 10.0)
		
		var center_x: float = cursor_x + gap + plat_w * 0.5
		create_floating_platform(Vector2(center_x, plat_y), plat_w)
		if p >= 1:
			enemy_spawn_points.append(Vector2(center_x, plat_y - 16.0))
		
		cursor_x += gap + plat_w
		prev_y = plat_y
	
	var exit_gap: float = clampf(max_dist * lerpf(0.35, 0.72, difficulty), 30.0, max_dist * 0.80)
	ground_y = clampf(prev_y + rng.randf_range(-max_h * 0.5, max_h * 0.7), min_y, max_y)
	return cursor_x + exit_gap


func _generate_pillars(start_x: float, difficulty: float, min_y: float, max_y: float) -> float:
	var count: int = rng.randi_range(3, 4) if difficulty < 0.5 else rng.randi_range(4, 6)
	var pillar_w: float = lerpf(32.0, 22.0, difficulty)
	var max_dist: float = cfg["max_jump_distance_x"]
	var max_h: float = cfg["max_jump_height_y"]
	var cursor_x: float = start_x
	var prev_top_y: float = ground_y
	
	for k in range(count):
		var gap: float = clampf(rng.randf_range(max_dist * lerpf(0.30, 0.50, difficulty), max_dist * lerpf(0.48, 0.78, difficulty)), 30.0, max_dist * 0.80)
		var top_y: float = clampf(prev_top_y + rng.randf_range(-max_h * 0.72, max_h * 0.72), min_y - 20.0, max_y - 18.0)
		var pillar_h: float = maxf((cfg["room_height"] + 24.0) - top_y, 40.0)
		
		create_pillar_column(Vector2(cursor_x + gap + pillar_w * 0.5, top_y + pillar_h * 0.5), Vector2(pillar_w, pillar_h))
		cursor_x += gap + pillar_w
		prev_top_y = top_y
	
	var exit_gap: float = clampf(max_dist * lerpf(0.35, 0.72, difficulty), 30.0, max_dist * 0.80)
	ground_y = clampf(prev_top_y + rng.randf_range(-max_h * 0.5, max_h * 0.7), min_y, max_y)
	return cursor_x + exit_gap


func create_ground_block(start_x: float, width: float, top_y: float, thickness: float) -> void:
	if width <= 1.0:
		return
	var col_h: float = maxf(thickness, 16.0)
	var sz := Vector2(width, col_h)
	var body := _make_static_body(Vector2(start_x + width * 0.5, top_y + col_h * 0.5), sz)
	
	if visuals.tex_ground:
		var t_size: Vector2 = visuals.tex_ground.get_size()
		var count_x: int = maxi(int(round(width / 125.0)), 1)
		var step_w: float = width / float(count_x)
		var piece_w: float = step_w + 18.0
		var visual_h: float = clampf(piece_w * (t_size.y / maxf(t_size.x, 1.0)), maxf(col_h + 28.0, 56.0), 92.0)
		
		for i in range(count_x):
			var spr := Sprite2D.new()
			spr.texture = visuals.tex_ground
			spr.centered = false
			spr.material = visuals.magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2(piece_w / t_size.x, visual_h / t_size.y)
			spr.position = Vector2(-sz.x * 0.5 + i * step_w - 9.0, -sz.y * 0.5 - visual_h * 0.1)
			body.add_child(spr)
	else:
		_add_fallback_rect(body, sz, Color("#4a3f37"))
	
	room.add_child(body)


func create_floating_platform(center_pos: Vector2, width: float, one_way: bool = false) -> void:
	var sz := Vector2(width, 10.0)
	var body := _make_static_body(center_pos, sz)
	if one_way:
		var col := body.get_child(0) as CollisionShape2D
		col.one_way_collision = true
		col.one_way_collision_margin = 4.0
	
	var use_tex: Texture2D = visuals.tex_plat_mid if (width >= 70.0 and visuals.tex_plat_mid) else (visuals.tex_plat_small if visuals.tex_plat_small else visuals.tex_plat_mid)
	if use_tex:
		var spr := Sprite2D.new()
		spr.texture = use_tex
		spr.centered = false
		spr.material = visuals.magenta_key_mat
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		var t_size: Vector2 = use_tex.get_size()
		var visual_w: float = width + 14.0
		var visual_h: float = 28.0 if width >= 70.0 else 26.0
		spr.scale = Vector2(visual_w / t_size.x, visual_h / t_size.y)
		spr.position = Vector2(-visual_w * 0.5, -sz.y * 0.5 - 4.0)
		body.add_child(spr)
	else:
		_add_fallback_rect(body, sz, Color("#6b5a4c"))
	
	room.add_child(body)


func create_pillar_column(center_pos: Vector2, sz: Vector2) -> void:
	var body := _make_static_body(center_pos, sz)
	if visuals.tex_pillar:
		var seg_h: float = 95.0
		var count_y: int = int(ceil(sz.y / seg_h))
		var t_size: Vector2 = visuals.tex_pillar.get_size()
		var visual_w: float = sz.x + 12.0
		for i in range(count_y):
			var piece_h: float = minf(seg_h, sz.y - i * seg_h)
			var spr := Sprite2D.new()
			spr.texture = visuals.tex_pillar
			spr.centered = false
			spr.flip_v = (i % 2 == 1)
			spr.material = visuals.magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2(visual_w / t_size.x, (piece_h + 4.0) / t_size.y)
			spr.position = Vector2(-visual_w * 0.5, -sz.y * 0.5 + i * seg_h - 2.0)
			body.add_child(spr)
	else:
		_add_fallback_rect(body, sz, Color("#3d322b"))
	
	room.add_child(body)


func _build_outer_enclosure(fall_callback: Callable) -> void:
	var room_h: float = cfg["room_height"]
	var ceil_body := _make_static_body(Vector2(room_width * 0.5, 6.0), Vector2(room_width, 12.0))
	if visuals.tex_ground:
		var seg_w: float = 130.0
		var count_x: int = int(ceil(room_width / seg_w)) + 1
		var t_size: Vector2 = visuals.tex_ground.get_size()
		for i in range(count_x):
			var spr := Sprite2D.new()
			spr.texture = visuals.tex_ground
			spr.centered = false
			spr.flip_v = true
			spr.flip_h = (i % 2 == 1)
			spr.material = visuals.magenta_key_mat
			spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			spr.scale = Vector2((seg_w + 14.0) / t_size.x, 28.0 / t_size.y)
			spr.position = Vector2(-room_width * 0.5 - 8.0 + i * seg_w, -8.0)
			ceil_body.add_child(spr)
	room.add_child(ceil_body)
	
	create_pillar_column(Vector2(4.0, room_h * 0.5), Vector2(12.0, room_h))
	create_pillar_column(Vector2(room_width - 4.0, room_h * 0.5), Vector2(12.0, room_h))
	
	var fall_zone := Area2D.new()
	fall_zone.name = "FallHazardZone"
	fall_zone.position = Vector2(room_width * 0.5, room_h + 36.0)
	fall_zone.collision_layer = 0
	fall_zone.collision_mask = 0
	fall_zone.set_collision_mask_value(1, true)
	fall_zone.set_collision_mask_value(3, true)
	
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(room_width + 400.0, 48.0)
	shape.shape = rect
	fall_zone.add_child(shape)
	fall_zone.body_entered.connect(fall_callback)
	room.add_child(fall_zone)


func _make_static_body(center_pos: Vector2, sz: Vector2) -> StaticBody2D:
	var body := StaticBody2D.new()
	body.position = center_pos
	body.collision_layer = 0
	body.set_collision_layer_value(2, true)
	
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = sz
	shape.shape = rect
	body.add_child(shape)
	return body


func _add_fallback_rect(parent: Node, sz: Vector2, color: Color) -> void:
	var rect := ColorRect.new()
	rect.size = sz
	rect.position = -sz * 0.5
	rect.color = color
	parent.add_child(rect)
