extends Node

## 独立进程退出探针：在音频线程刚完成一次混音后开始播放并立即退出，
## 复现播放列表尚未排空导致的 ObjectDB 与资源残留。


func _ready() -> void:
	await get_tree().process_frame
	var manager := get_node_or_null("/root/AudioManager")
	if manager == null or not manager.configure():
		push_error("AUDIO_EXIT_PROBE configure failed")
		get_tree().quit(2)
		return
	_wait_for_fresh_mix()
	if not manager.play_music("forest") or not manager.play_sfx("ui_menu_confirm"):
		push_error("AUDIO_EXIT_PROBE playback failed")
		get_tree().quit(3)
		return
	print("AUDIO_EXIT_PROBE ready")
	get_tree().quit(0)


func _wait_for_fresh_mix() -> void:
	var deadline := Time.get_ticks_msec() + 2000
	while AudioServer.get_time_since_last_mix() > 0.004 and Time.get_ticks_msec() < deadline:
		OS.delay_usec(200)
