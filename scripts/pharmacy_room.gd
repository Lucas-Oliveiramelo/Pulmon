extends Node2D

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const HUD_SCENE := preload("res://scenes/ui/hud.tscn")
const DOOR_SCENE := preload("res://scenes/rooms/room_door.tscn")

var player: CharacterBody2D
var shop_panel: PanelContainer
var prompt_panel: PanelContainer
var capsules_label: Label
var feedback_label: Label

var player_in_range: bool = false
var shop_open: bool = false


func _ready() -> void:
	_build_pharmacy_environment()
	_spawn_pharmacist_npc()
	_spawn_exit_door()
	_spawn_player_and_hud()
	_create_shop_ui()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		var is_interact_key: bool = event.keycode in [KEY_E, KEY_W, KEY_UP, KEY_ENTER]
		var is_cancel_key: bool = event.keycode == KEY_ESCAPE
		
		if not shop_open and player_in_range and is_interact_key:
			_set_shop_open(true)
		elif shop_open and is_cancel_key:
			_set_shop_open(false)


func _build_pharmacy_environment() -> void:
	var bg := ColorRect.new()
	bg.color = Color("#2b231d")
	bg.size = Vector2(480, 270)
	bg.z_index = -10
	add_child(bg)
	
	# Prateleiras decorativas de frascos ao fundo
	for i in range(3):
		var shelf := ColorRect.new()
		shelf.color = Color("#3d2f26")
		shelf.position = Vector2(165, 135 + i * 24)
		shelf.size = Vector2(150, 5)
		add_child(shelf)
	
	# Chão, teto e paredes
	_create_wall(Vector2(240, 260), Vector2(480, 20), Color("#4a3f37"))
	_create_wall(Vector2(240, 6), Vector2(480, 12), Color("#382f29"))
	_create_wall(Vector2(4, 135), Vector2(8, 270), Color("#382f29"))
	_create_wall(Vector2(476, 135), Vector2(8, 270), Color("#382f29"))
	
	# Título da sala no topo
	var header := Label.new()
	header.text = "FARMACIA HOSPITALAR - ZONA SEGURA"
	header.add_theme_font_size_override("font_size", 16)
	header.add_theme_color_override("font_color", Color("#d9c29c"))
	header.scale = Vector2(0.5, 0.5)
	header.position = Vector2(145, 10)
	add_child(header)


func _spawn_pharmacist_npc() -> void:
	# Corpo do NPC Boticário (atrás do balcão)
	var npc_body := ColorRect.new()
	npc_body.color = Color("#d9c29c") # Jaleco creme de boticário
	npc_body.position = Vector2(231, 192)
	npc_body.size = Vector2(18, 30)
	add_child(npc_body)
	
	# Chapéu/Óculos de época do Boticário
	var npc_hat := ColorRect.new()
	npc_hat.color = Color("#5bc0be")
	npc_hat.position = Vector2(229, 186)
	npc_hat.size = Vector2(22, 6)
	add_child(npc_hat)
	
	# Balcão de madeira na frente do NPC
	var counter := ColorRect.new()
	counter.color = Color("#6f4e37")
	counter.position = Vector2(185, 218)
	counter.size = Vector2(110, 32)
	add_child(counter)
	
	# Área de Interação ao redor do balcão
	var interact_area := Area2D.new()
	interact_area.position = Vector2(240, 230)
	interact_area.set_collision_layer_value(1, false)
	interact_area.set_collision_mask_value(1, true)
	
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(130, 50)
	shape.shape = rect
	interact_area.add_child(shape)
	
	interact_area.body_entered.connect(_on_npc_area_entered)
	interact_area.body_exited.connect(_on_npc_area_exited)
	add_child(interact_area)
	
	# Plaquinha de interação "[E] / [W] FALAR COM BOTICARIO"
	prompt_panel = PanelContainer.new()
	prompt_panel.z_index = 15
	prompt_panel.scale = Vector2(0.5, 0.5)
	prompt_panel.position = Vector2(172, 162)
	prompt_panel.visible = false
	
	var p_style := StyleBoxFlat.new()
	p_style.bg_color = Color("#1f1a17ee")
	p_style.border_width_left = 2
	p_style.border_width_top = 2
	p_style.border_width_right = 2
	p_style.border_width_bottom = 2
	p_style.border_color = Color("#d9c29c")
	p_style.content_margin_left = 8
	p_style.content_margin_right = 8
	p_style.content_margin_top = 4
	p_style.content_margin_bottom = 4
	prompt_panel.add_theme_stylebox_override("panel", p_style)
	
	var prompt_lbl := Label.new()
	prompt_lbl.text = "[E] ou [W] FALAR COM BOTICARIO"
	prompt_lbl.add_theme_font_size_override("font_size", 16)
	prompt_lbl.add_theme_color_override("font_color", Color("#fff3b0"))
	prompt_panel.add_child(prompt_lbl)
	add_child(prompt_panel)


func _on_npc_area_entered(body: Node) -> void:
	if body.is_in_group("player"):
		player_in_range = true
		if prompt_panel and not shop_open:
			prompt_panel.visible = true


func _on_npc_area_exited(body: Node) -> void:
	if body.is_in_group("player"):
		player_in_range = false
		if prompt_panel:
			prompt_panel.visible = false
		if shop_open:
			_set_shop_open(false)


func _spawn_exit_door() -> void:
	var exit_door: Area2D = DOOR_SCENE.instantiate()
	if exit_door.get_script() == null:
		exit_door.set_script(load("res://scripts/room_door.gd"))
	exit_door.position = Vector2(448, 250)
	add_child(exit_door)
	exit_door.setup_door(-1, "left", "NOVA RUN >")
	exit_door.body_entered.connect(_on_exit_door_entered)


func _on_exit_door_entered(body: Node) -> void:
	if body.is_in_group("player") and not shop_open:
		_start_next_run()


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
	player.name = "Player"
	player.position = Vector2(64, 240)
	add_child(player)
	
	player.refresh_stats_from_run_manager(false)
	if RunManager.player_current_hp > 0.0:
		player.hp = RunManager.player_current_hp
		player.breath = RunManager.player_current_breath
		player.special = RunManager.player_current_special
		player.hp_changed.emit(player.hp, player.max_hp)
		player.breath_changed.emit(player.breath, player.get_effective_max_breath(), player.is_exhausted)
		player.special_changed.emit(player.special, player.max_special)
	
	var hud := HUD_SCENE.instantiate()
	hud.name = "HUD"
	add_child(hud)


func _create_shop_ui() -> void:
	var ui := CanvasLayer.new()
	add_child(ui)
	
	shop_panel = PanelContainer.new()
	shop_panel.position = Vector2(110, 28)
	shop_panel.size = Vector2(260, 170)
	shop_panel.visible = false # Começa fechado até o jogador interagir com o NPC!
	
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#1f1a17f5")
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.border_color = Color("#d9c29c")
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	shop_panel.add_theme_stylebox_override("panel", style)
	ui.add_child(shop_panel)
	
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 5)
	shop_panel.add_child(vbox)
	
	vbox.add_child(_make_label("BOTICARIO HOSPITALAR (1930)", Color("#fff3b0")))
	
	capsules_label = _make_label("CAPSULAS DISPONIVEIS: " + str(RunManager.capsules), Color("#5bc0be"))
	vbox.add_child(capsules_label)
	
	vbox.add_child(_make_shop_button("1. Xarope Restaurador (+50 HP) [15 Caps]", 15, _buy_heal))
	vbox.add_child(_make_shop_button("2. Tomo de Anatomia (+10 HP Max) [20 Caps]", 20, _buy_tome_hp))
	vbox.add_child(_make_shop_button("3. Tomo de Fisiologia (+10 Folego) [20 Caps]", 20, _buy_tome_breath))
	vbox.add_child(_make_shop_button("4. Tomo de Farmacologia (+10 Esp) [20 Caps]", 20, _buy_tome_special))
	vbox.add_child(_make_shop_button("Fechar Balcao [ESC]", 0, _close_shop_button))
	
	feedback_label = _make_label("Bom trabalho no pulmao, Doutor! O que deseja?", Color("#d9c29c"))
	vbox.add_child(feedback_label)


func _set_shop_open(open: bool) -> void:
	shop_open = open
	if shop_panel:
		shop_panel.visible = open
	if prompt_panel:
		prompt_panel.visible = player_in_range and not open
	
	# Pausa a física do Player enquanto o menu está aberto para ele não andar nem atacar sem querer
	if player:
		player.velocity = Vector2.ZERO
		player.set_physics_process(not open)


func _close_shop_button() -> void:
	_set_shop_open(false)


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
			feedback_label.text = "Capsulas insuficientes, Doutor!"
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


func _buy_tome_special() -> void:
	RunManager.apply_tome("farmacologia")
	feedback_label.text = "Tomo de Farmacologia adquirido (+10 Especial)!"


func _start_next_run() -> void:
	RunManager.start_new_run()
	get_tree().change_scene_to_file("res://scenes/rooms/procedural_room.tscn")
