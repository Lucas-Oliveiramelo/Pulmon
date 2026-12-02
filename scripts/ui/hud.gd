extends CanvasLayer

const MINIMAP_SCRIPT := preload("res://scripts/ui/zone_minimap.gd")

var gauges_control: Control = null
var capsules_label: Label = null
var connected_player: Node = null

var hp_current: float = 100.0
var hp_max: float = 100.0
var hp_display: float = 100.0
var hp_trail: float = 100.0

var breath_current: float = 100.0
var breath_max: float = 100.0
var breath_display: float = 100.0
var is_exhausted_state: bool = false

var special_current: float = 0.0
var special_max: float = 100.0
var special_display: float = 0.0

var last_capsules: int = -1
var anim_time: float = 0.0
var hurt_shake: float = 0.0


func _ready() -> void:
	layer = 20
	_hide_legacy_hud_bars(self)
	_create_rubber_hose_gauges()
	_create_minimal_capsule_counter()
	_connect_signals()
	_sync_initial_values()
	
	if not get_node_or_null("ZoneMinimap"):
		var minimap := Control.new()
		minimap.name = "ZoneMinimap"
		minimap.set_script(MINIMAP_SCRIPT)
		add_child(minimap)



func _hide_legacy_hud_bars(node: Node) -> void:
	for child in node.get_children():
		if child.name in ["RetroStatusHUD", "CapsulesMinimalHUD"]:
			continue
		if child.name == "StatusCard":
			child.queue_free()
			continue
		# Oculta qualquer barra antiga aninhada na cena hud.tscn (sem afetar o contador de cura)
		if child is ProgressBar or child is TextureProgressBar:
			child.visible = false
			continue
		if child is ColorRect and child.global_position.x < 200.0:
			child.visible = false
			continue
		_hide_legacy_hud_bars(child)


func _create_rubber_hose_gauges() -> void:
	gauges_control = Control.new()
	gauges_control.name = "RetroStatusHUD"
	gauges_control.position = Vector2(8, 8)
	gauges_control.custom_minimum_size = Vector2(120, 44)
	gauges_control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	gauges_control.draw.connect(_on_draw_gauges)
	add_child(gauges_control)


func _create_minimal_capsule_counter() -> void:
	var cap_row := HBoxContainer.new()
	cap_row.name = "CapsulesMinimalHUD"
	cap_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cap_row.alignment = BoxContainer.ALIGNMENT_END
	cap_row.add_theme_constant_override("separation", 4)
	
	# Ancorado no canto superior direito, logo abaixo do contador de itens de cura
	cap_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	cap_row.offset_left = -80.0
	cap_row.offset_right = -10.0
	cap_row.offset_top = 24.0
	cap_row.offset_bottom = 38.0
	add_child(cap_row)
	
	# Ícone minimalista de cápsula 1930 desenhado em nanquim
	var pill_icon := Control.new()
	pill_icon.custom_minimum_size = Vector2(12, 12)
	pill_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill_icon.draw.connect(func() -> void:
		var ink := Color("#14110f")
		# Sombra sutil
		pill_icon.draw_rect(Rect2(2.0, 4.5, 9.0, 5.0), Color(0.05, 0.04, 0.03, 0.45))
		# Metades da cápsula
		pill_icon.draw_rect(Rect2(1.5, 3.5, 4.5, 5.0), Color("#a8342c"))
		pill_icon.draw_rect(Rect2(6.0, 3.5, 4.5, 5.0), Color("#eadbc0"))
		# Brilho cartoon e contorno nanquim
		pill_icon.draw_line(Vector2(2.5, 4.7), Vector2(9.0, 4.7), Color(1.0, 0.96, 0.88, 0.45), 1.0)
		pill_icon.draw_rect(Rect2(1.5, 3.5, 9.0, 5.0), ink, false, 1.4)
		pill_icon.draw_line(Vector2(6.0, 3.5), Vector2(6.0, 8.5), ink, 1.0)
	)
	cap_row.add_child(pill_icon)
	
	capsules_label = Label.new()
	capsules_label.text = "0"
	capsules_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	capsules_label.add_theme_font_size_override("font_size", 10)
	capsules_label.add_theme_color_override("font_color", Color("#eadbc0"))
	capsules_label.add_theme_color_override("font_outline_color", Color("#14110f"))
	capsules_label.add_theme_constant_override("outline_size", 3)
	cap_row.add_child(capsules_label)


func _process(delta: float) -> void:
	anim_time += delta
	if not connected_player or not is_instance_valid(connected_player):
		_connect_signals()
	
	# Atualiza cápsulas caso tenham mudado no RunManager
	var current_caps: int = RunManager.get("capsules") if RunManager.get("capsules") != null else 0
	if current_caps != last_capsules:
		_on_capsules_changed(current_caps)
	
	hp_display = lerpf(hp_display, hp_current, minf(1.0, delta * 14.0))
	if hp_trail > hp_display:
		hp_trail = lerpf(hp_trail, hp_display, minf(1.0, delta * 4.5))
	else:
		hp_trail = hp_display
	
	breath_display = lerpf(breath_display, breath_current, minf(1.0, delta * 16.0))
	special_display = lerpf(special_display, special_current, minf(1.0, delta * 12.0))
	
	if hurt_shake > 0.0:
		hurt_shake = maxf(0.0, hurt_shake - delta * 6.0)
	
	if gauges_control:
		gauges_control.queue_redraw()


func _on_draw_gauges() -> void:
	var c := gauges_control
	var ink := Color("#14110f")
	var cream := Color("#eadbc0")
	
	# 1. BARRA DE HP
	var hp_ratio := clampf(hp_display / maxf(hp_max, 1.0), 0.0, 1.0)
	var trail_ratio := clampf(hp_trail / maxf(hp_max, 1.0), 0.0, 1.0)
	var hp_shake := Vector2(sin(anim_time * 55.0), cos(anim_time * 48.0)) * (hurt_shake * 1.8)
	var low_hp_pulse := 1.0 + (sin(anim_time * 10.0) * 0.12 if hp_ratio <= 0.3 else 0.0)
	
	_draw_vintage_tube(c, Vector2(16, 3) + hp_shake, Vector2(78, 8), hp_ratio, Color("#a8342c"), trail_ratio, Color("#e3c598"), 4)
	
	var hp_icon_center := Vector2(7, 7) + hp_shake
	c.draw_circle(hp_icon_center + Vector2(0.8, 1.0), 6.5 * low_hp_pulse, Color(0.05, 0.04, 0.03, 0.45))
	c.draw_circle(hp_icon_center, 6.2 * low_hp_pulse, cream)
	c.draw_arc(hp_icon_center, 6.2 * low_hp_pulse, 0.0, TAU, 20, ink, 1.8, true)
	var cross_s := 2.4 * low_hp_pulse
	c.draw_rect(Rect2(hp_icon_center.x - cross_s * 0.45, hp_icon_center.y - cross_s, cross_s * 0.9, cross_s * 2.0), Color("#a8342c"))
	c.draw_rect(Rect2(hp_icon_center.x - cross_s, hp_icon_center.y - cross_s * 0.45, cross_s * 2.0, cross_s * 0.9), Color("#a8342c"))
	
	# 2. BARRA DE FÔLEGO / AR
	var br_ratio := clampf(breath_display / maxf(breath_max, 1.0), 0.0, 1.0)
	var br_wobble := Vector2(sin(anim_time * 32.0) * 1.2, 0.0) if is_exhausted_state else Vector2.ZERO
	var br_col := Color("#d48b3b") if (is_exhausted_state and sin(anim_time * 16.0) > 0.0) else Color("#c9b38c")
	
	_draw_vintage_tube(c, Vector2(16, 15) + br_wobble, Vector2(64, 6), br_ratio, br_col, 0.0, Color.TRANSPARENT, 3)
	
	var br_icon := Vector2(7, 18) + br_wobble
	c.draw_circle(br_icon + Vector2(-2.2, 0.6), 3.0, ink)
	c.draw_circle(br_icon + Vector2(2.2, 0.6), 2.8, ink)
	c.draw_circle(br_icon + Vector2(0.0, -1.2), 3.4, ink)
	c.draw_circle(br_icon + Vector2(-2.2, 0.6), 1.9, cream)
	c.draw_circle(br_icon + Vector2(2.2, 0.6), 1.7, cream)
	c.draw_circle(br_icon + Vector2(0.0, -1.2), 2.3, cream)
	
	# 3. BARRA DE ESPECIAL
	var sp_ratio := clampf(special_display / maxf(special_max, 1.0), 0.0, 1.0)
	var sp_ready := sp_ratio >= 0.99
	var sp_bounce := Vector2(0.0, -absf(sin(anim_time * 7.0)) * 1.4) if sp_ready else Vector2.ZERO
	var sp_col := Color("#e0b853") if sp_ready else Color("#467585")
	
	_draw_vintage_tube(c, Vector2(16, 25) + sp_bounce, Vector2(52, 5), sp_ratio, sp_col, 0.0, Color.TRANSPARENT, 0)
	
	var sp_center := Vector2(7, 27.5) + sp_bounce
	var r_out := 5.2 if sp_ready else 4.4
	var r_in := 1.8
	var star_pts := PackedVector2Array([
		sp_center + Vector2(0, -r_out),
		sp_center + Vector2(r_in, -r_in),
		sp_center + Vector2(r_out, 0),
		sp_center + Vector2(r_in, r_in),
		sp_center + Vector2(0, r_out),
		sp_center + Vector2(-r_in, r_in),
		sp_center + Vector2(-r_out, 0),
		sp_center + Vector2(-r_in, -r_in)
	])
	c.draw_colored_polygon(star_pts, sp_col if sp_ready else cream)
	var star_outline := star_pts.duplicate()
	star_outline.append(star_pts[0])
	c.draw_polyline(star_outline, ink, 1.4, true)


func _draw_vintage_tube(c: Control, pos: Vector2, sz: Vector2, ratio: float, fill_col: Color, trail_ratio: float, trail_col: Color, ticks: int) -> void:
	var ink := Color("#14110f")
	var radius := int(ceil(sz.y * 0.5))
	
	var shadow_sb := StyleBoxFlat.new()
	shadow_sb.bg_color = Color(0.05, 0.04, 0.03, 0.55)
	shadow_sb.set_corner_radius_all(radius)
	c.draw_style_box(shadow_sb, Rect2(pos + Vector2(1.0, 1.5), sz))
	
	var bg_sb := StyleBoxFlat.new()
	bg_sb.bg_color = Color("#1c1512")
	bg_sb.set_corner_radius_all(radius)
	c.draw_style_box(bg_sb, Rect2(pos, sz))
	
	var inner_w := sz.x - 2.0
	if trail_ratio > ratio + 0.01:
		var tw := maxf(2.0, inner_w * trail_ratio)
		var trail_sb := StyleBoxFlat.new()
		trail_sb.bg_color = trail_col
		trail_sb.set_corner_radius_all(max(1, radius - 1))
		c.draw_style_box(trail_sb, Rect2(pos + Vector2(1.0, 1.0), Vector2(tw, sz.y - 2.0)))
	
	if ratio > 0.005:
		var fw := maxf(2.0, inner_w * ratio)
		var fill_sb := StyleBoxFlat.new()
		fill_sb.bg_color = fill_col
		fill_sb.set_corner_radius_all(max(1, radius - 1))
		c.draw_style_box(fill_sb, Rect2(pos + Vector2(1.0, 1.0), Vector2(fw, sz.y - 2.0)))
		
		if fw > 6.0:
			c.draw_line(
				pos + Vector2(3.0, 2.2),
				pos + Vector2(fw - 2.0, 2.2),
				Color(1.0, 0.96, 0.88, 0.38),
				1.2,
				true
			)
	
	if ticks > 0:
		for i in range(1, ticks):
			var tx := pos.x + (sz.x * float(i) / float(ticks))
			c.draw_line(Vector2(tx, pos.y + 1.0), Vector2(tx, pos.y + sz.y * 0.45), Color(0.08, 0.06, 0.05, 0.65), 1.0)
	
	var border_sb := StyleBoxFlat.new()
	border_sb.draw_center = false
	border_sb.border_color = ink
	border_sb.set_border_width_all(2)
	border_sb.set_corner_radius_all(radius)
	c.draw_style_box(border_sb, Rect2(pos - Vector2(0.5, 0.5), sz + Vector2(1.0, 1.0)))


func _connect_signals() -> void:
	var players := get_tree().get_nodes_in_group("player")
	if players.size() > 0:
		connected_player = players[0]
		if connected_player.has_signal("hp_changed") and not connected_player.hp_changed.is_connected(_on_hp_changed):
			connected_player.hp_changed.connect(_on_hp_changed)
		if connected_player.has_signal("breath_changed") and not connected_player.breath_changed.is_connected(_on_breath_changed):
			connected_player.breath_changed.connect(_on_breath_changed)
		if connected_player.has_signal("special_changed") and not connected_player.special_changed.is_connected(_on_special_changed):
			connected_player.special_changed.connect(_on_special_changed)
	
	if RunManager.has_signal("capsules_changed") and not RunManager.capsules_changed.is_connected(_on_capsules_changed):
		RunManager.capsules_changed.connect(_on_capsules_changed)


func _sync_initial_values() -> void:
	if connected_player:
		_on_hp_changed(connected_player.hp, connected_player.max_hp)
		hp_display = hp_current
		hp_trail = hp_current
		var eff_breath: float = connected_player.get_effective_max_breath() if connected_player.has_method("get_effective_max_breath") else connected_player.max_breath
		_on_breath_changed(connected_player.breath, eff_breath, connected_player.is_exhausted)
		breath_display = breath_current
		_on_special_changed(connected_player.special, connected_player.max_special)
		special_display = special_current
	
	var caps: int = RunManager.get("capsules") if RunManager.get("capsules") != null else 0
	_on_capsules_changed(caps)


func _on_hp_changed(current: float, maximum: float) -> void:
	if current < hp_current:
		hurt_shake = 1.0
	hp_current = clampf(current, 0.0, maxf(maximum, 1.0))
	hp_max = maxf(maximum, 1.0)


func _on_breath_changed(current: float, maximum: float, exhausted: bool) -> void:
	is_exhausted_state = exhausted
	breath_current = clampf(current, 0.0, maxf(maximum, 1.0))
	breath_max = maxf(maximum, 1.0)


func _on_special_changed(current: float, maximum: float) -> void:
	special_current = clampf(current, 0.0, maxf(maximum, 1.0))
	special_max = maxf(maximum, 1.0)


func _on_capsules_changed(new_amount: int) -> void:
	last_capsules = new_amount
	if capsules_label:
		capsules_label.text = str(new_amount)
