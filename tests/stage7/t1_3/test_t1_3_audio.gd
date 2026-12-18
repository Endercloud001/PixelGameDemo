extends GdUnitTestSuite

const SPEC_PATH := "res://data/audio_spec.json"
const MANIFEST_PATH := "res://assets/audio/audio_manifest.json"
const CREDITS_PATH := "res://assets/CREDITS.json"
const EXPECTED_PENDING_BGMS := [
	"palace", "lab", "city", "shop", "rest", "machine", "wardens",
	"variation_1", "variation_2", "variation_3",
]
const EXPECTED_DELIVERED_BGMS := ["default", "forest", "boss"]
const EXPECTED_PICKUP_NOTES := ["C5", "D5", "E5", "G5", "A5", "C6"]
const EXIT_PROBE := "res://tests/stage7/t1_3/fixtures/audio_exit_probe.tscn"


func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_bool(parsed is Dictionary).is_true()
	return parsed if parsed is Dictionary else {}


func _active_sfx_paths(manager: Node) -> Array[String]:
	var paths: Array[String] = []
	for child in manager.get_children():
		if child is AudioStreamPlayer and child.bus == "SFX" and child.playing and child.stream != null:
			paths.append(child.stream.resource_path)
	return paths


func _tone_amplitude(frames: PackedVector2Array, rate: float, hz: float) -> float:
	var sum := Vector2.ZERO
	for i in frames.size():
		var window := 0.5 - 0.5 * cos(TAU * i / frames.size())
		sum += Vector2.from_angle(TAU * hz * i / rate) * frames[i].x * window
	return 4.0 * sum.length() / frames.size()


func test_spec_manifest_and_credits_delivered_vs_pending() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()

	var spec := _read_json(SPEC_PATH)
	var manifest := _read_json(MANIFEST_PATH)
	var credits := _read_json(CREDITS_PATH)

	var bgm_slots: Array = spec.get("bgm_registry", [])
	assert_int(bgm_slots.size()).is_equal(13)
	var delivered_ids := []
	var pending_ids := []
	for slot: Dictionary in bgm_slots:
		if slot.get("status") == "pending":
			pending_ids.append(slot["id"])
		else:
			delivered_ids.append(slot["id"])
	for id: String in EXPECTED_DELIVERED_BGMS:
		assert_bool(id in delivered_ids).is_true()
		assert_bool(manager.has_music(id)).is_true()
	for id: String in EXPECTED_PENDING_BGMS:
		assert_bool(id in pending_ids).is_true()
		assert_bool(manager.has_music(id)).is_false()

	var bgm_rows: Array = manifest.get("bgm", [])
	assert_int(bgm_rows.size()).is_equal(3)
	var bgm_credits: Array = credits.get("bgm_adaptations", [])
	assert_int(bgm_credits.size()).is_equal(3)
	for entry: Dictionary in bgm_credits:
		assert_str(str(entry.get("author", ""))).is_equal("Komiku")
		assert_str(str(entry.get("license", ""))).is_equal("CC0-1.0")
		assert_bool(not str(entry.get("source_url", "")).is_empty()).is_true()
		assert_bool(not str(entry.get("original_title", "")).is_empty()).is_true()
		assert_bool(not str(entry.get("adaptation", "")).is_empty()).is_true()
		assert_int(str(entry.get("source_sha256", "")).length()).is_equal(64)
		assert_int(str(entry.get("sha256", "")).length()).is_equal(64)

	var sfx_rows: Array = manifest.get("sfx", [])
	assert_int(sfx_rows.size()).is_greater_equal(20)
	for required_key: String in [
		"longsword_swing", "longsword_impact",
		"dual_blades_first", "dual_blades_second", "dual_blades_impact",
		"bow_release", "bow_full_charge", "bow_impact",
		"staff_cast", "staff_burst",
		"enemy_warning", "player_hurt", "combat_last_stand_shatter", "enemy_fade",
		"ui_menu_confirm", "ui_page_next",
	]:
		assert_bool(manager.has_sfx(required_key)).is_true()
	for note: String in EXPECTED_PICKUP_NOTES:
		assert_bool(manager.has_sfx("pickup_coin_scale:" + note)).is_true()


func test_three_bgms_loop_twice_cleanly_in_godot() -> void:
	for id: String in EXPECTED_DELIVERED_BGMS:
		var path := "res://assets/audio/bgm/%s.ogg" % id
		var stream := ResourceLoader.load(path) as AudioStreamOggVorbis
		assert_object(stream).is_not_null()
		assert_bool(stream.loop).is_true()
		assert_float(stream.loop_offset).is_equal(0.0)
		assert_float(stream.bpm).is_equal(0.0)
		assert_int(stream.beat_count).is_equal(0)
		assert_float(stream.get_length()).is_greater(30.0)

		var player := AudioStreamPlayer.new()
		add_child(player)
		player.bus = "Music"
		player.volume_db = -80.0
		player.stream = stream
		for cycle in 2:
			player.play(maxf(0.0, stream.get_length() - 0.10))
			await get_tree().create_timer(0.26).timeout
			assert_bool(player.playing).is_true()
			assert_float(player.get_playback_position()).is_less(0.6)
			player.stop()
		player.free()


func test_title_to_forest_to_boss_music_and_ui_sfx_mapping() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()
	var save_root := "user://t1_3_run_%d/" % Time.get_ticks_usec()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(save_root))

	var run_scene := preload("res://scenes/run/run.tscn").instantiate() as RunController
	run_scene.set_save_root(save_root)
	add_child(run_scene)
	await get_tree().process_frame
	assert_str(manager.get_current_music_id()).is_equal("default")

	# Menu confirmation SFX on TitleView button signal
	run_scene.get_node("TitleView").start_requested.emit()
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/ui/ui_menu_confirm.wav" in _active_sfx_paths(manager)).is_true()

	# Start run and enter L1 combat room -> forest BGM
	assert_int(run_scene.start_run(1001, -1, WeaponActions.LONGSWORD, "hermo", "default")).is_equal(OK)
	var route := run_scene.get_route()
	var boss_index := -1
	for i in RouteGenerator.NODES_PER_FLOOR:
		var entry := RouteGenerator.node_at(route, 0, i)
		if entry.get("type") == RouteGenerator.TYPE_BOSS:
			boss_index = i
			break
	assert_bool(run_scene.select_node(0, 0)).is_true()
	await get_tree().process_frame
	assert_str(manager.get_current_music_id()).is_equal("forest")

	# Direct boss BattleRoom -> boss BGM
	var boss_room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	boss_room.set_node_mode(true)
	boss_room.configure_wave([Enemy.KIND_CHIMERA_BOSS])
	add_child(boss_room)
	await get_tree().process_frame
	assert_str(manager.get_current_music_id()).is_equal("boss")

	# Codex page turn -> ui_page_next SFX
	var codex := CodexView.new()
	add_child(codex)
	codex.open(SaveStore.ReadResult.new(SaveStore.Status.EMPTY))
	codex.get_node("Next").pressed.emit()
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/ui/ui_page_next.wav" in _active_sfx_paths(manager)).is_true()

	codex.free()
	boss_room.free()
	run_scene.free()
	await get_tree().process_frame
	manager.stop_all()
	assert_str(manager.get_current_music_id()).is_equal("")


func test_audio_exits_without_leaked_playbacks() -> void:
	var output := []
	var command := [
		"--headless",
		"--path",
		ProjectSettings.globalize_path("res://"),
		EXIT_PROBE,
	]
	var code := OS.execute(OS.get_executable_path(), command, output, true)
	var text := "\n".join(output)
	assert_int(code).is_equal(0)
	assert_bool(text.contains("AUDIO_EXIT_PROBE ready")).is_true()
	for forbidden: String in [
		"ObjectDB instances leaked",
		"resources still in use",
		"Leaked instance:",
		"SCRIPT ERROR:",
		"ERROR:",
	]:
		assert_bool(text.contains(forbidden)).override_failure_message(
			"退出日志不应包含 %s：\n%s" % [forbidden, text]
		).is_false()


func test_combat_sfx_events_and_pickup_pentatonic_scale() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()

	var room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	room.set_node_mode(true)
	room.configure_wave([Enemy.KIND_ELITE])
	add_child(room)
	await get_tree().process_frame

	var player := room.get_player()
	var combat := room.get_node("RoomCombat") as RoomCombat
	var enemy := room.get_enemy()
	assert_object(enemy).is_not_null()

	# Longsword swing + impact
	player.equip_weapon(WeaponActions.LONGSWORD)
	player.weapon_actions.melee().start(1)
	for _i in 6:
		await get_tree().physics_frame
	var sfx_seen := _active_sfx_paths(manager)
	assert_bool("res://assets/audio/sfx/combat/longsword_swing.wav" in sfx_seen).is_true()

	combat.damage_receipt.emit({"attack_id": 101, "source_kind": "primary", "source": player})
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/combat/longsword_impact.wav" in _active_sfx_paths(manager)).is_true()

	# Dual blades first & second slash + impact
	manager.stop_all()
	player.equip_weapon(WeaponActions.DUAL_BLADES)
	player.weapon_actions.is_second_slash = false
	player.weapon_actions.melee().start(1)
	for _i in 4:
		await get_tree().physics_frame
	assert_bool("res://assets/audio/sfx/combat/dual_blades_first.wav" in _active_sfx_paths(manager)).is_true()
	for _i in 10:
		await get_tree().physics_frame
	player.weapon_actions.reset()
	player.weapon_actions.is_second_slash = true
	player.weapon_actions.melee().start(1)
	for _i in 4:
		await get_tree().physics_frame
	assert_bool("res://assets/audio/sfx/combat/dual_blades_second.wav" in _active_sfx_paths(manager)).is_true()
	combat.damage_receipt.emit({"attack_id": 102, "source_kind": "primary", "source": player})
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/combat/dual_blades_impact.wav" in _active_sfx_paths(manager)).is_true()

	# Bow perfect cue + release + impact
	manager.stop_all()
	player.equip_weapon(WeaponActions.BOW)
	combat.bow_perfect_cue.emit()
	combat.player_volley_fired.emit(201, "perfect", 1)
	combat.damage_receipt.emit({"attack_id": 201, "source_kind": "hold", "source": player})
	await get_tree().process_frame
	var bow_paths := _active_sfx_paths(manager)
	assert_bool("res://assets/audio/sfx/combat/bow_full_charge.wav" in bow_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/bow_release.wav" in bow_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/bow_impact.wav" in bow_paths).is_true()

	# Staff cast + burst
	manager.stop_all()
	player.equip_weapon(WeaponActions.STAFF)
	combat.player_volley_fired.emit(301, "tap", 1)
	combat.damage_receipt.emit({"attack_id": 301, "source_kind": "tap", "source": player})
	await get_tree().process_frame
	var staff_paths := _active_sfx_paths(manager)
	assert_bool("res://assets/audio/sfx/combat/staff_cast.wav" in staff_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/staff_burst.wav" in staff_paths).is_true()

	# Enemy warning via real telegraph windup
	manager.stop_all()
	enemy._enter_charge_windup(20)
	await get_tree().physics_frame
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/combat/enemy_warning.wav" in _active_sfx_paths(manager)).is_true()

	# Player hurt then Last Stand shatter
	player.take_damage(5, enemy.global_position)
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in _active_sfx_paths(manager)).is_true()

	manager.stop_all()
	player.set_health(player.get_max_health())
	player.set_last_stand_charges(1)
	player._invulnerable_ticks = 0
	player.take_damage(999, enemy.global_position)
	await get_tree().process_frame
	var last_stand_paths := _active_sfx_paths(manager)
	assert_int(player.get_health()).is_equal(1)
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in last_stand_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in last_stand_paths).is_false()

	# Enemy death fade
	enemy._begin_death()
	await get_tree().physics_frame
	await get_tree().process_frame
	assert_bool("res://assets/audio/sfx/combat/enemy_fade.wav" in _active_sfx_paths(manager)).is_true()

	# Pickup pentatonic ascending scale C5 -> D5 -> E5 -> G5 -> A5 -> C6
	manager.stop_all()
	for note: String in EXPECTED_PICKUP_NOTES:
		assert_bool(manager.play_pickup_coin()).is_true()
		var expected_path := "res://assets/audio/sfx/pickup/pickup_coin_%s.wav" % note.to_lower()
		assert_bool(expected_path in _active_sfx_paths(manager)).is_true()

	room.free()
	await get_tree().process_frame
	manager.stop_all()


func test_real_bgm_crossfade_with_eight_sfx_keeps_warning_audible_and_limited() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()
	manager.apply_volume("Music", 1.0)
	manager.apply_volume("SFX", 1.0)

	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	assert_bool(manager.play_music("forest")).is_true()
	await get_tree().create_timer(0.10).timeout
	assert_bool(manager.play_music("boss")).is_true()

	var eight := [
		"longsword_swing", "longsword_impact",
		"dual_blades_first", "dual_blades_impact",
		"bow_release", "staff_cast", "staff_burst", "player_hurt",
	]
	for sfx_id: String in eight:
		assert_bool(manager.play_sfx(sfx_id)).is_true()
	# High-priority enemy_warning (priority 2) preempts a lower-priority SFX voice
	assert_bool(manager.play_sfx("enemy_warning")).is_true()
	assert_bool("res://assets/audio/sfx/combat/enemy_warning.wav" in _active_sfx_paths(manager)).is_true()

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

	var peak := 0.0
	var silent_run := 0
	var longest_gap := 0
	var min_rms := 1.0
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
	assert_float(min_rms).is_greater(0.005)
	assert_int(longest_gap).is_less(roundi(rate * 0.002))
	var limiter := AudioServer.get_bus_effect(0, 0) as AudioEffectLimiter
	assert_float(peak).is_less_equal(db_to_linear(limiter.ceiling_db) + 0.00001)

	manager.stop_all()
	manager.load_volumes()
	await get_tree().create_timer(0.15).timeout


func _capture_master_frames(seconds: float) -> PackedVector2Array:
	var capture := AudioEffectCapture.new()
	capture.buffer_length = maxf(0.5, seconds + 0.25)
	AudioServer.add_bus_effect(0, capture)
	var rate := AudioServer.get_mix_rate()
	var count := roundi(rate * seconds)
	var deadline := Time.get_ticks_msec() + 5000
	while not capture.can_get_buffer(count) and Time.get_ticks_msec() < deadline:
		await get_tree().process_frame
	var frames := capture.get_buffer(mini(count, capture.get_frames_available()))
	AudioServer.remove_bus_effect(0, 1)
	assert_int(frames.size()).is_equal(count)
	assert_int(capture.get_discarded_frames()).is_zero()
	return frames


func test_full_health_last_stand_emits_shatter_only_while_normal_hurt_still_plays() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()

	var room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	room.set_node_mode(true)
	room.configure_wave([Enemy.KIND_ELITE])
	add_child(room)
	await get_tree().process_frame

	var player := room.get_player()
	var enemy := room.get_enemy()
	assert_object(player).is_not_null()
	assert_object(enemy).is_not_null()
	assert_int(player.get_max_health()).is_greater(1)

	# 1. Non-lethal hit while holding a Last Stand charge still plays player_hurt only.
	manager.stop_all()
	player.set_health(player.get_max_health())
	player.set_last_stand_charges(1)
	player._invulnerable_ticks = 0
	assert_bool(player.take_damage(5, enemy.global_position)).is_true()
	await get_tree().process_frame
	var hurt_before := _active_sfx_paths(manager)
	assert_int(player.get_last_stand_charges()).is_equal(1)
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in hurt_before).is_true()
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in hurt_before).is_false()

	# 2. Full-HP lethal damage drops health (>1 -> 1) and must play ONLY last_stand_shatter.
	manager.stop_all()
	player.set_health(player.get_max_health())
	player._invulnerable_ticks = 0
	assert_bool(player.take_damage(player.get_max_health() + 50, enemy.global_position)).is_true()
	var immediate_paths := _active_sfx_paths(manager)
	assert_int(player.get_health()).is_equal(1)
	assert_int(player.get_last_stand_charges()).is_zero()
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in immediate_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in immediate_paths).is_false()
	await get_tree().process_frame
	var delayed_paths := _active_sfx_paths(manager)
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in delayed_paths).is_true()
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in delayed_paths).is_false()

	# 3. Normal damage after Last Stand still plays player_hurt (no lingering suppression).
	manager.stop_all()
	player.set_health(player.get_max_health())
	player._invulnerable_ticks = 0
	assert_bool(player.take_damage(5, enemy.global_position)).is_true()
	await get_tree().process_frame
	var hurt_after := _active_sfx_paths(manager)
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in hurt_after).is_true()
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in hurt_after).is_false()

	room.free()
	await get_tree().process_frame
	manager.stop_all()


func test_eight_sfx_pressure_with_last_stand_and_bus_mute_silence() -> void:
	var manager := get_node("/root/AudioManager")
	assert_bool(manager.configure()).is_true()

	var room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	room.set_node_mode(true)
	room.configure_wave([Enemy.KIND_CHIMERA_BOSS])
	add_child(room)
	await get_tree().process_frame
	manager.apply_volume("Music", 1.0)
	manager.apply_volume("SFX", 1.0)

	var player := room.get_player()
	var enemy := room.get_enemy()
	assert_int(player.get_max_health()).is_greater(1)
	player.set_health(player.get_max_health())
	player.set_last_stand_charges(1)
	player._invulnerable_ticks = 0

	assert_bool(manager.play_music("forest")).is_true()
	await get_tree().create_timer(0.08).timeout
	assert_bool(manager.play_music("boss")).is_true()

	for sfx_id: String in [
		"longsword_swing", "longsword_impact",
		"dual_blades_first", "dual_blades_impact",
		"bow_release", "staff_cast", "staff_burst", "ui_menu_confirm",
	]:
		assert_bool(manager.play_sfx(sfx_id)).is_true()
	# Full-HP fatal damage under 8-voice SFX pressure preempts via priority 1 without spawning player_hurt.
	assert_bool(player.take_damage(player.get_max_health() + 50, enemy.global_position)).is_true()
	var active := _active_sfx_paths(manager)
	assert_int(active.size()).is_equal(8)
	assert_bool("res://assets/audio/sfx/combat/last_stand_shatter.wav" in active).is_true()
	assert_bool("res://assets/audio/sfx/combat/player_hurt.wav" in active).is_false()

	var loud_frames := await _capture_master_frames(0.06)
	var loud_peak := 0.0
	for frame in loud_frames:
		loud_peak = maxf(loud_peak, maxf(absf(frame.x), absf(frame.y)))
	var limiter := AudioServer.get_bus_effect(0, 0) as AudioEffectLimiter
	assert_float(loud_peak).is_greater(0.01)
	assert_float(loud_peak).is_less_equal(db_to_linear(limiter.ceiling_db) + 0.00001)

	# Muting both Music and SFX buses must produce silence on Master even under active events.
	manager.apply_volume("Music", 0.0)
	manager.apply_volume("SFX", 0.0)
	assert_bool(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music"))).is_true()
	assert_bool(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX"))).is_true()
	player.set_health(player.get_max_health())
	player._invulnerable_ticks = 0
	player.take_damage(5, enemy.global_position)
	manager.play_sfx("enemy_warning")
	await get_tree().process_frame
	var muted_frames := await _capture_master_frames(0.06)
	var muted_peak := 0.0
	for frame in muted_frames:
		muted_peak = maxf(muted_peak, maxf(absf(frame.x), absf(frame.y)))
	assert_float(muted_peak).is_less(0.00001)

	room.free()
	await get_tree().process_frame
	manager.stop_all()
	manager.load_volumes()
	await get_tree().create_timer(0.15).timeout
