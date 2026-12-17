extends GdUnitTestSuite

const Fixture = preload("res://tests/support/run_scene_fixture.gd")
var path := "user://test-pause-%d.cfg" % Time.get_ticks_usec()


func after_test() -> void:
	get_tree().paused = false
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)


func test_legacy_preferences_and_theme_cycle() -> void:
	var settings = scene_runner("res://scenes/ui/touch_settings.tscn").scene()
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "direction_buttons", true)
	cfg.save(path)
	settings.load_preferences(path)
	assert_bool(settings.direction_buttons).is_true()
	assert_str(settings.ui_theme).is_equal("theme_c")
	assert_float(settings.music_volume).is_equal(0.8)
	assert_float(settings.sfx_volume).is_equal(0.8)
	assert_bool(settings.dynamic_joystick).is_false()
	assert_bool(settings.haptics_enabled).is_true()
	assert_float(settings.button_opacity).is_equal(0.85)
	for id in ["theme_a", "theme_b", "theme_c"]:
		settings.get_node("Menu/Theme").pressed.emit()
		settings.load_preferences(path)
		assert_str(settings.ui_theme).is_equal(id)
		assert_object(settings.theme.default_font).is_same(UiFont.FONT)
		assert_int(settings.theme.default_font_size).is_equal(16)
	var calls := []
	settings.codex_requested.connect(func(): calls.append("codex"))
	settings.get_node("Menu/Codex").pressed.emit()
	assert_array(calls).contains_exactly(["codex"])


func test_independent_audio_and_touch_round_trip() -> void:
	var settings = scene_runner("res://scenes/ui/touch_settings.tscn").scene()
	settings.load_preferences(path)
	settings.get_node("Menu/Music").value = 0.5
	settings.get_node("Menu/Sfx").value = 0.0
	settings.get_node("Menu/Dynamic").pressed.emit()
	settings.get_node("Menu/Haptics").pressed.emit()
	settings.get_node("Menu/Opacity").value = 0.4
	settings.load_preferences(path + ".missing")
	settings.load_preferences(path)
	assert_bool(settings.dynamic_joystick).is_true()
	assert_bool(settings.haptics_enabled).is_false()
	assert_bool(is_equal_approx(settings.button_opacity, 0.4)).is_true()
	var music := AudioServer.get_bus_index("Music")
	var sfx := AudioServer.get_bus_index("SFX")
	assert_bool(is_equal_approx(AudioServer.get_bus_volume_db(music), linear_to_db(0.5))).is_true()
	assert_bool(AudioServer.is_bus_mute(sfx)).is_true()
	assert_bool(is_nan(AudioServer.get_bus_volume_db(sfx))).is_false()
	settings.get_node("Menu/Sfx").value = 0.8
	assert_bool(AudioServer.is_bus_mute(sfx)).is_false()


func test_battle_hud_and_pause_flow() -> void:
	var run := scene_runner(auto_free(Fixture.instantiate())).scene() as RunController
	run.start_run(11)
	run.select_node(0, 0)
	var room := run.get_current_room()
	var hud = room.get_node("HealthHud")
	var bar = hud.get_node("Bar")
	assert_float(bar.size.y).is_equal(40.0)
	hud.set_currency(57)
	hud.set_weapon("bow")
	assert_str(bar.get_node("Currency").text).contains("57")
	assert_str(bar.get_node("Weapon").text).contains("弓")
	assert_str(hud.get_health_text()).contains(" / ")
	assert_int(bar.get_node("Route").get_child_count()).is_equal(8)
	hud.set_route_progress(["combat","event","shop","elite","rest","combat","event","boss"], 4)
	assert_bool(bar.get_node("Route").get_child(4).get_node("Current").visible).is_true()
	assert_bool(bar.get_node("Route").get_child(0).get_node("Current").visible).is_false()
	var menu = room.get_node("TouchControls/PauseMenu")
	var calls := []
	hud.pause_requested.connect(func(): calls.append("pause"))
	menu.resume_requested.connect(func(): calls.append("resume"))
	menu.settings_requested.connect(func(): calls.append("settings"))
	menu.return_to_title_requested.connect(func(): calls.append("title"))
	bar.get_node("Pause").pressed.emit()
	assert_bool(get_tree().paused).is_true()
	assert_bool(menu.visible).is_true()
	await get_tree().process_frame
	assert_bool(menu.get_global_rect().encloses(menu.get_node("Choices").get_global_rect())).is_true()
	assert_bool(menu.get_global_rect().encloses(menu.get_node("Scroll").get_global_rect())).is_true()
	menu.set_marks([{"description":"加速"}], [{"description":"减速"}])
	menu.get_node("Choices/Marks").pressed.emit()
	assert_str(menu.get_node("Scroll/Details").text).contains("馈赠").contains("加速").contains("残响").contains("减速")
	menu.get_node("Choices/Keys").pressed.emit()
	var desktop_help: String = menu.get_node("Scroll/Details").text
	assert_str(desktop_help).contains("键鼠").contains("空格").contains("鼠标左键").contains("ESC")
	assert_bool("手柄" in desktop_help or "A 确认" in desktop_help or "B 返回" in desktop_help).is_false()
	var touch_help: String = menu.key_help(true)
	assert_str(touch_help).contains("触屏").contains("摇杆").contains("右上角暂停")
	assert_bool("手柄" in touch_help or "键鼠" in touch_help).is_false()
	menu.get_node("Choices/Rules").pressed.emit()
	assert_str(menu.get_node("Scroll/Details").text).contains("净化").contains("锁血").contains("重选")
	menu.get_node("Choices/Settings").pressed.emit()
	var settings = room.get_node("TouchControls/Settings")
	settings.load_preferences(path)
	assert_bool(settings.is_menu_open()).is_true()
	_touch(Vector2(456, 132), true)
	_touch(Vector2(456, 132), false)
	assert_bool(is_equal_approx(settings.music_volume, 0.5)).is_true()
	settings.close_menu()
	menu.get_node("Choices/Resume").pressed.emit()
	assert_bool(get_tree().paused).is_false()
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	get_viewport().push_input(escape)
	assert_bool(menu.visible).is_true()
	menu.get_node("Choices/Title").pressed.emit()
	assert_array(calls).contains_exactly(["pause", "settings", "resume", "pause", "title"])
	assert_bool(get_tree().paused).is_false()
	assert_object(run.get_run_state()).is_null()



func test_touch_pause_and_dynamic_stick() -> void:
	var room := scene_runner("res://scenes/rooms/room_01.tscn").scene() as BattleRoom
	var controls := room.get_node("TouchControls") as TouchControls
	var settings := controls.get_node("Settings") as TouchSettings
	settings.load_preferences(path)
	settings.get_node("Menu/Dynamic").pressed.emit()
	settings.get_node("Menu/Opacity").value = 0.35
	assert_bool(is_equal_approx(controls.get_node("Visual").modulate.a, 0.35)).is_true()
	var source := room.get_player().get_input_source()
	_touch(Vector2(220, 230), true)
	assert_float(source.poll(1).move_axis).is_equal(0.0)
	var drag := InputEventScreenDrag.new()
	drag.position = Vector2(290, 230)
	get_viewport().push_input(drag, true)
	assert_float(source.poll(2).move_axis).is_equal(1.0)
	_touch(Vector2(290, 230), false)
	for expected in [true, false]:
		_touch(Vector2(600, 20), true)
		_touch(Vector2(600, 20), false)
		assert_bool(get_tree().paused).is_equal(expected)


func _touch(point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.position = point
	event.pressed = pressed
	get_viewport().push_input(event, true)
