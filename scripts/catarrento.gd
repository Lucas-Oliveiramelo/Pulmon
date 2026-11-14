extends CharacterBody2D

enum State { CRAWL, TELEGRAPH_SPAWN, RECOVERY }
var current_state: State = State.CRAWL

@export var max_hp: float = 28.0
@export var crawl_speed: float = 32.0
@export var puddle_interval: float = 2.4

const GRAVITY: float = 950.0
const PUDDLE_SCENE := preload("res://scenes/enemies/mucus_puddle.tscn")

var hp: float = 28.0
var crawl_dir: int = -1
var state_timer: float = 2.4
var visual: ColorRect


func _ready() -> void:
	add_to_group("enemies")
	hp = max_hp
	state_timer = puddle_interval
	visual = get_node_or_null("Visual")
	
	set_collision_layer_value(3, true)
	set_collision_mask_value(1, false)
	set_collision_mask_value(2, true)


func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y += GRAVITY * delta
	
	state_timer -= delta
	
	match current_state:
		State.CRAWL:
			velocity.x = crawl_dir * crawl_speed
			if is_on_wall():
				crawl_dir *= -1
			if state_timer <= 0.0:
				# Telegrafia: Brilha antes de desovar poça de muco (Seção 5.2)
				current_state = State.TELEGRAPH_SPAWN
				state_timer = 0.45
		
		State.TELEGRAPH_SPAWN:
			velocity.x = 0.0
			if visual:
				visual.color = Color("#b7e4c7") # Brilho verde claro
			if state_timer <= 0.0:
				_spawn_mucus_puddle()
				if visual:
					visual.color = Color("#52796f")
				current_state = State.RECOVERY
				state_timer = 0.4
		
		State.RECOVERY:
			velocity.x = 0.0
			if state_timer <= 0.0:
				current_state = State.CRAWL
				state_timer = puddle_interval
	
	move_and_slide()


func _spawn_mucus_puddle() -> void:
	if not is_on_floor():
		return
	var puddle: Area2D = PUDDLE_SCENE.instantiate()
	if puddle.get_script() == null:
		puddle.set_script(load("res://scripts/mucus_puddle.gd"))
	get_parent().add_child(puddle)
	puddle.global_position = global_position


func take_damage(amount: float, attacker_dir: int = 1) -> void:
	var final_dmg: float = amount
	# Fraqueza (Seção 5.2): Ataque rápido (golpes leves < 20 de dano causam +50% de dano extra)
	if amount < 20.0:
		final_dmg *= 1.5
	
	hp -= final_dmg
	velocity.x = attacker_dir * 60.0
	
	if visual:
		visual.color = Color.WHITE
		await get_tree().create_timer(0.08).timeout
		if is_inside_tree() and visual:
			visual.color = Color("#52796f")
	
	if hp <= 0.0:
		queue_free()
