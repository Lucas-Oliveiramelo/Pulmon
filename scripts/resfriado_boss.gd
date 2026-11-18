extends CharacterBody2D

signal boss_defeated

enum State {
	INTRO,
	IDLE,
	ENRAGE,
	TELEGRAPH_SNEEZE,
	ATTACK_SNEEZE,
	TELEGRAPH_CHARGE,
	ATTACK_CHARGE,
	TELEGRAPH_LEAP,
	ATTACK_LEAP_RAIN,
	RECOVERY
}
var current_state: State = State.INTRO

@export var max_hp: float = 450.0
@export var contact_damage: float = 15.0

const GRAVITY: float = 950.0
const DROPLET_SCENE := preload("res://scenes/enemies/droplet_projectile.tscn")
const PUDDLE_SCENE := preload("res://scenes/enemies/mucus_puddle.tscn")

var hp: float = 450.0
var is_phase_2: bool = false
var facing_dir: int = -1
var state_timer: float = 1.2
var attack_counter: int = 0
var player_ref: Node2D = null
var base_sprite_scale: Vector2 = Vector2.ONE

@onready var visual: ColorRect = get_node_or_null("Visual")
@onready var anim_sprite: AnimatedSprite2D = get_node_or_null("AnimatedSprite2D")
@onready var muzzle: Marker2D = get_node_or_null("Muzzle")

# UI da Barra de Vida do Boss (estilo anos 1930 na parte inferior da tela)
var boss_ui_layer: CanvasLayer
var boss_hp_bar: ProgressBar
var boss_title: Label


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	
	if anim_sprite:
		base_sprite_scale = anim_sprite.scale
		if visual:
			visual.visible = false
		_play_boss_anim("idle")
	
	set_collision_layer_value(1, false)
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)
	
	_create_boss_health_ui()


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += GRAVITY * delta
	
	if not is_instance_valid(player_ref):
		player_ref = get_tree().get_first_node_in_group("player")
	
	state_timer -= delta
	_check_contact_damage()
	
	match current_state:
		State.INTRO:
			velocity.x = 0.0
			_play_boss_anim("idle")
			if state_timer <= 0.0:
				_change_state(State.IDLE, 0.8)
		
		State.IDLE:
			velocity.x = move_toward(velocity.x, 0.0, 500.0 * delta)
			_face_player()
			_play_boss_anim("idle")
			if state_timer <= 0.0:
				_choose_next_attack()
		
		State.ENRAGE:
			velocity.x = 0.0
			_face_player()
			_play_boss_anim("enrage")
			if anim_sprite:
				anim_sprite.scale = anim_sprite.scale.lerp(base_sprite_scale * 1.12, 12.0 * delta)
			if state_timer <= 0.0:
				_reset_visual()
				_change_state(State.IDLE, 0.4)
		
		State.TELEGRAPH_SNEEZE:
			velocity.x = 0.0
			_face_player()
			_play_boss_anim("sneeze")
			if visual and visual.visible:
				visual.scale = Vector2(1.2, 1.2)
				visual.position = Vector2(-21 + randf_range(-2.0, 2.0), -56)
				visual.color = Color("#bde0fe")
			if state_timer <= 0.0:
				_reset_visual()
				_fire_fan_sneeze()
				_change_state(State.ATTACK_SNEEZE, 0.40)
		
		State.ATTACK_SNEEZE:
			velocity.x = 0.0
			_play_boss_anim("sneeze")
			if state_timer <= 0.0:
				_change_state(State.RECOVERY, 0.7 if is_phase_2 else 1.1)
		
		State.TELEGRAPH_CHARGE:
			velocity.x = 0.0
			_face_player()
			_play_boss_anim("idle")
			if anim_sprite:
				anim_sprite.scale = anim_sprite.scale.lerp(Vector2(base_sprite_scale.x * 1.18, base_sprite_scale.y * 0.82), 14.0 * delta)
			elif visual and visual.visible:
				visual.scale = Vector2(1.3, 0.75)
				visual.position = Vector2(-23, -36)
				visual.color = Color("#ffd166")
			if state_timer <= 0.0:
				_reset_visual()
				velocity.x = facing_dir * (270.0 if is_phase_2 else 210.0)
				_change_state(State.ATTACK_CHARGE, 0.85)
		
		State.ATTACK_CHARGE:
			_play_boss_anim("run")
			if is_phase_2 and Engine.get_physics_frames() % 18 == 0:
				_spawn_puddle()
			if is_on_wall() or state_timer <= 0.0:
				velocity.x = 0.0
				_change_state(State.RECOVERY, 0.8 if is_phase_2 else 1.2)
		
		State.TELEGRAPH_LEAP:
			velocity.x = 0.0
			_face_player()
			_play_boss_anim("smash")
			if visual and visual.visible:
				visual.color = Color("#ef476f")
			if state_timer <= 0.0:
				_reset_visual()
				velocity.y = -380.0
				velocity.x = facing_dir * 135.0
				_change_state(State.ATTACK_LEAP_RAIN, 1.0)
		
		State.ATTACK_LEAP_RAIN:
			_play_boss_anim("smash")
			if is_on_floor() and velocity.y >= 0.0:
				velocity.x = 0.0
				_spawn_ceiling_droplet_rain()
				_change_state(State.RECOVERY, 1.1)
		
		State.RECOVERY:
			velocity.x = move_toward(velocity.x, 0.0, 400.0 * delta)
			_play_boss_anim("idle")
			if state_timer <= 0.0:
				_change_state(State.IDLE, 0.45 if is_phase_2 else 0.75)
	
	_update_sprite_orientation(delta)
	move_and_slide()


func _change_state(new_state: State, duration: float) -> void:
	current_state = new_state
	state_timer = duration
	
	# Reinicia o frame para ataques pontuais executarem desde o início
	if anim_sprite and anim_sprite.sprite_frames:
		match new_state:
			State.TELEGRAPH_SNEEZE:
				_play_boss_anim("sneeze", true)
			State.ENRAGE:
				_play_boss_anim("enrage", true)
			State.TELEGRAPH_LEAP:
				_play_boss_anim("smash", true)


func _play_boss_anim(anim_name: String, force_restart: bool = false) -> void:
	if not anim_sprite or not anim_sprite.sprite_frames:
		return
	if anim_sprite.sprite_frames.has_animation(anim_name):
		if force_restart or anim_sprite.animation != anim_name:
			anim_sprite.frame = 0
			anim_sprite.play(anim_name)


func _update_sprite_orientation(delta: float) -> void:
	if not anim_sprite:
		return
	# Se o sprite padrão olhar para a direita (+1), flip_h = true quando facing_dir < 0
	# Caso o sprite original olhe para a esquerda (-1), inverta para: (facing_dir > 0)
	anim_sprite.flip_h = (facing_dir < 0)
	
	if current_state not in [State.ENRAGE, State.TELEGRAPH_CHARGE]:
		anim_sprite.scale = anim_sprite.scale.lerp(base_sprite_scale, 14.0 * delta)


func _face_player() -> void:
	if is_instance_valid(player_ref):
		facing_dir = 1 if player_ref.global_position.x >= global_position.x else -1
		if muzzle:
			muzzle.position.x = 20.0 * facing_dir


func _choose_next_attack() -> void:
	attack_counter += 1
	if is_phase_2 and attack_counter % 3 == 0:
		_change_state(State.TELEGRAPH_LEAP, 0.55)
	elif attack_counter % 2 == 0:
		_change_state(State.TELEGRAPH_CHARGE, 0.65)
	else:
		_change_state(State.TELEGRAPH_SNEEZE, 0.60)


func _fire_fan_sneeze() -> void:
	var angles := [-25.0, -12.0, 0.0, 12.0, 25.0] if is_phase_2 else [-18.0, 0.0, 18.0]
	var base_dir := Vector2(float(facing_dir), 0.0)
	if is_instance_valid(player_ref):
		base_dir = (player_ref.global_position + Vector2(0, 10) - (global_position + Vector2(0, -24))).normalized()
	
	for a in angles:
		var drop: Node2D = DROPLET_SCENE.instantiate()
		if drop.get_script() == null:
			drop.set_script(load("res://scripts/droplet_projectile.gd"))
		get_parent().add_child(drop)
		drop.global_position = muzzle.global_position if muzzle else global_position + Vector2(0, -24)
		drop.set("direction", base_dir.rotated(deg_to_rad(a)))
		drop.set("speed", 220.0 if is_phase_2 else 185.0)
		drop.set("damage", 10.0)


func _spawn_ceiling_droplet_rain() -> void:
	for i in range(6):
		var drop: Node2D = DROPLET_SCENE.instantiate()
		if drop.get_script() == null:
			drop.set_script(load("res://scripts/droplet_projectile.gd"))
		get_parent().add_child(drop)
		drop.global_position = Vector2(60.0 + i * 70.0 + randf_range(-15.0, 15.0), 24.0)
		drop.set("direction", Vector2.DOWN)
		drop.set("speed", 160.0)
		drop.set("damage", 10.0)


func _spawn_puddle() -> void:
	if not is_on_floor():
		return
	var puddle: Area2D = PUDDLE_SCENE.instantiate()
	if puddle.get_script() == null:
		puddle.set_script(load("res://scripts/mucus_puddle.gd"))
	get_parent().add_child(puddle)
	puddle.global_position = global_position


func _check_contact_damage() -> void:
	if not is_instance_valid(player_ref):
		return
	var player_center := player_ref.global_position + Vector2(0.0, 15.0)
	if global_position.distance_to(player_center) <= 32.0:
		if player_ref.has_method("take_damage"):
			var push_dir: int = 1 if player_center.x >= global_position.x else -1
			player_ref.take_damage(contact_damage, push_dir)


func _reset_visual() -> void:
	var base_tint := Color(1.15, 0.85, 0.85, 1.0) if is_phase_2 else Color.WHITE
	if anim_sprite:
		anim_sprite.scale = base_sprite_scale
		anim_sprite.modulate = base_tint
	if visual:
		visual.scale = Vector2.ONE
		visual.position = Vector2(-18, -48)
		visual.color = Color("#c95d5d") if is_phase_2 else Color("#6b9080")


func take_damage(amount: float, _attacker_dir: int = 1) -> void:
	hp = max(hp - amount, 0.0)
	if boss_hp_bar:
		boss_hp_bar.value = hp
	
	# Entra na Fase 2 ao chegar em 50% de HP e aciona o estado ENRAGE
	if not is_phase_2 and hp <= max_hp * 0.5:
		is_phase_2 = true
		if boss_title:
			boss_title.text = "RESFRIADO COMUM (FASE 2: FEBRE ALTA)"
		_change_state(State.ENRAGE, 1.05)
	
	if anim_sprite:
		anim_sprite.modulate = Color(1.7, 1.2, 1.2, 1.0)
		await get_tree().create_timer(0.06).timeout
		if is_inside_tree():
			_reset_visual()
	elif visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.06).timeout
		if is_inside_tree():
			_reset_visual()
	
	if hp <= 0.0:
		_on_boss_die()


func _on_boss_die() -> void:
	RunManager.add_capsules(35)
	RunManager.research_points += 10
	boss_defeated.emit()
	if boss_ui_layer:
		boss_ui_layer.queue_free()
	queue_free()


func _create_boss_health_ui() -> void:
	boss_ui_layer = CanvasLayer.new()
	add_child(boss_ui_layer)
	
	boss_title = Label.new()
	boss_title.text = "RESFRIADO COMUM"
	boss_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	boss_title.add_theme_font_size_override("font_size", 16)
	boss_title.add_theme_color_override("font_color", Color("#e6d6b8"))
	boss_title.scale = Vector2(0.5, 0.5)
	boss_title.position = Vector2(140, 236)
	boss_title.size = Vector2(400, 20)
	boss_ui_layer.add_child(boss_title)
	
	boss_hp_bar = ProgressBar.new()
	boss_hp_bar.show_percentage = false
	boss_hp_bar.max_value = max_hp
	boss_hp_bar.value = hp
	boss_hp_bar.position = Vector2(120, 248)
	boss_hp_bar.size = Vector2(240, 8)
	
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1f1a17")
	bg.border_width_left = 1
	bg.border_width_top = 1
	bg.border_width_right = 1
	bg.border_width_bottom = 1
	bg.border_color = Color("#d9c29c")
	
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#9e2a2b")
	
	boss_hp_bar.add_theme_stylebox_override("background", bg)
	boss_hp_bar.add_theme_stylebox_override("fill", fill)
	boss_ui_layer.add_child(boss_hp_bar)
