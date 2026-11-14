extends CharacterBody2D

enum State { FLOAT_IDLE, APPROACH, TELEGRAPH_PULSE, PULSE_ATTACK, RECOVERY }
var current_state: State = State.FLOAT_IDLE

@export var max_hp: float = 24.0 # Mais frágil para incentivar matar rápido (Seção 5.2)
@export var contact_damage: float = 6.0
@export var float_speed: float = 55.0
@export var detection_range: float = 170.0
@export var pulse_radius: float = 40.0

var hp: float = 24.0
var state_timer: float = 0.0
var hover_time: float = 0.0
var player_ref: Node2D = null
var visual: ColorRect


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	visual = get_node_or_null("Visual")
	
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)


func _physics_process(delta: float) -> void:
	hover_time += delta * 5.0
	if not player_ref:
		player_ref = get_tree().get_first_node_in_group("player")
	
	state_timer -= delta
	
	match current_state:
		State.FLOAT_IDLE:
			velocity = Vector2(0.0, sin(hover_time) * 18.0)
			if _dist_to_player() <= detection_range:
				current_state = State.APPROACH
		
		State.APPROACH:
			if not player_ref:
				current_state = State.FLOAT_IDLE
			else:
				var target_pos: Vector2 = player_ref.global_position + Vector2(0, -16)
				var dir: Vector2 = (target_pos - global_position).normalized()
				velocity = dir * float_speed
				if _dist_to_player() <= 30.0:
					# Telegrafia: Pulsa e murcha antes de liberar falta de ar (Seção 5.2)
					current_state = State.TELEGRAPH_PULSE
					state_timer = 0.60
		
		State.TELEGRAPH_PULSE:
			velocity = Vector2.ZERO
			if visual:
				# Efeito de pulsar e murchar
				var s: float = 0.65 + abs(sin(hover_time * 3.0)) * 0.65
				visual.scale = Vector2(s, s)
				visual.color = Color("#e5989b")
			if state_timer <= 0.0:
				_reset_visual()
				_trigger_dyspnea_pulse()
				current_state = State.PULSE_ATTACK
				state_timer = 0.25
		
		State.PULSE_ATTACK:
			velocity = Vector2.ZERO
			if state_timer <= 0.0:
				current_state = State.RECOVERY
				state_timer = 1.2
		
		State.RECOVERY:
			velocity = Vector2(0.0, sin(hover_time) * 12.0)
			if state_timer <= 0.0:
				current_state = State.APPROACH
	
	move_and_slide()


func _dist_to_player() -> float:
	if not player_ref:
		return 9999.0
	return global_position.distance_to(player_ref.global_position)


func _trigger_dyspnea_pulse() -> void:
	if player_ref and _dist_to_player() <= pulse_radius:
		# Aplica Dispneia (-30% de Fôlego máximo por 10 s - Seções 4.2 e 5.2)
		if player_ref.has_method("apply_dyspnea"):
			player_ref.apply_dyspnea(10.0)
		if player_ref.has_method("take_damage"):
			var push_dir: int = 1 if player_ref.global_position.x >= global_position.x else -1
			player_ref.take_damage(contact_damage, push_dir)


func _reset_visual() -> void:
	if visual:
		visual.scale = Vector2.ONE
		visual.color = Color("#9d8189")


func take_damage(amount: float, attacker_dir: int = 1) -> void:
	hp -= amount
	velocity.x = attacker_dir * 110.0
	
	if visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and visual:
			visual.color = Color("#9d8189")
	
	if hp <= 0.0:
		queue_free()
