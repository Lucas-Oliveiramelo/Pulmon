class_name RoomContentSpawner
extends RefCounted

const PICKUP_SCENE := preload("res://scenes/rooms/pickup_item.tscn")
const BARRIER_SCENE := preload("res://scenes/rooms/mucus_barrier.tscn")
const BOSS_SCENE := preload("res://scenes/enemies/resfriado_boss.tscn")
const DRAWER_SCRIPT := preload("res://scripts/rubber_hose_character_drawer.gd")

const ENEMY_SCENES := [
	preload("res://scenes/enemies/tossinho.tscn"),
	preload("res://scenes/enemies/febrao.tscn"),
	preload("res://scenes/enemies/espirrao.tscn"),
	preload("res://scenes/enemies/catarrento.tscn"),
	preload("res://scenes/enemies/dispneu.tscn")
]
const ENEMY_KINDS := ["tossinho", "febrao", "espirrao", "catarrento", "dispneu"]
const TOME_TYPES := ["tome_anatomia", "tome_fisiologia", "tome_farmacologia", "tome_clinica_geral"]

var room: Node2D
var rng: RandomNumberGenerator

var active_mini_boss: Node2D = null
var mini_boss_ui_layer: CanvasLayer = null
var mini_boss_hp_bar: ProgressBar = null


func _init(target_room: Node2D, random_gen: RandomNumberGenerator) -> void:
	room = target_room
	rng = random_gen


func update_mini_boss_hud() -> void:
	if is_instance_valid(active_mini_boss) and is_instance_valid(mini_boss_hp_bar):
		var curr_hp = active_mini_boss.get("hp")
		if curr_hp != null:
			mini_boss_hp_bar.value = float(curr_hp)
	elif is_instance_valid(mini_boss_ui_layer):
		mini_boss_ui_layer.queue_free()
		mini_boss_ui_layer = null


func spawn_pickup(item_type: String, pos: Vector2, on_taken: Callable) -> void:
	var pickup := PICKUP_SCENE.instantiate()
	pickup.item_type = item_type
	pickup.position = pos
	pickup.z_index = 5
	pickup.tree_exited.connect(on_taken)
	room.add_child(pickup)


func spawn_tome_for_room(room_id: int, pos: Vector2, on_taken: Callable) -> void:
	spawn_pickup(TOME_TYPES[room_id % TOME_TYPES.size()], pos, on_taken)


func spawn_mucus_barrier(x_pos: float, ground_y: float, on_opened: Callable) -> void:
	var barrier := BARRIER_SCENE.instantiate()
	var full_height: float = maxf(ground_y + 16.0, 80.0)
	barrier.position = Vector2(x_pos, full_height * 0.5)
	barrier.z_index = -1
	barrier.tree_exited.connect(on_opened)
	room.add_child(barrier)
	_stretch_mucus_barrier(barrier, full_height)


func spawn_random_enemies(spawn_points: Array[Vector2], fallback_pos: Vector2, count: int) -> void:
	var points: Array[Vector2] = spawn_points.duplicate()
	if points.is_empty():
		points = [fallback_pos]
	points.shuffle()
	
	for i in range(mini(count, points.size())):
		var idx: int = rng.randi_range(0, ENEMY_SCENES.size() - 1)
		var enemy_scene: PackedScene = ENEMY_SCENES[idx]
		var enemy: CharacterBody2D = enemy_scene.instantiate()
		enemy.position = points[i]
		_apply_balance_scaling(enemy)
		room.add_child(enemy)
		attach_rubber_hose_art(enemy, ENEMY_KINDS[idx])
		configure_character_physics(enemy, false)


# Gera um Mini-Boss mutante em salas ramificadas com escala, vida e HUD próprios.
func spawn_branch_mini_boss(spawn_pos: Vector2) -> void:
	var idx: int = rng.randi_range(0, ENEMY_SCENES.size() - 1)
	var kind: String = ENEMY_KINDS[idx]
	var boss_enemy: CharacterBody2D = ENEMY_SCENES[idx].instantiate()
	
	boss_enemy.position = spawn_pos
	boss_enemy.scale = Vector2(1.85, 1.85)
	boss_enemy.modulate = Color(1.18, 0.85, 0.85, 1.0)
	_apply_balance_scaling(boss_enemy, 4.5, 1.6)
	
	for spd_prop in ["move_speed", "chase_speed", "lunge_speed"]:
		var spd = boss_enemy.get(spd_prop)
		if spd != null:
			boss_enemy.set(spd_prop, float(spd) * 1.15)
	
	room.add_child(boss_enemy)
	attach_rubber_hose_art(boss_enemy, kind)
	configure_character_physics(boss_enemy, false)
	
	var max_boss_hp: float = float(boss_enemy.get("max_hp")) if boss_enemy.get("max_hp") != null else 180.0
	active_mini_boss = boss_enemy
	_create_mini_boss_ui(kind.to_upper() + " ALFA (MUTAÇÃO)", max_boss_hp)


func spawn_main_boss(pos: Vector2, on_defeated: Callable) -> void:
	var boss := BOSS_SCENE.instantiate()
	if boss.get_script() == null:
		boss.set_script(load("res://scripts/resfriado_boss.gd"))
	boss.position = pos
	_apply_balance_scaling(boss)
	boss.boss_defeated.connect(on_defeated)
	room.add_child(boss)
	attach_rubber_hose_art(boss, "boss")
	configure_character_physics(boss, false)


static func configure_character_physics(body: CharacterBody2D, is_player: bool) -> void:
	if not body:
		return
	body.collision_layer = 0
	body.collision_mask = 0
	if is_player:
		body.set_collision_layer_value(1, true)
	else:
		body.set_collision_layer_value(3, true)
	body.set_collision_mask_value(2, true)


static func attach_rubber_hose_art(target: Node, kind: String) -> void:
	if not target or target.get_node_or_null("RubberHoseArt"):
		return
	for child in target.get_children():
		if child is AnimatedSprite2D or child is Sprite2D:
			return
	var drawer := Node2D.new()
	drawer.name = "RubberHoseArt"
	drawer.set_script(DRAWER_SCRIPT)
	drawer.set("character_kind", kind)
	target.add_child(drawer)


func _apply_balance_scaling(enemy: Node, extra_hp_mult: float = 1.0, extra_dmg_mult: float = 1.0) -> void:
	var hp_mult: float = RunManager.get_enemy_hp_multiplier() * extra_hp_mult
	var dmg_mult: float = RunManager.get_enemy_damage_multiplier() * extra_dmg_mult
	
	var base_hp = enemy.get("max_hp")
	if base_hp != null:
		var scaled_hp: float = round(float(base_hp) * hp_mult)
		enemy.set("max_hp", scaled_hp)
		enemy.set("hp", scaled_hp)
	
	for dmg_prop in ["contact_damage", "ground_slam_damage", "projectile_damage", "attack_damage"]:
		var val = enemy.get(dmg_prop)
		if val != null:
			enemy.set(dmg_prop, float(val) * dmg_mult)


func _stretch_mucus_barrier(barrier: Node2D, target_height: float) -> void:
	for child in barrier.get_children():
		if child is CollisionShape2D and child.shape is RectangleShape2D:
			var rect := child.shape.duplicate() as RectangleShape2D
			rect.size.y = target_height
			child.shape = rect
			child.position.y = 0.0
		elif child is ColorRect:
			child.size.y = target_height
			child.position.y = -target_height * 0.5
		elif child is Sprite2D and child.texture:
			var tex_h: float = child.texture.get_size().y
			if tex_h > 0.0:
				child.scale.y = target_height / tex_h
				child.position.y = 0.0


func _create_mini_boss_ui(title_text: String, max_boss_hp: float) -> void:
	mini_boss_ui_layer = CanvasLayer.new()
	room.add_child(mini_boss_ui_layer)
	
	var title := Label.new()
	title.text = title_text
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color("#e6d6b8"))
	title.scale = Vector2(0.5, 0.5)
	title.position = Vector2(140.0, 236.0)
	title.size = Vector2(400.0, 20.0)
	mini_boss_ui_layer.add_child(title)
	
	mini_boss_hp_bar = ProgressBar.new()
	mini_boss_hp_bar.show_percentage = false
	mini_boss_hp_bar.max_value = max_boss_hp
	mini_boss_hp_bar.value = max_boss_hp
	mini_boss_hp_bar.position = Vector2(120.0, 248.0)
	mini_boss_hp_bar.size = Vector2(240.0, 8.0)
	
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1f1a17")
	bg.set_border_width_all(1)
	bg.border_color = Color("#d9c29c")
	
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#b5482a")
	
	mini_boss_hp_bar.add_theme_stylebox_override("background", bg)
	mini_boss_hp_bar.add_theme_stylebox_override("fill", fill)
	mini_boss_ui_layer.add_child(mini_boss_hp_bar)
