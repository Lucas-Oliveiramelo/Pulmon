extends CharacterBody2D

# --- CONSTANTES DE MOVIMENTAÇÃO ---
@export_group("Movimentação")
@export var move_speed: float = 140.0
@export var acceleration: float = 1200.0
@export var friction: float = 1400.0

# --- CONSTANTES DE PULO E GRAVIDADE ---
@export_group("Pulo e Física")
@export var jump_velocity: float = -300.0
@export var jump_release_multiplier: float = 0.45 # Corta o pulo ao soltar Espaço/A
@export var gravity_up: float = 850.0
@export var gravity_down: float = 1100.0 # Queda mais rápida para sensação ágil (estilo Dead Cells)

# --- REGRAS DO GDD (Seção 3.2) ---
const COYOTE_TIME: float = 0.08
const JUMP_BUFFER_TIME: float = 0.10

# --- VARIÁVEIS DE CONTROLE INTERNO ---
var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var facing_direction: int = 1 # 1 = Direita, -1 = Esquerda


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_apply_gravity(delta)
	_handle_jump()
	_handle_horizontal_movement(delta)
	
	move_and_slide()


func _update_timers(delta: float) -> void:
	# Atualiza o Coyote Time (permite pular até 0.08s após sair da plataforma)
	if is_on_floor():
		coyote_timer = COYOTE_TIME
	else:
		coyote_timer = max(coyote_timer - delta, 0.0)
	
	# Atualiza o Buffer de Pulo (registra o clique até 0.1s antes de tocar o chão)
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		jump_buffer_timer = max(jump_buffer_timer - delta, 0.0)


func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		if velocity.y < 0:
			velocity.y += gravity_up * delta
		else:
			velocity.y += gravity_down * delta


func _handle_jump() -> void:
	# Executa o pulo se o buffer estiver ativo e o Coyote Time permitir
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		velocity.y = jump_velocity
		jump_buffer_timer = 0.0
		coyote_timer = 0.0
	
	# Pulo de altura variável (soltar o botão reduz a subida imediatamente)
	if Input.is_action_just_released("jump") and velocity.y < 0.0:
		velocity.y *= jump_release_multiplier


func _handle_horizontal_movement(delta: float) -> void:
	var input_axis: float = Input.get_axis("move_left", "move_right")
	
	if input_axis != 0:
		velocity.x = move_toward(velocity.x, input_axis * move_speed, acceleration * delta)
		facing_direction = sign(input_axis)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)
