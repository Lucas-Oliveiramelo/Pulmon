extends CharacterBody2D

# ==============================================================================
# SINAIS PARA A INTERFACE (HUD) E SISTEMAS EXTERNOS
# ==============================================================================
signal hp_changed(current: float, maximum: float)
signal breath_changed(current: float, maximum: float, is_exhausted: bool)
signal special_changed(current: float, maximum: float)
signal heal_charges_changed(current: int, maximum: int)

# ==============================================================================
# MÁQUINA DE ESTADOS E COMPONENTES
# ==============================================================================
enum State { IDLE, RUN, JUMP, FALL, WALL_CLIMB, DASH, ATTACK, HURT, KNOCKBACK, DEAD }
var current_state: State = State.IDLE
var facing_direction: int = 1
var _last_heal_frame: int = -1

const STATS_SCRIPT := preload("res://scripts/player_components/player_stats.gd")
const MOVEMENT_SCRIPT := preload("res://scripts/player_components/player_movement.gd")
const COMBAT_SCRIPT := preload("res://scripts/player_components/player_combat.gd")
const HEALING_SCRIPT := preload("res://scripts/player_components/player_healing.gd")
const VISUALS_SCRIPT := preload("res://scripts/player_components/player_visuals.gd")

var stats: Node = null
var movement: Node = null
var combat: Node = null
var healing: Node = null
var visuals: Node = null

# ==============================================================================
# PROPRIEDADES PROXY (COMPATIBILIDADE COM PROCEDURAL_ROOM, HUD E INIMIGOS)
# ==============================================================================
var hp: float:
	get: return stats.hp if stats else 100.0
	set(v):
		if stats:
			stats.hp = v

var max_hp: float:
	get: return stats.max_hp if stats else 100.0
	set(v):
		if stats:
			stats.max_hp = v

var breath: float:
	get: return stats.breath if stats else 100.0
	set(v):
		if stats:
			stats.breath = v

var max_breath: float:
	get: return stats.max_breath if stats else 100.0
	set(v):
		if stats:
			stats.max_breath = v

var special: float:
	get: return stats.special if stats else 0.0
	set(v):
		if stats:
			stats.special = v

var max_special: float:
	get: return stats.max_special if stats else 100.0
	set(v):
		if stats:
			stats.max_special = v

var is_exhausted: bool:
	get: return stats.is_exhausted if stats else false
	set(v):
		if stats:
			stats.is_exhausted = v


## Inicializa camadas físicas, carrega todos os componentes e configura o estado inicial do jogador.
func _ready() -> void:
	add_to_group("player")
	
	# Jogador na Layer 1; colide fisicamente APENAS com o cenário (Layer 2)
	collision_layer = 0
	collision_mask = 0
	set_collision_layer_value(1, true)
	set_collision_mask_value(2, true)
	
	stats = _get_or_create_component("StatsComponent", STATS_SCRIPT)
	visuals = _get_or_create_component("VisualsComponent", VISUALS_SCRIPT)
	movement = _get_or_create_component("MovementComponent", MOVEMENT_SCRIPT)
	combat = _get_or_create_component("CombatComponent", COMBAT_SCRIPT)
	healing = _get_or_create_component("HealingComponent", HEALING_SCRIPT)
	
	stats.setup(self)
	visuals.setup(self)
	movement.setup(self)
	combat.setup(self)
	healing.setup(self)


## Busca um componente já presente na árvore da cena ou cria uma instância automaticamente em tempo de execução.
func _get_or_create_component(node_name: String, script_res: GDScript) -> Node:
	var comp := get_node_or_null(node_name)
	if not comp:
		comp = script_res.new()
		comp.name = node_name
		add_child(comp)
	return comp


## Loop principal de física: atualiza timers/recursos e executa o comportamento do estado atual da máquina de estados.
func _physics_process(delta: float) -> void:
	stats.update_timers(delta)
	stats.update_resources(delta)
	movement.update_timers(delta)
	combat.update_timers(delta)
	
	var hp_before_heal: float = hp
	healing.update_timers(delta)
	healing.check_heal_input()
	if hp > hp_before_heal:
		_trigger_heal_feedback(hp - hp_before_heal)
	
	match current_state:
		State.KNOCKBACK:
			movement.set_dash_iframes(false)
			movement.process_knockback_state(delta)
		State.DASH:
			movement.process_dash_state(delta)
		State.WALL_CLIMB:
			movement.set_dash_iframes(false)
			movement.process_wall_climb_state(delta)
		State.ATTACK:
			movement.set_dash_iframes(false)
			movement.apply_gravity(delta)
			if movement.check_dash_input():
				combat.end_attack_cleanup()
			else:
				combat.process_attack_state(delta)
		State.HURT:
			movement.set_dash_iframes(false)
			movement.apply_gravity(delta)
			velocity.x = move_toward(velocity.x, 0.0, movement.friction * delta)
			if movement.hurt_timer <= 0.0:
				movement.update_locomotion_state()
		State.DEAD:
			movement.set_dash_iframes(false)
			movement.apply_gravity(delta)
			velocity.x = move_toward(velocity.x, 0.0, movement.friction * delta)
		_:
			movement.set_dash_iframes(false)
			movement.apply_gravity(delta)
			movement.handle_jump()
			movement.handle_horizontal_movement(delta)
			if not movement.check_dash_input():
				if not combat.check_special_input():
					if not combat.check_attack_input():
						if not movement.check_wall_climb_entry():
							movement.update_locomotion_state()
	
	move_and_slide()
	visuals.update_visuals(delta)
	movement.check_enemy_head_bounce()


# ==============================================================================
# API PÚBLICA (FACHADA PARA INIMIGOS, PROJÉTEIS, SALAS E ITENS)
# ==============================================================================

## Aplica dano ao jogador respeitando invencibilidade, gerenciando knockback ou morte/reinício da run.
func take_damage(amount: float, attacker_dir: int = 0) -> void:
	if movement.is_invincible or movement.stomp_invuln_timer > 0.0 or movement.hurt_timer > 0.0 or current_state in [State.DEAD, State.HURT, State.KNOCKBACK]:
		return
	
	var is_dead: bool = stats.apply_damage(amount)
	
	GameFeel.shake_camera(6.5)
	GameFeel.hitstop(0.06)
	GameFeel.spawn_hit_burst(global_position, Color("#a8342c"), 10)
	AudioManager.play_sfx("player_hurt")
	
	if current_state == State.ATTACK:
		combat.end_attack_cleanup()
	
	if is_dead:
		current_state = State.DEAD
		await get_tree().create_timer(1.0).timeout
		if is_inside_tree():
			healing.reset_charges_on_death()
			RunManager.start_new_run()
			get_tree().reload_current_scene()
	else:
		movement.hurt_timer = 0.60
		apply_knockback(attacker_dir)


## Dispara número flutuante verde e som de cura sem duplicar no mesmo frame físico.
func _trigger_heal_feedback(heal_amount: float) -> void:
	var frame_now: int = Engine.get_physics_frames()
	if heal_amount <= 0.0 or _last_heal_frame == frame_now:
		return
	_last_heal_frame = frame_now
	GameFeel.spawn_damage_number(global_position, heal_amount, false, true)
	AudioManager.play_sfx("heal")


## Impulsiona o jogador para trás (knockback), interrompendo ataques em andamento.
func apply_knockback(attacker_dir: int = 0, custom_duration: float = -1.0) -> void:
	movement.apply_knockback(attacker_dir, custom_duration)


## Retorna o fôlego máximo efetivo considerando penalidades ativas (como dispneia).
func get_effective_max_breath() -> float:
	return stats.get_effective_max_breath()


## Tenta consumir uma quantidade de fôlego, ativando exaustão se zerar.
func consume_breath(amount: float) -> bool:
	return stats.consume_breath(amount)


## Aplica o efeito negativo de dispneia (reduz temporariamente o fôlego máximo em 30%).
func apply_dyspnea(duration: float = 10.0) -> void:
	stats.apply_dyspnea(duration)


## Aplica o efeito negativo de sufocamento (impede temporariamente a regeneração de fôlego).
func apply_suffocation(duration: float = 5.0) -> void:
	stats.apply_suffocation(duration)


## Recalcula atributos máximos com base nos bônus acumulados no RunManager.
func refresh_stats_from_run_manager(heal_bonus: bool = false) -> void:
	stats.refresh_stats_from_run_manager(heal_bonus)


## Consome uma carga do tônico para curar o jogador.
func use_heal_consumable() -> bool:
	var hp_before: float = hp
	var used: bool = healing.use_heal_consumable()
	if used and hp > hp_before:
		_trigger_heal_feedback(hp - hp_before)
	return used


## Restaura todas as cargas do tônico curativo (chamado ao derrotar bosses).
func refill_healing_charges() -> void:
	healing.refill_healing_charges()
