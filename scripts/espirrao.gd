extends CharacterBody2D

enum State { IDLE, PATROL, TELEGRAPH, SNEEZE_JET, RECOVERY, STUNNED }
var current_state: State = State.PATROL

@export var max_hp: float = 35.0
@export var jet_damage: float = 10.0
@export var move_speed: float = 40.0
@export var recoil_force: float = 220.0 # Recuo forte ao espirrar (Seção 5.2)
@export var detection_range: float = 170.0

const GRAVITY: float = 950.0
const DROPLET_SCENE := preload("res://scenes/enemies/droplet_projectile.tscn")

var hp: float = 35.0
var facing_dir: int = -1
var state_timer: float = 2.0
var player_ref: Node2D = null
var visual: ColorRect
var nozzle_marker: Marker2D


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	visual = get_node_or_null("Visual")
	nozzle_marker = get_node_or_null("NozzleMarker")
	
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
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			if _can_see_player():
				_face_player()
				# Telegrafia: Pausa e levanta a cabeça (Seção 5.2)
				_change_state(State.TELEGRAPH, 0.65)
			elif state_timer <= 0.0:
				facing_dir *= -1
				_change_state(State.PATROL, 2.0)
		
		State.PATROL:
			velocity.x = facing_dir * move_speed
			if is_on_wall():
				facing_dir *= -1
			if _can_see_player():
				_face_player()
				_change_state(State.TELEGRAPH, 0.65)
			elif state_timer <= 0.0:
				_change_state(State.IDLE, 0.8)
		
		State.TELEGRAPH:
			velocity.x = 0.0
			# Efeito visual de levantar/esticar a cabeça antes do espirro
			if visual:
				visual.scale = Vector2(0.85, 1.3)
				visual.position = Vector2(-8, -36)
				visual.color = Color("#bde0fe")
			if state_timer <= 0.0:
				_reset_visual()
				_fire_sneeze_jet()
				_change_state(State.SNEEZE_JET, 0.35)
		
		State.SNEEZE_JET:
			# Desliza para trás com o recuo do espirro
			velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
			if state_timer <= 0.0:
				_change_state(State.RECOVERY, 1.2)
		
		State.RECOVERY:
			velocity.x = 0.0
			if state_timer <= 0.0:
				_change_state(State.PATROL, 2.0)
		
		State.STUNNED:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			if visual:
				visual.color = Color("#6c757d")
			if state_timer <= 0.0:
				_reset_visual()
				_change_state(State.PATROL, 1.5)
	
	move_and_slide()


func _change_state(new_state: State, duration: float) -> void:
	current_state = new_state
	state_timer = duration


func _can_see_player() -> bool:
	if not player_ref:
		return false
	return global_position.distance_to(player_ref.global_position) <= detection_range


func _face_player() -> void:
	if player_ref:
		facing_dir = 1 if player_ref.global_position.x >= global_position.x else -1
		if nozzle_marker:
			nozzle_marker.position.x = 12.0 * facing_dir


func _fire_sneeze_jet() -> void:
	# Dispara jato frontal rápido (3 gotículas alinhadas em alta velocidade) e aplica recuo
	for i in range(3):
		var drop: Node2D = DROPLET_SCENE.instantiate()
		if drop.get_script() == null:
			drop.set_script(load("res://scripts/droplet_projectile.gd"))
		get_parent().add_child(drop)
		var spawn_pos: Vector2 = nozzle_marker.global_position if nozzle_marker else global_position + Vector2(0, -18)
		drop.global_position = spawn_pos + Vector2(facing_dir * i * 8.0, randf_range(-2.0, 2.0))
		drop.set("direction", Vector2(float(facing_dir), 0.0))
		drop.set("speed", 290.0)
		drop.set("damage", jet_damage)
	
	# Aplica recuo para trás (Seção 5.2)
	velocity.x = -facing_dir * recoil_force


func _reset_visual() -> void:
	if visual:
		visual.scale = Vector2.ONE
		visual.position = Vector2(-9, -28)
		visual.color = Color("#7f9eb2")


func take_damage(amount: float, attacker_dir: int = 1) -> void:
	var final_dmg: float = amount
	
	# Fraqueza (Seção 5.2): Dash por trás! Se o jogador atacar pelas costas (mesma direção que o Espirrão olha)
	var hit_from_behind: bool = (attacker_dir == facing_dir)
	if hit_from_behind:
		final_dmg *= 1.8 # Dano crítico pelas costas e atordoa imediatamente
		_reset_visual()
		_change_state(State.STUNNED, 1.3)
	
	hp -= final_dmg
	velocity.x = attacker_dir * 70.0
	
	if visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and visual and current_state != State.STUNNED:
			visual.color = Color("#7f9eb2")
	
	if hp <= 0.0:
		queue_free()
