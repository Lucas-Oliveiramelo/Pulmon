extends Node2D

const ROOM_HEIGHT: float = 420.0
const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")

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
@export var custom_seed: int = 0

var rng := RandomNumberGenerator.new()
var active_seed: int = 0
var room_data: Dictionary = {}

var visuals: RoomVisualsFactory
var geometry: RoomGeometryBuilder
var spawner: RoomContentSpawner

var player: CharacterBody2D = null
var hud_layer: CanvasLayer = null
var spawned_doors: Array[Node] = []
var branch_door: Node = null


func _ready() -> void:
	_prepare_run_and_room_data()
	_initialize_seed()
	
	visuals = RoomVisualsFactory.new()
	geometry = RoomGeometryBuilder.new(self, visuals, rng, _get_geometry_config())
	spawner = RoomContentSpawner.new(self, rng)
	
	_setup_background()
	_ensure_player_and_hud()
	_ensure_end_of_branch_return_room()
	
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	var has_branch: bool = room_data.get("doors", {}).has("branch")
	geometry.build_room(r_type, _is_starting_room(), has_branch, _on_fall_zone_body_entered)
	
	_setup_room_camera()
	_spawn_doors()
	_position_player_at_entry()
	_restore_player_state()
	_populate_room_contents(r_type)
	_setup_ui_and_overlay(r_type)
	call_deferred("_snap_camera_to_room")


func _process(_delta: float) -> void:
	spawner.update_mini_boss_hud()
	_check_room_cleared()


func _physics_process(_delta: float) -> void:
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if enemy is CharacterBody2D:
			RoomContentSpawner.configure_character_physics(enemy, false)
	
	if is_instance_valid(player):
		player.global_position.x = clampf(player.global_position.x, 18.0, geometry.room_width - 18.0)


# Garante o layout compacto da run (4 salas principais + 1 ramificação) sem recriar ao trocar de sala.
func _prepare_run_and_room_data() -> void:
	if RunManager.dungeon_rooms.is_empty():
		RunManager.start_new_run()
	
	if not (RunManager.dungeon_rooms.has(0) and RunManager.dungeon_rooms[0].get("compact_layout", false)):
		if RunManager.current_zone == 1:
			AudioManager.play_music("zone1_theme", -6.0)
		
		RunManager.dungeon_rooms = {
			0: {"type": "START", "cleared": true, "compact_layout": true, "doors": {"right": 1}},
			1: {"type": "COMBAT", "cleared": false, "doors": {"left": 0, "right": 2}},
			2: {"type": "COMBAT", "cleared": false, "doors": {"left": 1, "right": 3, "branch": 5}},
			3: {"type": "GATE", "cleared": true, "barrier_opened": false, "doors": {"left": 2, "right": 4}},
			4: {"type": "BOSS", "cleared": false, "doors": {"left": 3}},
			5: {"type": "KEY_ITEM", "cleared": false, "item_taken": false, "doors": {"left": 2}}
		}
	
	if not RunManager.dungeon_rooms.has(RunManager.current_room_id):
		RunManager.current_room_id = 0
	room_data = RunManager.dungeon_rooms[RunManager.current_room_id]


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


func _get_geometry_config() -> Dictionary:
	return {
		"room_height": ROOM_HEIGHT,
		"segment_count": segment_count,
		"start_zone_length": start_zone_length,
		"end_zone_length": end_zone_length,
		"safe_connector_length": safe_connector_length,
		"rest_zone_length": rest_zone_length,
		"max_jump_distance_x": max_jump_distance_x,
		"max_jump_height_y": max_jump_height_y,
		"min_ground_y": min_ground_y,
		"max_ground_y": max_ground_y,
		"ground_thickness": ground_thickness
	}


func _setup_background() -> void:
	if get_node_or_null("RoomBackgroundLayer"):
		return
	var bg := visuals.create_parallax_background(get_viewport_rect().size.y)
	if bg:
		add_child(bg)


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
	
	RoomContentSpawner.attach_rubber_hose_art(player, "doctor")
	RoomContentSpawner.configure_character_physics(player, true)
	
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
	cam.limit_right = int(geometry.room_width)
	cam.limit_bottom = int(ROOM_HEIGHT)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0


func _snap_camera_to_room() -> void:
	await get_tree().process_frame
	if not is_inside_tree():
		return
	var cam: Camera2D = get_viewport().get_camera_2d()
	if is_instance_valid(cam):
		cam.anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
		cam.offset = Vector2.ZERO
		cam.make_current()
		cam.force_update_scroll()
		cam.reset_smoothing()


func _spawn_doors() -> void:
	branch_door = null
	var doors_dict: Dictionary = room_data.get("doors", {})
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	
	if doors_dict.has("left"):
		var target_left: int = int(doors_dict["left"])
		var return_side: String = "right"
		if RunManager.dungeon_rooms.has(target_left):
			if RunManager.dungeon_rooms[target_left].get("doors", {}).get("branch", -1) == RunManager.current_room_id:
				return_side = "branch"
		_instantiate_door(geometry.left_door_pos, target_left, return_side, "< S" + str(target_left))
	
	if r_type == "BRANCH_RETURN":
		var return_id: int = int(room_data.get("return_target_id", 0))
		_instantiate_door(geometry.right_door_pos, return_id, "branch", "RETORNO S" + str(return_id) + " >")
	elif doors_dict.has("right"):
		var target_right: int = int(doors_dict["right"])
		_instantiate_door(geometry.right_door_pos, target_right, "left", "S" + str(target_right) + " >")
	
	if doors_dict.has("branch"):
		var target_branch: int = int(doors_dict["branch"])
		_instantiate_door(geometry.branch_door_pos, target_branch, "left", "^ RAMO S" + str(target_branch))
		branch_door = spawned_doors.back()
		if is_instance_valid(branch_door):
			branch_door.set_locked(false)


func _instantiate_door(pos: Vector2, target_id: int, arrival: String, label_txt: String) -> void:
	var door: Area2D = DOOR_SCENE.instantiate()
	if door.get_script() == null:
		door.set_script(load("res://scripts/room_door.gd"))
	door.position = pos
	add_child(door)
	door.setup_door(target_id, arrival, label_txt)
	door.set_locked(false)
	
	var is_branch_style: bool = arrival in ["branch", "shortcut_return"] or str(room_data.get("type", "")).to_upper() == "BRANCH_RETURN"
	visuals.stylize_door(door, is_branch_style)
	spawned_doors.append(door)


func _set_main_doors_locked(locked: bool) -> void:
	for d in spawned_doors:
		if is_instance_valid(d):
			d.set_locked(false if d == branch_door else locked)


func _position_player_at_entry() -> void:
	if not player:
		return
	player.velocity = Vector2.ZERO
	match RunManager.spawn_entry_side:
		"right":
			player.global_position = geometry.right_door_pos + Vector2(-36.0, -14.0)
		"branch":
			if geometry.has_branch_spawned and room_data.get("doors", {}).has("branch"):
				player.global_position = geometry.branch_door_pos + Vector2(0.0, -14.0)
			else:
				player.global_position = geometry.left_door_pos + Vector2(36.0, -14.0)
		_:
			player.global_position = geometry.left_door_pos + Vector2(36.0, -14.0)
	geometry.last_safe_respawn_pos = player.global_position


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


# Distribui inimigos, itens ou obstáculos conforme o tipo da sala e se ela pertence a uma ramificação.
func _populate_room_contents(r_type: String) -> void:
	if _is_starting_room() or r_type == "BRANCH_RETURN":
		room_data["cleared"] = true
		_set_main_doors_locked(false)
		return
	
	var center_pos: Vector2 = _get_best_item_spawn_pos()
	if _is_branched_room() and r_type != "BOSS":
		_populate_branch_room(r_type, center_pos)
		return
	
	match r_type:
		"COMBAT":
			if not room_data.get("cleared", false):
				var count: int = clampi(geometry.enemy_spawn_points.size(), 6, 14)
				spawner.spawn_random_enemies(geometry.enemy_spawn_points, center_pos, count)
				_set_main_doors_locked(true)
			else:
				_set_main_doors_locked(false)
		"TOME":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				spawner.spawn_tome_for_room(RunManager.current_room_id, center_pos, _mark_room_item_taken)
		"KEY_ITEM":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				spawner.spawn_pickup("key_amoxicilina", center_pos, _mark_room_item_taken)
		"GATE":
			room_data["cleared"] = true
			if not room_data.get("barrier_opened", false):
				spawner.spawn_mucus_barrier(geometry.right_door_pos.x - 115.0, geometry.ground_y, _mark_room_barrier_opened)
		"BOSS":
			if not room_data.get("cleared", false):
				_set_main_doors_locked(true)
				spawner.spawn_main_boss(Vector2(geometry.room_width * 0.72, geometry.ground_y - 10.0), _on_boss_defeated)
			else:
				_spawn_pharmacy_exit()
		_:
			room_data["cleared"] = true
			_set_main_doors_locked(false)


func _populate_branch_room(r_type: String, center_pos: Vector2) -> void:
	if not room_data.get("cleared", false):
		var boss_pos: Vector2 = Vector2(geometry.room_width * 0.65, geometry.ground_y - 26.0) if center_pos.x < geometry.room_width * 0.45 else center_pos + Vector2(0.0, -10.0)
		spawner.spawn_branch_mini_boss(boss_pos)
		_set_main_doors_locked(true)
	else:
		_set_main_doors_locked(false)
	
	if not room_data.get("item_taken", false):
		if r_type == "TOME":
			spawner.spawn_tome_for_room(RunManager.current_room_id, center_pos, _mark_room_item_taken)
		elif r_type == "KEY_ITEM":
			spawner.spawn_pickup("key_amoxicilina", center_pos, _mark_room_item_taken)


func _check_room_cleared() -> void:
	if room_data.get("cleared", false) or get_tree().get_nodes_in_group("enemies").size() > 0:
		return
	
	room_data["cleared"] = true
	RunManager.rooms_cleared_in_run += 1
	var is_branch: bool = _is_branched_room()
	var base_reward: int = RunManager.get_room_capsule_reward()
	RunManager.add_capsules(int(round(float(base_reward) * 2.0)) if is_branch else base_reward)
	
	if is_branch and is_instance_valid(player) and player.has_method("refill_healing_charges"):
		player.refill_healing_charges()
	_set_main_doors_locked(false)


func _setup_ui_and_overlay(r_type: String) -> void:
	var header := visuals.create_room_header(RunManager.current_zone, r_type)
	if hud_layer:
		hud_layer.add_child(header)
	else:
		add_child(header)
	add_child(visuals.create_vintage_film_overlay())


func _on_fall_zone_body_entered(body: Node) -> void:
	if body.is_in_group("enemies"):
		body.queue_free()
	elif body.is_in_group("player") and is_instance_valid(player):
		if kill_player_on_fall:
			if player.has_method("take_damage"):
				player.take_damage(9999.0, 0)
			else:
				RunManager.start_new_run()
				get_tree().call_deferred("reload_current_scene")
		else:
			player.velocity = Vector2.ZERO
			player.global_position = geometry.last_safe_respawn_pos
			if player.has_method("take_damage"):
				player.take_damage(fall_kill_damage, 0)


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
	pharm_door.position = geometry.right_door_pos
	add_child(pharm_door)
	pharm_door.setup_door(-1, "left", "FARMACIA >")
	visuals.stylize_door(pharm_door, false)
	pharm_door.body_entered.connect(_on_pharmacy_door_entered)


func _on_pharmacy_door_entered(body: Node) -> void:
	if body.is_in_group("player"):
		if player:
			RunManager.player_current_hp = player.hp
			RunManager.player_current_breath = player.breath
			RunManager.player_current_special = player.special
		get_tree().call_deferred("change_scene_to_file", "res://scenes/rooms/pharmacy_room.tscn")


func _mark_room_item_taken() -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		room_data["item_taken"] = true


func _mark_room_barrier_opened() -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		room_data["barrier_opened"] = true


func _is_starting_room() -> bool:
	var r_type: String = str(room_data.get("type", "COMBAT")).to_upper()
	if RunManager.current_room_id == 0 or r_type in ["START", "INITIAL"]:
		return true
	return not room_data.get("doors", {}).has("left") and RunManager.current_room_id <= 1


func _is_branched_room() -> bool:
	for r_id in RunManager.dungeon_rooms.keys():
		if int(RunManager.dungeon_rooms[r_id].get("doors", {}).get("branch", -1)) == RunManager.current_room_id:
			return true
	return false


func _get_best_item_spawn_pos() -> Vector2:
	if geometry.safe_item_spawn_points.is_empty():
		return Vector2(geometry.room_width * 0.5, geometry.ground_y - 22.0)
	var target_x: float = geometry.room_width * 0.5
	var best_pos: Vector2 = geometry.safe_item_spawn_points[0]
	for pt in geometry.safe_item_spawn_points:
		if absf(pt.x - target_x) < absf(best_pos.x - target_x):
			best_pos = pt
	return best_pos


func _ensure_end_of_branch_return_room() -> void:
	var doors_dict: Dictionary = room_data.get("doors", {})
	if doors_dict.has("right") or doors_dict.has("branch") or _is_starting_room():
		return
	if str(room_data.get("type", "")).to_upper() == "BRANCH_RETURN":
		return
	
	var curr_id: int = RunManager.current_room_id
	var branch_depth: int = 0
	var first_branch_host_id: int = -1
	
	for _step in range(25):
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
		if host_id == -1:
			break
		if via_branch:
			branch_depth += 1
			first_branch_host_id = host_id
		curr_id = host_id
	
	if branch_depth >= 1 and first_branch_host_id != -1:
		var new_room_id: int = 100 + RunManager.current_room_id
		while RunManager.dungeon_rooms.has(new_room_id):
			new_room_id += 1
		doors_dict["right"] = new_room_id
		room_data["doors"] = doors_dict
		RunManager.dungeon_rooms[new_room_id] = {
			"type": "BRANCH_RETURN",
			"cleared": true,
			"return_target_id": first_branch_host_id,
			"doors": {"left": RunManager.current_room_id}
		}
