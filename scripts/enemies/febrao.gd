extends CharacterBody2D

enum State { IDLE, PATROL, LUNGE_PREP, LUNGE, RECOVER, HURT, DEAD }
var current_state: State = State.PATROL

@export var max_hp: float = 40.0
@export var move_speed: float = 60.0
@export var lunge_speed: float = 195.0
@export var lunge_jump_force: float = -215.0
@export var contact_damage: float = 15.0
@export var ground_slam_damage: float = 25.0
@export var ground_slam_radius: float = 30.0
@export var detection_range: float = 200.0
@export var lunge_range: float = 95.0

var hp: float = 45.0
var gravity: float = 980.0
var facing_dir: int = 1
var state_timer: float = 0.0
var lunge_cooldown: float = 0.0
var hurt_timer: float = 0.0
var anim_clock: float = 0.0
var was_in_air: bool = false

var player_ref: CharacterBody2D = null
var base_sprite_scale: Vector2 = Vector2(0.14, 0.14)

@onready var visual: ColorRect = get_node_or_null("Visual")
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var hitbox: Area2D = get_node_or_null("Hitbox")


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	if anim_sprite:
		base_sprite_scale = anim_sprite.scale
		if visual:
			visual.visible = false
		if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("idle"):
			anim_sprite.play("idle")
	
	# Corpo físico do Febrão: Layer 3 (inimigos) e colide apenas com o chão na Layer 2
	set_collision_layer_value(1, false)
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	
	# Garante que a Hitbox detecte o Player (Layer 1) em qualquer estado
	if hitbox:
		hitbox.monitoring = true
		hitbox.monitorable = true
		hitbox.collision_layer = 0
		hitbox.collision_mask = 0
		hitbox.set_collision_mask_value(1, true)
		if not hitbox.body_entered.is_connected(_on_hitbox_body_entered):
			hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return
	
	anim_clock += delta * 7.0
	if lunge_cooldown > 0.0:
		lunge_cooldown = max(lunge_cooldown - delta, 0.0)
	
	if not is_on_floor():
		velocity.y += gravity * delta
		was_in_air = true
	
	_find_player()
	
	match current_state:
		State.IDLE:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			state_timer -= delta
			if state_timer <= 0.0:
				facing_dir *= -1
				current_state = State.PATROL
				state_timer = randf_range(2.2, 3.5)
		
		State.PATROL:
			velocity.x = facing_dir * move_speed
			state_timer -= delta
			if is_on_wall():
				facing_dir *= -1
			
			var detected_player := false
			if is_instance_valid(player_ref):
				var target_pos := _get_player_body_center()
				var dist: float = global_position.distance_to(target_pos)
				var dx: float = target_pos.x - global_position.x
				var dy: float = abs(target_pos.y - global_position.y)
				if dist <= detection_range:
					detected_player = true
					if abs(dx) > 6.0:
						facing_dir = 1 if dx > 0.0 else -1
					if abs(dx) <= lunge_range and dy <= 55.0 and lunge_cooldown <= 0.0 and is_on_floor():
						_start_lunge_prep()
			
			if not detected_player and state_timer <= 0.0:
				current_state = State.IDLE
				state_timer = 1.2
		
		State.LUNGE_PREP:
			velocity.x = move_toward(velocity.x, 0.0, 600.0 * delta)
			state_timer -= delta
			if state_timer <= 0.0:
				current_state = State.LUNGE
				velocity.x = facing_dir * lunge_speed
				velocity.y = lunge_jump_force
				state_timer = 0.45
		
		State.LUNGE:
			state_timer -= delta
			if is_on_floor() and state_timer < 0.35:
				_on_landed_on_floor()
				current_state = State.RECOVER
				state_timer = 0.45
				lunge_cooldown = 1.8
			elif state_timer <= 0.0:
				current_state = State.RECOVER
				state_timer = 0.45
				lunge_cooldown = 1.8
		
		State.RECOVER:
			velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
			state_timer -= delta
			if state_timer <= 0.0:
				current_state = State.PATROL
				state_timer = 2.2
		
		State.HURT:
			hurt_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 450.0 * delta)
			if hurt_timer <= 0.0:
				current_state = State.PATROL
	
	move_and_slide()
	
	# Detecta aterrissagem no chão após qualquer queda/salto
	if is_on_floor() and was_in_air:
		was_in_air = false
		if current_state != State.HURT:
			_trigger_ground_slam()
	
	_check_contact_damage()
	_update_animation(delta)


func _get_player_body_center() -> Vector2:
	if not is_instance_valid(player_ref):
		return Vector2.ZERO
	# Compensa o deslocamento vertical do colisor do Player (escala 0.16)
	return player_ref.global_position + Vector2(0.0, 15.0)


func _on_landed_on_floor() -> void:
	if was_in_air:
		was_in_air = false
		_trigger_ground_slam()


func _trigger_ground_slam() -> void:
	# Cria uma onda de choque visual no chão ao aterrissar
	if get_parent():
		var wave := Polygon2D.new()
		wave.global_position = global_position + Vector2(0.0, 12.0)
		wave.color = Color(0.95, 0.45, 0.25, 0.75)
		wave.polygon = PackedVector2Array([
			Vector2(-ground_slam_radius, 0.0),
			Vector2(-ground_slam_radius * 0.6, -8.0),
			Vector2(0.0, -4.0),
			Vector2(ground_slam_radius * 0.6, -8.0),
			Vector2(ground_slam_radius, 0.0)
		])
		wave.scale = Vector2(0.2, 0.5)
		get_parent().add_child(wave)
		
		var tw := wave.create_tween()
		tw.tween_property(wave, "scale", Vector2(1.0, 1.0), 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.parallel().tween_property(wave, "modulate:a", 0.0, 0.22)
		tw.tween_callback(wave.queue_free)
	
	# Causa dano ao Player se ele estiver no chão dentro do raio do impacto
	if is_instance_valid(player_ref) and player_ref.has_method("take_damage"):
		var player_pos := _get_player_body_center()
		var dx: float = abs(player_pos.x - global_position.x)
		var dy: float = abs(player_pos.y - global_position.y)
		if dx <= ground_slam_radius and dy <= 28.0 and player_ref.is_on_floor():
			var push_dir: int = 1 if player_pos.x >= global_position.x else -1
			player_ref.take_damage(ground_slam_damage, push_dir)


func _check_contact_damage() -> void:
	if current_state == State.DEAD or current_state == State.HURT:
		return
	
	# 1. Verifica sobreposição contínua na Hitbox (mesmo parado ou andando)
	if hitbox:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("player") and body.has_method("take_damage"):
				var dir: int = 1 if body.global_position.x >= global_position.x else -1
				body.take_damage(contact_damage, dir)
				return
	
	# 2. Checagem de proximidade alinhada com o centro real do corpo do Player
	if is_instance_valid(player_ref) and player_ref.has_method("take_damage"):
		var player_center := _get_player_body_center()
		var dx: float = abs(player_center.x - global_position.x)
		var dy: float = abs(player_center.y - global_position.y)
		if dx <= 24.0 and dy <= 24.0:
			var dir: int = 1 if player_center.x >= global_position.x else -1
			player_ref.take_damage(contact_damage, dir)


func _start_lunge_prep() -> void:
	current_state = State.LUNGE_PREP
	state_timer = 0.35
	if anim_sprite and anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("lunge"):
		anim_sprite.frame = 0
		anim_sprite.play("lunge")


func _update_animation(delta: float) -> void:
	if not anim_sprite:
		return
	
	anim_sprite.flip_h = (facing_dir < 0)
	var target_anim := "idle"
	var target_scale := base_sprite_scale
	
	match current_state:
		State.IDLE:
			target_anim = "idle"
		State.PATROL:
			target_anim = "walk" if abs(velocity.x) > 5.0 else "idle"
			var bounce: float = sin(anim_clock) * 0.05
			target_scale = Vector2(base_sprite_scale.x * (1.0 - bounce), base_sprite_scale.y * (1.0 + bounce))
		State.LUNGE_PREP:
			target_anim = "lunge"
			target_scale = Vector2(base_sprite_scale.x * 1.22, base_sprite_scale.y * 0.78)
		State.LUNGE:
			target_anim = "lunge"
			target_scale = Vector2(base_sprite_scale.x * 0.88, base_sprite_scale.y * 1.18)
		State.RECOVER:
			target_anim = "lunge"
			target_scale = Vector2(base_sprite_scale.x * 1.18, base_sprite_scale.y * 0.84)
		State.HURT:
			target_anim = "idle"
			target_scale = Vector2(base_sprite_scale.x * 1.25, base_sprite_scale.y * 0.8)
	
	if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation(target_anim):
		if anim_sprite.animation != target_anim:
			anim_sprite.play(target_anim)
	
	anim_sprite.scale = anim_sprite.scale.lerp(target_scale, 16.0 * delta)
	anim_sprite.modulate = Color(1.6, 1.15, 1.1, 1.0) if current_state == State.HURT else Color.WHITE


func _find_player() -> void:
	if not is_instance_valid(player_ref):
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player_ref = players[0] as CharacterBody2D


func _on_hitbox_body_entered(body: Node) -> void:
	if current_state != State.DEAD and body.is_in_group("player") and body.has_method("take_damage"):
		var dir: int = 1 if body.global_position.x >= global_position.x else -1
		body.take_damage(contact_damage, dir)


func take_damage(amount: float, attacker_dir: int = 0) -> void:
	if current_state == State.DEAD:
		return
	hp -= amount
	if hp <= 0.0:
		current_state = State.DEAD
		set_physics_process(false)
		if hitbox:
			hitbox.set_deferred("monitoring", false)
		if anim_sprite:
			var tw := create_tween()
			tw.tween_property(anim_sprite, "scale", Vector2.ZERO, 0.2)
			tw.parallel().tween_property(anim_sprite, "modulate:a", 0.0, 0.2)
			tw.tween_callback(queue_free)
		else:
			queue_free()
	else:
		current_state = State.HURT
		hurt_timer = 0.18
		velocity.y = -110.0
		if attacker_dir != 0:
			velocity.x = attacker_dir * 120.0
