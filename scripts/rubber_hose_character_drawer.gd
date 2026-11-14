extends Node2D

@export_enum("doctor", "tossinho", "febrao", "espirrao", "catarrento", "dispneu", "boss", "pharmacist")
var character_kind: String = "doctor"

var anim_time: float = 0.0
var squash_scale: Vector2 = Vector2.ONE
var parent_body: Node2D = null


func _ready() -> void:
	parent_body = get_parent() as Node2D
	# Esconde o ColorRect provisório do pai para exibir a arte Rubber Hose
	if parent_body:
		for child in parent_body.get_children():
			if child is ColorRect and child.name in ["ColorRect", "Visual"]:
				child.visible = false


func _process(delta: float) -> void:
	anim_time += delta * 10.0
	squash_scale = squash_scale.lerp(Vector2.ONE, delta * 12.0)
	queue_redraw()


func _draw() -> void:
	if not parent_body:
		return
	
	var facing: int = 1
	if "facing_direction" in parent_body:
		facing = parent_body.facing_direction
	elif "facing_dir" in parent_body:
		facing = parent_body.facing_dir
	elif "crawl_dir" in parent_body:
		facing = parent_body.crawl_dir
	
	var vel := Vector2.ZERO
	if "velocity" in parent_body:
		vel = parent_body.velocity
	
	# Aplica Squash & Stretch elástico conforme velocidade vertical
	var stretch_y: float = clamp(1.0 + abs(vel.y) * 0.0006, 0.85, 1.25)
	var stretch_x: float = 1.0 / sqrt(stretch_y)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2(float(facing) * stretch_x, stretch_y))
	
	match character_kind:
		"doctor":
			_draw_doctor(vel)
		"tossinho":
			_draw_symptom_blob(Color("#d9a05b"), 9.0, vel, false)
		"febrao":
			_draw_symptom_blob(Color("#c94a4a"), 13.0, vel, true)
		"espirrao":
			_draw_espirrao(vel)
		"catarrento":
			_draw_catarrento()
		"dispneu":
			_draw_dispneu()
		"boss":
			_draw_boss()


func _draw_pie_eye(center: Vector2, radius: float) -> void:
	draw_circle(center, radius, Color("#14110f"))
	# Recorte triangular clássico "pie-cut" dos anos 1930
	var pts := PackedVector2Array([
		center,
		center + Vector2(radius * 1.1, -radius * 0.9),
		center + Vector2(radius * 1.1, -radius * 0.1)
	])
	draw_colored_polygon(pts, Color("#f2e8d5"))


func _draw_doctor(vel: Vector2) -> void:
	var walk_cycle: float = sin(anim_time * 1.4) * (4.0 if abs(vel.x) > 10.0 else 0.0)
	var bob: float = abs(cos(anim_time * 1.4)) * (1.5 if abs(vel.x) > 10.0 else 0.4)
	
	# Pernas Rubber Hose (pretas com sapatos arredondados)
	draw_line(Vector2(-3, -9), Vector2(-3 + walk_cycle, -1), Color("#14110f"), 3.0)
	draw_line(Vector2(3, -9), Vector2(3 - walk_cycle, -1), Color("#14110f"), 3.0)
	draw_circle(Vector2(-2 + walk_cycle, -1.5), 2.5, Color("#3d312a"))
	draw_circle(Vector2(4 - walk_cycle, -1.5), 2.5, Color("#3d312a"))
	
	# Jaleco Médico (contorno nanquim + preenchimento creme vintage)
	draw_rect(Rect2(-7, -21 - bob, 14, 13), Color("#14110f"), true)
	draw_rect(Rect2(-5.5, -19.5 - bob, 11, 10.5), Color("#f2e8d5"), true)
	# Botões do jaleco
	draw_circle(Vector2(2, -16 - bob), 1.0, Color("#14110f"))
	draw_circle(Vector2(2, -12 - bob), 1.0, Color("#14110f"))
	
	# Cabeça Cartoon
	var head_pos := Vector2(0, -26 - bob)
	draw_circle(head_pos, 7.5, Color("#14110f"))
	draw_circle(head_pos, 6.0, Color("#f2e8d5"))
	
	# Olhos Pie-Cut 1930
	_draw_pie_eye(head_pos + Vector2(1.5, -0.5), 2.2)
	_draw_pie_eye(head_pos + Vector2(4.8, -0.5), 2.0)
	
	# Faixa e Espelho de Testa Médico (Head Mirror)
	draw_line(head_pos + Vector2(-6, -3), head_pos + Vector2(6, -3), Color("#14110f"), 2.0)
	draw_circle(head_pos + Vector2(3.5, -5.0), 3.5, Color("#14110f"))
	draw_circle(head_pos + Vector2(3.5, -5.0), 2.3, Color("#d9c29c"))
	draw_circle(head_pos + Vector2(3.5, -5.0), 0.8, Color("#14110f"))
	
	# Braço com Luva Branca Clássica e Bisturi
	var hand_pos := Vector2(8, -14 - bob)
	draw_line(Vector2(4, -17 - bob), hand_pos, Color("#14110f"), 2.8)
	draw_circle(hand_pos, 3.2, Color("#14110f"))
	draw_circle(hand_pos, 2.2, Color("#ffffff"))
	draw_line(hand_pos + Vector2(1, -1), hand_pos + Vector2(7, -6), Color("#d9c29c"), 1.8)


func _draw_symptom_blob(col: Color, radius: float, vel: Vector2, has_flames: bool) -> void:
	var pulse: float = sin(anim_time) * 1.2
	var center := Vector2(0, -radius - 3.0)
	
	# Pés elásticos
	var step: float = sin(anim_time * 1.3) * (3.0 if abs(vel.x) > 5.0 else 0.0)
	draw_circle(Vector2(-4 + step, -2), 3.0, Color("#14110f"))
	draw_circle(Vector2(4 - step, -2), 3.0, Color("#14110f"))
	
	if has_flames:
		# Coroa de febre pulsante no Febrão
		for i in range(5):
			var ang: float = -PI * 0.85 + float(i) * (PI * 0.42)
			var spike := center + Vector2(cos(ang), sin(ang)) * (radius + 3.5 + pulse)
			draw_circle(spike, 3.0, Color("#14110f"))
			draw_circle(spike, 1.8, Color("#ffb703"))
	
	# Corpo com contorno grosso nanquim
	draw_circle(center, radius + 1.8, Color("#14110f"))
	draw_circle(center, radius, col)
	
	# Olhos furiosos estilo anos 1930
	draw_circle(center + Vector2(2, -2), 3.2, Color("#f2e8d5"))
	_draw_pie_eye(center + Vector2(2.8, -2), 2.0)


func _draw_espirrao(vel: Vector2) -> void:
	var center := Vector2(0, -14)
	draw_rect(Rect2(-9, -26, 18, 24), Color("#14110f"), true)
	draw_rect(Rect2(-7.5, -24.5, 15, 21), Color("#7f9eb2"), true)
	# Tromba de espirro frontal
	draw_circle(Vector2(9, -18), 4.5, Color("#14110f"))
	draw_circle(Vector2(9, -18), 3.0, Color("#7f9eb2"))
	_draw_pie_eye(center + Vector2(2, -6), 2.2)


func _draw_catarrento() -> void:
	var squish: float = sin(anim_time * 0.8) * 1.5
	draw_rect(Rect2(-12 - squish, -11, 24 + squish * 2.0, 11), Color("#14110f"), true)
	draw_rect(Rect2(-10.5 - squish, -9.5, 21 + squish * 2.0, 8.5), Color("#588157"), true)
	_draw_pie_eye(Vector2(5, -6), 1.8)


func _draw_dispneu() -> void:
	var puff: float = sin(anim_time * 1.2) * 1.5
	var c := Vector2(0, -12)
	draw_circle(c, 9.5 + puff, Color("#14110f"))
	draw_circle(c, 8.0 + puff, Color("#9d8189"))
	_draw_pie_eye(c + Vector2(-2, -1), 1.8)
	_draw_pie_eye(c + Vector2(3, -1), 1.8)


func _draw_boss() -> void:
	var breath_bob: float = sin(anim_time * 0.7) * 2.0
	var c := Vector2(0, -24 + breath_bob)
	# Silhueta imponente do Resfriado Comum com cartola velha
	draw_circle(c, 21.0, Color("#14110f"))
	draw_circle(c, 18.5, Color("#6b9080"))
	# Cartola anos 1930
	draw_rect(Rect2(-16, -48 + breath_bob, 32, 4), Color("#14110f"), true)
	draw_rect(Rect2(-10, -62 + breath_bob, 20, 15), Color("#14110f"), true)
	# Olhos grandes cartoon
	draw_circle(c + Vector2(-5, -4), 4.5, Color("#f2e8d5"))
	draw_circle(c + Vector2(5, -4), 4.5, Color("#f2e8d5"))
	_draw_pie_eye(c + Vector2(-4, -4), 2.6)
	_draw_pie_eye(c + Vector2(6, -4), 2.6)
