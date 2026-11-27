extends Node

# ==============================================================================
# PARÂMETROS DE FÍSICA, ESCALADA, DASH E KNOCKBACK
# ==============================================================================
@export_group("Movimentação e Física")
@export var move_speed: float = 140.0
@export var acceleration: float = 1200.0
@export var friction: float = 1400.0
@export var jump_velocity: float = -360.0
@export var jump_release_multiplier: float = 0.45
@export var gravity_up: float = 850.0
@export var gravity_down: float = 1100.0

@export_group("Escalada de Parede")
@export var climb_up_speed: float = 115.0
@export var climb_slide_speed: float = 55.0
@export var wall_jump_push_x: float = 220.0
@export var wall_jump_velocity_y: float = -350.0

@export_group("Dash")
@export var dash_speed: float = 380.0
const DASH_DURATION: float = 0.25
const DASH_IFRAMES_DURATION: float = 0.18
const DASH_COOLDOWN: float = 0.30

@export_group("Knockback")
@export var knockback_force: float = 350.0
@export var knockback_duration: float = 0.18

const COYOTE_TIME: float = 0.08
const JUMP_BUFFER_TIME: float = 0.10

var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var wall_jump_lock_timer: float = 0.0
var dash_timer: float = 0.0
var dash_cooldown_timer: float = 0.0
var knockback_timer: float = 0.0
var hurt_timer: float = 0.0
var stomp_invuln_timer: float = 0.0

var is_invincible: bool = false
var knockback_direction: Vector2 = Vector2.ZERO

var player: CharacterBody2D = null


## Vincula o componente de movimentação ao nó principal do jogador.
func setup(p_player: CharacterBody2D) -> void:
	player = p_player


## Lê o eixo horizontal de movimento (com fallback para ui_left/ui_right).
func get_horizontal_input() -> float:
	var axis: float = Input.get_axis("move_left", "move_right")
	if axis == 0.0:
		axis = Input.get_axis("ui_left", "ui_right")
	return axis


## Atualiza todos os timers relacionados a pulo, wall jump, dash, dano e invulnerabilidade.
func update_timers(delta: float) -> void:
	if player.is_on_floor():
		coyote_timer = COYOTE_TIME
	else:
		coyote_timer = max(coyote_timer - delta, 0.0)
	
	if wall_jump_lock_timer > 0.0:
		wall_jump_lock_timer = max(wall_jump_lock_timer - delta, 0.0)
	
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		jump_buffer_timer = max(jump_buffer_timer - delta, 0.0)
	
	if dash_cooldown_timer > 0.0:
		dash_cooldown_timer = max(dash_cooldown_timer - delta, 0.0)
	if hurt_timer > 0.0:
		hurt_timer = max(hurt_timer - delta, 0.0)
	if stomp_invuln_timer > 0.0:
		stomp_invuln_timer = max(stomp_invuln_timer - delta, 0.0)


# ==============================================================================
# GRAVIDADE, PULO E LOCOMOÇÃO BASE
# ==============================================================================

## Aplica gravidade assimétrica (mais leve na subida, mais firme na queda).
func apply_gravity(delta: float) -> void:
	if not player.is_on_floor():
		if player.velocity.y < 0.0:
			player.velocity.y += gravity_up * delta
		else:
			player.velocity.y += gravity_down * delta


## Processa pulo com coyote time, jump buffer, custo de fôlego e altura variável ao soltar o botão.
func handle_jump() -> void:
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		if player.stats.consume_breath(player.stats.COST_JUMP):
			player.velocity.y = jump_velocity
			jump_buffer_timer = 0.0
			coyote_timer = 0.0
	
	if Input.is_action_just_released("jump") and player.velocity.y < 0.0:
		player.velocity.y *= jump_release_multiplier


## Controla aceleração/atrito horizontal e atualiza a direção para a qual o personagem olha.
func handle_horizontal_movement(delta: float) -> void:
	if wall_jump_lock_timer > 0.0:
		return
	
	var input_axis: float = get_horizontal_input()
	var speed_mult: float = player.stats.exhaustion_speed_multiplier if player.stats.is_exhausted else 1.0
	var current_max_speed: float = move_speed * speed_mult
	
	if input_axis != 0.0:
		player.velocity.x = move_toward(player.velocity.x, input_axis * current_max_speed, acceleration * delta)
		player.facing_direction = 1 if input_axis > 0.0 else -1
		player.combat.update_attack_direction()
	else:
		player.velocity.x = move_toward(player.velocity.x, 0.0, friction * delta)


## Define o estado de locomoção padrão (IDLE, RUN, JUMP ou FALL) conforme contato com o solo e velocidade.
func update_locomotion_state() -> void:
	if not player.is_on_floor():
		player.current_state = player.State.JUMP if player.velocity.y < 0.0 else player.State.FALL
	elif abs(player.velocity.x) > 5.0:
		player.current_state = player.State.RUN
	else:
		player.current_state = player.State.IDLE


# ==============================================================================
# ESCALADA DE PAREDES E WALL JUMP
# ==============================================================================

## Verifica se o personagem está encostado em uma parede válida para escalada (ignorando inimigos e barreiras de muco).
func can_climb_current_wall() -> bool:
	if not player.is_on_wall():
		return false
	
	for i in range(player.get_slide_collision_count()):
		var col: KinematicCollision2D = player.get_slide_collision(i)
		if abs(col.get_normal().x) > 0.7:
			var collider: Object = col.get_collider()
			if collider is Node:
				if collider.is_in_group("key_obstacle") or collider.has_method("dissolve_mucus"):
					return false
				if collider.is_in_group("enemies"):
					return false
	return true


## Retorna true se o jogador estiver pressionando o comando de subir (W ou Seta Cima).
func is_pressing_climb_up() -> bool:
	return Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)


## Retorna true se o jogador estiver pressionando o comando de descer (S ou Seta Baixo).
func is_pressing_climb_down() -> bool:
	return Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)


## Avalia se o personagem deve entrar no estado de escalada de parede.
func check_wall_climb_entry() -> bool:
	if wall_jump_lock_timer > 0.0 or not can_climb_current_wall():
		return false
	
	var wall_normal_x: float = player.get_wall_normal().x
	var input_axis: float = get_horizontal_input()
	var pushing_toward_wall: bool = (input_axis * wall_normal_x) < -0.1
	
	if (not player.is_on_floor() and pushing_toward_wall) or is_pressing_climb_up():
		player.current_state = player.State.WALL_CLIMB
		return true
	
	return false


## Executa a física de subida, deslizamento, saída ou wall jump enquanto estiver escalando.
func process_wall_climb_state(_delta: float) -> void:
	if not can_climb_current_wall():
		update_locomotion_state()
		return
	
	var wall_normal_x: float = player.get_wall_normal().x
	var wall_dir: int = -int(sign(wall_normal_x))
	var input_axis: float = get_horizontal_input()
	
	if check_dash_input():
		return
	
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		player.velocity.y = wall_jump_velocity_y
		player.velocity.x = wall_normal_x * wall_jump_push_x
		player.facing_direction = int(sign(wall_normal_x))
		player.combat.update_attack_direction()
		wall_jump_lock_timer = 0.16
		player.current_state = player.State.JUMP
		return
	
	if (input_axis * wall_normal_x) > 0.2 and not is_pressing_climb_up():
		player.velocity.x = input_axis * move_speed
		update_locomotion_state()
		return
	
	player.velocity.x = wall_dir * 40.0
	player.facing_direction = wall_dir
	player.combat.update_attack_direction()
	
	var speed_mult: float = player.stats.exhaustion_speed_multiplier if player.stats.is_exhausted else 1.0
	if is_pressing_climb_up() or (input_axis * wall_normal_x) < -0.1:
		player.velocity.y = -climb_up_speed * speed_mult
	elif is_pressing_climb_down():
		player.velocity.y = climb_slide_speed * 1.6
	else:
		player.velocity.y = climb_slide_speed
		if player.is_on_floor():
			update_locomotion_state()


# ==============================================================================
# DASH COM FRAMES DE INVENCIBILIDADE (I-FRAMES)
# ==============================================================================

## Verifica se o botão de dash foi pressionado e se há fôlego e cooldown disponíveis.
func check_dash_input() -> bool:
	if Input.is_action_just_pressed("dash"):
		if not player.stats.is_exhausted and dash_cooldown_timer <= 0.0 and player.stats.breath >= player.stats.COST_DASH:
			start_dash()
			return true
	return false


## Inicia o dash horizontal consumindo fôlego e ativando invencibilidade inicial.
func start_dash() -> void:
	AudioManager.play_sfx("dash", -3.0)
	player.stats.consume_breath(player.stats.COST_DASH)
	player.current_state = player.State.DASH
	dash_timer = DASH_DURATION
	
	var input_axis: float = get_horizontal_input()
	if input_axis != 0.0:
		player.facing_direction = 1 if input_axis > 0.0 else -1
	
	player.combat.update_attack_direction()
	set_dash_iframes(true)
	
	player.velocity.y = 0.0
	player.velocity.x = player.facing_direction * dash_speed


## Mantém a velocidade constante do dash e desliga os i-frames ao fim da janela de invencibilidade.
func process_dash_state(delta: float) -> void:
	dash_timer -= delta
	var elapsed: float = DASH_DURATION - dash_timer
	
	set_dash_iframes(elapsed <= DASH_IFRAMES_DURATION)
	
	player.velocity.y = 0.0
	player.velocity.x = player.facing_direction * dash_speed
	
	if dash_timer <= 0.0:
		end_dash()


## Ativa ou desativa a invencibilidade do dash na Layer 1, mantendo inimigos (Layer 3) fora da máscara física.
func set_dash_iframes(active: bool) -> void:
	is_invincible = active
	player.set_collision_layer_value(1, not active)
	player.set_collision_mask_value(3, false)


## Finaliza o dash, aplica cooldown e retorna o personagem à locomoção normal.
func end_dash() -> void:
	set_dash_iframes(false)
	dash_cooldown_timer = DASH_COOLDOWN
	player.velocity.x = 0.0
	update_locomotion_state()


# ==============================================================================
# KNOCKBACK E QUIQUE NA CABEÇA DE INIMIGOS (HEAD BOUNCE)
# ==============================================================================

## Aplica impulso de recuo ao sofrer dano e coloca o jogador no estado KNOCKBACK.
func apply_knockback(attacker_dir: int = 0, custom_duration: float = -1.0) -> void:
	if player.current_state == player.State.DEAD:
		return
	
	if player.current_state == player.State.ATTACK:
		player.combat.end_attack_cleanup()
	
	var dir_x: float = float(sign(attacker_dir)) if attacker_dir != 0 else -float(player.facing_direction)
	knockback_direction = Vector2(dir_x, -0.35).normalized()
	knockback_timer = custom_duration if custom_duration > 0.0 else knockback_duration
	
	player.current_state = player.State.KNOCKBACK
	player.velocity = knockback_direction * knockback_force


## Atualiza o movimento forçado de recuo até o término do knockback_timer.
func process_knockback_state(delta: float) -> void:
	knockback_timer -= delta
	player.velocity = knockback_direction * knockback_force
	if knockback_timer <= 0.0:
		update_locomotion_state()


## Detecta quando os pés do personagem caem sobre um inimigo e aplica um quique para cima com breve invulnerabilidade.
func check_enemy_head_bounce() -> void:
	if player.is_on_floor() or player.velocity.y <= 15.0:
		return
	if player.current_state in [player.State.DEAD, player.State.HURT, player.State.KNOCKBACK, player.State.DASH, player.State.WALL_CLIMB]:
		return
	
	var player_feet: Vector2 = player.global_position + Vector2(0.0, 34.0)
	
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or not (enemy is Node2D):
			continue
		
		var dx: float = abs(player_feet.x - enemy.global_position.x)
		var dy: float = enemy.global_position.y - player_feet.y
		
		if dx <= 18.0 and dy >= -8.0 and dy <= 20.0:
			player.velocity.y = jump_velocity * 0.85
			coyote_timer = 0.0
			stomp_invuln_timer = 0.15
			if player.current_state != player.State.ATTACK:
				player.current_state = player.State.JUMP
			break
