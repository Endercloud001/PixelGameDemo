extends GdUnitTestSuite

const PREF_PATH := "user://test-t1-2-prefs.cfg"


func after_test() -> void:
	get_tree().paused = false
	if FileAccess.file_exists(PREF_PATH):
		DirAccess.remove_absolute(PREF_PATH)


func _relative_luminance(color: Color) -> float:
	var channels := [color.r, color.g, color.b]
	var linear := []
	for value: float in channels:
		linear.append(value / 12.92 if value <= 0.03928 else pow((value + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


func _contrast_ratio(a: Color, b: Color) -> float:
	var la := _relative_luminance(a)
	var lb := _relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


func _collision_snapshot(room: BattleRoom) -> Array:
	var rows := []
	for path: String in ["Floor", "WallLeft", "WallRight", "Platform"]:
		var body := room.get_node(path) as StaticBody2D
		var shape_node := body.get_node("CollisionShape2D") as CollisionShape2D
		var rect_shape := shape_node.shape as RectangleShape2D
		rows.append([
			path, body.position, body.collision_layer, body.collision_mask,
			rect_shape.size, shape_node.one_way_collision,
		])
	return rows


func test_l1_ancient_tiles_integer_parallax_and_shared_geometry() -> void:
	var runner := scene_runner("res://scenes/rooms/room_01_scale2x.tscn")
	var room := runner.scene() as BattleRoom
	var baseline_collisions := _collision_snapshot(room)

	room.configure_scene_theme("l1_ancient")
	assert_str(room.get_theme_id()).is_equal("l1_ancient")
	assert_array(_collision_snapshot(room)).is_equal(baseline_collisions)

	var art := room.get_node_or_null("ThemeArt") as RoomParallax
	assert_object(art).is_not_null()
	if art == null:
		return
	for layer_name: String in ["WallLeftTiles", "WallRightTiles", "FloorTiles", "PlatformTiles"]:
		var layer := art.get_node_or_null(layer_name) as TileMapLayer
		assert_object(layer).is_not_null()
		assert_int(layer.get_used_cells().size()).is_greater(0)

	# 碰撞几何与原有可视色块对齐，正式瓦片覆盖全部地板/墙体/144px 平台。
	var floor_tiles := art.get_node("FloorTiles") as TileMapLayer
	var platform_tiles := art.get_node("PlatformTiles") as TileMapLayer
	assert_int(floor_tiles.get_used_cells().size()).is_equal(40)
	assert_vector(floor_tiles.position).is_equal(Vector2(0, 328))
	assert_int(platform_tiles.get_used_cells().size()).is_equal(6)
	assert_vector(platform_tiles.position).is_equal(Vector2(184, 244))
	for path: String in ["Floor/Visual", "WallLeft/Visual", "WallRight/Visual", "Platform/Visual"]:
		assert_bool((room.get_node(path) as CanvasItem).visible).is_false()

	var camera := room.get_node("Camera") as FollowCamera
	var far_layer := art.get_node("ParallaxFar") as Node2D
	var near_layer := art.get_node("ParallaxNear") as Node2D
	for cam_x: float in [320.0, 457.0, 960.0]:
		camera.global_position.x = cam_x
		art.sync()
		assert_bool(is_equal_approx(far_layer.position.x, roundf(far_layer.position.x))).is_true()
		assert_bool(is_equal_approx(near_layer.position.x, roundf(near_layer.position.x))).is_true()
		# 远/近景 1280px 拼接带始终覆盖当前 640px 视口 [cam_x - 320, cam_x + 320]。
		assert_float(far_layer.position.x).is_less_equal(cam_x - 320.0)
		assert_float(far_layer.position.x + 1280.0).is_greater_equal(cam_x + 320.0)
		assert_float(near_layer.position.x).is_less_equal(cam_x - 320.0)
		assert_float(near_layer.position.x + 1280.0).is_greater_equal(cam_x + 320.0)
	assert_float(far_layer.position.x).is_equal(480.0)
	assert_float(near_layer.position.x).is_equal(320.0)

	# 可落脚上缘亮色 (#b0c479) 相对远景/近景林海暗底清晰可辨。
	var edge_color := Color("#b0c479")
	assert_float(_contrast_ratio(edge_color, Color("#263641"))).is_greater_equal(4.5)
	assert_float(_contrast_ratio(edge_color, Color("#24403b"))).is_greater_equal(4.5)

	# 首次切回默认主题时释放 ThemeArt 并恢复色块外观，不留孤儿节点。
	room.configure_scene_theme(RoomTheme.DEFAULT)
	await get_tree().process_frame
	assert_str(room.get_theme_id()).is_equal(RoomTheme.DEFAULT)
	assert_object(room.get_node_or_null("ThemeArt")).is_null()
	for path: String in ["Floor/Visual", "WallLeft/Visual", "WallRight/Visual", "Platform/Visual"]:
		assert_bool((room.get_node(path) as CanvasItem).visible).is_true()
	assert_array(_collision_snapshot(room)).is_equal(baseline_collisions)

	# 第二次切回林海主题仍能完整重新装配且几何不变。
	room.configure_scene_theme("l1_ancient")
	assert_str(room.get_theme_id()).is_equal("l1_ancient")
	assert_object(room.get_node_or_null("ThemeArt")).is_not_null()
	assert_array(_collision_snapshot(room)).is_equal(baseline_collisions)


func test_ui_themes_default_c_preserves_existing_and_keeps_identical_layout_and_hotzones() -> void:
	var settings := scene_runner("res://scenes/ui/touch_settings.tscn").scene() as TouchSettings
	settings.load_preferences(PREF_PATH)
	assert_str(settings.ui_theme).is_equal("theme_c")
	assert_str(UiThemeCatalog.read_preference(PREF_PATH)).is_equal("theme_c")

	for kept_id: String in ["theme_a", "theme_b"]:
		var cfg := ConfigFile.new()
		cfg.set_value("controls", "ui_theme", kept_id)
		cfg.save(PREF_PATH)
		settings.load_preferences(PREF_PATH)
		assert_str(settings.ui_theme).is_equal(kept_id)
		assert_str(UiThemeCatalog.read_preference(PREF_PATH)).is_equal(kept_id)

	var event_view := scene_runner("res://scenes/ui/event_view.tscn").scene() as EventView
	var pause_view := auto_free(PauseMenuView.new()) as PauseMenuView
	add_child(pause_view)
	pause_view.show()

	var baseline_settings := {}
	var baseline_pause := {}
	var baseline_event := {}
	for theme_id: String in UiThemeCatalog.IDS:
		var theme := UiThemeCatalog.get_theme(theme_id)
		settings.theme = theme
		pause_view.theme = theme
		event_view.apply_ui_theme(theme_id)
		await get_tree().process_frame

		assert_object(theme.default_font).is_same(UiFont.FONT)
		assert_int(theme.default_font_size).is_equal(UiFont.SIZE_NORMAL)

		var s_rects := {}
		for node: Node in settings.get_node("Menu").get_children():
			if node is Control:
				s_rects[node.name] = (node as Control).get_global_rect()
		var p_rects := {}
		for node: Node in pause_view.get_node("Choices").get_children():
			p_rects[node.name] = (node as Control).get_global_rect()
		p_rects["Scroll"] = pause_view.get_node("Scroll").get_global_rect()
		var e_rects := {
			"Title": event_view.get_node("Screen/Title").get_global_rect(),
			"Illustration": event_view.get_node("Screen/Illustration").get_global_rect(),
			"Story": event_view.get_node("Screen/Story").get_global_rect(),
			"Status": event_view.get_node("Screen/Status").get_global_rect(),
			"Confirm": event_view.get_node("Modal/Confirm").get_global_rect(),
			"Cancel": event_view.get_node("Modal/Cancel").get_global_rect(),
			"Continue": event_view.get_node("Result/Continue").get_global_rect(),
		}
		if baseline_settings.is_empty():
			baseline_settings = s_rects
			baseline_pause = p_rects
			baseline_event = e_rects
		else:
			assert_dict(s_rects).is_equal(baseline_settings)
			assert_dict(p_rects).is_equal(baseline_pause)
			assert_dict(e_rects).is_equal(baseline_event)


func test_wcag_contrast_no_text_overflow_and_no_misclick_across_all_three_themes() -> void:
	for theme_id: String in UiThemeCatalog.IDS:
		var pal: Array = UiThemeCatalog.COLORS[theme_id]
		var tones: Array = UiThemeCatalog.EVENT_TONES[theme_id]
		var bg := Color(pal[0])
		bg.a = 1.0
		var card := Color(pal[1])
		var trim := Color(pal[2])
		var body := Color(pal[3])
		var card_txt := Color(pal[4])
		var selected_card := card.lerp(trim, 0.08)

		assert_float(_contrast_ratio(body, bg)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(card_txt, card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(card_txt, selected_card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(tones[0], card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(tones[1], card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(tones[0], selected_card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(tones[1], selected_card)).is_greater_equal(4.5)
		assert_float(_contrast_ratio(trim, bg)).is_greater_equal(4.5)

	assert_float(_contrast_ratio(HealthHud.LAST_STAND_FLASH_COLOR, Color("#240d2c"))).is_greater_equal(4.5)

	# HUD 在 3 格与正常血量下均不溢出或与古币文字重叠。
	var room := scene_runner("res://scenes/rooms/room_01_scale2x.tscn").scene() as BattleRoom
	var hud := room.get_node("HealthHud") as HealthHud
	hud.set_currency(999)
	hud.set_weapon("dual_blades")
	hud.set_route_progress(["combat", "event", "shop", "elite", "rest", "combat", "event", "boss"], 3)
	var bar := hud.get_node("Bar") as Control
	var health_label := hud.get_node("Lives/HealthCount") as Label
	var currency_label := bar.get_node("Currency") as Label
	var route_box := bar.get_node("Route") as Control
	var weapon_label := bar.get_node("Weapon") as Label
	var pause_btn := bar.get_node("Pause") as Button
	await get_tree().process_frame
	assert_float(health_label.get_global_rect().end.x).is_less_equal(currency_label.get_global_rect().position.x)
	assert_float(currency_label.get_global_rect().end.x).is_less_equal(route_box.get_global_rect().position.x)
	assert_float(route_box.get_global_rect().end.x).is_less_equal(weapon_label.get_global_rect().position.x)
	assert_float(weapon_label.get_global_rect().end.x).is_less_equal(pause_btn.get_global_rect().position.x)

	# 长文事件 + 素底异字色 + 保护帧/弹窗防误触。
	var run_fixture := preload("res://tests/support/run_scene_fixture.gd")
	var run := scene_runner(auto_free(run_fixture.instantiate())).scene() as RunController
	run.start_run(1)
	var route := run.get_route()
	for idx in 3:
		assert_bool(run.select_node(0, idx)).is_true()
		if route[idx].type == RouteGenerator.TYPE_SHOP:
			assert_bool(run.submit_shop_leave()).is_true()
		else:
			var battle := run.get_current_room()
			battle.parameters.edit("enemy.death_fade_ticks", 2)
			for enemy in battle.get_enemies():
				enemy.notify_contact_landed()
				enemy.take_damage(enemy.get_max_health(), battle.get_player().position)
			for _tick in 240:
				if run.is_awaiting_contract():
					break
				await get_tree().physics_frame
			assert_bool(run.choose_contract(0)).is_true()
	assert_bool(run.select_node(0, 3)).is_true()
	var ev := run.get_event_view()
	var long_story := "古生代林海的石碑上刻满勘察手记与旧纪元遗留的数据残片。".repeat(8)
	ev.get_node("Screen/Story/Description").text = long_story
	await get_tree().process_frame
	var story_box := ev.get_node("Screen/Story") as ScrollContainer
	var c0 := ev.get_choice_button(0)
	var c1 := ev.get_choice_button(1)
	assert_float(story_box.get_global_rect().end.y).is_less_equal(c0.get_global_rect().position.y)
	assert_bool(c0.get_global_rect().intersects(c1.get_global_rect())).is_false()
	assert_bool(c1.color == ev.get_card_color()).is_true()
	assert_bool(ev.get_choice_text_color(0) != ev.get_choice_text_color(1)).is_true()

	# 暂停长文与触摸划出防误触。
	var pause := room.get_node("TouchControls/PauseMenu") as PauseMenuView
	var many_marks := []
	for i in 12:
		many_marks.append({"description": "长印记条目 %d：连续命中后提升暴击与移速并维持节奏" % i})
	pause.set_marks(many_marks, many_marks)
	pause.open()
	await get_tree().process_frame
	var details := pause.get_node("Scroll/Details") as Label
	var scroll := pause.get_node("Scroll") as ScrollContainer
	assert_float(details.size.x).is_less_equal(scroll.size.x)
	var picked := []
	pause.return_to_title_requested.connect(func(): picked.append("title"))
	var resume_btn := pause.get_node("Choices/Resume") as Button
	var press := InputEventScreenTouch.new()
	press.index = 0
	press.pressed = true
	press.position = resume_btn.get_global_rect().get_center()
	pause.handle_touch(press, press.position)
	var drag_off := InputEventScreenDrag.new()
	drag_off.index = 0
	drag_off.position = Vector2(500, 200)
	pause.handle_touch(drag_off, drag_off.position)
	var release := InputEventScreenTouch.new()
	release.index = 0
	release.pressed = false
	release.position = drag_off.position
	pause.handle_touch(release, release.position)
	assert_array(picked).is_empty()
	assert_bool("手柄" in pause.key_help(false) or "手柄" in pause.key_help(true)).is_false()


func test_danger_cues_telegraph_occlusion_417_258_and_silent_no_haptic_last_stand() -> void:
	assert_float(_contrast_ratio(ChargeTelegraph.OUTLINE_COLOR, ChargeTelegraph.EDGE_COLOR)).is_greater_equal(14.0)

	var room := scene_runner("res://scenes/rooms/room_01_scale2x.tscn").scene() as BattleRoom
	var controls := room.get_node("TouchControls") as TouchControls
	var settings := controls.get_node("Settings") as TouchSettings
	settings.load_preferences(PREF_PATH)

	# 激活触屏模式以便 DangerCues 可见。
	var wake := InputEventScreenTouch.new()
	wake.index = 9
	wake.pressed = true
	wake.position = Vector2(84, 268)
	get_viewport().push_input(wake, true)
	var release_wake := InputEventScreenTouch.new()
	release_wake.index = 9
	release_wake.pressed = false
	release_wake.position = Vector2(84, 268)
	get_viewport().push_input(release_wake, true)

	var cues := controls.get_node("DangerCues") as TouchDangerCues
	assert_bool(cues.visible).is_true()

	# 核对提示框严格在所有热区与 (417,258) 弹心之外，且不被左右双拇指圆遮挡。
	var layout := controls.layout
	var dir_layout := load("res://scenes/ui/touch_direction_layout.tres") as TouchControlLayout
	var hotzones := [
		layout.jump_button,
		layout.attack_button,
		dir_layout.move_left_button,
		dir_layout.jump_button,
		dir_layout.move_right_button,
		dir_layout.attack_button,
		Rect2(0, 180, 320, 180),
		Rect2(0, 0, 640, 40),
	]
	var bullet_417 := Rect2(417 - 5, 258 - 3, 10, 6)
	for zone: Rect2 in hotzones:
		assert_bool(zone.intersects(bullet_417)).is_false()
	for idx in 2:
		var cue_rect := TouchDangerCues.get_cue_rect(idx)
		assert_bool(cue_rect.intersects(bullet_417)).is_false()
		for zone: Rect2 in hotzones:
			assert_bool(cue_rect.intersects(zone)).is_false()
		# 左右双拇指圆（半径 64px 居中于摇杆与跳跃/攻击热区）完全不遮挡两组箭头。
		var cue_center := cue_rect.get_center()
		assert_float(cue_center.distance_to(layout.joystick_center)).is_greater(64.0 + 16.0)
		assert_float(cue_center.distance_to(layout.jump_button.get_center())).is_greater(64.0 + 16.0)
		assert_float(cue_center.distance_to(layout.attack_button.get_center())).is_greater(64.0 + 16.0)

	# 1. 静止无预警 -> 无箭头
	cues.show_directions(false, false, [])
	assert_array(cues.get_active_directions()).is_empty()
	# 2. 左向来袭 -> [-1, -1]
	cues.show_directions(true, false, [])
	assert_array(cues.get_active_directions()).is_equal([-1, -1])
	# 3. 右向来袭 -> [1, 1]
	cues.show_directions(false, true, [])
	assert_array(cues.get_active_directions()).is_equal([1, 1])
	# 4. 左右同时来袭 -> [-1, 1]
	cues.show_directions(true, true, [])
	assert_array(cues.get_active_directions()).is_equal([-1, 1])

	# 5. (417, 258) 弹心在安全区，不遮挡任一箭头；弹体穿过左锚点时只隐藏左位，右位不跳位。
	cues.show_directions(true, true, [bullet_417])
	assert_array(cues.get_active_directions()).is_equal([-1, 1])
	var occlude_left := Rect2(TouchDangerCues.CUE_ANCHORS[0] - Vector2(4, 4), Vector2(8, 8))
	cues.show_directions(true, true, [occlude_left])
	assert_array(cues.get_active_directions()).is_equal([0, 1])
	# 6. 动态摇杆遮罩压到左锚点时，只隐藏左位、右位保持在 (464,124) 不跳位。
	cues.stick_occlusion = occlude_left
	cues.show_directions(true, true, [])
	assert_array(cues.get_active_directions()).is_equal([0, 1])
	cues.stick_occlusion = Rect2()

	# 7. 单按攻击与双按移动+攻击期间输入不丢失且不触发提示拦截。
	var source := room.get_player().get_input_source()
	var move_press := InputEventScreenTouch.new()
	move_press.index = 1
	move_press.pressed = true
	move_press.position = Vector2(118, 268)
	get_viewport().push_input(move_press, true)
	var atk_press := InputEventScreenTouch.new()
	atk_press.index = 2
	atk_press.pressed = true
	atk_press.position = layout.attack_button.get_center()
	get_viewport().push_input(atk_press, true)
	var state := source.poll(10)
	assert_float(state.move_axis).is_greater(0.2)
	assert_bool(state.attack_held).is_true()

	# 8. 静音与关闭震动后触发锁血：音频保持静音、震动关闭，锁血视觉闪光与徽章仍清晰可见。
	settings.get_node("Menu/Music").value = 0.0
	settings.get_node("Menu/Sfx").value = 0.0
	if settings.haptics_enabled:
		settings.get_node("Menu/Haptics").pressed.emit()
	assert_bool(AudioServer.is_bus_mute(AudioServer.get_bus_index("Music"))).is_true()
	assert_bool(AudioServer.is_bus_mute(AudioServer.get_bus_index("SFX"))).is_true()
	assert_bool(settings.haptics_enabled).is_false()

	var player := room.get_player()
	player.set_last_stand_charges(1)
	assert_bool(player.take_damage(player.get_health() + 5, Vector2(400, 314))).is_true()
	assert_int(player.get_health()).is_equal(1)
	var hud := room.get_node("HealthHud") as HealthHud
	assert_bool(hud.is_last_stand_flashing()).is_true()
	assert_bool(hud.is_last_stand_badge_visible()).is_true()
	assert_str(hud.get_last_stand_badge_text()).is_equal("锁血 0")
