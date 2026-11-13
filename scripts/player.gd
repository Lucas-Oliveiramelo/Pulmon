extends CharacterBody2D

# --- SINAIS PARA A INTERFACE (HUD) ---
signal hp_changed(current: float, maximum: float)
signal breath_changed(current: float, maximum: float, is_exhausted: bool)
signal special_changed(current: float, maximum: float)

# --- MÁQUINA DE ESTADOS (Seção 11 do GDD) ---
enum State { IDLE, RUN, JUMP, FALL, DASH, ATTACK, HURT, DEAD }
var current_state: State = State.IDLE

# --- ATRIBUTOS DO PERSONAGEM (Seção 4.1) ---
@export_group("Atributos Base")
@export var max_hp: float = 100.0
@export var max_breath: float = 100.0
@export var max_special: float = 100.0

var hp: float = max_hp
var breath: float = max_breath
var special: float = 0.0

# --- REGRAS DE FÔLEGO E EXAUSTÃO (Seção 4.2) ---
@export_group("Fôlego e Exaustão")
@export var breath_regen_rate: float = 35.0
@export var breath_regen_delay: float = 0.6
@export var exhaustion_duration: float = 1.5
@export var exhaustion_speed_multiplier: float = 0.5

const COST_DASH: float = 20.0
const COST_HEAVY_ATTACK: float = 15.0
const COST_SPRINT_PER_SEC: float = 5.0

var breath_delay_timer: float = 0.0
var exhaustion_timer: float = 0.0
var is_exhausted: bool = false

# Efeitos de doenças no Fôlego (Seção 4.2)
var dyspnea_timer: float = 0.0
var suffocation_timer: float = 0.0

# --- REGRAS DO DASH (Seção 4.3) ---
@export_group("Dash")
@export var dash_speed: float = 380.0
const DASH_DURATION: float = 0.25
const DASH_IFRAMES_DURATION: float = 0.18
const DASH_COOLDOWN: float = 0.30

var dash_timer: float = 0.0
var dash_cooldown_timer: float = 0.0
var is_invincible: bool = false

# --- MOVIMENTAÇÃO E PULO ---
@export_group("Movimentação e Física")
@export var move_speed: float = 140.0
@export var acceleration: float = 1200.0
@export var friction: float = 1400.0
@export var jump_velocity: float = -300.0
@export var jump_release_multiplier: float = 0.45
@export var gravity_up: float = 850.0
@export var gravity_down: float = 1100.0

const COYOTE_TIME: float = 0.08
const JUMP_BUFFER_TIME: float = 0.10

var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var facing_direction: int = 1

@onready var visual_rect: ColorRect = $ColorRect


func _ready() -> void:
	special = max_special
	# Força a configuração correta de camadas ao iniciar o jogo:
	# Layer 1 = Player | Mask 2 = Chão | Mask 3 = Inimigos
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	set_collision_mask_value(3, true)


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_update_resources(delta)
	
	match current_state:
		State.DASH:
			_process_dash_state(delta)
		State.HURT, State.DEAD:
			_set_dash_iframes(false)
			_apply_gravity(delta)
		_:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			_handle_jump()
			_handle_horizontal_movement(delta)
			_check_dash_input()
			_update_locomotion_state()
	
	move_and_slide()
	_update_debug_visuals()


# --- GERENCIAMENTO DE TIMERS E RECURSOS ---
func _update_timers(delta: float) -> void:
	if is_on_floor():
		coyote_timer = COYOTE_TIME
	else:
		coyote_timer = max(coyote_timer - delta, 0.0)
	
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		jump_buffer_timer = max(jump_buffer_timer - delta, 0.0)
	
	if dash_cooldown_timer > 0.0:
		dash_cooldown_timer = max(dash_cooldown_timer - delta, 0.0)
	
	if dyspnea_timer > 0.0:
		dyspnea_timer = max(dyspnea_timer - delta, 0.0)
	
	if suffocation_timer > 0.0:
		suffocation_timer = max(suffocation_timer - delta, 0.0)


func _update_resources(delta: float) -> void:
	if special < max_special:
		special = min(special + 1.0 * delta, max_special)
		special_changed.emit(special, max_special)
	
	if is_exhausted:
		exhaustion_timer -= delta
		if exhaustion_timer <= 0.0:
			is_exhausted = false
	
	if breath_delay_timer > 0.0:
		breath_delay_timer = max(breath_delay_timer - delta, 0.0)
	elif suffocation_timer <= 0.0:
		var effective_max: float = get_effective_max_breath()
		if breath < effective_max:
			breath = min(breath + breath_regen_rate * delta, effective_max)
			breath_changed.emit(breath, effective_max, is_exhausted)


func get_effective_max_breath() -> float:
	return max_breath * 0.7 if dyspnea_timer > 0.0 else max_breath


func consume_breath(amount: float) -> bool:
	if is_exhausted or breath < amount:
		return false
	
	breath = max(breath - amount, 0.0)
	breath_delay_timer = breath_regen_delay
	
	if breath <= 0.0:
		is_exhausted = true
		exhaustion_timer = exhaustion_duration
	
	breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)
	return true


# --- LÓGICA DO DASH COM I-FRAMES (Seção 4.3) ---
func _check_dash_input() -> void:
	if Input.is_action_just_pressed("dash"):
		if not is_exhausted and dash_cooldown_timer <= 0.0 and breath >= COST_DASH:
			_start_dash()


func _start_dash() -> void:
	consume_breath(COST_DASH)
	current_state = State.DASH
	dash_timer = DASH_DURATION
	
	var input_axis: float = Input.get_axis("move_left", "move_right")
	if input_axis != 0:
		facing_direction = sign(input_axis)
	
	# Ativa os i-frames imediatamente para não bater na parede do inimigo se estiver colado nele
	_set_dash_iframes(true)
	
	velocity.y = 0.0
	velocity.x = facing_direction * dash_speed


func _process_dash_state(delta: float) -> void:
	dash_timer -= delta
	var elapsed: float = DASH_DURATION - dash_timer
	
	# Mantém os i-frames ativos pelos 0.18s (e desliga nos 0.07s finais do dash)
	var should_have_iframes: bool = elapsed <= DASH_IFRAMES_DURATION
	_set_dash_iframes(should_have_iframes)
	
	velocity.y = 0.0
	velocity.x = facing_direction * dash_speed
	
	if dash_timer <= 0.0:
		_end_dash()


func _set_dash_iframes(active: bool) -> void:
	is_invincible = active
	# Desliga TANTO a Layer 1 do Player QUANTO a Mask 3 (Inimigos) durante os i-frames
	# Assim, nem o Player colide com o inimigo, nem o inimigo colide com o Player!
	set_collision_layer_value(1, not active)
	set_collision_mask_value(3, not active)


func _end_dash() -> void:
	_set_dash_iframes(false)
	dash_cooldown_timer = DASH_COOLDOWN
	velocity.x = 0.0
	_update_locomotion_state()


# --- MOVIMENTAÇÃO E FÍSICA ---
func _apply_gravity(delta: float) -> void:
	if not is_on_floor():
		if velocity.y < 0:
			velocity.y += gravity_up * delta
		else:
			velocity.y += gravity_down * delta


func _handle_jump() -> void:
	if jump_buffer_timer > 0.0 and coyote_timer > 0.0:
		velocity.y = jump_velocity
		jump_buffer_timer = 0.0
		coyote_timer = 0.0
	
	if Input.is_action_just_released("jump") and velocity.y < 0.0:
		velocity.y *= jump_release_multiplier


func _handle_horizontal_movement(delta: float) -> void:
	var input_axis: float = Input.get_axis("move_left", "move_right")
	var current_max_speed: float = move_speed * (exhaustion_speed_multiplier if is_exhausted else 1.0)
	
	if input_axis != 0:
		velocity.x = move_toward(velocity.x, input_axis * current_max_speed, acceleration * delta)
		facing_direction = sign(input_axis)
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)


func _update_locomotion_state() -> void:
	if not is_on_floor():
		current_state = State.JUMP if velocity.y < 0 else State.FALL
	elif abs(velocity.x) > 5.0:
		current_state = State.RUN
	else:
		current_state = State.IDLE


# --- FEEDBACK VISUAL PROVISÓRIO ---
func _update_debug_visuals() -> void:
	if not visual_rect:
		return
	if is_invincible:
		visual_rect.color = Color("#ffffff") # Branco durante i-frames (0.18s)
	elif is_exhausted:
		visual_rect.color = Color("#7a5c58") # Escuro quando exausto
	else:
		visual_rect.color = Color("#e6d6b8") # Sépia normal
