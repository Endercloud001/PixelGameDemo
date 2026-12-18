extends SceneTree


func _initialize() -> void:
	var path := OS.get_cmdline_user_args()[0]
	var stream := ResourceLoader.load(path) as AudioStreamOggVorbis
	if stream == null or not stream.loop or stream.loop_offset != 0.0 \
			or stream.bpm != 0.0 or stream.beat_count != 0 or stream.get_length() <= 0:
		quit(1)
		return
	_probe.call_deferred(stream, path)


func _probe(stream: AudioStreamOggVorbis, path: String) -> void:
	var player := AudioStreamPlayer.new()
	root.add_child(player)
	player.stream = stream
	# 每次从尾部进入接缝，验证两次实际回环，不等待整首曲长。
	for i in 2:
		player.play(maxf(0.0, stream.get_length() - 0.08))
		await create_timer(0.25).timeout
		if not player.playing or player.get_playback_position() >= 0.5:
			player.free()
			quit(1)
			return
		player.stop()
	player.free()
	print("VORBIS_OK ", path)
	quit(0)
