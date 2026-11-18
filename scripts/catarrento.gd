extends CharacterBody2D

enum State { PATROL, CHASE, SPIT_TRAIL, HURT, DEAD }
var current_state: State = State.PATROL

@export var max_hp: float = 15.0
@export var crawl_speed: float = 42.0
@export var chase_speed: float = 55.0
@export var contact_damage: float = 10.0
@export var puddle_interval: float = 2.4
@export var detection_range: float = 160.0

var hp: float = 15.0
var gravity: float = 980.0
var facing_dir: int = 1
var puddle_timer: float = 1.8
var state_timer: float = 0.0
var hurt_timer: float = 0.0
var slime_clock: float = 0.0

var wall_turn_cooldown: float = 0.0
var ignore_player_timer: float = 0.0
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
		if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("crawl"):
			anim_sprite.play("crawl")
	
	set_collision_layer_value(1, false)
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	
	if hitbox:
		hitbox.monitoring = true
		hitbox.set_collision_layer_value(1, false)
		hitbox.set_collision_mask_value(1, true)
		if not hitbox.body_entered.is_connected(_on_hitbox_body_entered):
			hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return
	
	slime_clock += delta * 6.0
	if wall_turn_cooldown > 0.0:
		wall_turn_cooldown = max(wall_turn_cooldown - delta, 0.0)
	if ignore_player_timer > 0.0:
		ignore_player_timer = max(ignore_player_timer - delta, 0.0)
	
	if not is_on_floor():
		velocity.y += gravity * delta
	
	_find_player()
	
	match current_state:
		State.PATROL:
			velocity.x = facing_dir * crawl_speed
			_handle_wall_bounce(false)
			
			if _can_see_player():
				current_state = State.CHASE
			else:
				_update_puddle_timer(delta)
		
		State.CHASE:
			if not _can_see_player():
				current_state = State.PATROL
			else:
				var dx: float = player_ref.global_position.x - global_position.x
				if abs(dx) > 8.0:
					facing_dir = 1 if dx > 0.0 else -1
				
				velocity.x = facing_dir * chase_speed
				
				# Se encontrar uma parede no caminho para o player, desiste de seguir
				if _is_pushing_against_wall():
					facing_dir *= -1
					wall_turn_cooldown = 0.35
					ignore_player_timer = 1.8
					current_state = State.PATROL
				else:
					_update_puddle_timer(delta)
		
		State.SPIT_TRAIL:
			velocity.x = move_toward(velocity.x, 0.0, 300.0 * delta)
			state_timer -= delta
			if state_timer <= 0.0:
				current_state = State.CHASE if _can_see_player() else State.PATROL
		
		State.HURT:
			hurt_timer -= delta
			velocity.x = move_toward(velocity.x, 0.0, 350.0 * delta)
			if hurt_timer <= 0.0:
				current_state = State.CHASE if _can_see_player() else State.PATROL
	
	move_and_slide()
	_check_contact_damage()
	_update_animation(delta)


func _is_pushing_against_wall() -> bool:
	if not is_on_wall():
		return false
	# Verifica se a normal da parede aponta contra o sentido de movimento atual
	return (get_wall_normal().x * facing_dir) < -0.5


func _handle_wall_bounce(is_chasing: bool) -> void:
	if wall_turn_cooldown <= 0.0 and _is_pushing_against_wall():
		facing_dir *= -1
		wall_turn_cooldown = 0.30
		if is_chasing:
			ignore_player_timer = 1.8
			current_state = State.PATROL


func _can_see_player() -> bool:
	if ignore_player_timer > 0.0 or not is_instance_valid(player_ref):
		return false
	
	var dist: float = global_position.distance_to(player_ref.global_position)
	if dist > detection_range:
		return false
	
	# Não persegue se o player estiver em uma plataforma muito acima ou abaixo
	if abs(player_ref.global_position.y - global_position.y) > 65.0:
		return false
	
	# Raycast na Layer 2 (paredes/cenário) para verificar se há parede entre o Catarrento e o Player
	var space_state := get_world_2d().direct_space_state
	var from_pos := global_position + Vector2(0.0, -8.0)
	var to_pos := player_ref.global_position + Vector2(0.0, -8.0)
	
	var query := PhysicsRayQueryParameters2D.create(from_pos, to_pos)
	query.collision_mask = 2 # Apenas camada do cenário/paredes
	query.exclude = [get_rid()]
	
	var hit := space_state.intersect_ray(query)
	return hit.is_empty()


func _update_puddle_timer(delta: float) -> void:
	puddle_timer -= delta
	if puddle_timer <= 0.0 and is_on_floor():
		current_state = State.SPIT_TRAIL
		state_timer = 0.45
		puddle_timer = puddle_interval
		_spawn_mucus_puddle()


func _check_contact_damage() -> void:
	if current_state == State.DEAD or current_state == State.HURT:
		return
	if hitbox:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("player") and body.has_method("take_damage"):
				body.take_damage(contact_damage, facing_dir)
				return


func _find_player() -> void:
	if not is_instance_valid(player_ref):
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player_ref = players[0] as CharacterBody2D


func _spawn_mucus_puddle() -> void:
	var puddle := Area2D.new()
	puddle.global_position = global_position + Vector2(0, -1)
	puddle.set_collision_layer_value(1, false)
	puddle.set_collision_mask_value(1, true)
	
	var col := CollisionShape2D.new()
	var rect_shape := RectangleShape2D.new()
	rect_shape.size = Vector2(22, 5)
	col.shape = rect_shape
	puddle.add_child(col)
	
	var sheet_tex: Texture2D = null
	if anim_sprite and anim_sprite.sprite_frames:
		var anims := anim_sprite.sprite_frames.get_animation_names()
		if anims.size() > 0 and anim_sprite.sprite_frames.get_frame_count(anims[0]) > 0:
			var frame_tex := anim_sprite.sprite_frames.get_frame_texture(anims[0], 0)
			if frame_tex is AtlasTexture:
				sheet_tex = frame_tex.atlas
			else:
				sheet_tex = frame_tex
	
	var visual_node: CanvasItem = null
	if sheet_tex:
		var spr := Sprite2D.new()
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet_tex
		var w: float = sheet_tex.get_width()
		var h: float = sheet_tex.get_height()
		atlas.region = Rect2(w * 0.35, h * 0.63, w * 0.28, h * 0.14)
		spr.texture = atlas
		spr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		spr.position = Vector2(0, -2)
		spr.scale = Vector2(0.01, 0.01)
		if anim_sprite and anim_sprite.material:
			spr.material = anim_sprite.material
		puddle.add_child(spr)
		visual_node = spr
		
		var pop_tw := puddle.create_tween()
		pop_tw.tween_property(spr, "scale", Vector2(0.065, 0.05), 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		var vis := ColorRect.new()
		vis.size = Vector2(22, 4)
		vis.position = Vector2(-11, -2)
		vis.color = Color(0.78, 0.72, 0.58, 0.85)
		puddle.add_child(vis)
		visual_node = vis
	
	get_parent().add_child(puddle)
	
	puddle.body_entered.connect(func(body: Node) -> void:
		if body.is_in_group("player") and "velocity" in body:
			body.velocity.x *= 0.45
	)
	
	var fade_tw := puddle.create_tween()
	fade_tw.tween_interval(3.5)
	if visual_node:
		fade_tw.tween_property(visual_node, "modulate:a", 0.0, 0.5)
	fade_tw.tween_callback(puddle.queue_free)


func _update_animation(delta: float) -> void:
	if not anim_sprite:
		return
	
	anim_sprite.flip_h = (facing_dir < 0)
	var target_anim := "crawl"
	var squish: float = sin(slime_clock) * 0.07
	var target_scale := Vector2(base_sprite_scale.x * (1.0 + squish), base_sprite_scale.y * (1.0 - squish))
	
	if current_state == State.SPIT_TRAIL:
		target_anim = "spit" if anim_sprite.sprite_frames.has_animation("spit") else "idle"
		target_scale = Vector2(base_sprite_scale.x * 1.2, base_sprite_scale.y * 0.82)
	elif current_state == State.HURT:
		target_anim = "idle"
		target_scale = Vector2(base_sprite_scale.x * 1.28, base_sprite_scale.y * 0.75)
	
	if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation(target_anim):
		if anim_sprite.animation != target_anim:
			anim_sprite.play(target_anim)
	
	anim_sprite.scale = anim_sprite.scale.lerp(target_scale, 14.0 * delta)
	anim_sprite.modulate = Color(1.6, 1.2, 1.2, 1.0) if current_state == State.HURT else Color.WHITE


func _on_hitbox_body_entered(body: Node) -> void:
	if current_state != State.DEAD and body.is_in_group("player") and body.has_method("take_damage"):
		body.take_damage(contact_damage, facing_dir)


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
		if attacker_dir != 0:
			velocity.x = attacker_dir * 80.0
