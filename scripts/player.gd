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

# --- SISTEMA DE COMBATE (Seções 3.2 e 4.4) ---
@export_group("Combate - Bisturi Inicial")
@export var light_damage_1: float = 10.0
@export var light_damage_2: float = 12.0
@export var light_damage_3: float = 18.0
@export var heavy_damage: float = 28.0
@export var special_gain_on_hit: float = 8.0 # Acelera Especial ao acertar golpes

const ATTACK_BUFFER_TIME: float = 0.10 # Buffer de 0,1 s (Seção 3.2)
const COMBO_RESET_TIME: float = 0.35 # Tempo máximo para encadear o próximo golpe

var combo_step: int = 0 # 1, 2 ou 3 (ou 4 para ataque pesado)
var attack_timer: float = 0.0
var combo_window_timer: float = 0.0
var attack_buffer_timer: float = 0.0
var buffered_heavy: bool = false
var current_attack_damage: float = 10.0
var hit_targets: Array[Node] = [] # Evita acertar o mesmo inimigo 2x no mesmo golpe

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
@onready var weapon_pivot: Node2D = $WeaponPivot
@onready var hitbox: Area2D = $WeaponPivot/Hitbox
@onready var slash_visual: ColorRect = $WeaponPivot/Hitbox/SlashVisual


func _ready() -> void:
	special = 0.0
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	set_collision_mask_value(3, true)
	
	_set_hitbox_active(false)
	hitbox.body_entered.connect(_on_hitbox_target_entered)
	hitbox.area_entered.connect(_on_hitbox_target_entered)


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_update_resources(delta)
	
	match current_state:
		State.DASH:
			# Ataques NÃO cancelam o Dash (Seção 3.2)
			_process_dash_state(delta)
		State.ATTACK:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			# O Dash PODE cancelar a animação de ataque imediatamente (Seção 3.2)
			if _check_dash_input():
				_end_attack_cleanup()
			else:
				_process_attack_state(delta)
		State.HURT, State.DEAD:
			_set_dash_iframes(false)
			_apply_gravity(delta)
		_:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			_handle_jump()
			_handle_horizontal_movement(delta)
			if not _check_dash_input():
				if not _check_attack_input():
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
	
	# Buffer de Ataque de 0,1 s (Seção 3.2)
	if Input.is_action_just_pressed("attack_light"):
		attack_buffer_timer = ATTACK_BUFFER_TIME
		buffered_heavy = false
	elif Input.is_action_just_pressed("attack_heavy"):
		attack_buffer_timer = ATTACK_BUFFER_TIME
		buffered_heavy = true
	else:
		attack_buffer_timer = max(attack_buffer_timer - delta, 0.0)
	
	if combo_window_timer > 0.0 and current_state != State.ATTACK:
		combo_window_timer = max(combo_window_timer - delta, 0.0)
		if combo_window_timer <= 0.0:
			combo_step = 0
	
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


# --- SISTEMA DE COMBATE (Combo de 3 golpes e Ataque Pesado) ---
func _check_attack_input() -> bool:
	if attack_buffer_timer <= 0.0:
		return false
	
	if buffered_heavy:
		# Ataque pesado gasta 15 de Fôlego (Seção 4.2)
		if not is_exhausted and breath >= COST_HEAVY_ATTACK:
			attack_buffer_timer = 0.0
			_start_heavy_attack()
			return true
	else:
		attack_buffer_timer = 0.0
		_start_light_combo_attack()
		return true
	
	return false


func _start_light_combo_attack() -> void:
	current_state = State.ATTACK
	hit_targets.clear()
	
	# Avança o combo (1 -> 2 -> 3 -> 1)
	combo_step = (combo_step % 3) + 1
	combo_window_timer = COMBO_RESET_TIME
	
	match combo_step:
		1:
			current_attack_damage = light_damage_1
			attack_timer = 0.16
			slash_visual.color = Color("#fff3b0") # Amarelo claro (Golpe 1)
		2:
			current_attack_damage = light_damage_2
			attack_timer = 0.16
			slash_visual.color = Color("#ffd166") # Laranja claro (Golpe 2)
		3:
			current_attack_damage = light_damage_3
			attack_timer = 0.24 # 3º golpe mais forte
			slash_visual.color = Color("#ef476f") # Vermelho forte (Finalizador do combo)
	
	# Pequeno impulso frontal para dar peso ao golpe (estilo Dead Cells)
	if is_on_floor():
		velocity.x = facing_direction * (70.0 if combo_step < 3 else 110.0)
	
	_set_hitbox_active(true)


func _start_heavy_attack() -> void:
	consume_breath(COST_HEAVY_ATTACK)
	current_state = State.ATTACK
	hit_targets.clear()
	combo_step = 0
	
	current_attack_damage = heavy_damage
	attack_timer = 0.32
	slash_visual.color = Color("#ff9f1c") # Laranja intenso para Ataque Pesado
	
	if is_on_floor():
		velocity.x = facing_direction * 130.0
	
	_set_hitbox_active(true)


func _process_attack_state(delta: float) -> void:
	attack_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, friction * delta)
	
	# Desliga a hitbox nos instantes finais do golpe (recovery frames)
	if attack_timer <= 0.05:
		_set_hitbox_active(false)
	
	if attack_timer <= 0.0:
		_end_attack_cleanup()
		# Se o jogador já apertou ataque no buffer (0,1s), encadeia o próximo golpe imediatamente
		if not _check_attack_input():
			_update_locomotion_state()


func _end_attack_cleanup() -> void:
	_set_hitbox_active(false)
	hit_targets.clear()


func _set_hitbox_active(active: bool) -> void:
	weapon_pivot.scale.x = float(facing_direction)
	hitbox.monitoring = active
	slash_visual.visible = active


func _on_hitbox_target_entered(target: Node) -> void:
	if target == self or target in hit_targets:
		return
	
	# Verifica se o alvo (ou o pai da Hurtbox) tem a função take_damage
	var receiver: Node = target
	if not receiver.has_method("take_damage") and target.get_parent().has_method("take_damage"):
		receiver = target.get_parent()
	
	if receiver.has_method("take_damage"):
		hit_targets.append(receiver)
		receiver.take_damage(current_attack_damage, facing_direction)
		
		# Ganha barra de Especial ao acertar golpes (Seção 4.1)
		special = min(special + special_gain_on_hit, max_special)
		special_changed.emit(special, max_special)


# --- LÓGICA DO DASH COM I-FRAMES (Seção 4.3) ---
func _check_dash_input() -> bool:
	if Input.is_action_just_pressed("dash"):
		if not is_exhausted and dash_cooldown_timer <= 0.0 and breath >= COST_DASH:
			_start_dash()
			return true
	return false


func _start_dash() -> void:
	consume_breath(COST_DASH)
	current_state = State.DASH
	dash_timer = DASH_DURATION
	
	var input_axis: float = Input.get_axis("move_left", "move_right")
	if input_axis != 0:
		facing_direction = sign(input_axis)
	
	_set_dash_iframes(true)
	
	velocity.y = 0.0
	velocity.x = facing_direction * dash_speed


func _process_dash_state(delta: float) -> void:
	dash_timer -= delta
	var elapsed: float = DASH_DURATION - dash_timer
	
	var should_have_iframes: bool = elapsed <= DASH_IFRAMES_DURATION
	_set_dash_iframes(should_have_iframes)
	
	velocity.y = 0.0
	velocity.x = facing_direction * dash_speed
	
	if dash_timer <= 0.0:
		_end_dash()


func _set_dash_iframes(active: bool) -> void:
	is_invincible = active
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
		weapon_pivot.scale.x = float(facing_direction)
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
		visual_rect.color = Color("#ffffff")
	elif is_exhausted:
		visual_rect.color = Color("#7a5c58")
	else:
		visual_rect.color = Color("#e6d6b8")
