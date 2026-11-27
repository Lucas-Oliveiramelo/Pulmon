extends Node

const SFX_DIR := "res://assets/audio/sfx/"
const MUSIC_DIR := "res://assets/audio/music/"
const SFX_POOL_SIZE: int = 8

var music_player: AudioStreamPlayer
var sfx_pool: Array[AudioStreamPlayer] = []
var sfx_index: int = 0
var current_music_name: String = ""
var stream_cache: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	
	music_player = AudioStreamPlayer.new()
	music_player.bus = _get_valid_bus("Music")
	add_child(music_player)
	
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = _get_valid_bus("SFX")
		add_child(p)
		sfx_pool.append(p)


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
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		idx = 0
	var clamped := clampf(linear_value, 0.0, 1.0)
	AudioServer.set_bus_mute(idx, clamped <= 0.001)
	if clamped > 0.001:
		AudioServer.set_bus_volume_db(idx, linear_to_db(clamped))
