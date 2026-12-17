extends SceneTree

var tap := AudioEffectCapture.new()
var players: Array[AudioStreamPlayer] = []

func voice(path: String, bus: String, gain: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	root.add_child(player)
	player.bus = bus
	player.stream = load("res://" + path)
	player.volume_db = linear_to_db(gain)
	players.append(player)
	return player

func _initialize() -> void:
	record.call_deferred()

func record() -> void:
	for name in ["Music", "SFX"]:
		AudioServer.add_bus()
		AudioServer.set_bus_name(AudioServer.bus_count - 1, name)
	tap.buffer_length = 22.0
	AudioServer.add_bus_effect(0, tap)
	var rate := OS.get_cmdline_user_args()[0]
	var a := voice(rate + ".wav", "Music", 1.0)
	var b := voice("answer.wav", "Music", 0.0)
	var stream := a.stream as AudioStreamWAV
	print("rate=", stream.mix_rate, " format=", stream.format, " stereo=", stream.stereo,
		" loop=", stream.loop_mode, " begin=", stream.loop_begin, " end=", stream.loop_end,
		" mix=", AudioServer.get_mix_rate())
	if stream.format != AudioStreamWAV.FORMAT_IMA_ADPCM or stream.loop_mode != AudioStreamWAV.LOOP_FORWARD or stream.mix_rate != int(rate):
		quit(2)
		return
	var pool: Array[AudioStreamPlayer] = []
	for i in 8:
		pool.append(voice(["last_stand_shatter.wav", "pickup_coin_c5.wav", "ui_page_next.wav"][i % 3], "SFX", 1.0))
	a.play()
	await create_timer(13.0).timeout
	print("switch=", tap.get_frames_available(), " position=", a.get_playback_position())
	b.play()
	var tween := create_tween()
	tween.tween_method(func(v: float):
		a.volume_db = linear_to_db(1.0 - v)
		b.volume_db = linear_to_db(v), 0.0, 1.0, 0.4)
	await tween.finished
	a.stop()
	await create_timer(.6).timeout
	for gain in [1.0, 0.125]:
		print("burst=", tap.get_frames_available(), " gain=", gain)
		for player in pool:
			player.volume_db = linear_to_db(gain)
			player.play()
		await create_timer(1.6).timeout
	print("discarded=", tap.get_discarded_frames())
	var frames := tap.get_buffer(tap.get_frames_available())
	var file := FileAccess.open("res://../" + rate + ".f32", FileAccess.WRITE)
	file.store_buffer(frames.to_byte_array())
	file.close()
	for player in players:
		player.stop()
		player.queue_free()
	players.clear()
	AudioServer.remove_bus_effect(0, 0)
	await create_timer(.25).timeout
	quit()
