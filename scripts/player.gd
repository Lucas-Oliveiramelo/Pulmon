extends CharacterBody2D

# --- SINAIS PARA A INTERFACE (HUD) ---
signal hp_changed(current: float, maximum: float)
signal breath_changed(current: float, maximum: float, is_exhausted: bool)
signal special_changed(current: float, maximum: float)

# --- MÁQUINA DE ESTADOS ---
enum State { IDLE, RUN, JUMP, FALL, WALL_CLIMB, DASH, ATTACK, HURT, DEAD }
var current_state: State = State.IDLE

# --- ATRIBUTOS DO PERSONAGEM ---
@export_group("Atributos Base")
@export var max_hp: float = 100.0
@export var max_breath: float = 100.0
@export var max_special: float = 100.0

var hp: float = 100.0
var breath: float = 100.0
var special: float = 0.0

# --- REGRAS DE FÔLEGO E EXAUSTÃO ---
@export_group("Fôlego e Exaustão")
@export var breath_regen_rate: float = 35.0
@export var breath_regen_delay: float = 0.6
@export var exhaustion_duration: float = 1.5
@export var exhaustion_speed_multiplier: float = 0.5

const COST_DASH: float = 20.0
const COST_HEAVY_ATTACK: float = 15.0

var breath_delay_timer: float = 0.0
var exhaustion_timer: float = 0.0
var is_exhausted: bool = false
var dyspnea_timer: float = 0.0
var suffocation_timer: float = 0.0

# --- REGRAS DO DASH ---
@export_group("Dash")
@export var dash_speed: float = 380.0
const DASH_DURATION: float = 0.25
const DASH_IFRAMES_DURATION: float = 0.18
const DASH_COOLDOWN: float = 0.30

var dash_timer: float = 0.0
var dash_cooldown_timer: float = 0.0
var is_invincible: bool = false
var hurt_timer: float = 0.0

# --- SISTEMA DE COMBATE ---
@export_group("Combate - Bisturi Inicial")
@export var light_damage_1: float = 10.0
@export var light_damage_2: float = 12.0
@export var light_damage_3: float = 18.0
@export var heavy_damage: float = 28.0
@export var special_gain_on_hit: float = 8.0

const ATTACK_BUFFER_TIME: float = 0.10
const COMBO_RESET_TIME: float = 0.35

var combo_step: int = 0
var attack_timer: float = 0.0
var combo_window_timer: float = 0.0
var attack_buffer_timer: float = 0.0
var buffered_heavy: bool = false
var current_attack_damage: float = 10.0
var hit_targets: Array[Node] = []

# --- MOVIMENTAÇÃO, PULO E ESCALADA ---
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

const COYOTE_TIME: float = 0.08
const JUMP_BUFFER_TIME: float = 0.10

var coyote_timer: float = 0.0
var jump_buffer_timer: float = 0.0
var wall_jump_lock_timer: float = 0.0
var facing_direction: int = 1

var visual_rect: ColorRect
var weapon_pivot: Node2D
var hitbox: Area2D
var slash_visual: ColorRect


func _ready() -> void:
	add_to_group("player")
	hp = max_hp
	breath = max_breath
	special = 0.0
	
	refresh_stats_from_run_manager(false)
	hp = max_hp
	breath = max_breath
	
	visual_rect = get_node_or_null("ColorRect")
	weapon_pivot = get_node_or_null("WeaponPivot")
	if weapon_pivot:
		hitbox = weapon_pivot.get_node_or_null("Hitbox")
		if hitbox:
			slash_visual = hitbox.get_node_or_null("SlashVisual")
			hitbox.body_entered.connect(_on_hitbox_target_entered)
			hitbox.area_entered.connect(_on_hitbox_target_entered)
	
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	set_collision_mask_value(3, true)
	
	_set_hitbox_active(false)


func _physics_process(delta: float) -> void:
	_update_timers(delta)
	_update_resources(delta)
	
	match current_state:
		State.DASH:
			_process_dash_state(delta)
		State.WALL_CLIMB:
			_set_dash_iframes(false)
			_process_wall_climb_state(delta)
		State.ATTACK:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			if _check_dash_input():
				_end_attack_cleanup()
			else:
				_process_attack_state(delta)
		State.HURT:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			velocity.x = move_toward(velocity.x, 0.0, friction * delta)
			hurt_timer -= delta
			if hurt_timer <= 0.0:
				_update_locomotion_state()
		State.DEAD:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			velocity.x = move_toward(velocity.x, 0.0, friction * delta)
		_:
			_set_dash_iframes(false)
			_apply_gravity(delta)
			_handle_jump()
			_handle_horizontal_movement(delta)
			if not _check_dash_input():
				if not _check_attack_input():
					if not _check_wall_climb_entry():
						_update_locomotion_state()
	
	move_and_slide()
	_update_debug_visuals()


# --- SISTEMA DE ESCALADA DE PAREDES (Ignorando Obstáculos de Item-Chave) ---
func _can_climb_current_wall() -> bool:
	if not is_on_wall():
		return false
	
	# Verifica todos os objetos colididos neste frame
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		# Considera apenas colisões horizontais (paredes)
		if abs(col.get_normal().x) > 0.7:
			var collider: Object = col.get_collider()
			if collider is Node:
				# Bloqueia escalada se for Barreira de Muco ou obstáculo que exige item-chave!
				if collider.is_in_group("key_obstacle") or collider.has_method("dissolve_mucus"):
					return false
				if collider.is_in_group("enemies"):
					return false
	return true


func _is_pressing_climb_up() -> bool:
	return Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)


func _is_pressing_climb_down() -> bool:
	return Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)


func _check_wall_climb_entry() -> bool:
	if wall_jump_lock_timer > 0.0 or not _can_climb_current_wall():
		return false
	
	var wall_normal_x: float = get_wall_normal().x
	var input_axis: float = Input.get_axis("move_left", "move_right")
	var pushing_toward_wall: bool = (input_axis * wall_normal_x) < -0.1
	
	# Entra em escalada ao empurrar contra a parede no ar ou ao segurar W/Cima perto da parede
	if (not is_on_floor() and pushing_toward_wall) or (_is_pressing_climb_up() and pushing_toward_wall):
		current_state = State.WALL_CLIMB
		return true
	
	return false


func _process_wall_climb_state(_delta: float) -> void:
	if not _can_climb_current_wall():
		_update_locomotion_state()
		return
	
	var wall_normal_x: float = get_wall_normal().x
	var wall_dir: int = -int(sign(wall_normal_x)) # Direção em que a parede está (-1 esquerda, 1 direita)
	var input_axis: float = Input.get_axis("move_left", "move_right")
	
	# Se permitir Dash direto da parede
	if _check_dash_input():
		return
	
	# Wall Jump: Se apertar Pulo enquanto escala, salta na direção oposta à parede
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		velocity.y = wall_jump_velocity_y
		velocity.x = wall_normal_x * wall_jump_push_x
		facing_direction = int(sign(wall_normal_x))
		if weapon_pivot:
			weapon_pivot.scale.x = float(facing_direction)
		wall_jump_lock_timer = 0.16
		current_state = State.JUMP
		return
	
	# Se o jogador segurar para o lado oposto da parede sem segurar W, solta da parede
	if (input_axis * wall_normal_x) > 0.2 and not _is_pressing_climb_up():
		velocity.x = input_axis * move_speed
		_update_locomotion_state()
		return
	
	# Mantém leve pressão contra a parede para o is_on_wall() continuar ativo no move_and_slide()
	velocity.x = wall_dir * 25.0
	facing_direction = wall_dir
	
	var speed_mult: float = exhaustion_speed_multiplier if is_exhausted else 1.0
	if _is_pressing_climb_up():
		velocity.y = -climb_up_speed * speed_mult
	elif _is_pressing_climb_down():
		velocity.y = climb_slide_speed * 1.6
	elif (input_axis * wall_normal_x) < -0.1:
		# Se estiver segurando a seta na direção da parede, sobe automaticamente!
		velocity.y = -climb_up_speed * speed_mult
	else:
		# Desliza suavemente se apenas encostar
		velocity.y = climb_slide_speed
		if is_on_floor():
			_update_locomotion_state()


# --- GERENCIAMENTO DE TIMERS E RECURSOS ---
func _update_timers(delta: float) -> void:
	if is_on_floor():
		coyote_timer = COYOTE_TIME
	else:
		coyote_timer = max(coyote_timer - delta, 0.0)
	
	if wall_jump_lock_timer > 0.0:
		wall_jump_lock_timer = max(wall_jump_lock_timer - delta, 0.0)
	
	if Input.is_action_just_pressed("jump"):
		jump_buffer_timer = JUMP_BUFFER_TIME
	else:
		jump_buffer_timer = max(jump_buffer_timer - delta, 0.0)
	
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
		var regen_speed: float = 1.0 + RunManager.bonus_special_regen
		special = min(special + regen_speed * delta, max_special)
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


# --- SISTEMA DE COMBATE ---
func _check_attack_input() -> bool:
	if attack_buffer_timer <= 0.0:
		return false
	
	if buffered_heavy:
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
	
	combo_step = (combo_step % 3) + 1
	combo_window_timer = COMBO_RESET_TIME
	
	match combo_step:
		1:
			current_attack_damage = light_damage_1
			attack_timer = 0.16
			if slash_visual:
				slash_visual.color = Color("#fff3b0")
		2:
			current_attack_damage = light_damage_2
			attack_timer = 0.16
			if slash_visual:
				slash_visual.color = Color("#ffd166")
		3:
			current_attack_damage = light_damage_3
			attack_timer = 0.24
			if slash_visual:
				slash_visual.color = Color("#ef476f")
	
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
	if slash_visual:
		slash_visual.color = Color("#ff9f1c")
	
	if is_on_floor():
		velocity.x = facing_direction * 130.0
	
	_set_hitbox_active(true)


func _process_attack_state(delta: float) -> void:
	attack_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, friction * delta)
	
	if attack_timer <= 0.05:
		_set_hitbox_active(false)
	
	if attack_timer <= 0.0:
		_end_attack_cleanup()
		if not _check_attack_input():
			_update_locomotion_state()


func _end_attack_cleanup() -> void:
	_set_hitbox_active(false)
	hit_targets.clear()


func _set_hitbox_active(active: bool) -> void:
	if weapon_pivot:
		weapon_pivot.scale.x = float(facing_direction)
	if hitbox:
		hitbox.monitoring = active
	if slash_visual:
		slash_visual.visible = active


func _on_hitbox_target_entered(target: Node) -> void:
	if target == self or target in hit_targets:
		return
	
	var receiver: Node = target
	if not receiver.has_method("take_damage") and target.get_parent() and target.get_parent().has_method("take_damage"):
		receiver = target.get_parent()
	
	if receiver.has_method("dissolve_mucus") and RunManager.has_key_item("amoxicilina"):
		hit_targets.append(receiver)
		receiver.dissolve_mucus()
		return
	
	if receiver.has_method("take_damage"):
		hit_targets.append(receiver)
		var final_dmg: float = current_attack_damage
		if RunManager.has_key_item("amoxicilina"):
			final_dmg *= 1.25
		receiver.take_damage(final_dmg, facing_direction)
		
		special = min(special + special_gain_on_hit, max_special)
		special_changed.emit(special, max_special)


# --- LÓGICA DO DASH COM I-FRAMES ---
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
	if wall_jump_lock_timer > 0.0:
		return
	
	var input_axis: float = Input.get_axis("move_left", "move_right")
	var current_max_speed: float = move_speed * (exhaustion_speed_multiplier if is_exhausted else 1.0)
	
	if input_axis != 0:
		velocity.x = move_toward(velocity.x, input_axis * current_max_speed, acceleration * delta)
		facing_direction = sign(input_axis)
		if weapon_pivot:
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
	elif current_state == State.WALL_CLIMB:
		visual_rect.color = Color("#c99e32") # Destaque ocre indicando escalada ativa
	else:
		visual_rect.color = Color("#e6d6b8")


# --- RECEBER DANO, MORTE E SINCRONIZAÇÃO COM RUNMANAGER ---
func take_damage(amount: float, attacker_dir: int = 0) -> void:
	if is_invincible or current_state == State.DEAD or current_state == State.HURT:
		return
	
	hp = max(hp - amount, 0.0)
	hp_changed.emit(hp, max_hp)
	
	if current_state == State.ATTACK:
		_end_attack_cleanup()
	
	if hp <= 0.0:
		current_state = State.DEAD
		await get_tree().create_timer(1.0).timeout
		if is_inside_tree():
			RunManager.start_new_run()
			get_tree().reload_current_scene()
	else:
		current_state = State.HURT
		hurt_timer = 0.20
		velocity.y = -140.0
		if attacker_dir != 0:
			velocity.x = attacker_dir * 160.0


func apply_dyspnea(duration: float = 10.0) -> void:
	dyspnea_timer = duration
	breath = min(breath, get_effective_max_breath())
	breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)


func apply_suffocation(duration: float = 5.0) -> void:
	suffocation_timer = duration


func refresh_stats_from_run_manager(heal_bonus: bool = false) -> void:
	max_hp = 100.0 + RunManager.bonus_max_hp
	max_breath = 100.0 + RunManager.bonus_max_breath
	max_special = 100.0 + RunManager.bonus_max_special
	
	if heal_bonus:
		hp = min(hp + 10.0, max_hp)
		breath = min(breath + 10.0, get_effective_max_breath())
	
	hp_changed.emit(hp, max_hp)
	breath_changed.emit(breath, get_effective_max_breath(), is_exhausted)
	special_changed.emit(special, max_special)
