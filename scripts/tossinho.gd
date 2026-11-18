extends CharacterBody2D

enum State { IDLE, PATROL, CHASE, PUFF_ATTACK, HURT, DEAD }
var current_state: State = State.PATROL

@export var max_hp: float = 30.0
@export var move_speed: float = 65.0
@export var chase_speed: float = 95.0
@export var contact_damage: float = 12.0
@export var detection_range: float = 190.0
@export var puff_attack_range: float = 65.0

var hp: float = 30.0
var gravity: float = 980.0
var facing_dir: int = 1
var state_timer: float = 0.0
var attack_cooldown: float = 0.0
var hurt_timer: float = 0.0
var float_time: float = 0.0

var player_ref: CharacterBody2D = null
var base_sprite_scale: Vector2 = Vector2(0.14, 0.14)
var base_sprite_y: float = -14.0

@onready var visual: ColorRect = get_node_or_null("Visual")
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var hitbox: Area2D = get_node_or_null("Hitbox")


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	float_time = randf() * TAU
	
	if anim_sprite:
		base_sprite_scale = anim_sprite.scale
		base_sprite_y = anim_sprite.position.y
		if visual:
			visual.visible = false
		if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("idle"):
			anim_sprite.play("idle")
	
	set_collision_layer_value(1, false)
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	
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
	
	float_time += delta * 5.0
	if attack_cooldown > 0.0:
		attack_cooldown = max(attack_cooldown - delta, 0.0)
	
	if not is_on_floor():
		velocity.y += gravity * delta
	
	_find_player()
	
	match current_state:
		State.IDLE:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			state_timer -= delta
			if _can_see_player():
				current_state = State.CHASE
			elif state_timer <= 0.0:
				facing_dir *= -1
				current_state = State.PATROL
				state_timer = randf_range(2.0, 3.5)
		
		State.PATROL:
			velocity.x = facing_dir * move_speed
			state_timer -= delta
			if is_on_wall():
				facing_dir *= -1
			if _can_see_player():
				current_state = State.CHASE
			elif state_timer <= 0.0:
				current_state = State.IDLE
				state_timer = randf_range(0.8, 1.5)
		
		State.CHASE:
			if not is_instance_valid(player_ref):
				current_state = State.PATROL
			else:
				var player_center := _get_player_body_center()
				var dist_x: float = player_center.x - global_position.x
				var dist_total: float = global_position.distance_to(player_center)
				if abs(dist_x) > 6.0:
					facing_dir = 1 if dist_x > 0.0 else -1
				
				if dist_total <= puff_attack_range and attack_cooldown <= 0.0:
					_start_puff_attack()
				elif dist_total > detection_range * 1.4:
					current_state = State.PATROL
					state_timer = 2.0
				else:
					velocity.x = facing_dir * chase_speed
		
		State.PUFF_ATTACK:
			state_timer -= delta
			if state_timer > 0.25:
				velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
			else:
				velocity.x = facing_dir * (chase_speed * 1.45)
			
			if state_timer <= 0.0:
				attack_cooldown = 1.3
				current_state = State.CHASE
		
		State.HURT:
			hurt_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
			if hurt_timer <= 0.0:
				current_state = State.CHASE
	
	move_and_slide()
	_check_contact_damage()
	_update_animation(delta)


func _get_player_body_center() -> Vector2:
	if not is_instance_valid(player_ref):
		return Vector2.ZERO
	return player_ref.global_position + Vector2(0.0, 15.0)


func _check_contact_damage() -> void:
	if current_state == State.DEAD or current_state == State.HURT:
		return
	
	if hitbox:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("player") and body.has_method("take_damage"):
				var dir: int = 1 if body.global_position.x >= global_position.x else -1
				body.take_damage(contact_damage, dir)
				return
	
	if is_instance_valid(player_ref) and player_ref.has_method("take_damage"):
		var player_center := _get_player_body_center()
		var dx: float = abs(player_center.x - global_position.x)
		var dy: float = abs(player_center.y - global_position.y)
		var reach_x: float = 28.0 if (current_state == State.PUFF_ATTACK and state_timer <= 0.25) else 22.0
		if dx <= reach_x and dy <= 24.0:
			var dir: int = 1 if player_center.x >= global_position.x else -1
			player_ref.take_damage(contact_damage, dir)


func _start_puff_attack() -> void:
	current_state = State.PUFF_ATTACK
	state_timer = 0.55
	if anim_sprite and anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("puffing"):
		anim_sprite.frame = 0
		anim_sprite.play("puffing")


func _update_animation(delta: float) -> void:
	if not anim_sprite:
		return
	
	anim_sprite.flip_h = (facing_dir < 0)
	anim_sprite.position.y = base_sprite_y + sin(float_time) * 2.5
	
	var target_anim := "idle"
	var target_scale := base_sprite_scale
	
	match current_state:
		State.IDLE:
			target_anim = "idle"
		State.PATROL, State.CHASE:
			target_anim = "moving" if abs(velocity.x) > 5.0 else "idle"
			var walk_squish: float = sin(float_time * 1.8) * 0.05
			target_scale = Vector2(base_sprite_scale.x * (1.0 + walk_squish), base_sprite_scale.y * (1.0 - walk_squish))
		State.PUFF_ATTACK:
			target_anim = "puffing"
			var puff_inflate: float = 1.15 if state_timer > 0.25 else 0.92
			target_scale = base_sprite_scale * puff_inflate
		State.HURT:
			target_anim = "idle"
			target_scale = Vector2(base_sprite_scale.x * 1.25, base_sprite_scale.y * 0.8)
	
	if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation(target_anim):
		if anim_sprite.animation != target_anim:
			anim_sprite.play(target_anim)
	
	anim_sprite.scale = anim_sprite.scale.lerp(target_scale, 16.0 * delta)
	
	if current_state == State.HURT:
		anim_sprite.modulate = Color(1.6, 1.2, 1.2, 1.0)
	else:
		anim_sprite.modulate = Color.WHITE


func _find_player() -> void:
	if not is_instance_valid(player_ref):
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player_ref = players[0] as CharacterBody2D


func _can_see_player() -> bool:
	if not is_instance_valid(player_ref):
		return false
	return global_position.distance_to(_get_player_body_center()) <= detection_range


func _on_hitbox_body_entered(body: Node) -> void:
	if current_state == State.DEAD or current_state == State.HURT:
		return
	if body.is_in_group("player") and body.has_method("take_damage"):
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
			velocity.x = attacker_dir * 130.0
