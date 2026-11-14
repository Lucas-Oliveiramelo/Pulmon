extends Node2D

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")

var player: CharacterBody2D
var capsules_label: Label
var feedback_label: Label


func _ready() -> void:
	_build_pharmacy_environment()
	_spawn_player_and_hud()
	_create_shop_ui()


func _build_pharmacy_environment() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#2b231d")
	bg.size = Vector2(480, 270)
	bg.z_index = -10
	add_child(bg)
	
	# Chão e paredes da Farmácia
	_create_wall(Vector2(240, 260), Vector2(480, 20), Color("#4a3f37"))
	_create_wall(Vector2(240, 6), Vector2(480, 12), Color("#382f29"))
	_create_wall(Vector2(4, 135), Vector2(8, 270), Color("#382f29"))
	_create_wall(Vector2(476, 135), Vector2(8, 270), Color("#382f29"))
	
	# Balcão de madeira da Farmácia anos 1930
	var counter := ColorRect.new()
	counter.color = Color("#6f4e37")
	counter.position = Vector2(180, 215)
	counter.size = Vector2(120, 35)
	add_child(counter)


func _create_wall(pos: Vector2, sz: Vector2, col: Color) -> void:
	var b := StaticBody2D.new()
	b.position = pos
	b.set_collision_layer_value(1, false)
	b.set_collision_layer_value(2, true)
	var cs := CollisionShape2D.new()
	var rs := RectangleShape2D.new()
	rs.size = sz
	cs.shape = rs
	b.add_child(cs)
	var cr := ColorRect.new()
	cr.size = sz
	cr.position = -sz * 0.5
	cr.color = col
	b.add_child(cr)
	add_child(b)


func _spawn_player_and_hud() -> void:
	player = PLAYER_SCENE.instantiate()
	player.position = Vector2(90, 240)
	add_child(player)
	
	player.refresh_stats_from_run_manager(false)
	if RunManager.player_current_hp > 0.0:
		player.hp = RunManager.player_current_hp
		player.breath = RunManager.player_current_breath
		player.special = RunManager.player_current_special
		player.hp_changed.emit(player.hp, player.max_hp)
	
	var hud := HUD_SCENE.instantiate()
	add_child(hud)


func _create_shop_ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	
	var panel := PanelContainer.new()
	panel.position = Vector2(115, 32)
	panel.size = Vector2(250, 155)
	
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1f1a17ee")
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color("#d9c29c")
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", style)
	ui.add_child(panel)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)
	
	var title := _make_label("FARMACIA HOSPITALAR (1930)", Color("#fff3b0"))
	vbox.add_child(title)
	
	capsules_label = _make_label("CAPSULAS DISPONIVEIS: " + str(RunManager.capsules), Color("#5bc0be"))
	vbox.add_child(capsules_label)
	
	vbox.add_child(_make_shop_button("1. Xarope Restaurador (+50 HP) [15 Caps]", 15, _buy_heal))
	vbox.add_child(_make_shop_button("2. Tomo de Anatomia (+10 HP Max) [20 Caps]", 20, _buy_tome_hp))
	vbox.add_child(_make_shop_button("3. Tomo de Fisiologia (+10 Folego) [20 Caps]", 20, _buy_tome_breath))
	vbox.add_child(_make_shop_button("Encerrar Vertical Slice / Nova Run ->", 0, _start_next_run))
	
	feedback_label = _make_label("Vitoria na Zona 1! Escolha seus suprimentos.", Color("#d9c29c"))
	vbox.add_child(feedback_label)


func _make_label(txt: String, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.add_theme_font_size_override("font_size", 8)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_shop_button(txt: String, cost: int, callback: Callable) -> Button:
	var btn := Button.new()
	btn.text = txt
	btn.add_theme_font_size_override("font_size", 8)
	btn.pressed.connect(func():
		if cost == 0:
			callback.call()
		elif RunManager.capsules >= cost:
			RunManager.add_capsules(-cost)
			capsules_label.text = "CAPSULAS DISPONIVEIS: " + str(RunManager.capsules)
			callback.call()
		else:
			feedback_label.text = "Capsulas insuficientes!"
	)
	return btn


func _buy_heal() -> void:
	if player:
		player.hp = min(player.hp + 50.0, player.max_hp)
		player.hp_changed.emit(player.hp, player.max_hp)
		RunManager.player_current_hp = player.hp
		feedback_label.text = "HP recuperado em +50!"


func _buy_tome_hp() -> void:
	RunManager.apply_tome("anatomia")
	feedback_label.text = "Tomo de Anatomia adquirido (+10 HP Max)!"


func _buy_tome_breath() -> void:
	RunManager.apply_tome("fisiologia")
	feedback_label.text = "Tomo de Fisiologia adquirido (+10 Folego Max)!"


func _start_next_run() -> void:
	RunManager.start_new_run()
	get_tree().change_scene_to_file("res://scenes/rooms/procedural_room.tscn")
