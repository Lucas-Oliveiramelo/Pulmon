extends CharacterBody2D

enum State { IDLE, INHALE, SHOOT, HURT, DEAD }
var current_state: State = State.IDLE

@export var max_hp: float = 40.0
@export var contact_damage: float = 12.0
@export var projectile_damage: float = 14.0
@export var projectile_speed: float = 230.0
@export var attack_range: float = 280.0
@export var shoot_interval: float = 2.2

var hp: float = 40.0
var gravity: float = 980.0
var facing_dir: int = -1
var state_timer: float = 1.4
var hurt_timer: float = 0.0
var has_fired_in_cycle: bool = false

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
	
	set_collision_layer_value(1, false)
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	
	if hitbox:
		hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return
	
	if not is_on_floor():
		velocity.y += gravity * delta
	velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
	
	_find_player()
	if is_instance_valid(player_ref):
		var dx: float = player_ref.global_position.x - global_position.x
		if abs(dx) > 4.0:
			facing_dir = 1 if dx > 0.0 else -1
	
	match current_state:
		State.IDLE:
			state_timer -= delta
			if state_timer <= 0.0:
				if is_instance_valid(player_ref) and global_position.distance_to(player_ref.global_position) <= attack_range:
					current_state = State.INHALE
					state_timer = 0.50
				else:
					# Mesmo se o player estiver um pouco mais longe, tenta novamente rápido
					state_timer = 0.35
		
		State.INHALE:
			state_timer -= delta
			if state_timer <= 0.0:
				current_state = State.SHOOT
				state_timer = 0.45
				has_fired_in_cycle = false
				if anim_sprite and anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation("shoot"):
					anim_sprite.frame = 0
					anim_sprite.play("shoot")
		
		State.SHOOT:
			state_timer -= delta
			if not has_fired_in_cycle and state_timer <= 0.25:
				has_fired_in_cycle = true
				_spawn_sneeze_projectile()
			if state_timer <= 0.0:
				current_state = State.IDLE
				state_timer = shoot_interval
		
		State.HURT:
			hurt_timer -= delta
			if hurt_timer <= 0.0:
				current_state = State.IDLE
				state_timer = 0.9
	
	move_and_slide()
	_update_animation(delta)


func _spawn_sneeze_projectile() -> void:
	var proj := Area2D.new()
	var dir: int = facing_dir if facing_dir != 0 else -1
	proj.global_position = global_position + Vector2(dir * 18.0, -14.0)
	proj.z_index = 5
	
	proj.monitoring = true
	proj.monitorable = true
	proj.set_collision_layer_value(1, false)
	proj.set_collision_mask_value(1, true)
	proj.set_collision_mask_value(2, true)
	
	var col := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 6.0
	col.shape = circle
	proj.add_child(col)
	
	# Procura a nova imagem de 4 frames (.png ou .jpg)
	var sneeze_tex: Texture2D = null
	for path in [
		"res://assets/sprites/res_sneeze_projectile.png",
		"res://assets/sprites/res_sneeze_projectile.jpg",
		"res://assets/sprites/res_sneeze_projectile.jpeg"
	]:
		if ResourceLoader.exists(path):
			sneeze_tex = load(path)
			break
	
	var proj_anim: AnimatedSprite2D = null
	if sneeze_tex:
		proj_anim = AnimatedSprite2D.new()
		var frames := SpriteFrames.new()
		frames.add_animation("fly")
		frames.set_animation_speed("fly", 12.0)
		frames.set_animation_loop("fly", true)
		
		var w: float = sneeze_tex.get_width()
		var h: float = sneeze_tex.get_height()
		var frame_w: float = w / 4.0
		
		# Recorta os 4 quadros horizontais perfeitamente
		for i in range(4):
			var atlas := AtlasTexture.new()
			atlas.atlas = sneeze_tex
			atlas.region = Rect2(i * frame_w, 0.0, frame_w, h)
			frames.add_frame("fly", atlas)
		
		proj_anim.sprite_frames = frames
		proj_anim.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		proj_anim.scale = Vector2(0.08, 0.08)
		proj_anim.flip_h = (dir < 0)
		
		# Reaproveita o ShaderMaterial (Chroma Key bege) do próprio Espirrão
		if anim_sprite and anim_sprite.material:
			proj_anim.material = anim_sprite.material
		elif ResourceLoader.exists("res://assets/shaders/sprite_chroma_key.gdshader"):
			var mat := ShaderMaterial.new()
			mat.shader = load("res://assets/shaders/sprite_chroma_key.gdshader")
			proj_anim.material = mat
		
		proj.add_child(proj_anim)
		proj_anim.play("fly")
	else:
		var rect := ColorRect.new()
		rect.size = Vector2(10, 6)
		rect.position = Vector2(-5, -3)
		rect.color = Color("#e8dcc4")
		proj.add_child(rect)
	
	get_parent().add_child(proj)
	
	var travel_dist: float = 260.0
	var duration: float = travel_dist / max(projectile_speed, 50.0)
	var move_tw := proj.create_tween()
	move_tw.tween_property(proj, "global_position:x", proj.global_position.x + (dir * travel_dist), duration)
	move_tw.tween_callback(proj.queue_free)
	
	proj.body_entered.connect(func(body: Node) -> void:
		if body == self or body.is_in_group("enemies"):
			return
		if body.is_in_group("player") and body.has_method("take_damage"):
			body.take_damage(projectile_damage, dir)
			proj.queue_free()
		elif body is StaticBody2D or body is TileMapLayer:
			proj.queue_free()
	)

func _update_animation(delta: float) -> void:
	if not anim_sprite:
		return
	
	# Na spritesheet, a boca do pulmão aponta para a direita (+1)
	anim_sprite.flip_h = (facing_dir < 0)
	
	var target_anim := "idle"
	var target_scale := base_sprite_scale
	
	match current_state:
		State.IDLE:
			target_anim = "idle"
		State.INHALE:
			target_anim = "inhale"
			target_scale = Vector2(base_sprite_scale.x * 1.18, base_sprite_scale.y * 1.14)
		State.SHOOT:
			target_anim = "shoot"
			target_scale = Vector2(base_sprite_scale.x * 1.24, base_sprite_scale.y * 0.86)
		State.HURT:
			target_anim = "idle"
			target_scale = Vector2(base_sprite_scale.x * 1.25, base_sprite_scale.y * 0.8)
	
	if anim_sprite.sprite_frames and anim_sprite.sprite_frames.has_animation(target_anim):
		if anim_sprite.animation != target_anim:
			anim_sprite.play(target_anim)
	
	anim_sprite.scale = anim_sprite.scale.lerp(target_scale, 16.0 * delta)
	anim_sprite.modulate = Color(1.6, 1.2, 1.2, 1.0) if current_state == State.HURT else Color.WHITE


func _find_player() -> void:
	if not is_instance_valid(player_ref):
		var players := get_tree().get_nodes_in_group("player")
		if players.size() > 0:
			player_ref = players[0] as CharacterBody2D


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
		velocity.y = -90.0
		if attacker_dir != 0:
			velocity.x = attacker_dir * 90.0
