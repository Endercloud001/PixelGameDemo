extends Node

const MANIFEST := "res://assets/audio/audio_manifest.json"
const SPEC := "res://data/audio_spec.json"
const FADE_SECONDS := 0.4
const MUSIC_GAIN := 0.32
const VOICES := 8
const RETRIGGER_MS := 40
const EXIT_DRAIN_TIMEOUT_MSEC := 250
const AudioEventRouterScript := preload("res://scripts/audio/audio_event_router.gd")

var _effects := {}
var _voices: Array[AudioStreamPlayer] = []
var _last_played := {}
var _tracks := {}
var _music: Array[AudioStreamPlayer] = []
var _current: AudioStreamPlayer
var _scope: Node
var _last_errors: Array[String] = []
var _custom_manifest := false
var _playback_started := false
var _router := AudioEventRouterScript.new()


func get_last_errors() -> Array[String]:
	return _last_errors.duplicate()


func is_custom_manifest() -> bool:
	return _custom_manifest


func get_current_music_id() -> String:
	if _current != null and _current.playing and _current.has_meta("id"):
		return str(_current.get_meta("id"))
	return ""


func has_sfx(key: String) -> bool:
	return _effects.has(key)


func has_music(id: String) -> bool:
	return _tracks.has(id)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_physics_priority = 10
	set_process(false)
	set_physics_process(false)
	load_volumes()
	for i in 2:
		_music.append(_player("Music"))
	for i in VOICES:
		_voices.append(_player("SFX"))
	configure()
	_router.attach(self, get_tree())


func _player(bus: String) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus
	add_child(player)
	return player


func configure(manifest := {}, scope: Node = null, spec := {}) -> bool:
	if manifest.is_empty():
		var errors: Array[String] = []
		var loaded_manifest := _load_json_dict(MANIFEST, errors)
		var loaded_spec := spec if not spec.is_empty() else _load_json_dict(SPEC, errors)
		return _apply_validated(loaded_manifest, loaded_spec, true, scope, MANIFEST, SPEC, errors)
	return _apply_validated(manifest, spec, not spec.is_empty(), scope, "audio_manifest.json", SPEC, [])


func configure_files(
	manifest_path: String = MANIFEST,
	spec_path: String = SPEC,
	scope: Node = null
) -> bool:
	var errors: Array[String] = []
	var loaded_manifest := _load_json_dict(manifest_path, errors)
	var require_spec := not spec_path.is_empty()
	var loaded_spec := _load_json_dict(spec_path, errors) if require_spec else {}
	return _apply_validated(loaded_manifest, loaded_spec, require_spec, scope, manifest_path, spec_path, errors)


func _load_json_dict(path: String, errors: Array[String]) -> Dictionary:
	if not FileAccess.file_exists(path):
		errors.append("%s: 音频配置文件不存在" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not (parsed is Dictionary):
		errors.append("%s: 音频配置必须是 JSON 对象" % path)
		return {}
	return parsed


func _apply_validated(
	manifest: Dictionary,
	spec: Dictionary,
	require_spec: bool,
	scope: Node,
	source_name: String,
	spec_name: String,
	pre_errors: Array[String]
) -> bool:
	var errors: Array[String] = pre_errors.duplicate()
	var built := {}
	if errors.is_empty():
		built = _build_registry(manifest, spec, require_spec, source_name, spec_name)
		errors = built["errors"]
	if not errors.is_empty():
		_last_errors = errors
		for message in errors:
			push_error(message)
		return false
	_commit_registry(built["tracks"], built["effects"], scope, source_name != MANIFEST)
	_last_errors.clear()
	return true


func _commit_registry(next_tracks: Dictionary, next_effects: Dictionary, scope: Node, custom: bool = false) -> void:
	stop_all()
	if is_instance_valid(_scope) and _scope.tree_exiting.is_connected(stop_all):
		_scope.tree_exiting.disconnect(stop_all)
	_scope = scope
	if scope != null:
		scope.tree_exiting.connect(stop_all, CONNECT_ONE_SHOT)
	_custom_manifest = custom
	_tracks = next_tracks
	_effects = next_effects


func _is_valid_token(value: Variant) -> bool:
	if not (value is String):
		return false
	var text: String = value
	return not text.is_empty() and text.strip_edges() == text and not text.contains(":")


func _is_int_value(value: Variant) -> bool:
	if value is int:
		return true
	if value is float:
		return is_finite(value) and value == floor(value)
	return false


func _parse_spec(spec: Dictionary, spec_name: String, errors: Array[String]) -> Dictionary:
	var expected_sfx := {}
	var expected_bgm := {}
	var sfx_entries: Variant = spec.get("sfx")
	var bgm_entries: Variant = spec.get("bgm_registry")
	if not (sfx_entries is Array) or not (bgm_entries is Array):
		errors.append("%s: 音频规格 sfx/bgm_registry 须为数组" % spec_name)
		return {"sfx": expected_sfx, "bgm": expected_bgm}

	var bgm_ids := {}
	for i in bgm_entries.size():
		var entry: Variant = bgm_entries[i]
		if not (entry is Dictionary):
			errors.append("%s: bgm_registry[%d] 须为对象" % [spec_name, i])
			continue
		var entry_id: Variant = entry.get("id")
		if not _is_valid_token(entry_id) or bgm_ids.has(entry_id):
			errors.append("%s: bgm_registry[%d] 重复或非法 id=%s" % [spec_name, i, str(entry_id)])
			continue
		bgm_ids[entry_id] = true
		if entry.get("status") == "pending":
			continue
		var track_path: Variant = entry.get("path", entry.get("output"))
		if not (track_path is String) or str(track_path).strip_edges().is_empty() or expected_bgm.has(track_path):
			errors.append("%s: bgm_registry[%d] id=%s 重复或非法 path=%s" % [spec_name, i, str(entry_id), str(track_path)])
			continue
		expected_bgm[track_path] = entry

	var sfx_ids := {}
	var spec_keys := {}
	for i in sfx_entries.size():
		var entry: Variant = sfx_entries[i]
		if not (entry is Dictionary):
			errors.append("%s: sfx[%d] 须为对象" % [spec_name, i])
			continue
		var entry_id: Variant = entry.get("id")
		if not _is_valid_token(entry_id) or sfx_ids.has(entry_id):
			errors.append("%s: sfx[%d] 重复或非法 id=%s" % [spec_name, i, str(entry_id)])
			continue
		sfx_ids[entry_id] = true
		if entry.has("priority") and not _is_int_value(entry.get("priority")):
			errors.append("%s: sfx[%d] id=%s 非法字段 priority" % [spec_name, i, str(entry_id)])
			continue
		var mode: Variant = entry.get("mode")
		if mode == "pitch_scale":
			var notes: Variant = entry.get("notes")
			var pattern: Variant = entry.get("output_pattern")
			if not (notes is Array) or notes.is_empty() or not (pattern is String) or str(pattern).is_empty():
				errors.append("%s: sfx[%d] id=%s 非法 notes/output_pattern" % [spec_name, i, str(entry_id)])
				continue
			for note_item in notes:
				if not _is_valid_token(note_item):
					errors.append("%s: sfx[%d] id=%s 非法字段 note=%s" % [spec_name, i, str(entry_id), str(note_item)])
					continue
				var note_str: String = note_item
				var out_path := str(pattern).format({"note": note_str.to_lower()})
				var pkey := "%s:%s" % [str(entry_id), note_str]
				if expected_sfx.has(out_path) or spec_keys.has(pkey):
					errors.append("%s: sfx[%d] id=%s 重复输出或播放键 %s" % [spec_name, i, str(entry_id), pkey])
					continue
				spec_keys[pkey] = true
				expected_sfx[out_path] = {"entry": entry, "note": note_str}
		elif mode in ["design", "recipe", "external_processed"]:
			var count_raw: Variant = entry.get("variations", 1)
			if not _is_int_value(count_raw) or int(count_raw) < 1:
				errors.append("%s: sfx[%d] id=%s 非法 variations" % [spec_name, i, str(entry_id)])
				continue
			var count := int(count_raw)
			for idx in count:
				var out_path: Variant = entry.get("output") if count == 1 else str(entry.get("output_pattern", "")).format({"i": idx + 1})
				if not (out_path is String) or str(out_path).is_empty():
					errors.append("%s: sfx[%d] id=%s 空输出路径" % [spec_name, i, str(entry_id)])
					continue
				var pkey := str(entry_id)
				if expected_sfx.has(out_path) or spec_keys.has(pkey):
					errors.append("%s: sfx[%d] id=%s 重复输出或播放键 %s" % [spec_name, i, str(entry_id), pkey])
					continue
				spec_keys[pkey] = true
				expected_sfx[out_path] = {"entry": entry, "note": null}
		else:
			errors.append("%s: sfx[%d] id=%s 未知 mode=%s" % [spec_name, i, str(entry_id), str(mode)])
	return {"sfx": expected_sfx, "bgm": expected_bgm}


func _collect_bgm_tracks(
	bgm_raw: Array,
	expected_bgm: Dictionary,
	has_spec: bool,
	source_name: String,
	errors: Array[String]
) -> Dictionary:
	var next_tracks := {}
	var seen_paths := {}
	for i in bgm_raw.size():
		var row: Variant = bgm_raw[i]
		if not (row is Dictionary):
			errors.append("%s: bgm[%d] 须为对象" % [source_name, i])
			continue
		var track_id: Variant = row.get("id")
		var track_path: Variant = row.get("path")
		if not _is_valid_token(track_id):
			errors.append("%s: bgm[%d] %s 非法字段 id=%s" % [source_name, i, str(track_path), str(track_id)])
			continue
		if not (track_path is String) or str(track_path).strip_edges().is_empty():
			errors.append("%s: bgm[%d] id=%s 非法字段 path" % [source_name, i, str(track_id)])
			continue
		if next_tracks.has(track_id):
			errors.append("%s: bgm[%d] %s id=%s 字段 id 重复" % [source_name, i, str(track_path), str(track_id)])
			continue
		if has_spec:
			if seen_paths.has(track_path) or not expected_bgm.has(track_path):
				errors.append("%s: %s id=%s 字段 path 未登记或重复" % [source_name, str(track_path), str(track_id)])
				continue
			seen_paths[track_path] = true
			if str(track_id) != str(expected_bgm[track_path]["id"]):
				errors.append("%s: %s id=%s 与登记 id=%s 不匹配（字段 id）" % [
					source_name, str(track_path), str(track_id), str(expected_bgm[track_path]["id"])
				])
				continue
		next_tracks[track_id] = "res://" + str(track_path)
	if has_spec:
		for path in expected_bgm:
			if not seen_paths.has(path):
				errors.append("%s: 缺少登记输出 %s id=%s 字段 path" % [
					source_name, str(path), str(expected_bgm[path]["id"])
				])
	return next_tracks


func _collect_sfx_effects(
	sfx_raw: Array,
	expected_sfx: Dictionary,
	has_spec: bool,
	source_name: String,
	errors: Array[String]
) -> Dictionary:
	var next_effects := {}
	var seen_paths := {}
	for i in sfx_raw.size():
		var row: Variant = sfx_raw[i]
		if not (row is Dictionary):
			errors.append("%s: sfx[%d] 须为对象" % [source_name, i])
			continue
		var sfx_id: Variant = row.get("id")
		var sfx_path: Variant = row.get("path")
		if not _is_valid_token(sfx_id):
			errors.append("%s: sfx[%d] %s 非法字段 id=%s" % [source_name, i, str(sfx_path), str(sfx_id)])
			continue
		if not (sfx_path is String) or str(sfx_path).strip_edges().is_empty():
			errors.append("%s: sfx[%d] id=%s 非法字段 path" % [source_name, i, str(sfx_id)])
			continue
		var has_note: bool = row.has("note")
		if has_note and not _is_valid_token(row.get("note")):
			errors.append("%s: sfx[%d] %s id=%s 非法字段 note=%s" % [
				source_name, i, str(sfx_path), str(sfx_id), str(row.get("note"))
			])
			continue
		var has_priority: bool = row.has("priority")
		if has_priority and not _is_int_value(row.get("priority")):
			errors.append("%s: sfx[%d] %s id=%s 非法字段 priority=%s" % [
				source_name, i, str(sfx_path), str(sfx_id), str(row.get("priority"))
			])
			continue
		if has_spec and not _matches_sfx_spec(
			row, sfx_id, sfx_path, has_note, has_priority, expected_sfx, seen_paths, source_name, errors
		):
			continue
		var key := str(sfx_id) if not has_note else "%s:%s" % [str(sfx_id), str(row.get("note"))]
		if next_effects.has(key):
			errors.append("%s: %s id=%s 字段 %s 重复播放键 %s" % [
				source_name, str(sfx_path), str(sfx_id), "note" if has_note else "id", key
			])
			continue
		next_effects[key] = row.duplicate(true)
	if has_spec:
		for path in expected_sfx:
			if not seen_paths.has(path):
				errors.append("%s: 缺少登记输出 %s id=%s 字段 path" % [
					source_name, str(path), str(expected_sfx[path]["entry"]["id"])
				])
	return next_effects


func _matches_sfx_spec(
	row: Dictionary,
	sfx_id: Variant,
	sfx_path: Variant,
	has_note: bool,
	has_priority: bool,
	expected_sfx: Dictionary,
	seen_paths: Dictionary,
	source_name: String,
	errors: Array[String]
) -> bool:
	if seen_paths.has(sfx_path) or not expected_sfx.has(sfx_path):
		errors.append("%s: %s id=%s 字段 path 未登记或重复" % [source_name, str(sfx_path), str(sfx_id)])
		return false
	seen_paths[sfx_path] = true
	var spec_item: Dictionary = expected_sfx[sfx_path]
	var spec_entry: Dictionary = spec_item["entry"]
	var spec_note: Variant = spec_item["note"]
	if str(sfx_id) != str(spec_entry["id"]):
		errors.append("%s: %s id=%s 与登记 id=%s 不匹配（字段 id）" % [
			source_name, str(sfx_path), str(sfx_id), str(spec_entry["id"])
		])
		return false
	if spec_note == null and has_note:
		errors.append("%s: %s id=%s 不应包含字段 note=%s" % [
			source_name, str(sfx_path), str(sfx_id), str(row.get("note"))
		])
		return false
	if spec_note != null and (not has_note or str(row.get("note")) != str(spec_note)):
		errors.append("%s: %s id=%s 字段 note=%s 与登记 note=%s 不匹配" % [
			source_name, str(sfx_path), str(sfx_id), str(row.get("note")), str(spec_note)
		])
		return false
	var spec_has_prio := spec_entry.has("priority")
	if spec_has_prio != has_priority or (spec_has_prio and int(row.get("priority")) != int(spec_entry.get("priority"))):
		errors.append("%s: %s id=%s 字段 priority=%s 与登记 priority=%s 不匹配" % [
			source_name, str(sfx_path), str(sfx_id), str(row.get("priority")), str(spec_entry.get("priority"))
		])
		return false
	return true


func _build_registry(
	manifest: Dictionary,
	spec: Dictionary,
	has_spec: bool,
	source_name: String,
	spec_name: String
) -> Dictionary:
	var errors: Array[String] = []
	var expected := _parse_spec(spec, spec_name, errors) if has_spec else {"sfx": {}, "bgm": {}}
	var bgm_raw: Variant = manifest.get("bgm", [])
	var sfx_raw: Variant = manifest.get("sfx", [])
	if not (bgm_raw is Array):
		errors.append("%s: 字段 bgm 须为数组" % source_name)
	if not (sfx_raw is Array):
		errors.append("%s: 字段 sfx 须为数组" % source_name)
	if not errors.is_empty():
		return {"errors": errors, "tracks": {}, "effects": {}}
	var next_tracks := _collect_bgm_tracks(bgm_raw, expected["bgm"], has_spec, source_name, errors)
	var next_effects := _collect_sfx_effects(sfx_raw, expected["sfx"], has_spec, source_name, errors)
	return {"errors": errors, "tracks": next_tracks, "effects": next_effects}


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
	_playback_started = true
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
		_playback_started = true
	_current = next
	set_process(true)
	return true


func play_pickup_coin(step: int = -1) -> bool:
	return _router.play_pickup_coin(step)


func on_audio_event(event_name: String, payload: Dictionary = {}) -> bool:
	return _router.on_audio_event(event_name, payload)


func _physics_process(_delta: float) -> void:
	_router.step_physics()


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
	_router.reset_pickup_scale()
	for voice in _voices:
		_release(voice)
	for player in _music:
		_release(player)


func _exit_tree() -> void:
	_router.detach()
	set_physics_process(false)
	stop_all()
	if _playback_started:
		_drain_audio_server()
		_playback_started = false


## AudioServer 在音频线程的下一次混音里才真正移除停止的播放节点及其流引用。
## 退出前等待这次混音完成，避免引擎清理时把播放对象和资源报成泄漏。
func _drain_audio_server() -> void:
	var previous := AudioServer.get_time_since_last_mix()
	var deadline := Time.get_ticks_msec() + EXIT_DRAIN_TIMEOUT_MSEC
	while Time.get_ticks_msec() < deadline:
		OS.delay_msec(1)
		var elapsed := AudioServer.get_time_since_last_mix()
		if elapsed < previous:
			return
		previous = elapsed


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
