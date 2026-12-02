extends CanvasLayer

const TITLE_SCENE_PATH := "res://scenes/ui/title_screen.tscn"
const FIRST_ROOM_PATH := "res://scenes/rooms/procedural_room.tscn"

const CONTROLS_LINES: Array[String] = [
	"MOVER:  A / D  ou  ANALÓGICO ESQ.",
	"PULAR / PAREDE:  ESPAÇO  ou  [A]",
	"DASH:  SHIFT  ou  [B] / [RB]",
	"ATAQUE LEVE / FORTE:  J / K  ou  [X] / [Y]",
	"ESPECIAL:  L  ou  [LB] + [RB]",
	"TÔNICO (CURA):  H / Q  ou  [LB]",
	"INTERAGIR / PORTA:  E / W  ou  [↑] / [A]"
]

enum MenuState { NONE, PAUSE, OPTIONS, CONTROLS, GAME_OVER, VICTORY }

var current_state: MenuState = MenuState.NONE
var root_control: Control
var title_lbl: Label
var subtitle_lbl: Label
var hint_lbl: Label
var buttons_box: VBoxContainer
var connected_player: Node = null
var first_button: Button = null

# Controle de retorno e referências do Menu de Opções
var options_return_to_pause: bool = false
var options_close_callback: Callable = Callable()
var btn_opt_master: Button = null
var btn_opt_music: Button = null
var btn_opt_sfx: Button = null
var btn_opt_fullscreen: Button = null


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_overlay()
	visible = false


func is_menu_open() -> bool:
	return current_state != MenuState.NONE


func _process(_delta: float) -> void:
	if current_state == MenuState.NONE and not _is_on_title_screen():
		if not connected_player or not is_instance_valid(connected_player):
			var players: Array[Node] = get_tree().get_nodes_in_group("player")
			if players.size() > 0:
				connected_player = players[0]
				if connected_player.has_signal("hp_changed") and not connected_player.hp_changed.is_connected(_on_player_hp_changed):
					connected_player.hp_changed.connect(_on_player_hp_changed)


func _input(event: InputEvent) -> void:
	if current_state == MenuState.NONE:
		return
	
	var vp: Viewport = get_viewport()
	if not vp:
		return
	
	# Controles específicos da tela de Opções (Esquerda/Direita ajustam, B/ESC volta)
	if current_state == MenuState.OPTIONS:
		var pressed_b: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
		if pressed_b or event.is_action_pressed("ui_cancel"):
			vp.set_input_as_handled()
			_close_options()
			return
		
		if event.is_action_pressed("ui_left"):
			if _adjust_focused_option(-0.1):
				vp.set_input_as_handled()
				return
		elif event.is_action_pressed("ui_right"):
			if _adjust_focused_option(0.1):
				vp.set_input_as_handled()
				return
	
	# Fechar tela de Controles com B ou ESC
	if current_state == MenuState.CONTROLS:
		var pressed_b_ctrl: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
		if pressed_b_ctrl or event.is_action_pressed("ui_cancel"):
			vp.set_input_as_handled()
			show_pause()
			return
	
	# Confirmação universal com botão A do controle
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		var focused: Control = vp.gui_get_focus_owner()
		if not (focused is Button) and is_instance_valid(first_button):
			first_button.grab_focus()
			focused = first_button
		if focused is Button:
			vp.set_input_as_handled()
			focused.pressed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if current_state == MenuState.OPTIONS or current_state == MenuState.CONTROLS:
		if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
			var vp_sub: Viewport = get_viewport()
			if vp_sub and vp_sub.gui_get_focus_owner() == null and is_instance_valid(first_button):
				first_button.grab_focus()
				vp_sub.set_input_as_handled()
		return
	
	if _is_on_title_screen():
		return
	
	# Atalhos diretos do controle (Start, B e X)
	if event is InputEventJoypadButton and event.pressed:
		var vp: Viewport = get_viewport()
		match event.button_index:
			JOY_BUTTON_START:
				if current_state == MenuState.NONE:
					show_pause()
					if vp:
						vp.set_input_as_handled()
					return
				elif current_state == MenuState.PAUSE:
					close_menus()
					if vp:
						vp.set_input_as_handled()
					return
			JOY_BUTTON_B:
				if current_state == MenuState.PAUSE:
					close_menus()
					if vp:
						vp.set_input_as_handled()
					return
			JOY_BUTTON_X:
				if current_state != MenuState.NONE:
					if vp:
						vp.set_input_as_handled()
					_restart_run()
					return
	
	if event.is_action_pressed("ui_cancel"):
		var vp: Viewport = get_viewport()
		if current_state == MenuState.NONE:
			show_pause()
			if vp:
				vp.set_input_as_handled()
		elif current_state == MenuState.PAUSE:
			close_menus()
			if vp:
				vp.set_input_as_handled()
		return
	
	if current_state != MenuState.NONE and (event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down")):
		var vp: Viewport = get_viewport()
		if vp and vp.gui_get_focus_owner() == null and is_instance_valid(first_button):
			first_button.grab_focus()
			vp.set_input_as_handled()


func _is_on_title_screen() -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == TITLE_SCENE_PATH


func _on_player_hp_changed(current: float, _maximum: float) -> void:
	if current <= 0.0 and current_state == MenuState.NONE:
		show_game_over()


func _build_overlay() -> void:
	root_control = Control.new()
	root_control.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(root_control)
	
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.08, 0.06, 0.05, 0.80)
	root_control.add_child(dim)
	
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -150.0
	card.offset_right = 150.0
	card.offset_top = -114.0
	card.offset_bottom = 114.0
	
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
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)
	
	title_lbl = Label.new()
	title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_lbl.add_theme_font_size_override("font_size", 15)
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
	buttons_box.add_theme_constant_override("separation", 4)
	vbox.add_child(buttons_box)
	
	hint_lbl = Label.new()
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_lbl.add_theme_font_size_override("font_size", 7)
	hint_lbl.add_theme_color_override("font_color", Color("#9c8564"))
	vbox.add_child(hint_lbl)


func _clear_buttons() -> void:
	first_button = null
	btn_opt_master = null
	btn_opt_music = null
	btn_opt_sfx = null
	btn_opt_fullscreen = null
	buttons_box.add_theme_constant_override("separation", 4)
	for c: Node in buttons_box.get_children():
		c.queue_free()


func _add_menu_button(text: String, callback: Callable, font_sz: int = 9) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(210, 21)
	btn.add_theme_font_size_override("font_size", font_sz)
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
	var count: int = btns.size()
	for i in range(count):
		var prev_btn: Button = btns[(i - 1 + count) % count]
		var next_btn: Button = btns[(i + 1) % count]
		btns[i].focus_neighbor_top = prev_btn.get_path()
		btns[i].focus_neighbor_bottom = next_btn.get_path()
	first_button.grab_focus()


# ==========================================================
# TELAS: PAUSA, CONTROLES, OPÇÕES, GAME OVER E VITÓRIA
# ==========================================================
func show_pause() -> void:
	current_state = MenuState.PAUSE
	get_tree().paused = true
	visible = true
	title_lbl.text = "PAUSA"
	subtitle_lbl.text = "INTERVALO DO PLANTÃO"
	hint_lbl.text = "[A] OK  •  [B/START] VOLTAR  •  [X] REINICIAR"
	_clear_buttons()
	var b1: Button = _add_menu_button("CONTINUAR", close_menus)
	var b2: Button = _add_menu_button("CONTROLES", show_controls)
	var b3: Button = _add_menu_button("OPÇÕES", func() -> void: show_options(true))
	var b4: Button = _add_menu_button("REINICIAR RUN", _restart_run)
	var b5: Button = _add_menu_button("MENU PRINCIPAL", _go_to_title)
	_wire_focus_loop([b1, b2, b3, b4, b5])


func show_controls() -> void:
	current_state = MenuState.CONTROLS
	get_tree().paused = true
	visible = true
	title_lbl.text = "CONTROLES"
	subtitle_lbl.text = "TECLADO E CONTROLE"
	hint_lbl.text = "[A / B / ESC] VOLTAR À PAUSA"
	_clear_buttons()
	buttons_box.add_theme_constant_override("separation", 3)
	
	for line_text: String in CONTROLS_LINES:
		var lbl := Label.new()
		lbl.text = line_text
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.add_theme_font_size_override("font_size", 7)
		lbl.add_theme_color_override("font_color", Color("#eadbc0"))
		buttons_box.add_child(lbl)
	
	var btn_back: Button = _add_menu_button("VOLTAR", show_pause, 9)
	_wire_focus_loop([btn_back])


func show_options(from_pause: bool = false, on_close: Callable = Callable()) -> void:
	current_state = MenuState.OPTIONS
	options_return_to_pause = from_pause
	options_close_callback = on_close
	if from_pause:
		get_tree().paused = true
	visible = true
	title_lbl.text = "OPÇÕES"
	subtitle_lbl.text = "ÁUDIO E EXIBIÇÃO"
	hint_lbl.text = "[← / →] AJUSTAR  •  [A] ALTERNAR  •  [B/ESC] VOLTAR"
	_clear_buttons()
	
	btn_opt_master = _add_menu_button("", func() -> void: _cycle_volume("master"), 8)
	btn_opt_music = _add_menu_button("", func() -> void: _cycle_volume("music"), 8)
	btn_opt_sfx = _add_menu_button("", func() -> void: _cycle_volume("sfx"), 8)
	btn_opt_fullscreen = _add_menu_button("", _toggle_fullscreen, 8)
	var btn_back: Button = _add_menu_button("VOLTAR", _close_options, 9)
	
	_refresh_options_labels()
	_wire_focus_loop([btn_opt_master, btn_opt_music, btn_opt_sfx, btn_opt_fullscreen, btn_back])


func _refresh_options_labels() -> void:
	var m_pct: int = int(round(AudioManager.get_volume_setting("master") * 100.0))
	var mu_pct: int = int(round(AudioManager.get_volume_setting("music") * 100.0))
	var s_pct: int = int(round(AudioManager.get_volume_setting("sfx") * 100.0))
	var fs_txt: String = "LIGADA" if AudioManager.is_fullscreen() else "DESLIGADA"
	
	if is_instance_valid(btn_opt_master):
		btn_opt_master.text = "VOLUME GERAL:   < %d%% >" % m_pct
	if is_instance_valid(btn_opt_music):
		btn_opt_music.text = "MÚSICA:   < %d%% >" % mu_pct
	if is_instance_valid(btn_opt_sfx):
		btn_opt_sfx.text = "EFEITOS (SFX):   < %d%% >" % s_pct
	if is_instance_valid(btn_opt_fullscreen):
		btn_opt_fullscreen.text = "TELA CHEIA:   [ %s ]" % fs_txt


func _cycle_volume(key: String) -> void:
	var cur: float = AudioManager.get_volume_setting(key)
	var next_val: float = 0.0 if cur >= 0.99 else cur + 0.1
	AudioManager.set_volume_setting(key, next_val)
	if key == "sfx":
		AudioManager.play_sfx("hit", -6.0, 0.04)
	_refresh_options_labels()


func _adjust_focused_option(step: float) -> bool:
	var vp: Viewport = get_viewport()
	if not vp:
		return false
	var focused: Control = vp.gui_get_focus_owner()
	if focused == btn_opt_master:
		AudioManager.set_volume_setting("master", AudioManager.get_volume_setting("master") + step)
		_refresh_options_labels()
		return true
	elif focused == btn_opt_music:
		AudioManager.set_volume_setting("music", AudioManager.get_volume_setting("music") + step)
		_refresh_options_labels()
		return true
	elif focused == btn_opt_sfx:
		AudioManager.set_volume_setting("sfx", AudioManager.get_volume_setting("sfx") + step)
		AudioManager.play_sfx("hit", -6.0, 0.04)
		_refresh_options_labels()
		return true
	elif focused == btn_opt_fullscreen:
		_toggle_fullscreen()
		return true
	return false


func _toggle_fullscreen() -> void:
	AudioManager.set_fullscreen(not AudioManager.is_fullscreen())
	_refresh_options_labels()


func _close_options() -> void:
	if options_return_to_pause:
		show_pause()
	else:
		var cb: Callable = options_close_callback
		options_close_callback = Callable()
		close_menus()
		if cb.is_valid():
			cb.call()


func show_game_over() -> void:
	current_state = MenuState.GAME_OVER
	get_tree().paused = true
	visible = true
	if RunManager.has_method("record_run_end"):
		RunManager.record_run_end(false)
	title_lbl.text = "FIM DE PLANTÃO"
	subtitle_lbl.text = "A INFECÇÃO VENCEU DESTA VEZ"
	hint_lbl.text = "[A] CONFIRMAR  •  [X] REINICIAR"
	_clear_buttons()
	var b1: Button = _add_menu_button("TENTAR NOVAMENTE", _restart_run)
	var b2: Button = _add_menu_button("MENU PRINCIPAL", _go_to_title)
	_wire_focus_loop([b1, b2])


func show_victory() -> void:
	current_state = MenuState.VICTORY
	get_tree().paused = true
	visible = true
	if RunManager.has_method("record_run_end"):
		RunManager.record_run_end(true)
	var caps: int = int(RunManager.get("capsules")) if RunManager.get("capsules") != null else 0
	title_lbl.text = "ALTA MÉDICA!"
	subtitle_lbl.text = "FIM DA DEMO (ZONA 1 CURADA)\nCÁPSULAS COLETADAS: %d  •  OBRIGADO POR JOGAR!" % caps
	hint_lbl.text = "[A] CONFIRMAR  •  [X] NOVA RUN"
	_clear_buttons()
	var b1: Button = _add_menu_button("JOGAR NOVAMENTE", _restart_run)
	var b2: Button = _add_menu_button("MENU / CONSULTÓRIO", _go_to_title)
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
	AudioManager.stop_music()
	get_tree().change_scene_to_file(TITLE_SCENE_PATH)
