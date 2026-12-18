extends Node

const MANIFEST := "res://assets/audio/audio_manifest.json"
const FADE_SECONDS := 0.4
const MUSIC_GAIN := 0.32
const VOICES := 8
const RETRIGGER_MS := 40

var _effects := {}
var _voices: Array[AudioStreamPlayer] = []
var _last_played := {}
var _tracks := {}
var _music: Array[AudioStreamPlayer] = []
var _current: AudioStreamPlayer
var _scope: Node


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_volumes()
	for i in 2:
		_music.append(_player("Music"))
	for i in VOICES:
		_voices.append(_player("SFX"))
	configure()


func _player(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


func configure(manifest := {}, scope: Node = null) -> void:
	stop_all()
	if is_instance_valid(_scope) and _scope.tree_exiting.is_connected(stop_all):
		_scope.tree_exiting.disconnect(stop_all)
	_scope = scope
	if scope != null:
		scope.tree_exiting.connect(stop_all, CONNECT_ONE_SHOT)
	if manifest.is_empty():
		manifest = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	_tracks.clear()
	for row in manifest.get("bgm", []):
		_tracks[row.id] = "res://" + row.path
	_effects.clear()
	for row in manifest.get("sfx", []):
		var key: String = row.id
		if row.has("note"):
			key += ":" + row.note
		_effects[key] = row


func play_sfx(id: String) -> bool:
	var now := Time.get_ticks_msec()
	if not _effects.has(id) or now - _last_played.get(id, -RETRIGGER_MS) < RETRIGGER_MS:
		return false
	var row: Dictionary = _effects[id]
	var priority := int(row.get("priority", 0))
	var voice: AudioStreamPlayer
	var lowest := priority
	for player in _voices:
		if not player.playing:
			voice = player
			break
		if player.get_meta("priority") < lowest:
			lowest = player.get_meta("priority")
			voice = player
	if not voice:
		return false
	voice.stream = load("res://" + row.path)
	voice.set_meta("priority", priority)
	voice.volume_db = linear_to_db(0.24 if priority > 0 else 0.09)
	voice.play()
	_last_played[id] = now
	return true


func play_music(id: String) -> bool:
	if not _tracks.has(id):
		return false
	if _current and _current.playing and _current.get_meta("id") == id:
		return true
	var next := _music[1] if _current == _music[0] else _music[0]
	if not next.playing or next.get_meta("id") != id:
		next.stream = load(_tracks[id])
		next.set_meta("id", id)
		next.volume_db = -80.0
		next.play()
	_current = next
	set_process(true)
	return true


func _process(delta: float) -> void:
	var fading := false
	for player in _music:
		if not player.playing:
			continue
		var target := MUSIC_GAIN if player == _current else 0.0
		var gain := move_toward(db_to_linear(player.volume_db), target, MUSIC_GAIN * delta / FADE_SECONDS)
		if gain == 0.0:
			_release(player)
		else:
			player.volume_db = linear_to_db(gain)
		fading = fading or gain != target
	set_process(fading)


func _release(player: AudioStreamPlayer) -> void:
	player.stop()
	player.stream = null


func stop_all() -> void:
	set_process(false)
	_current = null
	_last_played.clear()
	for voice in _voices:
		_release(voice)
	for player in _music:
		_release(player)


func _exit_tree() -> void:
	stop_all()


func load_volumes(path := "user://touch_settings.cfg") -> void:
	var config := ConfigFile.new()
	config.load(path)
	for bus in ["Music", "SFX"]:
		var value: Variant = config.get_value("controls", bus.to_lower() + "_volume", 0.8)
		if not (value is int or value is float) or not is_finite(value):
			value = 0.8
		apply_volume(bus, clampf(value, 0.0, 1.0))


func apply_volume(bus: String, value: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	AudioServer.set_bus_mute(index, value == 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(value, 0.0001)))
