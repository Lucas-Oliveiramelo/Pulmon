extends Node

var shake_strength: float = 0.0
var shake_decay: float = 18.0
var is_in_hitstop: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(delta: float) -> void:
	if shake_strength > 0.05:
		var cam: Camera2D = get_viewport().get_camera_2d()
		if is_instance_valid(cam):
			cam.offset = Vector2(
				randf_range(-shake_strength, shake_strength),
				randf_range(-shake_strength, shake_strength)
			)
		shake_strength = lerpf(shake_strength, 0.0, minf(1.0, delta * shake_decay))
	elif shake_strength > 0.0:
		shake_strength = 0.0
		var cam: Camera2D = get_viewport().get_camera_2d()
		if is_instance_valid(cam):
			cam.offset = Vector2.ZERO


# Tremor de câmera (ex: 3.5 para golpe comum, 7.0 para dano recebido ou boss)
func shake_camera(intensity: float = 4.0, decay_speed: float = 18.0) -> void:
	shake_strength = maxf(shake_strength, intensity)
	shake_decay = decay_speed


# Congelamento rápido de impacto (hitstop)
func hitstop(duration: float = 0.045, time_scale: float = 0.05) -> void:
	if is_in_hitstop:
		return
	is_in_hitstop = true
	Engine.time_scale = time_scale
	await get_tree().create_timer(duration, true, false, true).timeout
	Engine.time_scale = 1.0
	is_in_hitstop = false


# Números de dano/cura flutuantes no estilo 1930
func spawn_damage_number(world_pos: Vector2, amount: float, is_crit: bool = false, is_heal: bool = false) -> void:
	var scene := get_tree().current_scene
	if not scene:
		return
	
	var lbl := Label.new()
	lbl.text = ("+%d" % int(round(amount))) if is_heal else str(int(round(amount)))
	lbl.z_index = 40
	lbl.global_position = world_pos + Vector2(randf_range(-8.0, 8.0), -18.0)
	
	var font_sz: int = 13 if is_crit else 10
	lbl.add_theme_font_size_override("font_size", font_sz)
	
	var col := Color("#9ec482") if is_heal else (Color("#e0b853") if is_crit else Color("#eadbc0"))
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color("#14110f"))
	lbl.add_theme_constant_override("outline_size", 3)
	
	scene.add_child(lbl)
	
	var tw := lbl.create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "global_position:y", lbl.global_position.y - 22.0, 0.55).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.55).set_delay(0.18)
	tw.chain().tween_callback(lbl.queue_free)


# Explosão leve de partículas de impacto (sem depender de textura externa)
func spawn_hit_burst(world_pos: Vector2, color: Color = Color("#eadbc0"), count: int = 8) -> void:
	var scene := get_tree().current_scene
	if not scene:
		return
	
	var p := CPUParticles2D.new()
	p.global_position = world_pos
	p.z_index = 35
	p.emitting = true
	p.one_shot = true
	p.explosiveness = 0.92
	p.amount = count
	p.lifetime = 0.28
	p.spread = 180.0
	p.initial_velocity_min = 45.0
	p.initial_velocity_max = 110.0
	p.gravity = Vector2(0, 260.0)
	p.scale_amount_min = 2.0
	p.scale_amount_max = 4.0
	p.color = color
	
	scene.add_child(p)
	get_tree().create_timer(0.45).timeout.connect(p.queue_free)
	
func reset_camera_shake() -> void:
	shake_strength = 0.0
	var vp: Viewport = get_viewport()
	if vp:
		var cam: Camera2D = vp.get_camera_2d()
		if is_instance_valid(cam):
			cam.offset = Vector2.ZERO
