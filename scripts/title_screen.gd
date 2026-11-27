extends Control

const FILM_SHADER_PATH := "res://assets/shaders/vintage_film.gdshader"
const FIRST_ROOM_PATHS := [
	"res://scenes/rooms/procedural_room.tscn",
	"res://scenes/rooms/main_room.tscn"
]

var anim_time: float = 0.0
var title_label: Label
var btn_play: Button
var btn_quit: Button


func _ready() -> void:
	get_tree().paused = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_title_ui()
	_add_vintage_film_overlay()
	
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		var vp := get_viewport()
		if not vp:
			return
		var focused := vp.gui_get_focus_owner()
		if not (focused is Button) and btn_play:
			btn_play.grab_focus()
			focused = btn_play
		if focused is Button:
			vp.set_input_as_handled()
			focused.pressed.emit()


func _unhandled_input(event: InputEvent) -> void:
	# Atalho direto no controle: START inicia o jogo imediatamente
	if event is InputEventJoypadButton and event.pressed:
		if event.button_index == JOY_BUTTON_START:
			_on_start_pressed()
			get_viewport().set_input_as_handled()
			return
	
	# Recupera o foco automaticamente ao mexer no direcional se o mouse tirou o foco
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		var vp := get_viewport()
		if vp and vp.gui_get_focus_owner() == null and btn_play:
			btn_play.grab_focus()
			vp.set_input_as_handled()


func _process(delta: float) -> void:
	anim_time += delta
	if title_label:
		title_label.position.y = 44.0 + sin(anim_time * 2.2) * 2.5
	queue_redraw()


func _draw() -> void:
	var sz := size
	draw_rect(Rect2(Vector2.ZERO, sz), Color("#1c1511"))
	
	var ink := Color("#0f0b09")
	var cream := Color("#d9c29c")
	draw_rect(Rect2(10, 10, sz.x - 20, sz.y - 20), cream, false, 2.0)
	draw_rect(Rect2(15, 15, sz.x - 30, sz.y - 30), cream, false, 1.0)
	
	for corner in [
		Vector2(15, 15),
		Vector2(sz.x - 15, 15),
		Vector2(15, sz.y - 15),
		Vector2(sz.x - 15, sz.y - 15)
	]:
		draw_circle(corner, 4.0, cream)
		draw_circle(corner, 2.0, ink)


func _make_vintage_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(150, 26)
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_color", Color("#eadbc0"))
	btn.add_theme_color_override("font_hover_color", Color("#1c1511"))
	btn.add_theme_color_override("font_pressed_color", Color("#1c1511"))
	btn.add_theme_color_override("font_focus_color", Color("#1c1511"))
	
	var sb_normal := StyleBoxFlat.new()
	sb_normal.bg_color = Color("#2b211b")
	sb_normal.border_color = Color("#d9c29c")
	sb_normal.set_border_width_all(2)
	sb_normal.set_corner_radius_all(3)
	
	var sb_hover := StyleBoxFlat.new()
	sb_hover.bg_color = Color("#d9c29c")
	sb_hover.border_color = Color("#14110f")
	sb_hover.set_border_width_all(2)
	sb_hover.set_corner_radius_all(3)
	
	btn.add_theme_stylebox_override("normal", sb_normal)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	btn.add_theme_stylebox_override("focus", sb_hover)
	return btn


func _build_title_ui() -> void:
	title_label = Label.new()
	title_label.text = "PULMON"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title_label.offset_top = 44.0
	title_label.add_theme_font_size_override("font_size", 34)
	title_label.add_theme_color_override("font_color", Color("#eadbc0"))
	title_label.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	title_label.add_theme_constant_override("outline_size", 6)
	add_child(title_label)
	
	var subtitle := Label.new()
	subtitle.text = "— PLANTÃO NOS BRÔNQUIOS —"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.set_anchors_preset(Control.PRESET_TOP_WIDE)
	subtitle.offset_top = 88.0
	subtitle.add_theme_font_size_override("font_size", 9)
	subtitle.add_theme_color_override("font_color", Color("#b89f78"))
	add_child(subtitle)
	
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -75.0
	vbox.offset_right = 75.0
	vbox.offset_top = 18.0
	vbox.offset_bottom = 92.0
	vbox.add_theme_constant_override("separation", 8)
	add_child(vbox)
	
	btn_play = _make_vintage_button("INICIAR PLANTÃO")
	btn_play.pressed.connect(_on_start_pressed)
	vbox.add_child(btn_play)
	
	btn_quit = _make_vintage_button("SAIR")
	btn_quit.pressed.connect(func() -> void: get_tree().quit())
	vbox.add_child(btn_quit)
	
	# Loop de navegação no controle (cima/baixo cicla entre os dois botões)
	btn_play.focus_neighbor_top = btn_quit.get_path()
	btn_play.focus_neighbor_bottom = btn_quit.get_path()
	btn_quit.focus_neighbor_top = btn_play.get_path()
	btn_quit.focus_neighbor_bottom = btn_play.get_path()
	
	# Legenda minimalista de atalhos do controle no rodapé
	var hint := Label.new()
	hint.text = "[A] CONFIRMAR"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -32.0
	hint.offset_bottom = -18.0
	hint.add_theme_font_size_override("font_size", 7)
	hint.add_theme_color_override("font_color", Color("#9c8564"))
	add_child(hint)
	
	btn_play.grab_focus()


func _add_vintage_film_overlay() -> void:
	if not ResourceLoader.exists(FILM_SHADER_PATH):
		return
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load(FILM_SHADER_PATH)
	rect.material = mat
	add_child(rect)


func _on_start_pressed() -> void:
	if RunManager.has_method("start_new_run"):
		RunManager.start_new_run()
	for p in FIRST_ROOM_PATHS:
		if ResourceLoader.exists(p):
			get_tree().change_scene_to_file(p)
			return
