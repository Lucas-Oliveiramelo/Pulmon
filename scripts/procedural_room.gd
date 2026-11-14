extends Node2D

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")
const PICKUP_SCENE := preload("res://scenes/rooms/pickup_item.tscn")
const BARRIER_SCENE := preload("res://scenes/rooms/mucus_barrier.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/resfriado_boss.tscn")

const ENEMY_SCENES := [
	preload("res://scenes/enemies/tossinho.tscn"),
	preload("res://scenes/enemies/febrao.tscn"),
	preload("res://scenes/enemies/espirrao.tscn"),
	preload("res://scenes/enemies/catarrento.tscn"),
	preload("res://scenes/enemies/dispneu.tscn")
]

var player: CharacterBody2D = null
var spawned_doors: Array[Node] = []
var room_data: Dictionary = {}
var room_banner: Label


func _ready() -> void:
	if RunManager.dungeon_rooms.is_empty():
		RunManager.start_new_run()
	
	if not RunManager.dungeon_rooms.has(RunManager.current_room_id):
		RunManager.current_room_id = 0
	
	room_data = RunManager.dungeon_rooms[RunManager.current_room_id]
	
	_ensure_player_and_hud()
	_build_room_geometry()
	_spawn_doors()
	_position_player_at_entry()
	_restore_player_state()
	_populate_room_contents()
	_create_room_header_ui()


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
	
	var hud := get_node_or_null("HUD")
	if not hud:
		for child in get_children():
			if child is CanvasLayer:
				hud = child
				break
	if not hud:
		hud = HUD_SCENE.instantiate()
		hud.name = "HUD"
		add_child(hud)


func _process(_delta: float) -> void:
	if not room_data.get("cleared", false):
		var remaining_enemies: int = get_tree().get_nodes_in_group("enemies").size()
		if remaining_enemies == 0:
			room_data["cleared"] = true
			RunManager.add_capsules(randi_range(5, 10))
			for d in spawned_doors:
				if is_instance_valid(d):
					d.set_locked(false)


func _build_room_geometry() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#26201d")
	bg.size = Vector2(480, 270)
	bg.z_index = -10
	add_child(bg)
	
	_create_platform(Vector2(240, 260), Vector2(480, 20), Color("#4a3f37"))
	_create_platform(Vector2(240, 6), Vector2(480, 12), Color("#382f29"))
	_create_platform(Vector2(4, 135), Vector2(8, 270), Color("#382f29"))
	_create_platform(Vector2(476, 135), Vector2(8, 270), Color("#382f29"))
	
	var variant: int = room_data.get("layout_variant", 0)
	if variant == 0:
		_create_platform(Vector2(150, 195), Vector2(90, 10), Color("#5c4e43"))
		_create_platform(Vector2(330, 195), Vector2(90, 10), Color("#5c4e43"))
		_create_platform(Vector2(240, 140), Vector2(110, 10), Color("#5c4e43"))
	elif variant == 1:
		_create_platform(Vector2(240, 190), Vector2(140, 10), Color("#5c4e43"))
		_create_platform(Vector2(110, 135), Vector2(80, 10), Color("#5c4e43"))
		_create_platform(Vector2(370, 135), Vector2(80, 10), Color("#5c4e43"))
	else:
		_create_platform(Vector2(130, 200), Vector2(80, 10), Color("#5c4e43"))
		_create_platform(Vector2(240, 165), Vector2(80, 10), Color("#5c4e43"))
		_create_platform(Vector2(350, 200), Vector2(80, 10), Color("#5c4e43"))


func _create_platform(center_pos: Vector2, sz: Vector2, col: Color) -> void:
	var body := StaticBody2D.new()
	body.position = center_pos
	body.set_collision_layer_value(1, false)
	body.set_collision_layer_value(2, true)
	
	var shape := CollisionShape2D.new()
	var rect_shape := RectangleShape2D.new()
	rect_shape.size = sz
	shape.shape = rect_shape
	body.add_child(shape)
	
	var rect := ColorRect.new()
	rect.size = sz
	rect.position = -sz * 0.5
	rect.color = col
	body.add_child(rect)
	
	add_child(body)


func _instantiate_door(pos: Vector2, target_id: int, arrival: String, label_txt: String) -> void:
	var door: Area2D = DOOR_SCENE.instantiate()
	if door.get_script() == null:
		door.set_script(load("res://scripts/room_door.gd"))
	door.position = pos
	add_child(door)
	door.setup_door(target_id, arrival, label_txt)
	door.set_locked(false)
	spawned_doors.append(door)


func _spawn_doors() -> void:
	var doors_dict: Dictionary = room_data.get("doors", {})
	
	if doors_dict.has("left"):
		var target_left: int = doors_dict["left"]
		var return_side: String = "right"
		if RunManager.dungeon_rooms.has(target_left):
			var target_doors: Dictionary = RunManager.dungeon_rooms[target_left].get("doors", {})
			if target_doors.get("branch", -1) == RunManager.current_room_id:
				return_side = "branch"
		_instantiate_door(Vector2(20, 250), target_left, return_side, "< S" + str(target_left))
	
	if doors_dict.has("right"):
		var target_right: int = doors_dict["right"]
		_instantiate_door(Vector2(460, 250), target_right, "left", "S" + str(target_right) + " >")
	
	if doors_dict.has("branch"):
		var target_branch: int = doors_dict["branch"]
		_create_platform(Vector2(240, 140), Vector2(110, 10), Color("#5c4e43"))
		_instantiate_door(Vector2(240, 135), target_branch, "left", "^ RAMO S" + str(target_branch))


func _position_player_at_entry() -> void:
	if not player:
		return
	player.velocity = Vector2.ZERO
	match RunManager.spawn_entry_side:
		"left":
			player.global_position = Vector2(72, 240)
		"right":
			player.global_position = Vector2(408, 240)
		"branch":
			player.global_position = Vector2(240, 125)
		_:
			player.global_position = Vector2(120, 240)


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


func _populate_room_contents() -> void:
	var r_type: String = room_data.get("type", "COMBAT")
	
	match r_type:
		"COMBAT":
			if not room_data.get("cleared", false):
				_spawn_random_enemies(randi_range(2, 3))
				for d in spawned_doors:
					d.set_locked(true)
			else:
				for d in spawned_doors:
					d.set_locked(false)
		
		"TOME":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				var tome := PICKUP_SCENE.instantiate()
				var tomes := ["tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral"]
				tome.item_type = tomes[RunManager.current_room_id % tomes.size()]
				tome.position = Vector2(240, 245)
				tome.tree_exited.connect(_mark_room_item_taken)
				add_child(tome)
		
		"KEY_ITEM":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				var key_item := PICKUP_SCENE.instantiate()
				key_item.item_type = "key_amoxicilina"
				key_item.position = Vector2(240, 245)
				key_item.tree_exited.connect(_mark_room_item_taken)
				add_child(key_item)
		
		"GATE":
			room_data["cleared"] = true
			if not room_data.get("barrier_opened", false):
				var barrier := BARRIER_SCENE.instantiate()
				barrier.position = Vector2(420, 250)
				barrier.tree_exited.connect(_mark_room_barrier_opened)
				add_child(barrier)
		
		"BOSS":
			if not room_data.get("cleared", false):
				for d in spawned_doors:
					d.set_locked(true)
				var boss := BOSS_SCENE.instantiate()
				if boss.get_script() == null:
					boss.set_script(load("res://scripts/resfriado_boss.gd"))
				boss.position = Vector2(360, 240)
				boss.boss_defeated.connect(_on_boss_defeated)
				add_child(boss)
			else:
				_spawn_pharmacy_exit()
		
		_:
			room_data["cleared"] = true
			for d in spawned_doors:
				d.set_locked(false)


func _mark_room_item_taken() -> void:
	room_data["item_taken"] = true


func _mark_room_barrier_opened() -> void:
	room_data["barrier_opened"] = true


func _spawn_random_enemies(count: int) -> void:
	var spawn_x_positions := [180.0, 280.0, 360.0]
	for i in range(count):
		var enemy_scene: PackedScene = ENEMY_SCENES[randi() % ENEMY_SCENES.size()]
		var enemy := enemy_scene.instantiate()
		enemy.position = Vector2(spawn_x_positions[i % spawn_x_positions.size()], 240.0)
		add_child(enemy)


func _create_room_header_ui() -> void:
	room_banner = Label.new()
	var r_type: String = room_data.get("type", "COMBAT")
	room_banner.text = "ZONA 1 - SALA " + str(RunManager.current_room_id) + " [" + r_type + "]"
	room_banner.add_theme_font_size_override("font_size", 16)
	room_banner.add_theme_color_override("font_color", Color("#d9c29c"))
	room_banner.scale = Vector2(0.5, 0.5)
	room_banner.position = Vector2(160, 10)
	add_child(room_banner)


func _on_boss_defeated() -> void:
	room_data["cleared"] = true
	for d in spawned_doors:
		if is_instance_valid(d):
			d.set_locked(false)
	_spawn_pharmacy_exit()


func _spawn_pharmacy_exit() -> void:
	var pharm_door: Area2D = DOOR_SCENE.instantiate()
	if pharm_door.get_script() == null:
		pharm_door.set_script(load("res://scripts/room_door.gd"))
	pharm_door.position = Vector2(440, 250)
	add_child(pharm_door)
	pharm_door.setup_door(-1, "left", "FARMACIA >")
	pharm_door.body_entered.connect(_on_pharmacy_door_entered)


func _on_pharmacy_door_entered(body: Node) -> void:
	if body.is_in_group("player"):
		if player:
			RunManager.player_current_hp = player.hp
			RunManager.player_current_breath = player.breath
			RunManager.player_current_special = player.special
		get_tree().call_deferred("change_scene_to_file", "res://scenes/rooms/pharmacy_room.tscn")
