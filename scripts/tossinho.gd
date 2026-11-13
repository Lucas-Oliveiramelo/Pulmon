extends CharacterBody2D

# Máquina de Estados do GDD (Seção 5.5)
enum State { IDLE, PATROL, DETECT, TELEGRAPH, ATTACK, RECOVERY, STUNNED }
var current_state: State = State.PATROL

@export_group("Atributos Zona 1 (Seção 7.4)")
@export var max_hp: float = 30.0
@export var base_damage: float = 8.0
@export var move_speed: float = 45.0
@export var detection_range: float = 160.0
@export var posture_threshold: float = 20.0 # Armadura de postura (Seção 5.5)

const GRAVITY: float = 950.0
const DROPLET_SCENE := preload("res://scenes/enemies/droplet_projectile.tscn")

var hp: float = 30.0
var posture_damage: float = 0.0
var patrol_dir: int = -1
var state_timer: float = 2.0
var patrol_origin_x: float = 0.0
var player_ref: Node2D = null

var visual: ColorRect
var mouth_marker: Marker2D


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	patrol_origin_x = global_position.x
	visual = get_node_or_null("Visual")
	mouth_marker = get_node_or_null("MouthMarker")
	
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
			if _can_detect_player():
				_change_state(State.DETECT, 0.2)
			elif state_timer <= 0.0:
				patrol_dir *= -1
				_change_state(State.PATROL, 2.0)
		
		State.PATROL:
			velocity.x = patrol_dir * move_speed
			if abs(global_position.x - patrol_origin_x) > 55.0 or is_on_wall():
				_change_state(State.IDLE, 0.8)
			elif _can_detect_player():
				_change_state(State.DETECT, 0.2)
		
		State.DETECT:
			velocity.x = 0.0
			_face_player()
			if state_timer <= 0.0:
				# Telegrafia: infla o peito e treme por 0.55s antes de tossir (Seção 5.2)
				_change_state(State.TELEGRAPH, 0.55)
		
		State.TELEGRAPH:
			velocity.x = 0.0
			_face_player()
			# Efeito visual de inflar o peito e tremer
			if visual:
				visual.scale = Vector2(1.25, 1.25)
				visual.position = Vector2(-10 + randf_range(-1.5, 1.5), -26)
				visual.color = Color("#d4e09b")
			if state_timer <= 0.0:
				_reset_visual()
				_change_state(State.ATTACK, 0.2)
				_fire_cough_burst()
		
		State.ATTACK:
			velocity.x = 0.0
			if state_timer <= 0.0:
				_change_state(State.RECOVERY, 1.1)
		
		State.RECOVERY:
			velocity.x = 0.0
			if state_timer <= 0.0:
				_change_state(State.PATROL, 2.0)
		
		State.STUNNED:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			if visual:
				visual.color = Color("#6c757d") # Cinza enquanto atordoado
			if state_timer <= 0.0:
				posture_damage = 0.0
				_reset_visual()
				_change_state(State.PATROL, 1.5)
	
	move_and_slide()


func _change_state(new_state: State, duration: float) -> void:
	current_state = new_state
	state_timer = duration


func _can_detect_player() -> bool:
	if not player_ref:
		return false
	return global_position.distance_to(player_ref.global_position) <= detection_range


func _face_player() -> void:
	if player_ref:
		patrol_dir = 1 if player_ref.global_position.x >= global_position.x else -1
		if mouth_marker:
			mouth_marker.position.x = 10.0 * patrol_dir


func _fire_cough_burst() -> void:
	# Cospe rajada de 3 gotículas em leque (-18°, 0°, +18°) conforme Seção 5.2
	var base_dir := Vector2(float(patrol_dir), 0.0)
	if player_ref:
		base_dir = (player_ref.global_position + Vector2(0, -14) - global_position).normalized()
	
	var angles_deg := [-18.0, 0.0, 18.0]
	for angle in angles_deg:
		var drop := DROPLET_SCENE.instantiate()
		get_parent().add_child(drop)
		drop.global_position = mouth_marker.global_position if mouth_marker else global_position + Vector2(0, -14)
		drop.direction = base_dir.rotated(deg_to_rad(angle))
		drop.damage = base_damage


func _reset_visual() -> void:
	if visual:
		visual.scale = Vector2.ONE
		visual.position = Vector2(-8, -22)
		visual.color = Color("#8fb996")


func take_damage(amount: float, attacker_dir: int = 1) -> void:
	hp -= amount
	posture_damage += amount
	velocity.x = attacker_dir * 90.0
	
	# Fraqueza do Tossinho (Seção 5.2): Ataque pesado (>= 25 dano) ou postura quebrada atordoa na hora!
	if amount >= 25.0 or posture_damage >= posture_threshold:
		_reset_visual()
		_change_state(State.STUNNED, 1.2)
	
	if visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and visual and current_state != State.STUNNED:
			visual.color = Color("#8fb996")
	
	if hp <= 0.0:
		queue_free()
