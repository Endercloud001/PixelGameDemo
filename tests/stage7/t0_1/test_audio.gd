extends GdUnitTestSuite

const CLIP := "assets/audio/sfx/combat/last_stand_shatter.wav"


func test_audio_ready_before_opening_settings() -> void:
	assert_object(get_node_or_null("/root/AudioManager")).is_not_null()
	assert_int(AudioServer.get_bus_index("Music")).is_greater(0)
	assert_int(AudioServer.get_bus_index("SFX")).is_greater(0)
	assert_int(AudioServer.get_bus_effect_count(0)).is_equal(1)
	assert_bool(AudioServer.get_bus_effect(0, 0) is AudioEffectLimiter).is_true()
	assert_bool(AudioServer.is_bus_effect_enabled(0, 0)).is_true()
	var limiter := AudioServer.get_bus_effect(0, 0) as AudioEffectLimiter
	assert_float(limiter.threshold_db).is_equal(0.0)
	assert_float(limiter.ceiling_db).is_equal(-1.0)


func test_sliders_restore_before_reopening_menu() -> void:
	var manager = get_node("/root/AudioManager")
	var settings = scene_runner("res://scenes/ui/touch_settings.tscn").scene()
	var path := "user://audio-%d.cfg" % Time.get_ticks_usec()
	settings.load_preferences(path)
	settings.get_node("Menu/Music").value = 0.0
	settings.get_node("Menu/Sfx").value = 0.35
	var music := AudioServer.get_bus_index("Music")
	var sfx := AudioServer.get_bus_index("SFX")
	assert_bool(AudioServer.is_bus_mute(music)).is_true()
	assert_bool(AudioServer.is_bus_mute(sfx)).is_false()
	settings.load_preferences(path + ".missing")
	manager.load_volumes(path)
	assert_bool(AudioServer.is_bus_mute(music)).is_true()
	assert_bool(is_equal_approx(AudioServer.get_bus_volume_db(sfx), linear_to_db(0.35))).is_true()
	settings.load_preferences(path)
	settings.get_node("Menu/Music").value = 0.5
	settings.get_node("Menu/Sfx").value = 0.0
	manager.load_volumes(path)
	assert_bool(AudioServer.is_bus_mute(sfx)).is_true()
	assert_bool(AudioServer.is_bus_mute(music)).is_false()
	manager.load_volumes()
	DirAccess.remove_absolute(path)


func _players(manager: Node, bus: String) -> Array:
	return manager.get_children().filter(func(node):
		return node is AudioStreamPlayer and node.bus == bus and node.playing)


func test_crossfade_reversal_reuses_playback_and_leaving_stops_it() -> void:
	var manager = get_node("/root/AudioManager")
	var room := Node.new()
	add_child(room)
	manager.configure({"bgm": [{"id": "a", "path": CLIP}, {"id": "b", "path": CLIP}]}, room)
	assert_bool(manager.play_music("a")).is_true()
	await get_tree().create_timer(0.07).timeout
	var first = _players(manager, "Music").front().get_stream_playback()
	manager.play_music("b")
	assert_int(_players(manager, "Music").size()).is_equal(2)
	manager.play_music("a")
	manager.play_music("a")
	assert_object(_players(manager, "Music").front().get_stream_playback()).is_same(first)
	await get_tree().create_timer(0.12).timeout
	assert_int(_players(manager, "Music").size()).is_equal(1)
	room.free()
	assert_int(_players(manager, "Music").size()).is_zero()
	manager.configure()


func test_eight_effects_during_crossfade_protect_warning_and_limit_peak() -> void:
	var manager = get_node("/root/AudioManager")
	var effects := []
	for i in 9:
		effects.append({"id": str(i), "path": CLIP})
	effects.append({"id": "alarm", "path": "assets/audio/sfx/pickup/pickup_coin_c5.wav", "priority": 1})
	manager.configure({"bgm": [{"id": "a", "path": CLIP}, {"id": "b", "path": CLIP}], "sfx": effects})
	manager.apply_volume("Music", 1.0)
	manager.apply_volume("SFX", 1.0)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	manager.play_music("a")
	await get_tree().create_timer(0.1).timeout
	manager.play_music("b")
	for i in 8:
		assert_bool(manager.play_sfx(str(i))).is_true()
	assert_bool(manager.play_sfx("0")).is_false()
	assert_bool(manager.play_sfx("alarm")).is_true()
	assert_bool(manager.play_sfx("8")).is_false()
	assert_int(_players(manager, "SFX").size()).is_equal(8)
	assert_int(_players(manager, "Music").size()).is_equal(2)
	# 切歌前的 100 ms 不接入采集。只取双曲仍重叠的前 80 ms，按音频帧计时。
	AudioServer.add_bus_effect(0, capture)
	var rate := AudioServer.get_mix_rate()
	var count := roundi(rate * 0.08)
	var deadline := Time.get_ticks_msec() + 5000
	while not capture.can_get_buffer(count) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var frames := capture.get_buffer(mini(count, capture.get_frames_available()))
	AudioServer.remove_bus_effect(0, 1)
	var dropped := capture.get_discarded_frames()
	assert_int(frames.size()).is_equal(count)
	assert_int(dropped).is_zero()
	if frames.size() != count:
		manager.configure()
		manager.load_volumes()
		return
	var peak := 0.0
	var silent_run := 0
	var longest_gap := 0
	var min_rms := 1.0
	# 每个连续 10 ms 块均须有输出，避免仅靠瞬时峰值掩盖中途静音。
	for block in 8:
		var energy := 0.0
		var start := count * block / 8
		var end := count * (block + 1) / 8
		for i in range(start, end):
			var frame := frames[i]
			peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
			energy += frame.length_squared() * 0.5
			silent_run = silent_run + 1 if frame.length_squared() < 1e-10 else 0
			longest_gap = maxi(longest_gap, silent_run)
		min_rms = minf(min_rms, sqrt(energy / (end - start)))
	# 预警夹具为 C5。比较 Master 中 523.25 Hz 基频和两侧频带，排除普通音效泄漏。
	var alarm := _tone_amplitude(frames, rate, 523.25)
	var side := maxf(_tone_amplitude(frames, rate, 450.0), _tone_amplitude(frames, rate, 600.0))
	print("stress frames=", frames.size(), " discarded=", dropped, " min_rms=", min_rms,
			" longest_gap_frames=", longest_gap,
			" peak_dbfs=", linear_to_db(peak), " alarm=", alarm, " side=", side)
	assert_float(min_rms).is_greater(0.005)
	assert_int(longest_gap).is_less(roundi(rate * 0.002))
	# 线性幅度留 1e-5 的浮点舍入余量，约 0.0001 dB。
	var limiter := AudioServer.get_bus_effect(0, 0) as AudioEffectLimiter
	assert_float(limiter.ceiling_db).is_equal(-1.0)
	assert_float(peak).is_less_equal(db_to_linear(limiter.ceiling_db) + 0.00001)
	assert_float(alarm).is_greater(maxf(0.025, 3.0 * side))
	manager.configure()
	manager.load_volumes()
	# 让音频线程处理 stop 请求，再退出套件。
	await get_tree().create_timer(0.15).timeout
	assert_int(_players(manager, "SFX").size()).is_zero()
	assert_int(_players(manager, "Music").size()).is_zero()


func _tone_amplitude(frames: PackedVector2Array, rate: float, hz: float) -> float:
	var sum := Vector2.ZERO
	for i in frames.size():
		var window := 0.5 - 0.5 * cos(TAU * i / frames.size())
		sum += Vector2.from_angle(TAU * hz * i / rate) * frames[i].x * window
	return 4.0 * sum.length() / frames.size()


func _has_error_fragment(errors: Array, fragment: String) -> bool:
	for msg: Variant in errors:
		if str(msg).contains(fragment):
			return true
	return false


func test_configure_rejects_duplicates_and_conflicts_without_breaking_active_playback() -> void:
	var manager = get_node("/root/AudioManager")
	var room := Node.new()
	add_child(room)
	var valid := {
		"bgm": [{"id": "a", "path": CLIP}, {"id": "b", "path": CLIP}],
		"sfx": [
			{"id": "hit", "path": CLIP},
			{"id": "scale", "note": "C5", "path": "assets/audio/sfx/pickup/pickup_coin_c5.wav"},
			{"id": "scale", "note": "D5", "path": CLIP},
		],
	}
	assert_bool(manager.configure(valid, room)).is_true()
	assert_bool(manager.play_music("a")).is_true()
	assert_bool(manager.play_sfx("hit")).is_true()
	assert_bool(manager.play_sfx("scale:C5")).is_true()
	assert_bool(manager.play_sfx("scale:D5")).is_true()
	await get_tree().create_timer(0.05).timeout
	var first_playback = _players(manager, "Music").front().get_stream_playback()

	var bad_room := Node.new()
	add_child(bad_room)
	var invalid_cases := [
		{
			"manifest": {"bgm": [{"id": "leak_bgm", "path": CLIP}, {"id": "leak_bgm", "path": CLIP}], "sfx": [{"id": "leak_sfx", "path": CLIP}]},
			"tokens": ["leak_bgm", "id"],
		},
		{
			"manifest": {"bgm": [{"id": "leak_bgm", "path": CLIP}], "sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "leak_sfx", "path": CLIP}]},
			"tokens": ["leak_sfx", "id"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "scale", "note": "C5", "path": CLIP}, {"id": "scale", "note": "C5", "path": CLIP}]},
			"tokens": ["scale", "note"],
		},
		{
			"manifest": {"sfx": [{"id": "scale:C5", "path": CLIP}, {"id": "scale", "note": "C5", "path": CLIP}]},
			"tokens": ["scale:C5", "id"],
		},
		{
			"manifest": {"sfx": [{"id": "scale", "note": "C5", "path": CLIP}, {"id": "scale:C5", "path": CLIP}]},
			"tokens": ["scale:C5", "id"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "scale", "note": "", "path": CLIP}]},
			"tokens": ["scale", "note"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "scale", "note": "C5:1", "path": CLIP}]},
			"tokens": ["scale", "note"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "bad_prio", "priority": "1", "path": CLIP}]},
			"tokens": ["bad_prio", "priority"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "bad_prio", "priority": true, "path": CLIP}]},
			"tokens": ["bad_prio", "priority"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "bad_prio", "priority": 1.000001, "path": CLIP}]},
			"tokens": ["bad_prio", "priority"],
		},
		{
			"manifest": {"sfx": [{"id": "leak_sfx", "path": CLIP}, {"id": "bad_prio", "priority": 0.999999, "path": CLIP}]},
			"tokens": ["bad_prio", "priority"],
		},
	]
	for item in invalid_cases:
		assert_bool(manager.configure(item["manifest"], bad_room)).is_false()
		var errors: Array = manager.get_last_errors()
		assert_array(errors).is_not_empty()
		for token in item["tokens"]:
			assert_bool(_has_error_fragment(errors, token)).is_true()

	assert_bool(manager.play_music("leak_bgm")).is_false()
	assert_bool(manager.play_sfx("leak_sfx")).is_false()
	assert_int(_players(manager, "Music").size()).is_equal(1)
	assert_object(_players(manager, "Music").front().get_stream_playback()).is_same(first_playback)
	assert_bool(manager.play_music("b")).is_true()
	bad_room.free()
	assert_int(_players(manager, "Music").size()).is_greater(0)
	room.free()
	assert_int(_players(manager, "Music").size()).is_zero()
	await get_tree().create_timer(0.15).timeout
	assert_bool(manager.configure()).is_true()


func test_configure_validates_manifest_against_spec_atomically() -> void:
	var manager = get_node("/root/AudioManager")
	var real_spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/audio_spec.json"))
	var real_manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/audio_manifest.json"))
	var tmp_manifest := "user://test_audio_manifest_%d.json" % Time.get_ticks_usec()
	var tmp_spec := "user://test_audio_spec_%d.json" % Time.get_ticks_usec()

	var multi_spec := {
		"sfx": [
			{"id": "scale", "mode": "pitch_scale", "notes": ["C5", "D5"], "output_pattern": "assets/audio/sfx/ui/scale_{note}.wav"},
			{"id": "combat_last_stand_shatter", "mode": "recipe", "priority": 1, "output": CLIP},
		],
		"bgm_registry": [],
	}
	var multi_manifest := {
		"sfx": [
			{"id": "scale", "note": "C5", "path": "assets/audio/sfx/ui/scale_c5.wav"},
			{"id": "scale", "note": "D5", "path": "assets/audio/sfx/ui/scale_d5.wav"},
			{"id": "combat_last_stand_shatter", "priority": 1, "path": CLIP},
		],
	}
	assert_bool(manager.configure(multi_manifest, null, multi_spec)).is_true()
	assert_bool(manager.has_sfx("scale:C5")).is_true()
	assert_bool(manager.has_sfx("scale:D5")).is_true()
	assert_bool(manager.play_sfx("combat_last_stand_shatter")).is_true()

	var bad_id_manifest: Dictionary = real_manifest.duplicate(true)
	for row in bad_id_manifest["sfx"]:
		if row["path"] == "assets/audio/sfx/ui/ui_page_next.wav":
			row["id"] = "combat_last_stand_shatter"
	var mf := FileAccess.open(tmp_manifest, FileAccess.WRITE)
	mf.store_string(JSON.stringify(bad_id_manifest))
	mf.close()
	var sf := FileAccess.open(tmp_spec, FileAccess.WRITE)
	sf.store_string(JSON.stringify(real_spec))
	sf.close()
	assert_bool(manager.configure_files(tmp_manifest, tmp_spec)).is_false()
	var id_errors: Array = manager.get_last_errors()
	for detail in [tmp_manifest, "ui_page_next", "combat_last_stand_shatter", "id"]:
		assert_bool(_has_error_fragment(id_errors, detail)).is_true()

	var bad_note := multi_manifest.duplicate(true)
	bad_note["sfx"][1]["note"] = "C5"
	assert_bool(manager.configure(bad_note, null, multi_spec)).is_false()
	for detail in ["scale", "note", "D5"]:
		assert_bool(_has_error_fragment(manager.get_last_errors(), detail)).is_true()

	var missing_prio := multi_manifest.duplicate(true)
	missing_prio["sfx"][2].erase("priority")
	assert_bool(manager.configure(missing_prio, null, multi_spec)).is_false()
	for detail in ["combat_last_stand_shatter", "priority"]:
		assert_bool(_has_error_fragment(manager.get_last_errors(), detail)).is_true()

	var wrong_prio := multi_manifest.duplicate(true)
	wrong_prio["sfx"][0]["priority"] = 1
	assert_bool(manager.configure(wrong_prio, null, multi_spec)).is_false()
	for detail in ["scale", "priority"]:
		assert_bool(_has_error_fragment(manager.get_last_errors(), detail)).is_true()

	await get_tree().create_timer(0.05).timeout
	assert_bool(manager.has_sfx("scale:C5")).is_true()
	assert_bool(manager.has_sfx("scale:D5")).is_true()
	assert_bool(manager.play_sfx("combat_last_stand_shatter")).is_true()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_manifest))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_spec))
	await get_tree().create_timer(0.15).timeout
	assert_bool(manager.configure()).is_true()


func test_configure_files_rejects_empty_spec_file_without_losing_active_state() -> void:
	var manager = get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()
	assert_bool(manager.has_sfx("ui_page_next")).is_true()

	var real_manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/audio/audio_manifest.json"))
	var mutated: Dictionary = real_manifest.duplicate(true)
	for row in mutated["sfx"]:
		if row["id"] == "ui_page_next":
			row["id"] = "mismatch"

	var tmp_manifest := "user://test_empty_spec_manifest_%d.json" % Time.get_ticks_usec()
	var tmp_spec := "user://test_empty_spec_%d.json" % Time.get_ticks_usec()
	var mf := FileAccess.open(tmp_manifest, FileAccess.WRITE)
	mf.store_string(JSON.stringify(mutated))
	mf.close()
	var sf := FileAccess.open(tmp_spec, FileAccess.WRITE)
	sf.store_string("{}")
	sf.close()

	assert_bool(manager.configure_files(tmp_manifest, tmp_spec)).is_false()
	var errors: Array = manager.get_last_errors()
	assert_bool(_has_error_fragment(errors, tmp_spec)).is_true()
	assert_bool(_has_error_fragment(errors, "bgm_registry")).is_true()
	assert_bool(manager.has_sfx("ui_page_next")).is_true()
	assert_bool(manager.has_sfx("mismatch")).is_false()

	# 显式传入空 spec_path 或程序化不带 spec 夹具仍允许通过。
	assert_bool(manager.configure_files(tmp_manifest, "")).is_true()
	assert_bool(manager.has_sfx("mismatch")).is_true()
	assert_bool(manager.configure({"sfx": [{"id": "fixture_sfx", "path": CLIP}]})).is_true()
	assert_bool(manager.has_sfx("fixture_sfx")).is_true()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_manifest))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_spec))
	await get_tree().create_timer(0.15).timeout
	assert_bool(manager.configure()).is_true()
