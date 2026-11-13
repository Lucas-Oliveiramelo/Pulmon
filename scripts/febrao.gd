extends CharacterBody2D

enum State { IDLE, CHASE, TELEGRAPH, EXPLODE_HEAT, RECOVERY, STUNNED }
var current_state: State = State.IDLE

@export_group("Atributos Zona 1 (Seção 7.4)")
@export var max_hp: float = 35.0
@export var heat_damage: float = 12.0
@export var chase_speed: float = 82.0
@export var detection_range: float = 180.0
@export var trigger_range: float = 28.0
@export var explosion_radius: float = 42.0
@export var posture_threshold: float = 25.0

const GRAVITY: float = 950.0

var hp: float = 35.0
var posture_damage: float = 0.0
var state_timer: float = 0.0
var player_ref: Node2D = null

var visual: ColorRect
var heat_wave_visual: ColorRect


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	visual = get_node_or_null("Visual")
	heat_wave_visual = get_node_or_null("HeatWaveVisual")
	if heat_wave_visual:
		heat_wave_visual.visible = false
	
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += GRAVITY * delta
	
	if not player_ref:
		player_ref = get_tree().get_first_node_in_group("player")
	
	state_timer -= delta
	
	match current_state:
		State.IDLE:
			velocity.x = 0.0
			if _dist_to_player() <= detection_range:
				current_state = State.CHASE
		
		State.CHASE:
			if not player_ref:
				current_state = State.IDLE
			else:
				var dir: float = sign(player_ref.global_position.x - global_position.x)
				velocity.x = dir * chase_speed
				# Quando encosta/chega perto do médico, inicia a telegrafia (Seção 5.2)
				if _dist_to_player() <= trigger_range:
					velocity.x = 0.0
					_change_state(State.TELEGRAPH, 0.65)
		
		State.TELEGRAPH:
			velocity.x = 0.0
			# Telegrafia: Fica vermelho intenso e vibra (Seção 5.2)
			if visual:
				visual.color = Color("#ff1e1e")
				visual.position = Vector2(-9 + randf_range(-2.5, 2.5), -26 + randf_range(-1.5, 1.5))
			if state_timer <= 0.0:
				_reset_visual()
				_trigger_heat_explosion()
				_change_state(State.EXPLODE_HEAT, 0.25)
		
		State.EXPLODE_HEAT:
			velocity.x = 0.0
			if state_timer <= 0.0:
				if heat_wave_visual:
					heat_wave_visual.visible = false
				_change_state(State.RECOVERY, 1.0)
		
		State.RECOVERY:
			velocity.x = 0.0
			if state_timer <= 0.0:
				current_state = State.CHASE
		
		State.STUNNED:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			if heat_wave_visual:
				heat_wave_visual.visible = false
			if visual:
				visual.color = Color("#6c757d")
			if state_timer <= 0.0:
				posture_damage = 0.0
				_reset_visual()
				current_state = State.CHASE
	
	move_and_slide()


func _change_state(new_state: State, duration: float) -> void:
	current_state = new_state
	state_timer = duration


func _dist_to_player() -> float:
	if not player_ref:
		return 9999.0
	return global_position.distance_to(player_ref.global_position)


func _trigger_heat_explosion() -> void:
	if heat_wave_visual:
		heat_wave_visual.visible = true
	
	if player_ref and _dist_to_player() <= explosion_radius:
		if player_ref.has_method("take_damage"):
			var push_dir: int = 1 if player_ref.global_position.x >= global_position.x else -1
			player_ref.take_damage(heat_damage, push_dir)


func _reset_visual() -> void:
	if visual:
		visual.position = Vector2(-9, -26)
		visual.color = Color("#d96b43")


func take_damage(amount: float, attacker_dir: int = 1) -> void:
	hp -= amount
	posture_damage += amount
	velocity.x = attacker_dir * 80.0
	
	if posture_damage >= posture_threshold:
		_reset_visual()
		_change_state(State.STUNNED, 1.0)
	
	if visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and visual and current_state != State.STUNNED:
			visual.color = Color("#d96b43")
	
	if hp <= 0.0:
		queue_free()
