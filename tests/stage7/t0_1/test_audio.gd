extends GdUnitTestSuite

const CLIP := "assets/audio/sfx/combat/last_stand_shatter.wav"


func test_audio_ready_before_opening_settings() -> void:
	assert_object(get_node_or_null("/root/AudioManager")).is_not_null()
	assert_int(AudioServer.get_bus_index("Music")).is_greater(0)
	assert_int(AudioServer.get_bus_index("SFX")).is_greater(0)
	assert_int(AudioServer.get_bus_effect_count(0)).is_equal(1)
	assert_bool(AudioServer.get_bus_effect(0, 0) is AudioEffectLimiter).is_true()
	assert_bool(AudioServer.is_bus_effect_enabled(0, 0)).is_true()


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
	effects.append({"id": "alarm", "path": "assets/audio/sfx/ui/ui_page_next.wav", "priority": 1})
	manager.configure({"bgm": [{"id": "a", "path": CLIP}, {"id": "b", "path": CLIP}], "sfx": effects})
	manager.apply_volume("Music", 1.0)
	manager.apply_volume("SFX", 1.0)
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(0, capture)
	manager.play_music("a")
	await get_tree().create_timer(0.1).timeout
	manager.play_music("b")
	for i in 8:
		assert_bool(manager.play_sfx(str(i))).is_true()
	assert_bool(manager.play_sfx("0")).is_false()
	assert_bool(manager.play_sfx("alarm")).is_true()
	assert_bool(manager.play_sfx("8")).is_false()
	assert_int(_players(manager, "SFX").size()).is_equal(8)
	assert_bool(_players(manager, "SFX").any(func(p): return p.stream.resource_path.ends_with("ui_page_next.wav"))).is_true()
	await get_tree().create_timer(0.32).timeout
	var frames := capture.get_buffer(capture.get_frames_available())
	AudioServer.remove_bus_effect(0, 1)
	var peak := 0.0
	for frame in frames:
		peak = maxf(peak, maxf(absf(frame.x), absf(frame.y)))
	print("audio stress: frames=", frames.size(), " peak_dbfs=", linear_to_db(peak))
	assert_float(peak).is_greater(0.01).is_less(1.0)
	manager.configure()
	manager.load_volumes()
	assert_int(_players(manager, "SFX").size()).is_zero()
	assert_int(_players(manager, "Music").size()).is_zero()
