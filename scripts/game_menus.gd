extends CanvasLayer

const TITLE_SCENE_PATH := "res://scenes/ui/title_screen.tscn"
const FIRST_ROOM_PATH := "res://scenes/rooms/procedural_room.tscn"

enum MenuState { NONE, PAUSE, GAME_OVER, VICTORY }

var current_state: MenuState = MenuState.NONE
var root_control: Control
var title_lbl: Label
var subtitle_lbl: Label
var hint_lbl: Label
var buttons_box: VBoxContainer
var connected_player: Node = null
var first_button: Button = null


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()
	visible = false


func _process(_delta: float) -> void:
	if current_state == MenuState.NONE and not _is_on_title_screen():
		if not connected_player or not is_instance_valid(connected_player):
			var players := get_tree().get_nodes_in_group("player")
			if players.size() > 0:
				connected_player = players[0]
				if connected_player.has_signal("hp_changed") and not connected_player.hp_changed.is_connected(_on_player_hp_changed):
					connected_player.hp_changed.connect(_on_player_hp_changed)
					
func _input(event: InputEvent) -> void:
	if current_state == MenuState.NONE or _is_on_title_screen():
		return
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		var vp := get_viewport()
		if not vp:
			return
		var focused := vp.gui_get_focus_owner()
		if not (focused is Button) and is_instance_valid(first_button):
			first_button.grab_focus()
			focused = first_button
		if focused is Button:
			vp.set_input_as_handled()
			focused.pressed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if _is_on_title_screen():
		return
	
	# Atalhos diretos do controle (Start, B e X)
	if event is InputEventJoypadButton and event.pressed:
		match event.button_index:
			JOY_BUTTON_START:
				if current_state == MenuState.NONE:
					show_pause()
					get_viewport().set_input_as_handled()
					return
				elif current_state == MenuState.PAUSE:
					close_menus()
					get_viewport().set_input_as_handled()
					return
			JOY_BUTTON_B:
				if current_state == MenuState.PAUSE:
					close_menus()
					get_viewport().set_input_as_handled()
					return
			JOY_BUTTON_X:
				if current_state != MenuState.NONE:
					var vp := get_viewport()
					if vp:
						vp.set_input_as_handled()
					_restart_run()
					return
	
	# Teclado (ESC) continua funcionando para abrir/fechar pausa
	if event.is_action_pressed("ui_cancel"):
		if current_state == MenuState.NONE:
			show_pause()
			get_viewport().set_input_as_handled()
		elif current_state == MenuState.PAUSE:
			close_menus()
			get_viewport().set_input_as_handled()
		return
	
	# Recupera foco no primeiro botão se o jogador usar o direcional sem foco ativo
	if current_state != MenuState.NONE and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		if get_viewport().gui_get_focus_owner() == null and is_instance_valid(first_button):
			first_button.grab_focus()
			get_viewport().set_input_as_handled()


func _is_on_title_screen() -> bool:
	var scene := get_tree().current_scene
	return scene != null and scene.scene_file_path == TITLE_SCENE_PATH


func _on_player_hp_changed(current: float, _maximum: float) -> void:
	if current <= 0.0 and current_state == MenuState.NONE:
		show_game_over()
		RunManager.record_run_end(false)


func _build_overlay() -> void:
	root_control = Control.new()
	root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root_control)
	
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.08, 0.06, 0.05, 0.78)
	root_control.add_child(dim)
	
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -120.0
	card.offset_right = 120.0
	card.offset_top = -86.0
	card.offset_bottom = 86.0
	
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#241b16")
	sb.border_color = Color("#d9c29c")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	card.add_theme_stylebox_override("panel", sb)
	root_control.add_child(card)
	
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)
	
	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 6)
	margin.add_child(vbox)
	
	title_lbl = Label.new()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 16)
	title_lbl.add_theme_color_override("font_color", Color("#eadbc0"))
	title_lbl.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	title_lbl.add_theme_constant_override("outline_size", 3)
	vbox.add_child(title_lbl)
	
	subtitle_lbl = Label.new()
	subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle_lbl.add_theme_font_size_override("font_size", 8)
	subtitle_lbl.add_theme_color_override("font_color", Color("#b89f78"))
	vbox.add_child(subtitle_lbl)
	
	buttons_box = VBoxContainer.new()
	buttons_box.add_theme_constant_override("separation", 5)
	vbox.add_child(buttons_box)
	
	hint_lbl = Label.new()
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 7)
	hint_lbl.add_theme_color_override("font_color", Color("#9c8564"))
	vbox.add_child(hint_lbl)


func _clear_buttons() -> void:
	first_button = null
	for c in buttons_box.get_children():
		c.queue_free()


func _add_menu_button(text: String, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(140, 22)
	btn.add_theme_font_size_override("font_size", 10)
	btn.add_theme_color_override("font_color", Color("#eadbc0"))
	btn.add_theme_color_override("font_hover_color", Color("#1c1511"))
	btn.add_theme_color_override("font_focus_color", Color("#1c1511"))
	
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = Color("#332720")
	sb_n.border_color = Color("#d9c29c")
	sb_n.set_border_width_all(1)
	sb_n.set_corner_radius_all(2)
	
	var sb_h := StyleBoxFlat.new()
	sb_h.bg_color = Color("#d9c29c")
	sb_h.border_color = Color("#14110f")
	sb_h.set_border_width_all(1)
	sb_h.set_corner_radius_all(2)
	
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_h)
	btn.add_theme_stylebox_override("focus", sb_h)
	btn.pressed.connect(callback)
	buttons_box.add_child(btn)
	return btn


func _wire_focus_loop(btns: Array[Button]) -> void:
	if btns.is_empty():
		return
	first_button = btns[0]
	var count := btns.size()
	for i in range(count):
		var prev_btn := btns[(i - 1 + count) % count]
		var next_btn := btns[(i + 1) % count]
		btns[i].focus_neighbor_top = prev_btn.get_path()
		btns[i].focus_neighbor_bottom = next_btn.get_path()
	first_button.grab_focus()


func show_pause() -> void:
	current_state = MenuState.PAUSE
	get_tree().paused = true
	visible = true
	title_lbl.text = "PAUSA"
	subtitle_lbl.text = "INTERVALO DO PLANTÃO"
	hint_lbl.text = "[A] OK  •  [B/START] VOLTAR  •  [X] REINICIAR"
	_clear_buttons()
	var b1 := _add_menu_button("CONTINUAR", close_menus)
	var b2 := _add_menu_button("REINICIAR RUN", _restart_run)
	var b3 := _add_menu_button("MENU PRINCIPAL", _go_to_title)
	_wire_focus_loop([b1, b2, b3])


func show_game_over() -> void:
	current_state = MenuState.GAME_OVER
	get_tree().paused = true
	visible = true
	title_lbl.text = "FIM DE PLANTÃO"
	subtitle_lbl.text = "A INFECÇÃO VENCEU DESTA VEZ"
	hint_lbl.text = "[A] CONFIRMAR  •  [X] REINICIAR"
	_clear_buttons()
	var b1 := _add_menu_button("TENTAR NOVAMENTE", _restart_run)
	var b2 := _add_menu_button("MENU PRINCIPAL", _go_to_title)
	_wire_focus_loop([b1, b2])


func show_victory() -> void:
	RunManager.record_run_end(true)
	current_state = MenuState.VICTORY
	get_tree().paused = true
	visible = true
	var caps: int = RunManager.get("capsules") if RunManager.get("capsules") != null else 0
	title_lbl.text = "ALTA MÉDICA!"
	subtitle_lbl.text = "ZONA 1 CURADA  |  CÁPSULAS: %d" % caps
	hint_lbl.text = "[A] CONFIRMAR  •  [X] NOVA RUN"
	_clear_buttons()
	var b1 := _add_menu_button("NOVA RUN", _restart_run)
	var b2 := _add_menu_button("MENU PRINCIPAL", _go_to_title)
	_wire_focus_loop([b1, b2])


func close_menus() -> void:
	current_state = MenuState.NONE
	visible = false
	get_tree().paused = false


func _restart_run() -> void:
	close_menus()
	connected_player = null
	if RunManager.has_method("start_new_run"):
		RunManager.start_new_run()
	get_tree().change_scene_to_file(FIRST_ROOM_PATH)


func _go_to_title() -> void:
	close_menus()
	connected_player = null
	get_tree().change_scene_to_file(TITLE_SCENE_PATH)
