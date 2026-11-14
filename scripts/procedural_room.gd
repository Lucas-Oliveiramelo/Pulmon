extends Node2D

const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")
const PICKUP_SCENE := preload("res://scenes/rooms/pickup_item.tscn")
const BARRIER_SCENE := preload("res://scenes/rooms/mucus_barrier.tscn")

const ENEMY_SCENES := [
	preload("res://scenes/enemies/tossinho.tscn"),
	preload("res://scenes/enemies/febrao.tscn"),
	preload("res://scenes/enemies/espirrao.tscn"),
	preload("res://scenes/enemies/catarrento.tscn"),
	preload("res://scenes/enemies/dispneu.tscn")
]

@onready var player: CharacterBody2D = $Player

var spawned_doors: Array[Node] = []
var room_data: Dictionary = {}
var room_banner: Label


func _ready() -> void:
	if RunManager.dungeon_rooms.is_empty():
		RunManager.start_new_run()
	
	room_data = RunManager.dungeon_rooms[RunManager.current_room_id]
	
	_build_room_geometry()
	_spawn_doors()
	_position_player_at_entry()
	_restore_player_state()
	_populate_room_contents()
	_create_room_header_ui()


func _process(_delta: float) -> void:
	# Verifica se todos os inimigos da sala foram derrotados para destrancar as portas
	if not room_data.get("cleared", false):
		var remaining_enemies: int = get_tree().get_nodes_in_group("enemies").size()
		if remaining_enemies == 0:
			room_data["cleared"] = true
			RunManager.add_capsules(randi_range(5, 10))
			for d in spawned_doors:
				if is_instance_valid(d):
					d.set_locked(false)


func _build_room_geometry() -> void:
	# Fundo sépia escuro das Vias Aéreas Superiores
	var bg := ColorRect.new()
	bg.color = Color("#26201d")
	bg.size = Vector2(480, 270)
	bg.z_index = -10
	add_child(bg)
	
	# Chão principal (Camada 2)
	_create_platform(Vector2(240, 260), Vector2(480, 20), Color("#4a3f37"))
	# Teto e paredes laterais
	_create_platform(Vector2(240, 6), Vector2(480, 12), Color("#382f29"))
	_create_platform(Vector2(4, 135), Vector2(8, 270), Color("#382f29"))
	_create_platform(Vector2(476, 135), Vector2(8, 270), Color("#382f29"))
	
	# Plataformas internas variáveis conforme o layout da sala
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


func _spawn_doors() -> void:
	var doors_dict: Dictionary = room_data.get("doors", {})
	
	if doors_dict.has("left"):
		var d_left := DOOR_SCENE.instantiate()
		d_left.position = Vector2(20, 250)
		d_left.target_room_id = doors_dict["left"]
		d_left.arrival_side = "right"
		d_left.door_label_text = "< S" + str(doors_dict["left"])
		add_child(d_left)
		spawned_doors.append(d_left)
	
	if doors_dict.has("right"):
		var d_right := DOOR_SCENE.instantiate()
		d_right.position = Vector2(460, 250)
		d_right.target_room_id = doors_dict["right"]
		d_right.arrival_side = "left"
		d_right.door_label_text = "S" + str(doors_dict["right"]) + " >"
		add_child(d_right)
		spawned_doors.append(d_right)
	
	if doors_dict.has("branch"):
		# Porta de ramificação na plataforma superior central
		_create_platform(Vector2(240, 140), Vector2(110, 10), Color("#5c4e43"))
		var d_branch := DOOR_SCENE.instantiate()
		d_branch.position = Vector2(240, 135)
		d_branch.target_room_id = doors_dict["branch"]
		d_branch.arrival_side = "left"
		d_branch.door_label_text = "^ RAMO S" + str(doors_dict["branch"])
		add_child(d_branch)
		spawned_doors.append(d_branch)


func _position_player_at_entry() -> void:
	if not player:
		return
	match RunManager.spawn_entry_side:
		"left":
			player.global_position = Vector2(52, 240)
		"right":
			player.global_position = Vector2(428, 240)
		_:
			player.global_position = Vector2(100, 240)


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
		
		"TOME":
			if not room_data.get("item_taken", false):
				var tome := PICKUP_SCENE.instantiate()
				var tomes := ["tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral"]
				tome.item_type = tomes[RunManager.current_room_id % tomes.size()]
				tome.position = Vector2(240, 245)
				tome.tree_exited.connect(func(): room_data["item_taken"] = true)
				add_child(tome)
		
		"KEY_ITEM":
			if not room_data.get("item_taken", false):
				var key_item := PICKUP_SCENE.instantiate()
				key_item.item_type = "key_amoxicilina"
				key_item.position = Vector2(240, 245)
				key_item.tree_exited.connect(func(): room_data["item_taken"] = true)
				add_child(key_item)
		
		"GATE":
			# Coloca a Barreira de Muco bloqueando a porta direita que leva ao Boss
			if not room_data.get("barrier_opened", false):
				var barrier := BARRIER_SCENE.instantiate()
				barrier.position = Vector2(420, 250)
				barrier.tree_exited.connect(func(): room_data["barrier_opened"] = true)
				add_child(barrier)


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
