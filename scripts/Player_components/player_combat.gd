extends Node

# ==============================================================================
# PARÂMETROS DE COMBATE (BISTURI, ATAQUE FORTE E ESPECIAL)
# ==============================================================================
@export_group("Combate - Bisturi Inicial")
@export var light_damage_1: float = 15.0
@export var light_damage_2: float = 18.0
@export var light_damage_3: float = 20.0
@export var heavy_damage: float = 28.0
@export var special_damage: float = 55.0
@export var special_gain_on_hit: float = 8.0

const ATTACK_BUFFER_TIME: float = 0.10
const COMBO_RESET_TIME: float = 0.35
const HITBOX_OFFSET_X: float = 22.0

var combo_step: int = 0
var attack_timer: float = 0.0
var attack_total_duration: float = 0.20
var impact_start_ratio: float = 0.35
var impact_end_ratio: float = 0.75

var combo_window_timer: float = 0.0
var attack_buffer_timer: float = 0.0
var buffered_heavy: bool = false
var current_attack_damage: float = 10.0
var hit_targets: Array[Node] = []
var is_heavy_attacking: bool = false
var is_special_attacking: bool = false

var player: CharacterBody2D = null
var weapon_pivot: Node2D = null
var hitbox: Area2D = null
var slash_visual: ColorRect = null


## Vincula o componente ao jogador, configura a hitbox da arma e desativa o corte inicial.
func setup(p_player: CharacterBody2D) -> void:
	player = p_player
	_setup_weapon_hitbox()
	set_hitbox_active(false)


## Garante a existência e o alinhamento simétrico de WeaponPivot, Hitbox e SlashVisual no jogador.
func _setup_weapon_hitbox() -> void:
	weapon_pivot = player.get_node_or_null("WeaponPivot")
	if not weapon_pivot:
		weapon_pivot = Node2D.new()
		weapon_pivot.name = "WeaponPivot"
		player.add_child(weapon_pivot)
	
	weapon_pivot.position = Vector2.ZERO
	weapon_pivot.scale = Vector2.ONE
	
	hitbox = weapon_pivot.get_node_or_null("Hitbox")
	if not hitbox:
		hitbox = Area2D.new()
		hitbox.name = "Hitbox"
		weapon_pivot.add_child(hitbox)
	
	hitbox.position = Vector2(HITBOX_OFFSET_X, 0.0)
	hitbox.scale = Vector2.ONE
	hitbox.collision_layer = 0
	hitbox.collision_mask = 0
	hitbox.set_collision_mask_value(2, true)
	hitbox.set_collision_mask_value(3, true)
	
	var has_shape := false
	for child in hitbox.get_children():
		if child is CollisionShape2D:
			has_shape = true
			child.position = Vector2.ZERO
			child.scale = Vector2.ONE
	
	if not has_shape:
		var shape := CollisionShape2D.new()
		var rect := RectangleShape2D.new()
		rect.size = Vector2(32.0, 26.0)
		shape.shape = rect
		hitbox.add_child(shape)
	
	slash_visual = hitbox.get_node_or_null("SlashVisual")
	if not slash_visual:
		slash_visual = ColorRect.new()
		slash_visual.name = "SlashVisual"
		slash_visual.size = Vector2(28.0, 6.0)
		slash_visual.position = Vector2(-14.0, -3.0)
		slash_visual.visible = false
		hitbox.add_child(slash_visual)
	else:
		slash_visual.position = Vector2(-slash_visual.size.x * 0.5, -slash_visual.size.y * 0.5)
	
	if not hitbox.body_entered.is_connected(_on_hitbox_target_entered):
		hitbox.body_entered.connect(_on_hitbox_target_entered)
	if not hitbox.area_entered.is_connected(_on_hitbox_target_entered):
		hitbox.area_entered.connect(_on_hitbox_target_entered)


## Atualiza buffers de entrada de ataque leve/forte e reseta o passo do combo quando a janela expira.
func update_timers(delta: float) -> void:
	if Input.is_action_just_pressed("attack_light"):
		attack_buffer_timer = ATTACK_BUFFER_TIME
		buffered_heavy = false
	elif Input.is_action_just_pressed("attack_heavy"):
		attack_buffer_timer = ATTACK_BUFFER_TIME
		buffered_heavy = true
	else:
		attack_buffer_timer = max(attack_buffer_timer - delta, 0.0)
	
	if combo_window_timer > 0.0 and player.current_state != player.State.ATTACK:
		combo_window_timer = max(combo_window_timer - delta, 0.0)
		if combo_window_timer <= 0.0:
			combo_step = 0


## Verifica se o ataque especial foi acionado com a barra completamente cheia.
func check_special_input() -> bool:
	if Input.is_action_just_pressed("special") and player.stats.special >= player.stats.max_special:
		trigger_special_attack()
		return true
	return false


## Inicia o ataque especial: restaura o fôlego, limpa debuffs e configura antecipação antes do impacto.
func trigger_special_attack() -> void:
	AudioManager.play_sfx("special", -1.0)
	var input_axis: float = player.movement.get_horizontal_input()
	if input_axis != 0.0:
		player.facing_direction = 1 if input_axis > 0.0 else -1
	update_attack_direction()
	
	player.stats.consume_special_and_boost_breath()
	
	is_heavy_attacking = true
	is_special_attacking = true
	player.current_state = player.State.ATTACK
	
	current_attack_damage = special_damage
	attack_total_duration = 0.80
	attack_timer = attack_total_duration
	impact_start_ratio = 0.55
	impact_end_ratio = 0.85
	
	hit_targets.clear()
	combo_step = 0
	player.velocity.x = 0.0
	
	if slash_visual:
		slash_visual.color = Color("#4cc9f0")
	
	set_hitbox_active(false)


## Consome o buffer de ataque e dispara golpe leve ou golpe forte se houver fôlego suficiente.
func check_attack_input() -> bool:
	if attack_buffer_timer <= 0.0:
		return false
	
	var input_axis: float = player.movement.get_horizontal_input()
	if input_axis != 0.0:
		player.facing_direction = 1 if input_axis > 0.0 else -1
	update_attack_direction()
	
	if buffered_heavy:
		if not player.stats.is_exhausted and player.stats.breath >= player.stats.COST_HEAVY_ATTACK:
			attack_buffer_timer = 0.0
			start_heavy_attack()
			return true
	else:
		if not player.stats.is_exhausted and player.stats.breath >= player.stats.COST_LIGHT_ATTACK:
			attack_buffer_timer = 0.0
			start_light_combo_attack()
			return true
	
	return false


## Inicia o próximo golpe do combo leve de 3 etapas, definindo dano, duração e janela de impacto.
func start_light_combo_attack() -> void:
	AudioManager.play_sfx("attack_light", -4.0)
	player.stats.consume_breath(player.stats.COST_LIGHT_ATTACK)
	is_heavy_attacking = false
	is_special_attacking = false
	player.current_state = player.State.ATTACK
	hit_targets.clear()
	
	combo_step = (combo_step % 3) + 1
	combo_window_timer = COMBO_RESET_TIME
	
	match combo_step:
		1:
			current_attack_damage = light_damage_1
			attack_total_duration = 0.22
			impact_start_ratio = 0.30
			impact_end_ratio = 0.75
			if slash_visual:
				slash_visual.color = Color("#fff3b0")
		2:
			current_attack_damage = light_damage_2
			attack_total_duration = 0.22
			impact_start_ratio = 0.30
			impact_end_ratio = 0.75
			if slash_visual:
				slash_visual.color = Color("#ffd166")
		3:
			current_attack_damage = light_damage_3
			attack_total_duration = 0.28
			impact_start_ratio = 0.35
			impact_end_ratio = 0.80
			if slash_visual:
				slash_visual.color = Color("#ef476f")
	
	attack_timer = attack_total_duration
	if player.is_on_floor():
		player.velocity.x = player.facing_direction * (70.0 if combo_step < 3 else 110.0)
	
	set_hitbox_active(false)


## Inicia o ataque forte com maior antecipação, avanço no chão e dano elevado.
func start_heavy_attack() -> void:
	AudioManager.play_sfx("attack_heavy", -2.0)
	player.stats.consume_breath(player.stats.COST_HEAVY_ATTACK)
	is_heavy_attacking = true
	is_special_attacking = false
	player.current_state = player.State.ATTACK
	hit_targets.clear()
	combo_step = 0
	
	current_attack_damage = heavy_damage
	attack_total_duration = 0.42
	attack_timer = attack_total_duration
	impact_start_ratio = 0.45
	impact_end_ratio = 0.80
	if slash_visual:
		slash_visual.color = Color("#ff9f1c")
	
	if player.is_on_floor():
		player.velocity.x = player.facing_direction * 130.0
	
	set_hitbox_active(false)


## Atualiza a progressão do golpe ativo, ligando a hitbox somente durante os frames de impacto.
func process_attack_state(delta: float) -> void:
	attack_timer -= delta
	player.velocity.x = move_toward(player.velocity.x, 0.0, player.movement.friction * delta)
	
	var progress: float = 1.0 - (attack_timer / max(attack_total_duration, 0.001))
	
	if progress >= impact_start_ratio and progress <= impact_end_ratio:
		if is_special_attacking and hit_targets.is_empty() and player.is_on_floor():
			player.velocity.x = player.facing_direction * 140.0
		set_hitbox_active(true)
		deal_melee_damage_in_front()
	else:
		set_hitbox_active(false)
	
	if attack_timer <= 0.0:
		end_attack_cleanup()
		if not check_attack_input():
			player.movement.update_locomotion_state()


## Limpa flags, desliga a hitbox e esvazia a lista de alvos atingidos ao finalizar ou cancelar um ataque.
func end_attack_cleanup() -> void:
	is_heavy_attacking = false
	is_special_attacking = false
	set_hitbox_active(false)
	hit_targets.clear()


## Ativa ou desativa o monitoramento da Area2D da arma e a visibilidade do rastro do corte.
func set_hitbox_active(active: bool) -> void:
	update_attack_direction()
	if hitbox:
		hitbox.monitoring = active
		if active:
			for body in hitbox.get_overlapping_bodies():
				_on_hitbox_target_entered(body)
			for area in hitbox.get_overlapping_areas():
				_on_hitbox_target_entered(area)
	if slash_visual:
		slash_visual.visible = active


## Espelha a posição horizontal da hitbox conforme a direção atual do jogador (esquerda ou direita).
func update_attack_direction() -> void:
	if weapon_pivot:
		weapon_pivot.position = Vector2.ZERO
		weapon_pivot.scale = Vector2.ONE
	
	if hitbox:
		hitbox.scale = Vector2.ONE
		hitbox.position = Vector2(HITBOX_OFFSET_X * player.facing_direction, 0.0)
		for child in hitbox.get_children():
			if child is CollisionShape2D:
				child.position = Vector2.ZERO
				child.scale = Vector2.ONE
		if slash_visual:
			slash_visual.position = Vector2(-slash_visual.size.x * 0.5, -slash_visual.size.y * 0.5)


## Varre inimigos e obstáculos destrutíveis à frente do personagem dentro do alcance do ataque atual.
func deal_melee_damage_in_front() -> void:
	var reach_x: float = 95.0 if is_special_attacking else 48.0
	var reach_y: float = 55.0 if is_special_attacking else 38.0
	var back_margin: float = -16.0 if is_special_attacking else -12.0
	
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or not (enemy is Node2D):
			continue
		var diff: Vector2 = enemy.global_position - player.global_position
		var is_in_front: bool = (diff.x * player.facing_direction >= back_margin) and (abs(diff.x) <= reach_x)
		var is_in_height: bool = abs(diff.y) <= reach_y
		if is_in_front and is_in_height:
			_on_hitbox_target_entered(enemy)
	
	for obstacle in get_tree().get_nodes_in_group("key_obstacle"):
		if not is_instance_valid(obstacle) or not (obstacle is Node2D):
			continue
		var diff: Vector2 = obstacle.global_position - player.global_position
		if (diff.x * player.facing_direction >= back_margin) and (abs(diff.x) <= reach_x + 12.0) and (abs(diff.y) <= reach_y + 12.0):
			_on_hitbox_target_entered(obstacle)


## Processa o acerto em um alvo único por golpe, aplicando bônus de Amoxicilina, dissolução de muco, ganho de especial e GameFeel.
func _on_hitbox_target_entered(target: Node) -> void:
	if target == player or target in hit_targets:
		return
	
	var receiver: Node = target
	if not receiver.has_method("take_damage") and not receiver.has_method("dissolve_mucus") and target.get_parent():
		if target.get_parent().has_method("take_damage") or target.get_parent().has_method("dissolve_mucus"):
			receiver = target.get_parent()
	
	if receiver in hit_targets:
		return
	
	var hit_pos: Vector2 = receiver.global_position if receiver is Node2D else player.global_position
	
	if receiver.has_method("dissolve_mucus") and RunManager.has_key_item("amoxicilina"):
		hit_targets.append(receiver)
		receiver.dissolve_mucus()
		GameFeel.spawn_hit_burst(hit_pos, Color("#9ec482"), 12)
		GameFeel.shake_camera(4.5)
		AudioManager.play_sfx("hit")
		return
	
	if receiver.has_method("take_damage"):
		hit_targets.append(receiver)
		var final_dmg: float = current_attack_damage
		if RunManager.has_method("get_meta_damage_multiplier"):
			final_dmg *= RunManager.get_meta_damage_multiplier()
		if RunManager.has_key_item("amoxicilina"):
			final_dmg *= 1.25
		
		receiver.take_damage(final_dmg, player.facing_direction)
		player.stats.add_special(special_gain_on_hit)
		
		# --- Game Feel e Áudio ---
		var is_strong: bool = is_heavy_attacking or is_special_attacking
		var burst_color: Color = Color("#4cc9f0") if is_special_attacking else Color("#d9c29c")
		GameFeel.spawn_damage_number(hit_pos, final_dmg, is_strong)
		GameFeel.spawn_hit_burst(hit_pos, burst_color, 12 if is_strong else 8)
		GameFeel.shake_camera(5.5 if is_strong else 3.5)
		GameFeel.hitstop(0.06 if is_strong else 0.04)
		AudioManager.play_sfx("hit")
