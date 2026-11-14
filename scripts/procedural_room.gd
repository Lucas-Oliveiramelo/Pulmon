extends Node2D

const ROOM_WIDTH: float = 960.0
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

var player: CharacterBody2D = null
var hud_layer: CanvasLayer = null
var spawned_doors: Array[Node] = []
var enemy_spawn_points: Array[Vector2] = []
var room_data: Dictionary = {}
var room_banner: Label

var left_door_y: float = 320.0
var right_door_y: float = 170.0
var branch_door_pos: Vector2 = Vector2(480, 100)


func _ready() -> void:
	if RunManager.dungeon_rooms.is_empty():
		RunManager.start_new_run()
	
	if not RunManager.dungeon_rooms.has(RunManager.current_room_id):
		RunManager.current_room_id = 0
	
	room_data = RunManager.dungeon_rooms[RunManager.current_room_id]
	
	_ensure_player_and_hud()
	_setup_room_camera()
	_build_room_geometry()
	_spawn_doors()
	_position_player_at_entry()
	_restore_player_state()
	_populate_room_contents()
	_create_room_header_ui()
	_create_vintage_film_overlay()


func _attach_rubber_hose_art(target: Node, kind: String) -> void:
	if not target or target.get_node_or_null("RubberHoseArt"):
		return
	var drawer := Node2D.new()
	drawer.name = "RubberHoseArt"
	drawer.set_script(DRAWER_SCRIPT)
	drawer.set("character_kind", kind)
	target.add_child(drawer)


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
	
	hud_layer = get_node_or_null("HUD")
	if not hud_layer:
		for child in get_children():
			if child is CanvasLayer:
				hud_layer = child
				break
	if not hud_layer:
		hud_layer = HUD_SCENE.instantiate()
		hud_layer.name = "HUD"
		add_child(hud_layer)


func _create_vintage_film_overlay() -> void:
	var film_layer := CanvasLayer.new()
	film_layer.layer = 50 # Acima do jogo e do HUD para efeito autêntico de película 1930
	add_child(film_layer)
	
	var film_rect := ColorRect.new()
	film_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	film_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	var mat := ShaderMaterial.new()
	mat.shader = FILM_SHADER
	film_rect.material = mat
	film_layer.add_child(film_rect)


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
	cam.limit_right = int(ROOM_WIDTH)
	cam.limit_bottom = int(ROOM_HEIGHT)
	cam.position_smoothing_enabled = true
	cam.position_smoothing_speed = 8.0


func _process(_delta: float) -> void:
	if not room_data.get("cleared", false):
		var remaining_enemies: int = get_tree().get_nodes_in_group("enemies").size()
		if remaining_enemies == 0:
			room_data["cleared"] = true
			RunManager.add_capsules(randi_range(8, 15))
			for d in spawned_doors:
				if is_instance_valid(d):
					d.set_locked(false)


func _build_room_geometry() -> void:
	enemy_spawn_points.clear()
	
	# Fundo de Caverna Pulmonar Sépia
	var bg := ColorRect.new()
	bg.color = Color("#211b18")
	bg.size = Vector2(ROOM_WIDTH, ROOM_HEIGHT)
	bg.z_index = -15
	add_child(bg)
	
	# Anéis Brônquicos / Arcos de Costelas Decorativos ao Fundo (Estilo 1930)
	for i in range(6):
		var rib := ColorRect.new()
		rib.color = Color("#2d241f")
		rib.size = Vector2(36, ROOM_HEIGHT)
		rib.position = Vector2(90 + i * 155, 0)
		rib.z_index = -12
		add_child(rib)
		
		var rib_outline := ColorRect.new()
		rib_outline.color = Color("#16120f")
		rib_outline.size = Vector2(4, ROOM_HEIGHT)
		rib_outline.position = Vector2(90 + i * 155, 0)
		rib_outline.z_index = -11
		add_child(rib_outline)
	
	# Moldura externa da câmara
	_create_platform(Vector2(ROOM_WIDTH * 0.5, 410), Vector2(ROOM_WIDTH, 20), Color("#4a3f37"))
	_create_platform(Vector2(ROOM_WIDTH * 0.5, 6), Vector2(ROOM_WIDTH, 12), Color("#382f29"))
	_create_platform(Vector2(4, ROOM_HEIGHT * 0.5), Vector2(8, ROOM_HEIGHT), Color("#382f29"))
	_create_platform(Vector2(ROOM_WIDTH - 4, ROOM_HEIGHT * 0.5), Vector2(8, ROOM_HEIGHT), Color("#382f29"))
	
	var r_type: String = room_data.get("type", "COMBAT")
	var variant: int = room_data.get("layout_variant", 0)
	
	if r_type == "GATE" or r_type == "BOSS":
		left_door_y = 330.0
		right_door_y = 260.0
		_create_platform(Vector2(65, 335), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(880, 265), Vector2(145, 12), Color("#6b5a4c"))
		_create_platform(Vector2(230, 345), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(480, 295), Vector2(160, 12), Color("#6b5a4c"))
		_create_platform(Vector2(710, 325), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(350, 225), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(620, 215), Vector2(110, 12), Color("#6b5a4c"))
		return
	
	if variant == 0:
		left_door_y = 320.0
		right_door_y = 160.0
		branch_door_pos = Vector2(480, 105)
		
		_create_platform(Vector2(65, 325), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(895, 165), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(480, 340), Vector2(24, 120), Color("#3d322b"))
		
		_create_platform(Vector2(230, 345), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(360, 285), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(210, 225), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(480, 225), Vector2(130, 12), Color("#6b5a4c"))
		_create_platform(Vector2(640, 335), Vector2(120, 12), Color("#6b5a4c"))
		_create_platform(Vector2(760, 280), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(680, 215), Vector2(120, 12), Color("#6b5a4c"))
		
		enemy_spawn_points = [
			Vector2(230, 335), Vector2(330, 390), Vector2(360, 275),
			Vector2(480, 215), Vector2(640, 325), Vector2(750, 390),
			Vector2(760, 270), Vector2(680, 205)
		]
	
	elif variant == 1:
		left_door_y = 170.0
		right_door_y = 270.0
		branch_door_pos = Vector2(520, 95)
		
		_create_platform(Vector2(65, 175), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(895, 275), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(310, 350), Vector2(22, 100), Color("#3d322b"))
		_create_platform(Vector2(670, 350), Vector2(22, 100), Color("#3d322b"))
		
		_create_platform(Vector2(210, 235), Vector2(100, 12), Color("#6b5a4c"))
		_create_platform(Vector2(170, 330), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(380, 185), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(490, 285), Vector2(140, 12), Color("#6b5a4c"))
		_create_platform(Vector2(520, 220), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(760, 335), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(720, 215), Vector2(110, 12), Color("#6b5a4c"))
		
		enemy_spawn_points = [
			Vector2(210, 225), Vector2(170, 320), Vector2(490, 275),
			Vector2(490, 390), Vector2(380, 175), Vector2(720, 205),
			Vector2(760, 325), Vector2(820, 390)
		]
	
	else:
		left_door_y = 250.0
		right_door_y = 150.0
		branch_door_pos = Vector2(320, 105)
		
		_create_platform(Vector2(65, 255), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(895, 155), Vector2(115, 12), Color("#6b5a4c"))
		_create_platform(Vector2(780, 340), Vector2(24, 120), Color("#3d322b"))
		
		_create_platform(Vector2(200, 325), Vector2(110, 12), Color("#6b5a4c"))
		_create_platform(Vector2(320, 265), Vector2(120, 12), Color("#6b5a4c"))
		_create_platform(Vector2(210, 185), Vector2(100, 12), Color("#6b5a4c"))
		_create_platform(Vector2(480, 335), Vector2(130, 12), Color("#6b5a4c"))
		_create_platform(Vector2(490, 215), Vector2(120, 12), Color("#6b5a4c"))
		_create_platform(Vector2(650, 275), Vector2(120, 12), Color("#6b5a4c"))
		_create_platform(Vector2(740, 205), Vector2(110, 12), Color("#6b5a4c"))
		
		enemy_spawn_points = [
			Vector2(200, 315), Vector2(320, 255), Vector2(480, 325),
			Vector2(490, 205), Vector2(610, 390), Vector2(650, 265),
			Vector2(740, 195), Vector2(350, 390)
		]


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
	
	# Contorno nanquim 1930 ao redor da plataforma
	var outline := ColorRect.new()
	outline.size = sz + Vector2(4, 4)
	outline.position = -sz * 0.5 - Vector2(2, 2)
	outline.color = Color("#14110f")
	body.add_child(outline)
	
	# Preenchimento principal de tecido brônquico
	var rect := ColorRect.new()
	rect.size = sz
	rect.position = -sz * 0.5
	rect.color = col
	body.add_child(rect)
	
	# Camada superior de brilho epitelial/cartilagem
	var top_highlight := ColorRect.new()
	top_highlight.size = Vector2(sz.x, min(3.0, sz.y * 0.3))
	top_highlight.position = -sz * 0.5
	top_highlight.color = col.lightened(0.22)
	body.add_child(top_highlight)
	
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
		_instantiate_door(Vector2(24, left_door_y), target_left, return_side, "< S" + str(target_left))
	
	if doors_dict.has("right"):
		var target_right: int = doors_dict["right"]
		_instantiate_door(Vector2(ROOM_WIDTH - 24, right_door_y), target_right, "left", "S" + str(target_right) + " >")
	
	if doors_dict.has("branch"):
		var target_branch: int = doors_dict["branch"]
		_create_platform(branch_door_pos + Vector2(0, 6), Vector2(120, 12), Color("#6b5a4c"))
		_create_platform(branch_door_pos + Vector2(-95, 55), Vector2(85, 12), Color("#6b5a4c"))
		_instantiate_door(branch_door_pos, target_branch, "left", "^ RAMO S" + str(target_branch))


func _position_player_at_entry() -> void:
	if not player:
		return
	player.velocity = Vector2.ZERO
	match RunManager.spawn_entry_side:
		"left":
			player.global_position = Vector2(78, left_door_y - 10)
		"right":
			player.global_position = Vector2(ROOM_WIDTH - 78, right_door_y - 10)
		"branch":
			player.global_position = branch_door_pos + Vector2(0, -10)
		_:
			player.global_position = Vector2(90, left_door_y - 10)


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
				_spawn_random_enemies(randi_range(5, 7))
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
				tome.position = Vector2(480, 200)
				tome.tree_exited.connect(_mark_room_item_taken)
				add_child(tome)
		
		"KEY_ITEM":
			room_data["cleared"] = true
			if not room_data.get("item_taken", false):
				var key_item := PICKUP_SCENE.instantiate()
				key_item.item_type = "key_amoxicilina"
				key_item.position = Vector2(480, 200)
				key_item.tree_exited.connect(_mark_room_item_taken)
				add_child(key_item)
		
		"GATE":
			room_data["cleared"] = true
			if not room_data.get("barrier_opened", false):
				var barrier := BARRIER_SCENE.instantiate()
				barrier.position = Vector2(835, 260)
				barrier.tree_exited.connect(_mark_room_barrier_opened)
				add_child(barrier)
		
		"BOSS":
			if not room_data.get("cleared", false):
				for d in spawned_doors:
					d.set_locked(true)
				var boss := BOSS_SCENE.instantiate()
				if boss.get_script() == null:
					boss.set_script(load("res://scripts/resfriado_boss.gd"))
				boss.position = Vector2(680, 390)
				boss.boss_defeated.connect(_on_boss_defeated)
				add_child(boss)
				_attach_rubber_hose_art(boss, "boss")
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
	if enemy_spawn_points.is_empty():
		enemy_spawn_points = [Vector2(280, 390), Vector2(480, 390), Vector2(680, 390)]
	
	var available_points := enemy_spawn_points.duplicate()
	available_points.shuffle()
	
	var actual_count: int = min(count, available_points.size())
	for i in range(actual_count):
		var idx: int = randi() % ENEMY_SCENES.size()
		var enemy_scene: PackedScene = ENEMY_SCENES[idx]
		var enemy := enemy_scene.instantiate()
		enemy.position = available_points[i]
		add_child(enemy)
		_attach_rubber_hose_art(enemy, ENEMY_KINDS[idx])


func _create_room_header_ui() -> void:
	room_banner = Label.new()
	var r_type: String = room_data.get("type", "COMBAT")
	room_banner.text = "ZONA 1 - SALA " + str(RunManager.current_room_id) + " [" + r_type + "]"
	room_banner.add_theme_font_size_override("font_size", 16)
	room_banner.add_theme_color_override("font_color", Color("#d9c29c"))
	room_banner.scale = Vector2(0.5, 0.5)
	room_banner.position = Vector2(165, 8)
	if hud_layer:
		hud_layer.add_child(room_banner)
	else:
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
	pharm_door.position = Vector2(ROOM_WIDTH - 32, right_door_y)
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
