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
	load_progress()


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
		
		
const SAVE_PATH := "user://pulmon_save.json"

# ==========================================================
# TABELA CENTRAL DE BALANCEAMENTO
# ==========================================================
const BALANCE := {
	"enemy_hp_per_zone": 0.35,        # +35% HP por zona
	"enemy_hp_per_room": 0.04,        # +4% HP por sala avançada na zona
	"enemy_dmg_per_zone": 0.25,       # +25% Dano por zona
	"base_capsule_min": 8,
	"base_capsule_max": 15,
	"capsule_bonus_per_zone": 6,
	"pharmacy_inflation_per_zone": 0.20, # +20% no preço por zona
	"meta_capsule_retention": 0.25    # 25% das cápsulas da run vão para o banco permanente ao morrer
}

# Progressão da Run Atual
var current_zone: int = 1
var rooms_cleared_in_run: int = 0

# Meta-Progressão Permanente (salva em disco)
var meta_data: Dictionary = {
	"total_runs": 0,
	"victories": 0,
	"best_zone": 1,
	"banked_capsules": 0,
	"upgrades": {
		"vitality_lv": 0,   # +10 HP máx por nível
		"lungs_lv": 0,      # +10 Fôlego máx por nível
		"scalpel_lv": 0     # +8% Dano base por nível
	}
}




# ==========================================================
# CURVAS DE DIFICULDADE E ECONOMIA
# ==========================================================
func get_enemy_hp_multiplier() -> float:
	var zone_scale := 1.0 + float(current_zone - 1) * BALANCE["enemy_hp_per_zone"]
	var room_scale := 1.0 + float(rooms_cleared_in_run) * BALANCE["enemy_hp_per_room"]
	return zone_scale * room_scale


func get_enemy_damage_multiplier() -> float:
	return 1.0 + float(current_zone - 1) * BALANCE["enemy_dmg_per_zone"]


func get_room_capsule_reward() -> int:
	var z_bonus: int = (current_zone - 1) * int(BALANCE["capsule_bonus_per_zone"])
	var min_c: int = int(BALANCE["base_capsule_min"]) + z_bonus
	var max_c: int = int(BALANCE["base_capsule_max"]) + z_bonus
	return randi_range(min_c, max_c)


func get_pharmacy_price(base_price: int) -> int:
	var mult := 1.0 + float(current_zone - 1) * BALANCE["pharmacy_inflation_per_zone"]
	return int(round(float(base_price) * mult))


# Bônus permanentes aplicados ao Player no início da run
func get_meta_bonus_hp() -> float:
	return float(meta_data["upgrades"].get("vitality_lv", 0)) * 10.0


func get_meta_bonus_breath() -> float:
	return float(meta_data["upgrades"].get("lungs_lv", 0)) * 10.0


func get_meta_damage_multiplier() -> float:
	return 1.0 + float(meta_data["upgrades"].get("scalpel_lv", 0)) * 0.08


# ==========================================================
# REGISTRO DE FIM DE RUN E SALVAMENTO EM DISCO
# ==========================================================
func record_run_end(victory: bool) -> void:
	meta_data["total_runs"] = int(meta_data.get("total_runs", 0)) + 1
	if victory:
		meta_data["victories"] = int(meta_data.get("victories", 0)) + 1
	if current_zone > int(meta_data.get("best_zone", 1)):
		meta_data["best_zone"] = current_zone
	
	# Converte parte das cápsulas da run em cápsulas permanentes (100% na vitória, 25% na derrota)
	var current_caps: int = get("capsules") if get("capsules") != null else 0
	var retention: float = 1.0 if victory else float(BALANCE["meta_capsule_retention"])
	var banked_gain: int = int(floor(float(current_caps) * retention))
	meta_data["banked_capsules"] = int(meta_data.get("banked_capsules", 0)) + banked_gain
	
	save_progress()


func buy_meta_upgrade(upgrade_key: String, cost: int) -> bool:
	var banked: int = int(meta_data.get("banked_capsules", 0))
	if banked < cost:
		return false
	if not meta_data["upgrades"].has(upgrade_key):
		return false
	meta_data["banked_capsules"] = banked - cost
	meta_data["upgrades"][upgrade_key] = int(meta_data["upgrades"][upgrade_key]) + 1
	save_progress()
	return true


func save_progress() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(meta_data, "\t"))
		file.close()


func load_progress() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		for key in parsed.keys():
			if key == "upgrades" and parsed[key] is Dictionary:
				for u_key in parsed[key].keys():
					meta_data["upgrades"][u_key] = parsed[key][u_key]
			else:
				meta_data[key] = parsed[key]
		
