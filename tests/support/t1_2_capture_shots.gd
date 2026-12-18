extends SceneTree

const OUT_DIR := "res://reports/t1_2_shots"


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var out_abs := ProjectSettings.globalize_path(OUT_DIR)
	DirAccess.make_dir_recursive_absolute(out_abs)

	# 1. 林海双端镜头、三套主题 HUD + 锁血徽章 + 危险提示与 (417,258) 弹心
	var room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	room.set_node_mode(true)
	room.configure_wave([Enemy.KIND_ELITE], [280.0])
	root.add_child(room)
	room.configure_scene_theme("l1_ancient")
	await _wait_frames(3)

	var camera := room.get_node("Camera") as FollowCamera
	var player := room.get_player()
	var hud := room.get_node("HealthHud") as HealthHud
	var controls := room.get_node("TouchControls") as TouchControls
	var settings := controls.get_node("Settings") as TouchSettings
	var pause := controls.get_node("PauseMenu") as PauseMenuView
	var cues := controls.get_node("DangerCues") as TouchDangerCues

	hud.set_currency(57)
	player.set_weapon_id("bow")
	hud.set_weapon(player.get_weapon_id())
	hud.set_route_progress(["combat", "event", "shop", "elite", "rest", "combat", "event", "boss"], 3)
	settings.get_node("Open").hide()

	# 1a. 镜头左端与右端
	camera.global_position.x = 320.0
	_sync_theme_art(room)
	await _capture(out_abs, "l1_forest_left.png")

	player.position = Vector2(1140.0, 314.0)
	camera.global_position.x = 960.0
	_sync_theme_art(room)
	await _capture(out_abs, "l1_forest_right.png")

	# 1b. 激活触屏可视化，等待真实精英进入冲锋前摇，叠加 (417,258) 弹心与静默锁血徽章
	player.position = Vector2(180.0, 314.0)
	camera.global_position.x = 320.0
	_sync_theme_art(room)

	var wake := InputEventScreenTouch.new()
	wake.index = 9
	wake.pressed = true
	wake.position = Vector2(84, 268)
	root.push_input(wake, true)
	var wake_up := InputEventScreenTouch.new()
	wake_up.index = 9
	wake_up.pressed = false
	wake_up.position = Vector2(84, 268)
	root.push_input(wake_up, true)

	var elite := room.get_enemy()
	for _tick in 120:
		await physics_frame
		if elite.is_charge_telegraph_active():
			break

	var proj := room.get_node("Projectiles").get_child(0) as EnemyProjectile
	proj.activate(Vector2(417.0, 258.0), Vector2.ZERO, 1, EnemyProjectile.DEFAULT_SIZE)

	settings.get_node("Menu/Music").value = 0.0
	settings.get_node("Menu/Sfx").value = 0.0
	if settings.haptics_enabled:
		settings.get_node("Menu/Haptics").pressed.emit()

	player.set_last_stand_charges(1)
	player.take_damage(player.get_health() + 2, Vector2(560, 314))

	# 冻结战斗推进与继承 PROCESS_MODE_ALWAYS 的提示节点，确保三套主题拍到同一帧的左右箭头、(417,258) 弹心与锁血徽章。
	room.set_process_mode(Node.PROCESS_MODE_DISABLED)
	cues.set_process(false)
	cues.process_mode = Node.PROCESS_MODE_DISABLED
	cues.show_directions(true, true, [Rect2(412, 255, 10, 6)])
	var expected_both: Array[int] = [-1, 1]
	assert(cues.get_active_directions() == expected_both, "Expected left/right danger cues [-1, 1]")

	for theme_id: String in UiThemeCatalog.IDS:
		settings.ui_theme = theme_id
		settings._apply_theme()
		hud.set_ui_theme(settings.theme)
		pause.theme = settings.theme
		await _capture(out_abs, "hud_%s.png" % theme_id)

	# 1c. 动态摇杆遮挡左锚点（右锚点保持原位并维持向右箭头）
	cues.stick_occlusion = Rect2(TouchDangerCues.CUE_ANCHORS[0] - Vector2(20, 20), Vector2(40, 40))
	cues.show_directions(true, true, [Rect2(412, 255, 10, 6)])
	var expected_right: Array[int] = [0, 1]
	assert(cues.get_active_directions() == expected_right, "Expected occluded left and right arrow [0, 1]")
	await _capture(out_abs, "cues_dynamic_occlusion.png")
	cues.stick_occlusion = Rect2()
	cues.show_directions(false, false, [])
	cues.process_mode = Node.PROCESS_MODE_INHERIT
	cues.set_process(true)
	proj.deactivate()
	room.set_process_mode(Node.PROCESS_MODE_INHERIT)

	# 1d. 三套主题暂停长文与设置面板
	var marks := []
	for i in 10:
		marks.append({"description": "长印记条目 %d：每次命中提升暴击与移速并维持节奏" % (i + 1)})
	pause.set_marks(marks, marks)
	pause.open()
	for theme_id: String in UiThemeCatalog.IDS:
		var theme := UiThemeCatalog.get_theme(theme_id)
		pause.theme = theme
		hud.set_ui_theme(theme)
		await _capture(out_abs, "pause_long_%s.png" % theme_id)
	pause.close()

	settings.open_menu()
	for theme_id: String in UiThemeCatalog.IDS:
		settings.theme = UiThemeCatalog.get_theme(theme_id)
		settings.ui_theme = theme_id
		settings._refresh_labels()
		await _capture(out_abs, "settings_%s.png" % theme_id)
	settings.close_menu()
	room.queue_free()
	await _wait_frames(2)

	# 2. 三套主题事件长文界面（含左图右文、滚动长文、素底异色选项）
	var ev := preload("res://scenes/ui/event_view.tscn").instantiate() as EventView
	root.add_child(ev)
	await _wait_frames(2)
	var state := RunState.new()
	state.health = 12
	state.currency = 88
	var fake_event := {
		"id": "t1_2_shot_probe",
		"title": "林海裂隙祭坛",
		"desc": "古生代林海的石碑上刻满勘察手记与旧纪元遗留的数据残片。".repeat(6),
		"choices": [
			{"label": "献祭一半生命换取古币（致死风险示例）", "cost": {"hp": 15}, "result": {"currency": 45}, "outcomes": []},
			{"label": "以 10 古币祈求正面印记", "cost": {"currency": 10}, "result": {"add_positive": true}, "outcomes": []},
			{"label": "静默观察并离开", "is_free": true, "cost": {}, "result": {}, "outcomes": []},
		],
	}
	ev._state = state
	ev._title.text = fake_event.title
	ev._description.text = fake_event.desc
	ev._choices = fake_event.choices
	ev._selected = 0
	ev.visible = true
	for theme_id: String in UiThemeCatalog.IDS:
		ev.apply_ui_theme(theme_id)
		await _capture(out_abs, "event_long_%s.png" % theme_id)
	ev.queue_free()
	await _wait_frames(2)

	print("T1_2_SHOTS_DONE dir=%s" % out_abs)
	quit(0)


func _sync_theme_art(room: BattleRoom) -> void:
	var art := room.get_node_or_null("ThemeArt") as RoomParallax
	if art != null:
		art.sync()


func _wait_frames(count: int) -> void:
	for _i in count:
		await process_frame


func _capture(out_abs: String, filename: String) -> void:
	await _wait_frames(2)
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var path := out_abs.path_join(filename)
	var err := image.save_png(path)
	print("SHOT file=%s size=%dx%d err=%d" % [filename, image.get_width(), image.get_height(), err])
