extends GdUnitTestSuite

var _root: String
var _store: SettlementCoordinator


func before_test() -> void:
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	_root = temp.replace("\\", "/").path_join("title-ui-" + Crypto.new().generate_random_bytes(12).hex_encode())
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)
	_store = SettlementCoordinator.new(_root)
	assert_int(MetaSaveStore.new(_root).credit(0, "test", 24)).is_equal(OK)


func after_test() -> void:
	for file in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)


func _wait_for_input() -> void:
	for tick in SaveMenuView.INPUT_GRACE_TICKS + 1:
		await get_tree().physics_frame


func _press(control: Control) -> void:
	var event := InputEventScreenTouch.new()
	event.pressed = true
	control.gui_input.emit(event)


func test_title_navigation_and_collection_round_trip() -> void:
	var run := auto_free(load("res://scenes/run/run.tscn").instantiate()) as RunController
	run.set_save_root(_root)
	add_child(run)
	var title := run.get_node("TitleView") as TitleView
	assert_str(title.get_node("Main/Landscape").background).is_equal("camp")
	for button in ["BackgroundButton", "BgmButton"]:
		assert_bool(title.get_node("Main/" + button).visible).is_false()
	assert_bool(title.select_background("forest_lab")).is_false()
	assert_bool(title.select_bgm("variation_1")).is_false()
	await _wait_for_input()
	_press(title.get_node("Main/TechTreeButton"))
	var view := run.get_node("TechTreeView") as TechTreeView
	assert_bool(view.visible).is_true()
	assert_bool(title.visible).is_false()
	await _wait_for_input()
	_press(view.get_node("Main/Nodes/Node24"))
	assert_str(view.get_node("Main/Description").text).contains("正式音乐尚未收录（阶段 7 实装）")
	for id in [1, 2, 3, 7, 8, 16, 17, 18, 24, 25]:
		_press(view.get_node("Main/Nodes/Node%d" % id))
		_press(view.get_node("Main/Purchase"))
		assert_str(view.get_node("Main/Purchase/Fill/Label").text).is_equal("已购")
	_press(view.get_node("Main/BackButton"))
	assert_bool(title.visible).is_true()
	assert_bool(view.visible).is_false()
	assert_bool(title.get_node("Main/Playback").disabled).is_true()
	assert_str(title.get_node("Main/Playback").text).is_equal("曲目待收录")
	await _wait_for_input()
	for bg in ["ancient_forest", "baroque_hall", "forest_lab", "twilight_city", "camp"]:
		_press(title.get_node("Main/BackgroundButton"))
		assert_str(title.get_node("Main/Landscape").background).is_equal(bg)
		assert_str(_store.read_meta().envelope.payload.collection_prefs.selected_background).is_equal(bg)
	for track in ["variation_1", "variation_2", "variation_3", "default"]:
		_press(title.get_node("Main/BgmButton"))
		assert_str(_store.read_meta().envelope.payload.collection_prefs.selected_bgm).is_equal(track)
	assert_bool(title.select_background("twilight_city")).is_true()
	assert_bool(title.select_bgm("variation_2")).is_true()
	title.show_title(SettlementCoordinator.new(_root).read_meta())
	assert_str(title.get_node("Main/Landscape").background).is_equal("twilight_city")
	assert_str(title.get_node("Main/BgmButton/Fill/Label").text).contains("变奏二")
	await _wait_for_input()
	var settings := [false]
	title.settings_requested.connect(func(): settings[0] = true)
	_press(title.get_node("Main/SettingsButton"))
	assert_bool(settings[0]).is_true()


func test_mixed_gates_and_balance_refresh() -> void:
	var view := auto_free(TechTreeView.new()) as TechTreeView
	add_child(view)
	view.show_tree(_store)
	assert_int(view.get_node("Main/Nodes").get_child_count()).is_equal(25)
	for id in [2, 8, 15, 24]:
		view.select_node(id)
		assert_int(view.purchase_selected()).is_not_equal(OK)
	for id in [9, 10, 11, 12, 13]:
		view.select_node(id)
		assert_int(view.purchase_selected()).is_equal(OK)
	for id in [16, 17, 18]:
		view.select_node(id)
		assert_int(view.purchase_selected()).is_not_equal(OK)
	for id in [6, 18, 15, 19, 23]:
		view.select_node(id)
		assert_int(view.purchase_selected()).is_equal(OK)
		assert_int(view.purchase_selected()).is_not_equal(OK)
	assert_int(SettlementCoordinator.new(_root).read_meta().envelope.payload.meta_currency).is_equal(4)
	assert_str(view.get_node("Main/Balance").text).contains("4 M")
	view.select_node(25)
	assert_str(view.get_node("Main/Purchase/Fill/Label").text).is_equal("余额不足")


func test_skin_only_tints_body_and_respects_recruitment() -> void:
	var body := auto_free(AnimatedSprite2D.new()) as AnimatedSprite2D
	var weapon := AnimatedSprite2D.new()
	body.add_child(weapon)
	var colors := []
	assert_array(CharacterSkinCatalog.available_skins("lumi", [23])).is_empty()
	assert_array(CharacterSkinCatalog.available_skins("hermo", [])).is_equal(["default"])
	for character in ["hermo", "lina", "gnosis", "lumi"]:
		assert_array(CharacterSkinCatalog.available_skins(character, [13, 14, 15, 23])).is_equal(["default", "alternate"])
		assert_bool(CharacterSkinCatalog.apply_skin(body, character, "alternate")).is_true()
		assert_bool(body.self_modulate in colors).is_false()
		colors.append(body.self_modulate)
		assert_bool(body.self_modulate != Color.WHITE and body.modulate == Color.WHITE).is_true()
		assert_bool(weapon.self_modulate == Color.WHITE).is_true()
		assert_bool(CharacterSkinCatalog.apply_skin(body, character, "default")).is_true()
		assert_bool(body.self_modulate == Color.WHITE).is_true()
