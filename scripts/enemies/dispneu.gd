extends CharacterBody2D

enum State { IDLE, INHALE, SHOOT, HURT, DEAD }
var current_state: State = State.IDLE

@export var max_hp: float = 30.0
@export var contact_damage: float = 14.0
@export var detection_range: float = 210.0
@export var shoot_cooldown: float = 1.6

@export_group("Projétil de Lentidão")
@export var projectile_speed: float = 165.0
@export var projectile_scale: float = 0.55
@export var slow_multiplier: float = 0.55 # Mantém 55% da velocidade (45% de lentidão)
@export var slow_duration: float = 2.5

var hp: float = 35.0
var gravity: float = 980.0
var facing_dir: int = -1
var state_timer: float = 1.0
var hurt_timer: float = 0.0
var pulse_clock: float = 0.0

var player_ref: CharacterBody2D = null
var base_sprite_scale: Vector2 = Vector2(0.15, 0.15)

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
		hitbox.monitoring = true
		hitbox.set_collision_layer_value(1, false)
		hitbox.set_collision_mask_value(1, true)
		if not hitbox.body_entered.is_connected(_on_hitbox_body_entered):
			hitbox.body_entered.connect(_on_hitbox_body_entered)


func _physics_process(delta: float) -> void:
	if current_state == State.DEAD:
		return
	
	pulse_clock += delta * 7.0
	if not is_on_floor():
		velocity.y += gravity * delta
	velocity.x = move_toward(velocity.x, 0.0, 450.0 * delta)
	
	_find_player()
	if is_instance_valid(player_ref) and current_state != State.SHOOT:
		var dx: float = player_ref.global_position.x - global_position.x
		if abs(dx) > 4.0:
			facing_dir = 1 if dx > 0.0 else -1
	
	match current_state:
		State.IDLE:
			state_timer -= delta
			if state_timer <= 0.0 and is_instance_valid(player_ref):
				var dist: float = global_position.distance_to(player_ref.global_position)
				var dy: float = abs(player_ref.global_position.y - global_position.y)
				if dist <= detection_range and dy <= 85.0:
					current_state = State.INHALE
					state_timer = 0.55
				else:
					state_timer = 0.4
		
		State.INHALE:
			state_timer -= delta
			if state_timer <= 0.0:
				_fire_slow_projectile()
				current_state = State.SHOOT
				state_timer = 0.45
		
		State.SHOOT:
			state_timer -= delta
			if state_timer <= 0.0:
				current_state = State.IDLE
				state_timer = shoot_cooldown
		
		State.HURT:
			hurt_timer -= delta
			if hurt_timer <= 0.0:
				current_state = State.IDLE
				state_timer = 0.8
	
	move_and_slide()
	_check_contact_damage()
	_update_animation(delta)


func _fire_slow_projectile() -> void:
	if not get_parent():
		return
	
	var proj := Area2D.new()
	proj.name = "DispneuSlowProjectile"
	proj.global_position = global_position + Vector2(facing_dir * 14.0, -4.0)
	proj.scale = Vector2(projectile_scale, projectile_scale)
	
	proj.collision_layer = 0
	proj.collision_mask = 0
	proj.set_collision_mask_value(1, true) # Detecta o Player
	proj.set_collision_mask_value(2, true) # Detecta paredes/cenário
	
	var col := CollisionShape2D.new()
	var circle := CircleShape2D.new()
	circle.radius = 9.0
	col.shape = circle
	proj.add_child(col)
	
	# Visual estilo cartoon anos 1930 (nuvem compacta de ar/muco em escala menor)
	var puff_pts := PackedVector2Array([
		Vector2(-10, -2), Vector2(-7, -8), Vector2(0, -10),
		Vector2(8, -7), Vector2(11, 0), Vector2(8, 7),
		Vector2(0, 9), Vector2(-7, 7)
	])
	var puff_fill := Polygon2D.new()
	puff_fill.color = Color("#cfc2ad")
	puff_fill.polygon = puff_pts
	proj.add_child(puff_fill)
	
	var puff_ink := Line2D.new()
	puff_ink.width = 2.0
	puff_ink.default_color = Color("#14110f")
	puff_ink.closed = true
	puff_ink.points = puff_pts
	proj.add_child(puff_ink)
	
	var swirl := Line2D.new()
	swirl.width = 1.5
	swirl.default_color = Color("#7a6e5d")
	swirl.points = PackedVector2Array([Vector2(-4, -3), Vector2(2, -3), Vector2(4, 1), Vector2(-1, 3)])
	proj.add_child(swirl)
	
	# Script embutido para movimento contínuo, impacto sem dano e aplicação de lentidão
	var proj_script := GDScript.new()
	proj_script.source_code = """
extends Area2D

var dir: int = 1
var speed: float = 165.0
var slow_mult: float = 0.55
var slow_time: float = 2.5
var life_time: float = 2.4

func _ready() -> void:
	body_entered.connect(_on_body_entered)

func _physics_process(delta: float) -> void:
	position.x += dir * speed * delta
	rotation += dir * 6.0 * delta
	life_time -= delta
	if life_time <= 0.0:
		queue_free()

func _on_body_entered(body: Node) -> void:
	if body.is_in_group("player"):
		_apply_slow_to_player(body)
		queue_free()
	elif body is StaticBody2D or body is TileMapLayer:
		queue_free()

func _apply_slow_to_player(target: Node) -> void:
	if target.has_method("apply_slow"):
		target.apply_slow(slow_time, slow_mult)
		return
	
	if "move_speed" in target:
		if not target.has_meta("base_move_speed"):
			target.set_meta("base_move_speed", target.move_speed)
		var base_spd: float = float(target.get_meta("base_move_speed"))
		target.move_speed = base_spd * slow_mult
		
		var existing_timer := target.get_node_or_null("DispneuSlowTimer") as Timer
		if not existing_timer:
			existing_timer = Timer.new()
			existing_timer.name = "DispneuSlowTimer"
			existing_timer.one_shot = true
			target.add_child(existing_timer)
			existing_timer.timeout.connect(func() -> void:
				if is_instance_valid(target) and target.has_meta("base_move_speed"):
					target.move_speed = float(target.get_meta("base_move_speed"))
					target.modulate = Color.WHITE
			)
		target.modulate = Color(0.75, 0.85, 1.0, 1.0)
		existing_timer.start(slow_time)
"""
	proj_script.reload()
	proj.set_script(proj_script)
	proj.set("dir", facing_dir)
	proj.set("speed", projectile_speed)
	proj.set("slow_mult", slow_multiplier)
	proj.set("slow_time", slow_duration)
	
	get_parent().add_child(proj)


func _check_contact_damage() -> void:
	if current_state == State.DEAD or current_state == State.HURT:
		return
	if hitbox:
		for body in hitbox.get_overlapping_bodies():
			if body.is_in_group("player") and body.has_method("take_damage"):
				body.take_damage(contact_damage, facing_dir)
				return


func _update_animation(delta: float) -> void:
	if not anim_sprite:
		return
	
	anim_sprite.flip_h = (facing_dir < 0)
	var target_anim := "idle"
	var target_scale := base_sprite_scale
	
	match current_state:
		State.IDLE:
			target_anim = "idle"
		State.INHALE:
			target_anim = "inhale"
			target_scale = base_sprite_scale * 1.22
		State.SHOOT:
			target_anim = "shoot"
			var pulse: float = sin(pulse_clock * 2.0) * 0.08
			target_scale = Vector2(base_sprite_scale.x * (1.12 + pulse), base_sprite_scale.y * (0.92 - pulse))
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
