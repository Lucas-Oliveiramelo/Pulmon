extends Control

const DISPLAY_WIDTH: float = 72.0
const DISPLAY_HEIGHT: float = 52.0
const SUPERSAMPLE: float = 2.5 
const MAP_RIGHT_MARGIN: float = 60.0
const MAP_TOP: float = 5.0
const INNER_PAD: float = 14.0

const MIN_READABLE_SCALE: float = 0.14
const MAX_SCALE: float = 0.58

var pulse_time: float = 0.0
var cached_scene_id: int = -1
var rescan_timer: float = 0.0

# Renderização em alta resolução suavizada
var sub_viewport: SubViewport
var canvas_drawer: Control
var viewport_tex_rect: TextureRect

# Geometria estática extraída da sala atual (em coordenadas globais)
var solid_rects: Array[Rect2] = []
var platform_rects: Array[Rect2] = []
var solid_polys: Array[PackedVector2Array] = []
var door_nodes: Array[Node2D] = []
var room_bounds: Rect2 = Rect2()
var has_bounds: bool = false

# Transformação mundo -> minimapa
var map_scale: float = 0.30
var focus_world: Vector2 = Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 50
	_setup_hd_canvas()
	_update_bounds()
	_scan_current_room()
	rescan_timer = 0.25


func _setup_hd_canvas() -> void:
	sub_viewport = SubViewport.new()
	sub_viewport.size = Vector2i(int(DISPLAY_WIDTH * SUPERSAMPLE), int(DISPLAY_HEIGHT * SUPERSAMPLE))
	sub_viewport.transparent_bg = true
	sub_viewport.msaa_2d = Viewport.MSAA_4X
	sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(sub_viewport)
	
	canvas_drawer = Control.new()
	canvas_drawer.size = Vector2(sub_viewport.size)
	canvas_drawer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas_drawer.draw.connect(_on_canvas_draw)
	sub_viewport.add_child(canvas_drawer)
	
	viewport_tex_rect = TextureRect.new()
	viewport_tex_rect.texture = sub_viewport.get_texture()
	viewport_tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	viewport_tex_rect.stretch_mode = TextureRect.STRETCH_SCALE
	viewport_tex_rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	viewport_tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewport_tex_rect.size = Vector2(DISPLAY_WIDTH, DISPLAY_HEIGHT)
	add_child(viewport_tex_rect)


func _update_bounds() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 0.0 or vp_size.y <= 0.0:
		vp_size = Vector2(480.0, 270.0)
	size = Vector2(DISPLAY_WIDTH, DISPLAY_HEIGHT)
	position = Vector2(vp_size.x - DISPLAY_WIDTH - MAP_RIGHT_MARGIN, MAP_TOP)
	if viewport_tex_rect:
		viewport_tex_rect.size = size


func _process(delta: float) -> void:
	pulse_time += delta
	_update_bounds()
	
	var scene: Node = get_tree().current_scene
	if scene:
		var sid: int = scene.get_instance_id()
		if sid != cached_scene_id:
			cached_scene_id = sid
			_scan_current_room()
			rescan_timer = 0.25
		elif rescan_timer > 0.0:
			rescan_timer -= delta
			if rescan_timer <= 0.0:
				_scan_current_room()
	
	if canvas_drawer:
		canvas_drawer.queue_redraw()


# ==========================================================
# VARREDURA DA GEOMETRIA E ESTRUTURAS DA SALA ATUAL
# ==========================================================
func _scan_current_room() -> void:
	solid_rects.clear()
	platform_rects.clear()
	solid_polys.clear()
	door_nodes.clear()
	has_bounds = false
	room_bounds = Rect2()
	
	var scene: Node = get_tree().current_scene
	if not scene:
		return
	
	_collect_node_recursive(scene)
	
	var player: Node2D = _get_player()
	if player:
		_expand_bounds_point(player.global_position)


func _collect_node_recursive(node: Node) -> void:
	if node == self or node is CanvasLayer or node is ParallaxBackground:
		return
	
	if node is Node2D and _is_door_node(node):
		door_nodes.append(node as Node2D)
		_expand_bounds_point((node as Node2D).global_position)
		return
	
	if node is TileMapLayer:
		_extract_tilemap_layer(node as TileMapLayer)
	elif node is TileMap:
		_extract_legacy_tilemap(node as TileMap)
	elif node is StaticBody2D:
		_extract_static_body(node as StaticBody2D)
		return
	
	for child: Node in node.get_children():
		_collect_node_recursive(child)


func _is_door_node(node: Node) -> bool:
	if node.is_in_group("doors") or node.is_in_group("room_doors"):
		return true
	var n_low: String = node.name.to_lower()
	if "door" in n_low or "porta" in n_low:
		if node is Area2D or node is Node2D:
			var sc: Variant = node.get_script()
			if sc != null or node is Area2D:
				return true
	var script_res: Variant = node.get_script()
	if script_res is Script:
		var path_low: String = (script_res as Script).resource_path.to_lower()
		if "room_door" in path_low or "door" in path_low:
			return true
	return false


func _extract_static_body(body: StaticBody2D) -> void:
	var body_name_low: String = body.name.to_lower()
	var name_is_platform: bool = ("plat" in body_name_low) or ("oneway" in body_name_low) or ("one_way" in body_name_low)
	
	for child: Node in body.get_children():
		if child is CollisionShape2D:
			var cs: CollisionShape2D = child as CollisionShape2D
			if cs.disabled or cs.shape == null:
				continue
			var is_plat: bool = cs.one_way_collision or name_is_platform
			if cs.shape is RectangleShape2D:
				var r: Rect2 = _shape_rect_to_global(cs, (cs.shape as RectangleShape2D).size)
				_add_geometry_rect(r, is_plat)
			elif cs.shape is SegmentShape2D:
				var seg: SegmentShape2D = cs.shape as SegmentShape2D
				var p1: Vector2 = cs.global_transform * seg.a
				var p2: Vector2 = cs.global_transform * seg.b
				var min_p := Vector2(minf(p1.x, p2.x), minf(p1.y, p2.y))
				var sz := Vector2(maxf(absf(p2.x - p1.x), 4.0), maxf(absf(p2.y - p1.y), 4.0))
				_add_geometry_rect(Rect2(min_p, sz), is_plat)
		elif child is CollisionPolygon2D:
			var cp: CollisionPolygon2D = child as CollisionPolygon2D
			if cp.disabled or cp.polygon.size() < 3:
				continue
			var pts := PackedVector2Array()
			for pt: Vector2 in cp.polygon:
				var gpt: Vector2 = cp.global_transform * pt
				pts.append(gpt)
				_expand_bounds_point(gpt)
			solid_polys.append(pts)


func _shape_rect_to_global(node: Node2D, shape_size: Vector2) -> Rect2:
	var half: Vector2 = shape_size * 0.5
	var xf: Transform2D = node.global_transform
	var c0: Vector2 = xf * Vector2(-half.x, -half.y)
	var c1: Vector2 = xf * Vector2(half.x, -half.y)
	var c2: Vector2 = xf * Vector2(half.x, half.y)
	var c3: Vector2 = xf * Vector2(-half.x, half.y)
	
	var min_x: float = minf(minf(c0.x, c1.x), minf(c2.x, c3.x))
	var max_x: float = maxf(maxf(c0.x, c1.x), maxf(c2.x, c3.x))
	var min_y: float = minf(minf(c0.y, c1.y), minf(c2.y, c3.y))
	var max_y: float = maxf(maxf(c0.y, c1.y), maxf(c2.y, c3.y))
	return Rect2(Vector2(min_x, min_y), Vector2(max_x - min_x, max_y - min_y))


func _extract_tilemap_layer(layer: TileMapLayer) -> void:
	if not layer.enabled or layer.tile_set == null:
		return
	var used: Array[Vector2i] = layer.get_used_cells()
	if used.is_empty():
		return
	
	var tile_sz: Vector2 = Vector2(layer.tile_set.tile_size)
	var name_low: String = layer.name.to_lower()
	var is_plat: bool = ("plat" in name_low) or ("oneway" in name_low)
	
	var rows: Dictionary = {}
	for cell: Vector2i in used:
		if not rows.has(cell.y):
			var arr: Array[int] = []
			rows[cell.y] = arr
		(rows[cell.y] as Array[int]).append(cell.x)
	
	for y_key in rows.keys():
		var y: int = int(y_key)
		var xs: Array[int] = rows[y_key] as Array[int]
		xs.sort()
		var run_start: int = xs[0]
		var run_prev: int = xs[0]
		
		for i in range(1, xs.size()):
			var x: int = xs[i]
			if x == run_prev + 1:
				run_prev = x
			else:
				_add_tile_span_layer(layer, tile_sz, run_start, run_prev, y, is_plat)
				run_start = x
				run_prev = x
		_add_tile_span_layer(layer, tile_sz, run_start, run_prev, y, is_plat)


func _add_tile_span_layer(layer: TileMapLayer, tile_sz: Vector2, x_start: int, x_end: int, y: int, is_plat: bool) -> void:
	var p1: Vector2 = layer.to_global(layer.map_to_local(Vector2i(x_start, y)) - tile_sz * 0.5)
	var p2: Vector2 = layer.to_global(layer.map_to_local(Vector2i(x_end, y)) + tile_sz * 0.5)
	var rect := Rect2(
		Vector2(minf(p1.x, p2.x), minf(p1.y, p2.y)),
		Vector2(absf(p2.x - p1.x), absf(p2.y - p1.y))
	)
	_add_geometry_rect(rect, is_plat)


func _extract_legacy_tilemap(tm: TileMap) -> void:
	if tm.tile_set == null:
		return
	var tile_sz: Vector2 = Vector2(tm.tile_set.tile_size)
	for layer_idx in range(tm.get_layers_count()):
		var used: Array[Vector2i] = tm.get_used_cells(layer_idx)
		for cell: Vector2i in used:
			var p1: Vector2 = tm.to_global(tm.map_to_local(cell) - tile_sz * 0.5)
			var p2: Vector2 = tm.to_global(tm.map_to_local(cell) + tile_sz * 0.5)
			var rect := Rect2(
				Vector2(minf(p1.x, p2.x), minf(p1.y, p2.y)),
				Vector2(absf(p2.x - p1.x), absf(p2.y - p1.y))
			)
			_add_geometry_rect(rect, false)


func _add_geometry_rect(r: Rect2, is_platform: bool) -> void:
	if r.size.x <= 0.1 or r.size.y <= 0.1:
		return
	if is_platform:
		platform_rects.append(r)
	else:
		solid_rects.append(r)
	_expand_bounds_rect(r)


func _expand_bounds_rect(r: Rect2) -> void:
	if not has_bounds:
		room_bounds = r
		has_bounds = true
	else:
		room_bounds = room_bounds.merge(r)


func _expand_bounds_point(p: Vector2) -> void:
	_expand_bounds_rect(Rect2(p - Vector2(16.0, 16.0), Vector2(32.0, 32.0)))


func _get_player() -> Node2D:
	var players: Array[Node] = get_tree().get_nodes_in_group("player")
	if not players.is_empty() and is_instance_valid(players[0]) and players[0] is Node2D:
		return players[0] as Node2D
	return null


# ==========================================================
# PROJEÇÃO E RENDERIZAÇÃO RUBBER HOSE / ANOS 1930
# ==========================================================
func _compute_camera_projection(inner: Rect2, player: Node2D) -> void:
	var bounds: Rect2 = room_bounds
	if not has_bounds or bounds.size.x < 10.0 or bounds.size.y < 10.0:
		var center: Vector2 = player.global_position if player else Vector2(240.0, 135.0)
		bounds = Rect2(center - Vector2(240.0, 135.0), Vector2(480.0, 270.0))
	
	var fit_x: float = inner.size.x / maxf(bounds.size.x, 1.0)
	var fit_y: float = inner.size.y / maxf(bounds.size.y, 1.0)
	var fit_scale: float = minf(fit_x, fit_y)
	
	if fit_scale >= MIN_READABLE_SCALE:
		map_scale = minf(fit_scale, MAX_SCALE)
		focus_world = bounds.get_center()
	else:
		map_scale = MIN_READABLE_SCALE
		var half_view: Vector2 = (inner.size * 0.5) / map_scale
		var target: Vector2 = player.global_position if player else bounds.get_center()
		var min_fx: float = bounds.position.x + half_view.x
		var max_fx: float = bounds.end.x - half_view.x
		var min_fy: float = bounds.position.y + half_view.y
		var max_fy: float = bounds.end.y - half_view.y
		
		focus_world.x = clampf(target.x, min_fx, max_fx) if min_fx <= max_fx else bounds.get_center().x
		focus_world.y = clampf(target.y, min_fy, max_fy) if min_fy <= max_fy else bounds.get_center().y


func _world_to_map(world_pos: Vector2, inner: Rect2) -> Vector2:
	return inner.get_center() + (world_pos - focus_world) * map_scale


func _world_rect_to_map(r: Rect2, inner: Rect2) -> Rect2:
	var tl: Vector2 = _world_to_map(r.position, inner)
	var sz: Vector2 = r.size * map_scale
	return Rect2(tl, Vector2(maxf(sz.x, 3.5), maxf(sz.y, 3.5)))


func _draw_rounded_panel(c: Control, rect: Rect2, radius: float, fill: Color, border: Color, border_w: float) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(int(round(border_w)))
	sb.set_corner_radius_all(int(round(radius)))
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 1.5
	c.draw_style_box(sb, rect)


func _on_canvas_draw() -> void:
	var c: Control = canvas_drawer
	var sz: Vector2 = c.size
	var inner := Rect2(INNER_PAD, INNER_PAD, sz.x - INNER_PAD * 2.0, sz.y - INNER_PAD * 2.0)
	var player: Node2D = _get_player()
	_compute_camera_projection(inner, player)
	
	var ink := Color("#120d0a")
	var cream := Color("#eadbc0")
	var parchment := Color("#d9c29c")
	
	# 1. Cartão estilo prancheta/pergaminho anos 1930 com cantos suaves
	_draw_rounded_panel(c, Rect2(Vector2.ZERO, sz), 14.0, Color(0.11, 0.08, 0.06, 0.90), parchment, 3.0)
	_draw_rounded_panel(c, Rect2(Vector2(5.0, 5.0), sz - Vector2(10.0, 10.0)), 10.0, Color(0.15, 0.11, 0.08, 0.65), Color(0.85, 0.76, 0.61, 0.35), 1.5)
	
	# 2. Silhueta orgânica interna da sala
	if has_bounds:
		var room_map_rect: Rect2 = _world_rect_to_map(room_bounds, inner)
		_draw_rounded_panel(c, room_map_rect, 8.0, Color(0.22, 0.17, 0.13, 0.85), Color(0.85, 0.76, 0.61, 0.25), 1.5)
	
	# 3. Paredes e chão sólidos com contorno de nanquim rubber hose + hachuras
	for r: Rect2 in solid_rects:
		var mr: Rect2 = _world_rect_to_map(r, inner)
		_draw_rounded_panel(c, mr, 4.0, parchment, ink, 2.2)
		if mr.size.x >= 10.0 and mr.size.y >= 8.0:
			var inner_r: Rect2 = mr.grow(-3.0)
			_draw_rounded_panel(c, inner_r, 2.0, Color("#4a382b"), Color.TRANSPARENT, 0.0)
			# Hachuras diagonais suaves no interior do terreno
			var step_x: float = 11.0
			var hx: float = inner_r.position.x + 4.0
			while hx < inner_r.end.x - 4.0:
				var top_p := Vector2(hx, inner_r.position.y + 1.5)
				var bot_p := Vector2(minf(hx + 4.0, inner_r.end.x - 1.5), inner_r.end.y - 1.5)
				c.draw_line(top_p, bot_p, Color(0.85, 0.76, 0.61, 0.25), 1.2, true)
				hx += step_x
	
	for poly: PackedVector2Array in solid_polys:
		var m_pts := PackedVector2Array()
		for pt: Vector2 in poly:
			m_pts.append(_world_to_map(pt, inner))
		if m_pts.size() >= 3:
			c.draw_colored_polygon(m_pts, parchment)
			m_pts.append(m_pts[0])
			c.draw_polyline(m_pts, ink, 2.2, true)
	
	# 4. Plataformas atravessáveis (vigas arredondadas com traço de nanquim)
	for pr: Rect2 in platform_rects:
		var mpr: Rect2 = _world_rect_to_map(pr, inner)
		mpr.size.y = clampf(mpr.size.y, 5.0, 7.0)
		_draw_rounded_panel(c, mpr, 3.0, Color("#c7ae86"), ink, 1.8)
	
	# 5. Obstáculos destrutíveis (barreiras de muco orgânicas)
	for obs: Node in get_tree().get_nodes_in_group("key_obstacle"):
		if is_instance_valid(obs) and obs is Node2D:
			var op: Vector2 = _world_to_map((obs as Node2D).global_position, inner)
			var obs_rect := Rect2(op - Vector2(5.0, 12.0), Vector2(10.0, 24.0))
			_draw_rounded_panel(c, obs_rect, 5.0, Color("#9ec482"), ink, 2.0)
	
	# 6. Portas da sala em estilo arco de pedra anni 1930
	for door: Node2D in door_nodes:
		if not is_instance_valid(door):
			continue
		var dp: Vector2 = _world_to_map(door.global_position, inner)
		_draw_rubber_hose_door(c, dp, ink, Color("#e0b853"))
	
	# 7. Itens / Coletáveis
	for grp: String in ["items", "pickups", "key_items"]:
		for item: Node in get_tree().get_nodes_in_group(grp):
			if is_instance_valid(item) and item is Node2D:
				var ip: Vector2 = _world_to_map((item as Node2D).global_position, inner)
				c.draw_circle(ip, 5.5, Color("#fff3b0"))
				c.draw_arc(ip, 5.5, 0.0, TAU, 24, ink, 1.8, true)
	
	# 8. Inimigos ativos (silhuetas orgânicas com contorno de nanquim)
	for enemy: Node in get_tree().get_nodes_in_group("enemies"):
		if is_instance_valid(enemy) and enemy is Node2D:
			var ep: Vector2 = _world_to_map((enemy as Node2D).global_position, inner)
			c.draw_circle(ep, 5.2, Color("#a8342c"))
			c.draw_arc(ep, 5.2, 0.0, TAU, 24, ink, 1.8, true)
			c.draw_circle(ep + Vector2(-1.6, -1.2), 1.2, cream)
			c.draw_circle(ep + Vector2(1.6, -1.2), 1.2, cream)
	
	# 9. Ícone em miniatura do rosto do jogador (estilo rubber hose 1930)
	if player:
		var pp: Vector2 = _world_to_map(player.global_position, inner)
		var facing: float = 1.0
		if player.get("facing_direction") != null:
			facing = float(player.get("facing_direction"))
		_draw_player_rubber_hose_head(c, pp, facing, pulse_time)
	
	# 10. Rebites nos 4 cantos da moldura (identidade visual do menu do Pulmon)
	for corner: Vector2 in [
		Vector2(8.0, 8.0),
		Vector2(sz.x - 8.0, 8.0),
		Vector2(8.0, sz.y - 8.0),
		Vector2(sz.x - 8.0, sz.y - 8.0)
	]:
		c.draw_circle(corner, 3.2, parchment)
		c.draw_arc(corner, 3.2, 0.0, TAU, 16, ink, 1.4, true)


func _draw_rubber_hose_door(c: Control, base_pos: Vector2, ink: Color, arch_col: Color) -> void:
	var w: float = 12.0
	var h: float = 15.0
	var r: float = w * 0.5
	var top_center := base_pos + Vector2(0.0, -h + r)
	
	# Arco externo de pedra
	c.draw_circle(top_center, r + 1.5, arch_col)
	c.draw_rect(Rect2(Vector2(base_pos.x - r - 1.5, top_center.y), Vector2(w + 3.0, h - r)), arch_col, true)
	c.draw_arc(top_center, r + 1.5, PI, TAU, 20, ink, 1.8, true)
	c.draw_line(Vector2(base_pos.x - r - 1.5, top_center.y), Vector2(base_pos.x - r - 1.5, base_pos.y), ink, 1.8, true)
	c.draw_line(Vector2(base_pos.x + r + 1.5, top_center.y), Vector2(base_pos.x + r + 1.5, base_pos.y), ink, 1.8, true)
	
	# Interior escuro da passagem
	c.draw_circle(top_center, r - 1.5, ink)
	c.draw_rect(Rect2(Vector2(base_pos.x - r + 1.5, top_center.y), Vector2(w - 3.0, h - r)), ink, true)


func _draw_player_rubber_hose_head(c: Control, center: Vector2, facing: float, t: float) -> void:
	var ink := Color("#120d0a")
	var skin := Color("#f2e4c9")
	var metal := Color("#d9c29c")
	var pulse: float = 0.5 + 0.5 * sin(t * 5.0)
	
	# Aura suave pulsante atrás do rosto
	var aura_r: float = 13.5 + pulse * 3.5
	c.draw_circle(center, aura_r, Color(0.92, 0.86, 0.75, 0.18 + pulse * 0.10))
	c.draw_arc(center, aura_r, 0.0, TAU, 32, Color(0.92, 0.86, 0.75, 0.55), 1.4, true)
	
	# Orelha traseira
	var ear_pos := center + Vector2(-7.8 * facing, 0.8)
	c.draw_circle(ear_pos, 2.6, skin)
	c.draw_arc(ear_pos, 2.6, 0.0, TAU, 16, ink, 1.8, true)
	
	# Cabeça oval estilo rubber hose (com leve squash/stretch sutil na respiração)
	var bob_y: float = sin(t * 6.0) * 0.6
	var head_center := center + Vector2(0.0, bob_y)
	c.draw_set_transform(head_center, 0.0, Vector2(1.06, 0.96))
	c.draw_circle(Vector2.ZERO, 8.2, skin)
	c.draw_arc(Vector2.ZERO, 8.2, 0.0, TAU, 32, ink, 2.0, true)
	c.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	
	# Faixa preta na testa
	c.draw_line(
		head_center + Vector2(-7.4, -3.4),
		head_center + Vector2(7.4, -3.4),
		ink, 2.2, true
	)
	
	# Espelho frontal de médico na testa
	var mirror_pos := head_center + Vector2(2.6 * facing, -6.8)
	c.draw_circle(mirror_pos, 3.6, metal)
	c.draw_arc(mirror_pos, 3.6, 0.0, TAU, 24, ink, 1.8, true)
	c.draw_circle(mirror_pos, 1.1, ink)
	
	# Olhos estilo anos 1930 (pie-cut) voltados para a direção do jogador
	var eye_1 := head_center + Vector2(1.4 * facing, -0.5)
	var eye_2 := head_center + Vector2(5.0 * facing, -0.5)
	for ep: Vector2 in [eye_1, eye_2]:
		c.draw_circle(ep, 1.7, ink)
		# Brilho clássico "pie-cut"
		c.draw_circle(ep + Vector2(0.5 * facing, -0.5), 0.55, skin)
	
	# Bigode curvo estilo anos 1930
	var stache_base := head_center + Vector2(3.2 * facing, 2.9)
	var stache_pts := PackedVector2Array([
		stache_base + Vector2(-3.4 * facing, 0.8),
		stache_base + Vector2(-1.4 * facing, -0.7),
		stache_base + Vector2(0.4 * facing, 0.1),
		stache_base + Vector2(2.2 * facing, -0.7),
		stache_base + Vector2(4.0 * facing, 0.8)
	])
	c.draw_polyline(stache_pts, ink, 2.1, true)
