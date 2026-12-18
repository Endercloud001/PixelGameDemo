extends SceneTree

const AudioManagerScript := preload("res://scripts/audio/audio_manager.gd")
const SAMPLE_RATE_FALLBACK := 44100


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out_dir := _parse_out_dir()
	DirAccess.make_dir_recursive_absolute(out_dir)

	var manager := AudioManagerScript.new()
	manager.name = "AudioManager"
	root.add_child(manager)
	await process_frame
	if not manager.configure():
		push_error("AudioManager configure failed: %s" % str(manager.get_last_errors()))
		quit(1)
		return

	manager.apply_volume("Music", 1.0)
	manager.apply_volume("SFX", 1.0)

	var capture := AudioEffectCapture.new()
	capture.buffer_length = 25.0
	AudioServer.add_bus_effect(0, capture)
	var mix_rate := roundi(AudioServer.get_mix_rate())
	if mix_rate <= 0:
		mix_rate = SAMPLE_RATE_FALLBACK

	var summary := {
		"mix_rate_hz": mix_rate,
		"output_dir": out_dir,
		"recordings": [],
	}

	for track_id: String in ["default", "forest", "boss"]:
		var rec := await _record_loop_seam(manager, capture, mix_rate, out_dir, track_id)
		summary["recordings"].append(rec)

	summary["recordings"].append(await _record_menu_switch(manager, capture, mix_rate, out_dir))
	summary["recordings"].append(await _record_skirmish(manager, capture, mix_rate, out_dir))

	AudioServer.remove_bus_effect(0, AudioServer.get_bus_effect_count(0) - 1)
	manager.stop_all()
	manager.free()

	var manifest_file := FileAccess.open(out_dir.path_join("auditions_manifest.json"), FileAccess.WRITE)
	manifest_file.store_string(JSON.stringify(summary, "  ") + "\n")
	manifest_file.close()
	print("AUDITION_OK ", out_dir)
	quit(0)


func _parse_out_dir() -> String:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0 and not args[0].is_empty():
		return ProjectSettings.globalize_path(args[0]) if args[0].begins_with("res://") or args[0].begins_with("user://") else args[0]
	return ProjectSettings.globalize_path("res://reports/t1_3_auditions")


func _drain(capture: AudioEffectCapture) -> void:
	var avail := capture.get_frames_available()
	if avail > 0:
		capture.get_buffer(avail)


func _record_for(capture: AudioEffectCapture, seconds: float, mix_rate: int) -> PackedVector2Array:
	var target := roundi(seconds * mix_rate)
	var collected := PackedVector2Array()
	var deadline := Time.get_ticks_msec() + roundi((seconds + 5.0) * 1000.0)
	while collected.size() < target and Time.get_ticks_msec() < deadline:
		var avail := capture.get_frames_available()
		if avail > 0:
			var want := mini(avail, target - collected.size())
			collected.append_array(capture.get_buffer(want))
		else:
			await process_frame
	return collected


func _record_loop_seam(
	manager: Node,
	capture: AudioEffectCapture,
	mix_rate: int,
	out_dir: String,
	track_id: String,
) -> Dictionary:
	manager.stop_all()
	await create_timer(0.1).timeout
	_drain(capture)

	var path := "res://assets/audio/bgm/%s.ogg" % track_id
	var stream := ResourceLoader.load(path) as AudioStreamOggVorbis
	var player := AudioStreamPlayer.new()
	player.bus = "Music"
	player.stream = stream
	player.volume_db = linear_to_db(0.32)
	root.add_child(player)
	player.play(maxf(0.0, stream.get_length() - 3.5))
	var frames := await _record_for(capture, 7.0, mix_rate)
	player.stop()
	player.free()

	var out_path := out_dir.path_join("loop_seam_%s.wav" % track_id)
	var stats := _write_stereo_wav(out_path, frames, mix_rate)
	stats["name"] = "loop_seam_%s" % track_id
	stats["trigger_sequence"] = ["play(%s @ %.2fs)" % [track_id, stream.get_length() - 3.5], "wrap_to_0s", "capture_7.0s"]
	return stats


func _record_menu_switch(
	manager: Node,
	capture: AudioEffectCapture,
	mix_rate: int,
	out_dir: String,
) -> Dictionary:
	manager.stop_all()
	await create_timer(0.1).timeout
	_drain(capture)

	var frames := PackedVector2Array()
	var seq := []
	manager.play_music("default")
	seq.append("t=0.0s play_music(default)")
	frames.append_array(await _record_for(capture, 3.0, mix_rate))

	manager.play_sfx("ui_menu_confirm")
	seq.append("t=3.0s play_sfx(ui_menu_confirm)")
	frames.append_array(await _record_for(capture, 0.5, mix_rate))

	manager.play_music("forest")
	seq.append("t=3.5s play_music(forest)")
	frames.append_array(await _record_for(capture, 1.5, mix_rate))

	manager.play_sfx("longsword_swing")
	seq.append("t=5.0s play_sfx(longsword_swing)")
	frames.append_array(await _record_for(capture, 0.2, mix_rate))
	manager.play_sfx("longsword_impact")
	seq.append("t=5.2s play_sfx(longsword_impact)")
	frames.append_array(await _record_for(capture, 0.4, mix_rate))
	for i in 3:
		manager.play_pickup_coin()
		seq.append("pickup_coin step=%d" % i)
		frames.append_array(await _record_for(capture, 0.25, mix_rate))

	manager.play_music("boss")
	seq.append("t=6.35s play_music(boss)")
	frames.append_array(await _record_for(capture, 3.0, mix_rate))

	manager.play_music("default")
	seq.append("t=9.35s play_music(default)")
	frames.append_array(await _record_for(capture, 2.0, mix_rate))

	var out_path := out_dir.path_join("menu_to_battle_to_boss_switch.wav")
	var stats := _write_stereo_wav(out_path, frames, mix_rate)
	stats["name"] = "menu_to_battle_to_boss_switch"
	stats["trigger_sequence"] = seq
	return stats


func _record_skirmish(
	manager: Node,
	capture: AudioEffectCapture,
	mix_rate: int,
	out_dir: String,
) -> Dictionary:
	manager.stop_all()
	await create_timer(0.1).timeout
	_drain(capture)

	var frames := PackedVector2Array()
	var seq := []
	manager.play_music("forest")
	seq.append("t=0.0s play_music(forest)")
	frames.append_array(await _record_for(capture, 1.5, mix_rate))

	manager.play_music("boss")
	seq.append("t=1.5s play_music(boss) + 8 combat SFX + enemy_warning(prio=2)")
	for sfx_id: String in [
		"longsword_swing", "longsword_impact",
		"dual_blades_first", "dual_blades_impact",
		"bow_release", "staff_cast", "staff_burst", "player_hurt",
	]:
		manager.play_sfx(sfx_id)
	manager.play_sfx("enemy_warning")
	frames.append_array(await _record_for(capture, 1.2, mix_rate))

	manager.play_sfx("bow_full_charge")
	manager.play_sfx("dual_blades_second")
	manager.play_sfx("bow_impact")
	manager.play_sfx("enemy_fade")
	manager.play_sfx("combat_last_stand_shatter")
	seq.append("t=2.7s second wave: bow_full_charge, dual_blades_second, bow_impact, enemy_fade, last_stand_shatter")
	frames.append_array(await _record_for(capture, 1.3, mix_rate))

	for i in 6:
		manager.play_pickup_coin()
		seq.append("pickup_coin_scale step=%d" % i)
		frames.append_array(await _record_for(capture, 0.2, mix_rate))

	frames.append_array(await _record_for(capture, 1.0, mix_rate))
	var out_path := out_dir.path_join("skirmish_8sfx_crossfade.wav")
	var stats := _write_stereo_wav(out_path, frames, mix_rate)
	stats["name"] = "skirmish_8sfx_crossfade"
	stats["trigger_sequence"] = seq
	return stats


func _write_stereo_wav(path: String, frames: PackedVector2Array, mix_rate: int) -> Dictionary:
	var n := frames.size()
	var data_bytes := n * 4
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer("RIFF".to_ascii_buffer())
	file.store_32(36 + data_bytes)
	file.store_buffer("WAVE".to_ascii_buffer())
	file.store_buffer("fmt ".to_ascii_buffer())
	file.store_32(16)
	file.store_16(1)
	file.store_16(2)
	file.store_32(mix_rate)
	file.store_32(mix_rate * 4)
	file.store_16(4)
	file.store_16(16)
	file.store_buffer("data".to_ascii_buffer())
	file.store_32(data_bytes)

	var pcm := PackedByteArray()
	pcm.resize(data_bytes)
	var peak := 0.0
	for i in n:
		var f := frames[i]
		peak = maxf(peak, maxf(absf(f.x), absf(f.y)))
		var lx := clampi(roundi(f.x * 32767.0), -32768, 32767)
		var rx := clampi(roundi(f.y * 32767.0), -32768, 32767)
		pcm.encode_s16(i * 4, lx)
		pcm.encode_s16(i * 4 + 2, rx)
	file.store_buffer(pcm)
	file.close()
	return {
		"path": path,
		"frames": n,
		"duration_s": float(n) / float(mix_rate),
		"peak_linear": peak,
		"peak_dbfs": linear_to_db(maxf(peak, 1e-9)),
	}
