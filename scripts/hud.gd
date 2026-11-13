extends CanvasLayer

var bars_container: VBoxContainer
var hp_bar: ProgressBar
var breath_bar: ProgressBar
var special_bar: ProgressBar
var breath_fill_style: StyleBoxFlat


func _ready() -> void:
	bars_container = get_node_or_null("BarsContainer")
	if bars_container:
		hp_bar = bars_container.get_node_or_null("HPBar")
		breath_bar = bars_container.get_node_or_null("BreathBar")
		special_bar = bars_container.get_node_or_null("SpecialBar")
	
	_setup_layout_and_sizes()
	_setup_vintage_styles()
	
	var player: Node = get_tree().get_first_node_in_group("player")
	if not player and get_parent():
		player = get_parent().get_node_or_null("Player")
	
	if player:
		player.hp_changed.connect(_on_hp_changed)
		player.breath_changed.connect(_on_breath_changed)
		player.special_changed.connect(_on_special_changed)
		
		_on_hp_changed(player.hp, player.max_hp)
		_on_breath_changed(player.breath, player.get_effective_max_breath(), player.is_exhausted)
		_on_special_changed(player.special, player.max_special)


func _setup_layout_and_sizes() -> void:
	if not bars_container:
		return
	bars_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	bars_container.scale = Vector2.ONE
	bars_container.position = Vector2(8, 8)
	bars_container.size = Vector2(84, 26)
	bars_container.add_theme_constant_override("separation", 3)
	
	for bar in [hp_bar, breath_bar, special_bar]:
		if bar:
			bar.show_percentage = false
			bar.scale = Vector2.ONE
			bar.custom_minimum_size = Vector2(80, 6)
			bar.size = Vector2(80, 6)


func _setup_vintage_styles() -> void:
	if hp_bar:
		_apply_bar_style(hp_bar, Color("#8c2d2d"))
	if breath_bar:
		breath_fill_style = _apply_bar_style(breath_bar, Color("#d9c29c"))
	if special_bar:
		_apply_bar_style(special_bar, Color("#c99e32"))


func _apply_bar_style(bar: ProgressBar, fill_color: Color) -> StyleBoxFlat:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("#1f1a17")
	bg.border_width_left = 1
	bg.border_width_top = 1
	bg.border_width_right = 1
	bg.border_width_bottom = 1
	bg.border_color = Color("#5c4e43")
	
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_color
	fill.border_width_left = 1
	fill.border_width_top = 1
	fill.border_width_right = 1
	fill.border_width_bottom = 1
	fill.border_color = Color("#1f1a17")
	
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fill)
	return fill


func _on_hp_changed(current: float, maximum: float) -> void:
	if hp_bar:
		hp_bar.max_value = maximum
		hp_bar.value = current


func _on_breath_changed(current: float, maximum: float, is_exhausted: bool) -> void:
	if breath_bar:
		breath_bar.max_value = maximum
		breath_bar.value = current
	if breath_fill_style:
		breath_fill_style.bg_color = Color("#59413e") if is_exhausted else Color("#d9c29c")


func _on_special_changed(current: float, maximum: float) -> void:
	if special_bar:
		special_bar.max_value = maximum
		special_bar.value = current
