extends Node

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const SETTINGS_PATH := "user://pulmon_settings.json"
const SFX_POOL_SIZE: int = 8

var music_player: AudioStreamPlayer
var sfx_pool: Array[AudioStreamPlayer] = []
var sfx_index: int = 0
var current_music_name: String = ""
var stream_cache: Dictionary = {}

var settings: Dictionary = {
	"master": 1.0,
	"music": 0.8,
	"sfx": 1.0,
	"fullscreen": false
}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_audio_buses()
	
	music_player = AudioStreamPlayer.new()
	music_player.bus = _get_valid_bus("Music")
	add_child(music_player)
	
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = _get_valid_bus("SFX")
		add_child(p)
		sfx_pool.append(p)
	
	load_settings()
	apply_all_settings()


func _ensure_audio_buses() -> void:
	for bus_name: String in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx: int = AudioServer.bus_count
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _get_valid_bus(bus_name: String) -> String:
	return bus_name if AudioServer.get_bus_index(bus_name) != -1 else "Master"


func _load_audio(base_dir: String, file_name: String) -> AudioStream:
	var cache_key: String = base_dir + file_name
	if stream_cache.has(cache_key):
		return stream_cache[cache_key]
	
	for ext: String in [".wav", ".ogg", ".mp3"]:
		var full_path: String = base_dir + file_name + ext
		if ResourceLoader.exists(full_path):
			var stream: AudioStream = load(full_path)
			stream_cache[cache_key] = stream
			return stream
	return null


func play_sfx(sfx_name: String, volume_db: float = 0.0, pitch_variance: float = 0.08) -> void:
	var stream := _load_audio(SFX_DIR, sfx_name)
	if not stream:
		return
	
	var player := sfx_pool[sfx_index]
	sfx_index = (sfx_index + 1) % sfx_pool.size()
	
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = randf_range(1.0 - pitch_variance, 1.0 + pitch_variance)
	player.play()


func play_music(track_name: String, volume_db: float = -6.0) -> void:
	if current_music_name == track_name and music_player.playing:
		return
	var stream := _load_audio(MUSIC_DIR, track_name)
	if not stream:
		return
	
	current_music_name = track_name
	music_player.stream = stream
	music_player.volume_db = volume_db
	music_player.play()


func stop_music() -> void:
	current_music_name = ""
	music_player.stop()


func set_bus_volume(bus_name: String, linear_value: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = 0
	var clamped: float = clampf(linear_value, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))


# ==========================================================
# CONFIGURAÇÕES PERSISTENTES (ÁUDIO + TELA CHEIA)
# ==========================================================
func get_volume_setting(key: String) -> float:
	return clampf(float(settings.get(key, 1.0)), 0.0, 1.0)


func set_volume_setting(key: String, linear_value: float) -> void:
	var clamped: float = snappedf(clampf(linear_value, 0.0, 1.0), 0.1)
	settings[key] = clamped
	match key:
		"master":
			set_bus_volume("Master", clamped)
		"music":
			set_bus_volume("Music", clamped)
		"sfx":
			set_bus_volume("SFX", clamped)
	save_settings()


func is_fullscreen() -> bool:
	return bool(settings.get("fullscreen", false))


func set_fullscreen(enabled: bool) -> void:
	settings["fullscreen"] = enabled
	var target_mode: int = DisplayServer.WINDOW_MODE_FULLSCREEN if enabled else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(target_mode)
	save_settings()


func apply_all_settings() -> void:
	set_bus_volume("Master", get_volume_setting("master"))
	set_bus_volume("Music", get_volume_setting("music"))
	set_bus_volume("SFX", get_volume_setting("sfx"))
	var target_mode: int = DisplayServer.WINDOW_MODE_FULLSCREEN if is_fullscreen() else DisplayServer.WINDOW_MODE_WINDOWED
	DisplayServer.window_set_mode(target_mode)


func save_settings() -> void:
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(settings, "\t"))
		file.close()


func load_settings() -> void:
	if not FileAccess.file_exists(SETTINGS_PATH):
		return
	var file := FileAccess.open(SETTINGS_PATH, FileAccess.READ)
	if not file:
		return
	var parsed = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		for key in parsed.keys():
			if settings.has(key):
				settings[key] = parsed[key]
