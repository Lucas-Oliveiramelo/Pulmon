extends Area2D

@export var target_room_id: int = -1
@export var arrival_side: String = "left"
@export var door_label_text: String = "->"

var is_locked: bool = false
var entry_grace_timer: float = 0.45 # Evita teleporte imediato em loop ao nascer na sala
var is_transitioning: bool = false
var visual: ColorRect
var info_label: Label


func _ready() -> void:
	visual = get_node_or_null("Visual")
	set_collision_layer_value(1, false)
	set_collision_mask_value(1, true) # Garante que detecte o Player (Camada 1)
	
	_create_door_label()
	body_entered.connect(_on_body_entered)


func _process(delta: float) -> void:
	if entry_grace_timer > 0.0:
		entry_grace_timer -= delta


func setup_door(target_id: int, side_on_arrival: String, label_txt: String) -> void:
	target_room_id = target_id
	arrival_side = side_on_arrival
	door_label_text = label_txt
	if info_label:
		info_label.text = door_label_text


func _create_door_label() -> void:
	info_label = Label.new()
	info_label.text = door_label_text
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	info_label.add_theme_font_size_override("font_size", 16)
	info_label.add_theme_color_override("font_color", Color("#d9c29c"))
	info_label.scale = Vector2(0.5, 0.5)
	info_label.position = Vector2(-20, -56)
	info_label.size = Vector2(80, 20)
	add_child(info_label)


func set_locked(locked: bool) -> void:
	is_locked = locked
	if visual:
		visual.color = Color("#6b2d2d") if locked else Color("#3d312a")


func _on_body_entered(body: Node) -> void:
	if entry_grace_timer > 0.0 or is_transitioning:
		return
	if not body.is_in_group("player"):
		return
	if is_locked or target_room_id < 0:
		return
	
	is_transitioning = true
	RunManager.call_deferred("transition_to_room", target_room_id, arrival_side)
