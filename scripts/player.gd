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
const COST_LIGHT_ATTACK: float = 8.0
const COST_JUMP: float = 10.0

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
var stomp_invuln_timer: float = 0.0

# --- SISTEMA DE COMBATE ---
@export_group("Combate - Bisturi Inicial")
@export var light_damage_1: float = 15.0
@export var light_damage_2: float = 18.0
@export var light_damage_3: float = 20.0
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
var is_heavy_attacking: bool = false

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
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
var weapon_pivot: Node2D
var hitbox: Area2D
var slash_visual: ColorRect

const HITBOX_OFFSET_X: float = 22.0


func _ready() -> void:
	add_to_group("player")
	hp = max_hp
	breath = max_breath
	special = 0.0
	
	refresh_stats_from_run_manager(false)
	hp = max_hp
	breath = max_breath
	
	visual_rect = get_node_or_null("ColorRect")
	_setup_weapon_hitbox()
	
	# Jogador na Layer 1; colide fisicamente APENAS com o cenário (Layer 2)
	collision_layer = 0
	collision_mask = 0
	set_collision_layer_value(1, true)
	set_collision_mask_value(2, true)
	
	_set_hitbox_active(false)


func _setup_weapon_hitbox() -> void:
	weapon_pivot = get_node_or_null("WeaponPivot")
	if not weapon_pivot:
		weapon_pivot = Node2D.new()
		weapon_pivot.name = "WeaponPivot"
		add_child(weapon_pivot)
	
	# Força WeaponPivot no centro exato (0,0) para que +X e -X sejam perfeitamente simétricos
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


func _get_horizontal_input() -> float:
	var axis: float = Input.get_axis("move_left", "move_right")
	if axis == 0.0:
		axis = Input.get_axis("ui_left", "ui_right")
	return axis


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
	_check_enemy_head_bounce()
	_update_debug_visuals()


# --- SISTEMA DE ESCALADA DE PAREDES ---
func _can_climb_current_wall() -> bool:
	if not is_on_wall():
		return false
	
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision2D = get_slide_collision(i)
		if abs(col.get_normal().x) > 0.7:
			var collider: Object = col.get_collider()
			if collider is Node:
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
	var input_axis: float = _get_horizontal_input()
	var pushing_toward_wall: bool = (input_axis * wall_normal_x) < -0.1
	
	if (not is_on_floor() and pushing_toward_wall) or _is_pressing_climb_up():
		current_state = State.WALL_CLIMB
		return true
	
	return false


func _process_wall_climb_state(_delta: float) -> void:
	if not _can_climb_current_wall():
		_update_locomotion_state()
		return
	
	var wall_normal_x: float = get_wall_normal().x
	var wall_dir: int = -int(sign(wall_normal_x))
	var input_axis: float = _get_horizontal_input()
	
	if _check_dash_input():
		return
	
	if jump_buffer_timer > 0.0:
		jump_buffer_timer = 0.0
		velocity.y = wall_jump_velocity_y
		velocity.x = wall_normal_x * wall_jump_push_x
		facing_direction = int(sign(wall_normal_x))
		_update_attack_direction()
		wall_jump_lock_timer = 0.16
		current_state = State.JUMP
		return
	
	if (input_axis * wall_normal_x) > 0.2 and not _is_pressing_climb_up():
		velocity.x = input_axis * move_speed
		_update_locomotion_state()
		return
	
	velocity.x = wall_dir * 40.0
	facing_direction = wall_dir
	_update_attack_direction()
	
	var speed_mult: float = exhaustion_speed_multiplier if is_exhausted else 1.0
	if _is_pressing_climb_up() or (input_axis * wall_normal_x) < -0.1:
		velocity.y = -climb_up_speed * speed_mult
	elif _is_pressing_climb_down():
		velocity.y = climb_slide_speed * 1.6
	else:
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
		
		
	if stomp_invuln_timer > 0.0:
		stomp_invuln_timer = max(stomp_invuln_timer - delta, 0.0)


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


# --- SISTEMA DE COMBATE (BIDIRECIONAL ESQUERDA / DIREITA) ---
func _check_attack_input() -> bool:
	if attack_buffer_timer <= 0.0:
		return false
	
	# Permite virar imediatamente para esquerda ou direita no instante do ataque
	var input_axis: float = _get_horizontal_input()
	if input_axis != 0.0:
		facing_direction = 1 if input_axis > 0.0 else -1
	
	_update_attack_direction()
	
	if buffered_heavy:
		if not is_exhausted and breath >= COST_HEAVY_ATTACK:
			attack_buffer_timer = 0.0
			_start_heavy_attack()
			return true
	else:
		if not is_exhausted and breath >= COST_LIGHT_ATTACK:
			attack_buffer_timer = 0.0
			_start_light_combo_attack()
			return true
	
	return false

func _start_light_combo_attack() -> void:
	consume_breath(COST_LIGHT_ATTACK)
	is_heavy_attacking = false
	current_state = State.ATTACK
	hit_targets.clear()
	
	combo_step = (combo_step % 3) + 1
	combo_window_timer = COMBO_RESET_TIME
	
	match combo_step:
		1:
			current_attack_damage = light_damage_1
			attack_timer = 0.18
			if slash_visual:
				slash_visual.color = Color("#fff3b0")
		2:
			current_attack_damage = light_damage_2
			attack_timer = 0.18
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
	_deal_melee_damage_in_front()


func _start_heavy_attack() -> void:
	consume_breath(COST_HEAVY_ATTACK)
	is_heavy_attacking = true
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
	_deal_melee_damage_in_front()


func _process_attack_state(delta: float) -> void:
	attack_timer -= delta
	velocity.x = move_toward(velocity.x, 0.0, friction * delta)
	
	if attack_timer > 0.05:
		_deal_melee_damage_in_front()
	else:
		_set_hitbox_active(false)
	
	if attack_timer <= 0.0:
		_end_attack_cleanup()
		if not _check_attack_input():
			_update_locomotion_state()


func _end_attack_cleanup() -> void:
	is_heavy_attacking = false
	_set_hitbox_active(false)
	hit_targets.clear()


func _set_hitbox_active(active: bool) -> void:
	_update_attack_direction()
	if hitbox:
		hitbox.monitoring = active
		if active:
			for body in hitbox.get_overlapping_bodies():
				_on_hitbox_target_entered(body)
			for area in hitbox.get_overlapping_areas():
				_on_hitbox_target_entered(area)
	if slash_visual:
		slash_visual.visible = active


func _update_attack_direction() -> void:
	if weapon_pivot:
		weapon_pivot.position = Vector2.ZERO
		weapon_pivot.scale = Vector2.ONE
	
	if hitbox:
		hitbox.scale = Vector2.ONE
		hitbox.position = Vector2(HITBOX_OFFSET_X * facing_direction, 0.0)
		for child in hitbox.get_children():
			if child is CollisionShape2D:
				child.position = Vector2.ZERO
				child.scale = Vector2.ONE
		if slash_visual:
			slash_visual.position = Vector2(-slash_visual.size.x * 0.5, -slash_visual.size.y * 0.5)


func _deal_melee_damage_in_front() -> void:
	var reach_x: float = 48.0
	var reach_y: float = 38.0
	
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or not (enemy is Node2D):
			continue
		var diff: Vector2 = enemy.global_position - global_position
		var is_in_front: bool = (diff.x * facing_direction >= -12.0) and (abs(diff.x) <= reach_x)
		var is_in_height: bool = abs(diff.y) <= reach_y
		if is_in_front and is_in_height:
			_on_hitbox_target_entered(enemy)
	
	for obstacle in get_tree().get_nodes_in_group("key_obstacle"):
		if not is_instance_valid(obstacle) or not (obstacle is Node2D):
			continue
		var diff: Vector2 = obstacle.global_position - global_position
		if (diff.x * facing_direction >= -12.0) and (abs(diff.x) <= reach_x + 12.0) and (abs(diff.y) <= reach_y + 12.0):
			_on_hitbox_target_entered(obstacle)


func _on_hitbox_target_entered(target: Node) -> void:
	if target == self or target in hit_targets:
		return
	
	var receiver: Node = target
	if not receiver.has_method("take_damage") and not receiver.has_method("dissolve_mucus") and target.get_parent():
		if target.get_parent().has_method("take_damage") or target.get_parent().has_method("dissolve_mucus"):
			receiver = target.get_parent()
	
	if receiver in hit_targets:
		return
	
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
	
	var input_axis: float = _get_horizontal_input()
	if input_axis != 0.0:
		facing_direction = 1 if input_axis > 0.0 else -1
	
	_update_attack_direction()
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
	# Mantém a Layer 3 sempre desativada na máscara física para nunca colidir/flutuar nos inimigos
	set_collision_mask_value(3, false)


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
		if consume_breath(COST_JUMP):
			velocity.y = jump_velocity
			jump_buffer_timer = 0.0
			coyote_timer = 0.0
	
	if Input.is_action_just_released("jump") and velocity.y < 0.0:
		velocity.y *= jump_release_multiplier
		
func _check_enemy_head_bounce() -> void:
# Só quica se estiver no ar, descendo e em estado válido
	if is_on_floor() or velocity.y <= 15.0:
		return
	if current_state in [State.DEAD, State.HURT, State.DASH, State.WALL_CLIMB]:
		return
	
	# Posição dos pés do Médico no mundo (calibrada para a escala 0.16 do player.tscn)
	var player_feet: Vector2 = global_position + Vector2(0.0, 34.0)
	
	for enemy in get_tree().get_nodes_in_group("enemies"):
		if not is_instance_valid(enemy) or not (enemy is Node2D):
			continue
		
		var dx: float = abs(player_feet.x - enemy.global_position.x)
		var dy: float = enemy.global_position.y - player_feet.y
		
		if dx <= 18.0 and dy >= -8.0 and dy <= 20.0:
			velocity.y = jump_velocity * 0.85
			coyote_timer = 0.0
			stomp_invuln_timer = 0.15
			if current_state != State.ATTACK:
				current_state = State.JUMP
			break


func _handle_horizontal_movement(delta: float) -> void:
	if wall_jump_lock_timer > 0.0:
		return
	
	var input_axis: float = _get_horizontal_input()
	var current_max_speed: float = move_speed * (exhaustion_speed_multiplier if is_exhausted else 1.0)
	
	if input_axis != 0.0:
		velocity.x = move_toward(velocity.x, input_axis * current_max_speed, acceleration * delta)
		facing_direction = 1 if input_axis > 0.0 else -1
		_update_attack_direction()
	else:
		velocity.x = move_toward(velocity.x, 0.0, friction * delta)


func _update_locomotion_state() -> void:
	if not is_on_floor():
		current_state = State.JUMP if velocity.y < 0 else State.FALL
	elif abs(velocity.x) > 5.0:
		current_state = State.RUN
	else:
		current_state = State.IDLE


# --- FEEDBACK VISUAL E ANIMAÇÕES ---
func _update_debug_visuals() -> void:
	_update_attack_direction()
	
	# Espelha também a arte procedural RubberHoseArt caso esteja em uso
	var rubber_art := get_node_or_null("RubberHoseArt")
	if rubber_art:
		rubber_art.scale.x = float(facing_direction)
	
	if anim_sprite and anim_sprite.sprite_frames:
		anim_sprite.flip_h = (facing_direction < 0)
		if is_invincible:
			anim_sprite.modulate = Color(1.5, 1.5, 1.5, 0.7)
		elif is_exhausted:
			anim_sprite.modulate = Color("#9e7b76")
		else:
			anim_sprite.modulate = Color.WHITE
		
		var target_anim := "idle"
		match current_state:
			State.RUN:
				target_anim = "run"
			State.JUMP, State.FALL:
				target_anim = "jump"
			State.WALL_CLIMB:
				target_anim = "climb"
			State.DASH:
				target_anim = "dash"
			State.ATTACK:
				if is_heavy_attacking:
					target_anim = "heavy_attack"
				else:
					target_anim = "attack"
		
		if not anim_sprite.sprite_frames.has_animation(target_anim) and current_state == State.WALL_CLIMB:
			for candidate in ["Climb", "CLIMB", "climp", "Climp"]:
				if anim_sprite.sprite_frames.has_animation(candidate):
					target_anim = candidate
					break
		
		if anim_sprite.sprite_frames.has_animation(target_anim):
			if anim_sprite.animation != target_anim or not anim_sprite.is_playing():
				anim_sprite.play(target_anim)


# --- RECEBER DANO, MORTE E SINCRONIZAÇÃO COM RUNMANAGER ---
func take_damage(amount: float, attacker_dir: int = 0) -> void:
	if is_invincible or stomp_invuln_timer > 0.0 or current_state == State.DEAD or current_state == State.HURT:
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
