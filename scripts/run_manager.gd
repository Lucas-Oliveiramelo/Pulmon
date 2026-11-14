extends Node

signal capsules_changed(total: int)
signal key_item_obtained(item_id: String)
signal tome_collected(tome_name: String)
signal room_changed(room_id: int, room_type: String)

# --- ESTADO ATUAL DA RUN ---
var current_seed: int = 0
var capsules: int = 0
var key_items: Array[String] = []

# Estado persistente do Médico entre salas
var player_current_hp: float = -1.0
var player_current_breath: float = -1.0
var player_current_special: float = 0.0

# Bônus acumulados por Tomos na run
var bonus_max_hp: float = 0.0
var bonus_max_breath: float = 0.0
var bonus_max_special: float = 0.0
var bonus_special_regen: float = 0.0

# Meta-progressão permanente
var research_points: int = 0

# --- GRAFO PROCEDURAL DA ZONA 1 (8 a 12 salas) ---
# Estrutura de cada sala:
# { "id": int, "type": String, "Cleared": bool, "item_taken": bool, "barrier_opened": bool, "doors": { "left": int, "right": int } }
var dungeon_rooms: Dictionary = {}
var current_room_id: int = 0
var spawn_entry_side: String = "center" # "left", "right" ou "center"


func _ready() -> void:
	start_new_run()


func start_new_run(custom_seed: int = 0) -> void:
	if custom_seed == 0:
		randomize()
		current_seed = randi()
	else:
		current_seed = custom_seed
	
	seed(current_seed)
	
	capsules = 0
	key_items.clear()
	bonus_max_hp = 0.0
	bonus_max_breath = 0.0
	bonus_max_special = 0.0
	bonus_special_regen = 0.0
	
	player_current_hp = -1.0
	player_current_breath = -1.0
	player_current_special = 0.0
	
	generate_zone_1_graph()


func generate_zone_1_graph() -> void:
	dungeon_rooms.clear()
	var total_rooms: int = randi_range(8, 12)
	
	# 1. Caminho principal (Espinha dorsal: Sala 0 até Sala N-3)
	# Deixamos 2 salas para o ramo lateral obrigatório (onde fica a Amoxicilina)
	var main_chain_count: int = total_rooms - 2
	
	for i in range(main_chain_count):
		var r_type: String = "COMBAT"
		if i == 0:
			r_type = "START"
		elif i == 3:
			r_type = "TOME"
		elif i == main_chain_count - 2:
			r_type = "GATE" # Sala com a Barreira de Muco antes do Boss
		elif i == main_chain_count - 1:
			r_type = "BOSS" # Sala do Resfriado Comum
		
		dungeon_rooms[i] = {
			"id": i,
			"type": r_type,
			"cleared": (i == 0),
			"item_taken": false,
			"barrier_opened": false,
			"layout_variant": randi_range(0, 2),
			"doors": {}
		}
		
		if i > 0:
			dungeon_rooms[i]["doors"]["left"] = i - 1
			dungeon_rooms[i - 1]["doors"]["right"] = i
	
	# 2. Ramo Lateral Solucionável (Garante Amoxicilina ANTES da sala GATE)
	var branch_origin: int = randi_range(1, main_chain_count - 3)
	var branch_combat_id: int = main_chain_count
	var branch_key_id: int = main_chain_count + 1
	
	dungeon_rooms[branch_combat_id] = {
		"id": branch_combat_id,
		"type": "TOME",
		"cleared": false,
		"item_taken": false,
		"barrier_opened": false,
		"layout_variant": randi_range(0, 2),
		"doors": { "left": branch_origin, "right": branch_key_id }
	}
	
	dungeon_rooms[branch_key_id] = {
		"id": branch_key_id,
		"type": "KEY_ITEM", # Contém o antibiótico Amoxicilina
		"cleared": false,
		"item_taken": false,
		"barrier_opened": false,
		"layout_variant": randi_range(0, 2),
		"doors": { "left": branch_combat_id }
	}
	
	# Porta superior/ramificação na sala de origem (usamos a chave "branch")
	dungeon_rooms[branch_origin]["doors"]["branch"] = branch_combat_id
	
	current_room_id = 0
	spawn_entry_side = "center"
	
	print("=== ZONA 1 GERADA (Seed: ", current_seed, " | Total de Salas: ", total_rooms, ") ===")
	print("Validador: Amoxicilina gerada na Sala ", branch_key_id, " (acessível via Sala ", branch_origin, " antes da Barreira na Sala ", main_chain_count - 2, ")")


func transition_to_room(target_room_id: int, entry_side: String) -> void:
	if not dungeon_rooms.has(target_room_id):
		return
	
	# Salva HP, Fôlego e Especial atuais do Médico antes de trocar a cena
	var player: Node = get_tree().get_first_node_in_group("player")
	if player:
		player_current_hp = player.hp
		player_current_breath = player.breath
		player_current_special = player.special
	
	current_room_id = target_room_id
	spawn_entry_side = entry_side
	room_changed.emit(current_room_id, dungeon_rooms[current_room_id]["type"])
	get_tree().change_scene_to_file("res://scenes/rooms/procedural_room.tscn")


func add_capsules(amount: int) -> void:
	capsules += amount
	capsules_changed.emit(capsules)


func add_key_item(item_id: String) -> void:
	if item_id not in key_items:
		key_items.append(item_id)
		key_item_obtained.emit(item_id)


func has_key_item(item_id: String) -> bool:
	return item_id in key_items


func apply_tome(tome_type: String) -> void:
	match tome_type:
		"anatomia":
			bonus_max_hp += 10.0
		"fisiologia":
			bonus_max_breath += 10.0
		"farmacologia":
			bonus_max_special += 10.0
			bonus_special_regen += 0.35
		"clinica_geral":
			bonus_max_hp += 5.0
			bonus_max_breath += 5.0
			bonus_max_special += 5.0
	
	tome_collected.emit(tome_type)
	
	var player: Node = get_tree().get_first_node_in_group("player")
	if player and player.has_method("refresh_stats_from_run_manager"):
		player.refresh_stats_from_run_manager(true)
