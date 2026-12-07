extends GdUnitTestSuite

const SCENE := "res://scenes/ui/contract_view.tscn"

var _view: ContractView
var _chosen: Array


func _contracts() -> Array:
	var catalog := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var by_id := {}
	for contract: Dictionary in catalog:
		by_id[contract["id"]] = contract
	return [by_id["move_speed_rare"], by_id["sword_gait_common"], by_id["float_fall_epic"]]


func before_test() -> void:
	_view = scene_runner(SCENE).scene() as ContractView
	_chosen = []
	_view.contract_chosen.connect(func(id: String) -> void: _chosen.append(id))
	_view.show_contracts(_contracts())


func _click(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		event.global_position = point
		_view.get_viewport().push_input(event, true)


func _touch(control: Control) -> void:
	var point := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.pressed = pressed
		event.position = point
		_view.get_viewport().push_input(event, true)


func test_three_cards_side_by_side_inside_screen() -> void:
	var screen := Rect2(0, 0, 320, 180)
	var previous_right := -1.0
	for index in 3:
		var card := _view.get_card_rect(index)
		assert_object(card).is_not_null()
		assert_bool(card.visible).is_true()
		var rect := card.get_global_rect()
		assert_float(rect.size.x).is_less_equal(96.0)
		assert_bool(screen.encloses(rect)).is_true()
		assert_float(rect.position.x).is_greater(previous_right)
		previous_right = rect.end.x
	assert_object(_view.get_card_rect(3)).is_null()


func test_cards_show_rarity_and_both_marks() -> void:
	assert_str(_view.get_card_text(0, "Rarity")).is_equal("罕见")
	assert_str(_view.get_card_text(1, "Rarity")).is_equal("普通")
	assert_str(_view.get_card_text(2, "Rarity")).is_equal("稀有")
	assert_str(_view.get_card_text(0, "Positive")).contains("移动速度 +12%")
	assert_str(_view.get_card_text(0, "Negative")).contains("起跳初速 -5%")
	assert_str(_view.get_card_text(1, "Positive")).contains("挥砍移速 +15%")
	assert_str(_view.get_card_text(1, "Negative")).is_equal("无负面")
	assert_str(_view.get_card_text(2, "Positive")).contains("下落重力 -16%")
	assert_str(_view.get_card_text(2, "Negative")).contains("移动速度 -6%")


func test_combat_effect_names_are_localized_and_formatted() -> void:
	_view.show_contracts([
		{
			"id": "crit_chance_epic",
			"rarity": "epic",
			"mark": {"id": "crit_chance_up", "kind": "sword", "effect": "player.crit_chance", "amount": 0.15},
			"negative_mark": null,
		},
		{
			"id": "max_health_common",
			"rarity": "common",
			"mark": {"id": "max_health_up", "kind": "general", "effect": "player.max_health", "amount": 0.1},
			"negative_mark": null,
		},
		{
			"id": "attack_speed_rare",
			"rarity": "rare",
			"mark": {"id": "attack_anticipation_down", "kind": "sword", "effect": "player.attack_anticipation_ticks", "amount": -0.15},
			"negative_mark": null,
		},
	])
	assert_str(_view.get_card_text(0, "Positive")).contains("暴击概率 +15%")
	assert_str(_view.get_card_text(1, "Positive")).contains("最大生命 +10%")
	assert_str(_view.get_card_text(2, "Positive")).contains("攻击前摇 -15%")
	for index in 3:
		assert_bool(_view.get_card_text(index, "Positive").contains("player.")).is_false()


func test_unknown_effect_falls_back_to_raw_key() -> void:
	_view.show_contracts([{
		"id": "custom",
		"rarity": "common",
		"mark": {"id": "x", "kind": "general", "effect": "player.unknown_stat", "amount": -0.05},
		"negative_mark": null,
	}])
	assert_str(_view.get_card_text(0, "Positive")).contains("player.unknown_stat -5%")
	assert_bool(_view.get_card_rect(1).visible).is_false()
	assert_bool(_view.choose(1)).is_false()


func test_choose_emits_once_and_rejects_repeats() -> void:
	assert_bool(_view.choose(0)).is_true()
	assert_array(_chosen).is_equal(["move_speed_rare"])
	assert_bool(_view.choose(0)).is_false()
	assert_bool(_view.choose(1)).is_false()
	assert_array(_chosen).is_equal(["move_speed_rare"])
	assert_bool(_view.is_choosable()).is_false()


func test_show_contracts_resets_choosable_state() -> void:
	assert_bool(_view.choose(2)).is_true()
	_view.show_contracts(_contracts())
	assert_bool(_view.is_choosable()).is_true()
	assert_bool(_view.choose(1)).is_true()
	assert_array(_chosen).is_equal(["float_fall_epic", "sword_gait_common"])


func test_out_of_range_index_is_rejected() -> void:
	assert_bool(_view.choose(3)).is_false()
	assert_bool(_view.choose(-1)).is_false()
	assert_array(_chosen).is_empty()
	assert_bool(_view.is_choosable()).is_true()


func test_click_and_touch_share_choose_path() -> void:
	_click(_view.get_card_rect(1))
	_click(_view.get_card_rect(1))
	_click(_view.get_card_rect(0))
	assert_array(_chosen).is_equal(["sword_gait_common"])

	_view.show_contracts(_contracts())
	_touch(_view.get_card_rect(2))
	assert_array(_chosen).is_equal(["sword_gait_common", "float_fall_epic"])
