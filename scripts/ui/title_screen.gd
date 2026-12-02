extends Control

const FILM_SHADER_PATH := "res://assets/shaders/vintage_film.gdshader"
const FIRST_ROOM_PATHS := [
	"res://scenes/rooms/procedural_room.tscn",
	"res://scenes/rooms/main_room.tscn"
]

const MAX_UPGRADE_LEVEL: int = 5
const UPGRADE_DEFS := [
	{"key": "vitality_lv", "name": "VITALIDADE", "desc": "+10 HP", "base_cost": 20, "step": 15},
	{"key": "lungs_lv", "name": "PULMÕES", "desc": "+10 FÔLEGO", "base_cost": 20, "step": 15},
	{"key": "scalpel_lv", "name": "BISTURI", "desc": "+8% DANO", "base_cost": 25, "step": 20}
]

var anim_time: float = 0.0
var title_label: Label

# Botões do Menu Principal
var btn_play: Button
var btn_clinic: Button
var btn_quit: Button
var btn_options: Button



# Modal do Consultório
var clinic_overlay: Control
var clinic_stats_lbl: Label
var clinic_bank_lbl: Label
var clinic_feedback_lbl: Label
var clinic_upgrade_buttons: Array[Button] = []
var btn_clinic_back: Button
var is_clinic_open: bool = false


func _ready() -> void:
	get_tree().paused = false
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_title_ui()
	_build_clinic_modal()
	_add_vintage_film_overlay()


func _input(event: InputEvent) -> void:
	var vp := get_viewport()
	if GameMenus.is_menu_open():
		return
	if not vp:
		
		return
	
	# Confirmação universal com botão A do controle
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A:
		var focused := vp.gui_get_focus_owner()
		if not (focused is Button):
			var fallback := clinic_upgrade_buttons[0] if (is_clinic_open and not clinic_upgrade_buttons.is_empty()) else btn_play
			if fallback:
				fallback.grab_focus()
				focused = fallback
		if focused is Button:
			vp.set_input_as_handled()
			focused.pressed.emit()
		return
	
	# Fechar Consultório com botão B do controle ou ESC
	if is_clinic_open:
		var pressed_b: bool = event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_B
		if pressed_b or event.is_action_pressed("ui_cancel"):
			vp.set_input_as_handled()
			_close_clinic()


func _unhandled_input(event: InputEvent) -> void:
	if GameMenus.is_menu_open():
		return
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		var vp := get_viewport()
		if vp and vp.gui_get_focus_owner() == null:
			var fallback := clinic_upgrade_buttons[0] if (is_clinic_open and not clinic_upgrade_buttons.is_empty()) else btn_play
			if fallback:
				fallback.grab_focus()
				vp.set_input_as_handled()


func _process(delta: float) -> void:
	anim_time += delta
	if title_label and not is_clinic_open:
		title_label.position.y = 36.0 + sin(anim_time * 2.2) * 2.5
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


func _make_vintage_button(text: String, min_sz: Vector2 = Vector2(156, 24), font_sz: int = 10) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = min_sz
	btn.add_theme_font_size_override("font_size", font_sz)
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


func _wire_focus_loop(btns: Array[Button]) -> void:
	var count := btns.size()
	if count == 0:
		return
	for i in range(count):
		var prev_btn := btns[(i - 1 + count) % count]
		var next_btn := btns[(i + 1) % count]
		btns[i].focus_neighbor_top = prev_btn.get_path()
		btns[i].focus_neighbor_bottom = next_btn.get_path()


func _build_title_ui() -> void:
	title_label = Label.new()
	title_label.text = "PULMON"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title_label.offset_top = 36.0
	title_label.add_theme_font_size_override("font_size", 34)
	title_label.add_theme_color_override("font_color", Color("#eadbc0"))
	title_label.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	title_label.add_theme_constant_override("outline_size", 6)
	add_child(title_label)
	
	var demo_badge := Label.new()
	demo_badge.text = "VERSÃO DEMO  •  ZONA 1"
	demo_badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	demo_badge.set_anchors_preset(Control.PRESET_TOP_WIDE)
	demo_badge.offset_top = 92.0
	demo_badge.add_theme_font_size_override("font_size", 7)
	demo_badge.add_theme_color_override("font_color", Color("#e0b853"))
	add_child(demo_badge)
	
	var subtitle := Label.new()
	subtitle.text = "— PLANTÃO NOS BRÔNQUIOS —"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.set_anchors_preset(Control.PRESET_TOP_WIDE)
	subtitle.offset_top = 80.0
	subtitle.add_theme_font_size_override("font_size", 9)
	subtitle.add_theme_color_override("font_color", Color("#b89f78"))
	add_child(subtitle)
	
	var vbox := VBoxContainer.new()
	vbox.set_anchors_preset(Control.PRESET_CENTER)
	vbox.offset_left = -78.0
	vbox.offset_right = 78.0
	vbox.offset_top = 4.0
	vbox.offset_bottom = 110.0
	vbox.add_theme_constant_override("separation", 5)
	add_child(vbox)
	
	btn_play = _make_vintage_button("INICIAR PLANTÃO", Vector2(156, 22), 10)
	btn_play.pressed.connect(_on_start_pressed)
	vbox.add_child(btn_play)
	
	btn_clinic = _make_vintage_button("CONSULTÓRIO", Vector2(156, 22), 10)
	btn_clinic.pressed.connect(_open_clinic)
	vbox.add_child(btn_clinic)
	
	btn_options = _make_vintage_button("OPÇÕES", Vector2(156, 22), 10)
	btn_options.pressed.connect(func() -> void:
		GameMenus.show_options(false, func() -> void:
			if is_instance_valid(btn_options):
				btn_options.grab_focus()
		)
	)
	vbox.add_child(btn_options)
	
	btn_quit = _make_vintage_button("SAIR", Vector2(156, 22), 10)
	btn_quit.pressed.connect(func() -> void: get_tree().quit())
	vbox.add_child(btn_quit)
	
	_wire_focus_loop([btn_play, btn_clinic, btn_options, btn_quit])
	
	var hint := Label.new()
	hint.text = "[A] CONFIRMAR"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hint.offset_top = -30.0
	hint.offset_bottom = -16.0
	hint.add_theme_font_size_override("font_size", 7)
	hint.add_theme_color_override("font_color", Color("#9c8564"))
	add_child(hint)
	
	btn_play.grab_focus()


# ==========================================================
# MODAL DO CONSULTÓRIO (UPGRADES PERMANENTES)
# ==========================================================
func _build_clinic_modal() -> void:
	clinic_overlay = Control.new()
	clinic_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	clinic_overlay.visible = false
	add_child(clinic_overlay)
	
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.06, 0.04, 0.03, 0.86)
	clinic_overlay.add_child(dim)
	
	var card := PanelContainer.new()
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -175.0
	card.offset_right = 175.0
	card.offset_top = -108.0
	card.offset_bottom = 108.0
	
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#241b16")
	sb.border_color = Color("#d9c29c")
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(4)
	card.add_theme_stylebox_override("panel", sb)
	clinic_overlay.add_child(card)
	
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 14)
	margin.add_theme_constant_override("margin_right", 14)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	card.add_child(margin)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	margin.add_child(vbox)
	
	var header := Label.new()
	header.text = "CONSULTÓRIO MÉDICO"
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	header.add_theme_font_size_override("font_size", 14)
	header.add_theme_color_override("font_color", Color("#eadbc0"))
	header.add_theme_color_override("font_outline_color", Color("#0f0b09"))
	header.add_theme_constant_override("outline_size", 3)
	vbox.add_child(header)
	
	clinic_stats_lbl = Label.new()
	clinic_stats_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clinic_stats_lbl.add_theme_font_size_override("font_size", 7)
	clinic_stats_lbl.add_theme_color_override("font_color", Color("#b89f78"))
	vbox.add_child(clinic_stats_lbl)
	
	clinic_bank_lbl = Label.new()
	clinic_bank_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clinic_bank_lbl.add_theme_font_size_override("font_size", 10)
	clinic_bank_lbl.add_theme_color_override("font_color", Color("#e0b853"))
	vbox.add_child(clinic_bank_lbl)
	
	clinic_upgrade_buttons.clear()
	for def in UPGRADE_DEFS:
		var up_btn := _make_vintage_button("", Vector2(310, 24), 8)
		var key: String = def["key"]
		up_btn.pressed.connect(func() -> void: _on_buy_upgrade(key))
		vbox.add_child(up_btn)
		clinic_upgrade_buttons.append(up_btn)
	
	clinic_feedback_lbl = Label.new()
	clinic_feedback_lbl.text = ""
	clinic_feedback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	clinic_feedback_lbl.add_theme_font_size_override("font_size", 7)
	clinic_feedback_lbl.add_theme_color_override("font_color", Color("#d9c29c"))
	vbox.add_child(clinic_feedback_lbl)
	
	btn_clinic_back = _make_vintage_button("VOLTAR", Vector2(140, 22), 9)
	btn_clinic_back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	btn_clinic_back.pressed.connect(_close_clinic)
	vbox.add_child(btn_clinic_back)
	
	var hint := Label.new()
	hint.text = "[A] COMPRAR   •   [B / ESC] VOLTAR"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 7)
	hint.add_theme_color_override("font_color", Color("#9c8564"))
	vbox.add_child(hint)
	
	var all_clinic_btns: Array[Button] = []
	all_clinic_btns.append_array(clinic_upgrade_buttons)
	all_clinic_btns.append(btn_clinic_back)
	_wire_focus_loop(all_clinic_btns)


func _get_upgrade_cost(def: Dictionary, current_lv: int) -> int:
	return int(def["base_cost"]) + current_lv * int(def["step"])


func _refresh_clinic_ui() -> void:
	var meta: Dictionary = RunManager.meta_data
	var runs: int = int(meta.get("total_runs", 0))
	var wins: int = int(meta.get("victories", 0))
	var best_z: int = int(meta.get("best_zone", 1))
	var banked: int = int(meta.get("banked_capsules", 0))
	var upgrades: Dictionary = meta.get("upgrades", {})
	
	clinic_stats_lbl.text = "PLANTÕES: %d   •   VITÓRIAS: %d   •   MELHOR ZONA: %d" % [runs, wins, best_z]
	clinic_bank_lbl.text = "CÁPSULAS NO BANCO: %d" % banked
	
	for i in range(UPGRADE_DEFS.size()):
		var def: Dictionary = UPGRADE_DEFS[i]
		var lv: int = int(upgrades.get(def["key"], 0))
		var btn := clinic_upgrade_buttons[i]
		if lv >= MAX_UPGRADE_LEVEL:
			btn.text = "%s (%s)  [Nv %d/%d]  —  MÁXIMO" % [def["name"], def["desc"], lv, MAX_UPGRADE_LEVEL]
		else:
			var cost := _get_upgrade_cost(def, lv)
			btn.text = "%s (%s)  [Nv %d/%d]  —  %d CÁPS." % [def["name"], def["desc"], lv, MAX_UPGRADE_LEVEL, cost]


func _open_clinic() -> void:
	is_clinic_open = true
	clinic_feedback_lbl.text = ""
	_refresh_clinic_ui()
	clinic_overlay.visible = true
	if not clinic_upgrade_buttons.is_empty():
		clinic_upgrade_buttons[0].grab_focus()


func _close_clinic() -> void:
	is_clinic_open = false
	clinic_overlay.visible = false
	if btn_clinic:
		btn_clinic.grab_focus()


func _on_buy_upgrade(upgrade_key: String) -> void:
	var def: Dictionary = {}
	for d in UPGRADE_DEFS:
		if d["key"] == upgrade_key:
			def = d
			break
	if def.is_empty():
		return
	
	var current_lv: int = int(RunManager.meta_data["upgrades"].get(upgrade_key, 0))
	if current_lv >= MAX_UPGRADE_LEVEL:
		clinic_feedback_lbl.text = "NÍVEL MÁXIMO ALCANÇADO!"
		clinic_feedback_lbl.add_theme_color_override("font_color", Color("#b89f78"))
		return
	
	var cost := _get_upgrade_cost(def, current_lv)
	if RunManager.buy_meta_upgrade(upgrade_key, cost):
		clinic_feedback_lbl.text = "%s APRIMORADO PARA NV %d!" % [def["name"], current_lv + 1]
		clinic_feedback_lbl.add_theme_color_override("font_color", Color("#9ec482"))
		_refresh_clinic_ui()
	else:
		clinic_feedback_lbl.text = "CÁPSULAS INSUFICIENTES (PRECISA DE %d)" % cost
		clinic_feedback_lbl.add_theme_color_override("font_color", Color("#d96b5b"))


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
