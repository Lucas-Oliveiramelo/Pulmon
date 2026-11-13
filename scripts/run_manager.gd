extends Node

signal capsules_changed(total: int)
signal key_item_obtained(item_id: String)
signal tome_collected(tome_name: String)

# --- ESTADO ATUAL DA RUN (Reinicia ao morrer - Seção 7) ---
var current_seed: int = 0
var capsules: int = 0 # Moeda da run gasta na Farmácia (Seção 7.2)
var key_items: Array[String] = [] # Ex.: ["amoxicilina"] (Seção 4.5)

# Bônus acumulados por Tomos na run (Seção 7.1)
var bonus_max_hp: float = 0.0
var bonus_max_breath: float = 0.0
var bonus_max_special: float = 0.0
var bonus_special_regen: float = 0.0

# Meta-progressão permanente (Consultório - Seção 2.5 e 7.3)
var research_points: int = 0


func _ready() -> void:
	start_new_run()


func start_new_run(custom_seed: int = 0) -> void:
	if custom_seed == 0:
		randomize()
		current_seed = randi()
	else:
		current_seed = custom_seed
	
	capsules = 0
	key_items.clear()
	bonus_max_hp = 0.0
	bonus_max_breath = 0.0
	bonus_max_special = 0.0
	bonus_special_regen = 0.0


func add_capsules(amount: int) -> void:
	capsules += amount
	capsules_changed.emit(capsules)


func add_key_item(item_id: String) -> void:
	if item_id not in key_items:
		key_items.append(item_id)
		key_item_obtained.emit(item_id)
		print("Item-chave obtido: ", item_id.to_upper())


func has_key_item(item_id: String) -> bool:
	return item_id in key_items


func apply_tome(tome_type: String) -> void:
	# Efeitos dos Tomos conforme Seção 7.1 do GDD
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
	
	# Atualiza o Player imediatamente se estiver na cena
	var player: Node = get_tree().get_first_node_in_group("player")
	if player and player.has_method("refresh_stats_from_run_manager"):
		player.refresh_stats_from_run_manager(true)
