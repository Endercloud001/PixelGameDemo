extends GdUnitTestSuite

## 点击类小游戏（阶段 5 T4a，G4 接缝 3）：
## `RunController` 正常事件入口 → 记忆翻牌 / 21 点 / 5x5 扫雷 → 保底或顶档二选一 → 一次提交写 `event_result`。
##
## 覆盖：3 款小游戏的同种子确定性布局、点击/键盘/触屏三通道、翻牌锁输入与踩雷保底档、
## 40 G 截断预显与 36 G 契约三选一、扫雷标旗模式切换、棋盘与待领牌中断后的同种子重玩，
## 以及阶段 4 旧 `v2` 存档迁移至 `v3` 后可读。

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const SLOT := 1
const MINIGAME_CHOICE := 0
const FLOOR_TWO := 1
const FLOOR_THREE := 2
const MEMORY_EVENT := "card_rack"
const BLACKJACK_EVENT := "dealer_corner"
const MINESWEEPER_EVENT := "buried_wire"

var _root: String
var _run: RunController
var _last_seed := 0
var _last_floor := -1
var _last_node := -1


func before_test() -> void:
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	_root = temp.replace("\\", "/").path_join("run-click-minigame-" + Crypto.new().generate_random_bytes(12).hex_encode())
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)
	_spawn()


func after_test() -> void:
	_run.free()
	for file_name in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)
	EventCatalog.clear_cache()
	MinigameRegistry.reset()


func _spawn() -> void:
	_run = RUN_SCENE.instantiate() as RunController
	_run.set_save_root(_root)
	add_child(_run)


func _read() -> Dictionary:
	var record := RunSaveCodec.store(_root, SLOT).read()
	assert_int(record.status).is_equal(SaveStore.Status.OK)
	return record.envelope


## 确认前冷启：丢掉进程内会话，只从磁盘既得快照恢复。
func _reload() -> void:
	_run.free()
	_spawn()
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)


func _timing() -> Dictionary:
	return {"total_seconds": 0.0, "battle_seconds": 0.0, "non_battle_seconds": 0.0}


func _event_node(route: Array, floor_index: int) -> int:
	for index in RouteGenerator.NODES_PER_FLOOR:
		if RouteGenerator.node_at(route, floor_index, index)["type"] == RouteGenerator.TYPE_EVENT:
			return index
	return -1


## 在地图指定楼层的事件节点上造一份可冷启的 `event_choice` 存档，避免打完整层战斗。
func _start_at_event(
	seed_value: int, event_id: String, floor_index: int, extra: Dictionary = {},
) -> void:
	var route := RouteGenerator.generate(seed_value)
	var node_index := _event_node(route, floor_index)
	assert_int(node_index).is_greater_equal(0)
	_last_seed = seed_value
	_last_floor = floor_index
	_last_node = node_index
	var snapshot := {
		"run_start_snapshot": RunContent.opening([9, 10, 11, 12]),
		"seed_value": seed_value, "floor_index": floor_index, "node_index": node_index,
		"weapon_id": "longsword", "initial_weapon_id": "longsword",
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": event_id},
		"seen_event_ids": [event_id],
		"node_option_pending": true, "option_consumed": true,
		"floors_cleared": floor_index,
		"health": 30, "currency": 99,
	}
	snapshot.merge(extra, true)
	var state := RunState.from_snapshot(snapshot, route)
	var record := RunSaveCodec.encode(
		SLOT, "click-minigame-run", RunSaveCodec.EVENT_CHOICE, 1, state, [], _timing()
	)
	assert_int(RunSaveCodec.store(_root, SLOT).write(record)).is_equal(OK)
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_str(_run.get_run_state().current_event()["id"]).is_equal(event_id)


func _open_choice() -> MinigamePanel:
	assert_bool(_run.submit_event_choice(MINIGAME_CHOICE)).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(_run.get_event_view().visible).is_false()
	assert_bool(_run.get_event_minigame_view().visible).is_true()
	var panel := _run.get_event_minigame_view().get_panel()
	assert_object(panel).is_not_null()
	return panel


func _memory_flip() -> MemoryFlipPanel:
	var panel := _open_choice() as MemoryFlipPanel
	assert_object(panel).is_not_null()
	return panel


func _blackjack() -> BlackjackPanel:
	var panel := _open_choice() as BlackjackPanel
	assert_object(panel).is_not_null()
	return panel


func _minesweeper() -> MinesweeperPanel:
	var panel := _open_choice() as MinesweeperPanel
	assert_object(panel).is_not_null()
	return panel


func _ticks(count: int) -> void:
	for _index in count:
		await get_tree().physics_frame


func _click(target: Control) -> void:
	var point := target.get_global_rect().get_center()
	# 先移动指针建立悬停控件，再按/抬左键：与真实桌面点击的事件序列一致。
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	_run.get_viewport().push_input(motion, true)
	_push_mouse(target, MOUSE_BUTTON_LEFT, true)
	_push_mouse(target, MOUSE_BUTTON_LEFT, false)


func _press_only(target: Control, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_push_mouse(target, button, true)


## 右键插旗：必须按/抬成对推送，否则 GUI 焦点会卡在这一格，后续点击都落到它身上。
func _right_press(target: Control) -> void:
	_push_mouse(target, MOUSE_BUTTON_RIGHT, true)
	_push_mouse(target, MOUSE_BUTTON_RIGHT, false)


## 合成的鼠标事件必须带按键掩码，否则 `Button` 会把它当作无效事件忽略。
func _push_mouse(target: Control, button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	if pressed:
		event.button_mask = (
			MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT
		)
	event.position = target.get_global_rect().get_center()
	event.global_position = event.position
	_run.get_viewport().push_input(event, true)


func _tap(target: Control) -> void:
	var point := target.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventScreenTouch.new()
		event.index = 0
		event.position = point
		event.pressed = pressed
		_run.get_viewport().push_input(event, true)


func _press_key(keycode: Key) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = keycode
		event.pressed = pressed
		_run.get_viewport().push_input(event, true)


func _ids(values: Array) -> Array:
	return values.map(func(entry: Dictionary) -> String: return str(entry["id"]))


func _partner_index(pairs: Array, index: int) -> int:
	for other in pairs.size():
		if other != index and pairs[other] == pairs[index]:
			return other
	return -1


func _pair_indices(pairs: Array, pair_id: int) -> Array:
	var result: Array = []
	for index in pairs.size():
		if pairs[index] == pair_id:
			result.append(index)
	return result


func _untouched_index(panel: MemoryFlipPanel) -> int:
	var taken := panel.get_face_up_indices()
	for index in MemoryFlipPanel.CELL_COUNT:
		if not taken.has(index):
			return index
	return -1


func _clear_board(panel: MemoryFlipPanel) -> void:
	var pairs := panel.get_pair_ids()
	for pair_id in MemoryFlipPanel.PAIR_COUNT:
		var indices := _pair_indices(pairs, pair_id)
		if panel.flip(indices[0]):
			assert_bool(panel.flip(indices[1])).is_true()
		# 最后一对翻完就结算，不再走物理帧，保留奖励屏的抬手宽限期给调用方验证。
		if not panel.is_finished():
			await _ticks(MemoryFlipPanel.MATCH_LOCK_TICKS + 1)


## 找一发「你天生 21 点、庄家不是」的种子，用来走通顶档二选一。
func _natural_blackjack_seed() -> int:
	for seed_value in range(1, 600):
		var route := RouteGenerator.generate(seed_value)
		var node_index := _event_node(route, FLOOR_TWO)
		if node_index < 0:
			continue
		var puzzle := MinigameSession.derive_puzzle_seed(
			seed_value, FLOOR_TWO, node_index, BLACKJACK_EVENT, "deal"
		)
		var deck := BlackjackPanel.shuffled_deck(puzzle)
		var player := [deck[0], deck[2]]
		var dealer := [deck[1], deck[3]]
		if BlackjackPanel.is_natural(player) and not BlackjackPanel.is_natural(dealer):
			return seed_value
	return -1


func test_click_minigames_are_registered_and_open_through_the_event_entry() -> void:
	assert_bool(MinigameRegistry.has(MinigameRegistry.MEMORY_FLIP_ID)).is_true()
	assert_bool(MinigameRegistry.has(MinigameRegistry.BLACKJACK_ID)).is_true()
	assert_bool(MinigameRegistry.has(MinigameRegistry.MINESWEEPER_ID)).is_true()

	_start_at_event(11, MEMORY_EVENT, FLOOR_TWO)
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	var memory := _memory_flip()
	assert_bool(memory is MemoryFlipPanel).is_true()
	assert_int(memory.get_pair_ids().size()).is_equal(16)
	# 小游戏期间存档相位不前进，也没有新增断点。
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)

	_start_at_event(11, BLACKJACK_EVENT, FLOOR_TWO)
	var blackjack := _blackjack()
	assert_bool(blackjack is BlackjackPanel).is_true()
	assert_int(blackjack.get_deck().size()).is_equal(BlackjackPanel.DECK_SIZE)

	_start_at_event(11, MINESWEEPER_EVENT, FLOOR_THREE)
	var minesweeper := _minesweeper()
	assert_bool(minesweeper is MinesweeperPanel).is_true()
	assert_int(MinesweeperPanel.CELL_COUNT).is_equal(25)
	assert_bool(minesweeper.has_placed_mines()).is_false()


func test_event_data_maps_every_click_minigame_to_fallback_and_top_tier() -> void:
	var expected := {
		MEMORY_EVENT: [MinigameRegistry.MEMORY_FLIP_ID, 4],
		BLACKJACK_EVENT: [MinigameRegistry.BLACKJACK_ID, 5],
		MINESWEEPER_EVENT: [MinigameRegistry.MINESWEEPER_ID, 2],
	}
	for event_id: String in expected:
		var event := EventCatalog.find(event_id)
		assert_dict(event).is_not_empty()
		var choice: Dictionary = event["choices"][MINIGAME_CHOICE]
		var minigame := EventCatalog.minigame_config(choice)
		assert_str(str(minigame["id"])).is_equal(expected[event_id][0])
		var tiers: Array = minigame["tiers"]
		assert_int(tiers.size()).is_equal(expected[event_id][1])
		# 保底档 0 分必中，顶档必须落在最后一档且是 40 G 现金 / 36 G 契约二选一。
		assert_int(int(tiers[0]["min_score"])).is_zero()
		assert_bool(tiers[0].has("result")).is_true()
		assert_bool(tiers.back().has("top")).is_true()
		assert_int(EventCatalog.minigame_top_cash(choice)).is_equal(40)
		assert_int(int(tiers.back()["top"]["contract"])).is_equal(36)
		# 小游戏选项本身不带资源代价，也不是免费出口。
		assert_dict(choice["cost"]).is_empty()
		assert_bool(choice["is_free"]).is_false()
		# 0 分必定落在保底档，最高分必定落在顶档。
		assert_int(EventCatalog.minigame_tier_index(choice, 0)).is_zero()
		assert_int(EventCatalog.minigame_tier_index(choice, int(tiers.back()["min_score"])))\
			.is_equal(tiers.size() - 1)


func test_same_seed_replays_identical_layouts_for_all_three_games() -> void:
	# 记忆翻牌：同一种子同一副牌，重开与冷启都不变。
	_start_at_event(21, MEMORY_EVENT, FLOOR_TWO)
	var memory := _memory_flip()
	var pairs := memory.get_pair_ids()
	for pair_id in MemoryFlipPanel.PAIR_COUNT:
		assert_int(pairs.count(pair_id)).is_equal(2)
	assert_bool(_run.abandon_event_minigame()).is_true()
	assert_array(_memory_flip().get_pair_ids()).is_equal(pairs)
	_reload()
	assert_array(_memory_flip().get_pair_ids()).is_equal(pairs)

	# 21 点：同一副整牌、同一发牌顺序。
	_start_at_event(21, BLACKJACK_EVENT, FLOOR_TWO)
	var blackjack := _blackjack()
	var deck := blackjack.get_deck()
	assert_int(deck.size()).is_equal(BlackjackPanel.DECK_SIZE)
	assert_array(blackjack.get_player_cards()).is_equal([deck[0], deck[2]])
	assert_array(blackjack.get_dealer_cards()).is_equal([deck[1], deck[3]])
	assert_bool(_run.abandon_event_minigame()).is_true()
	assert_array(_blackjack().get_deck()).is_equal(deck)
	_reload()
	assert_array(_blackjack().get_deck()).is_equal(deck)

	# 扫雷：同种子 + 同首点必得同一张雷图，且首点绝不是雷。
	_start_at_event(21, MINESWEEPER_EVENT, FLOOR_THREE)
	var minesweeper := _minesweeper()
	assert_bool(minesweeper.reveal(12)).is_true()
	var mines := minesweeper.get_mine_indices()
	assert_int(mines.size()).is_equal(MinesweeperPanel.MINE_COUNT)
	assert_bool(mines.has(12)).is_false()
	assert_int(minesweeper.get_revealed_count()).is_greater_equal(1)
	assert_bool(_run.abandon_event_minigame()).is_true()
	var again := _minesweeper()
	assert_bool(again.has_placed_mines()).is_false()
	assert_bool(again.reveal(12)).is_true()
	assert_array(again.get_mine_indices()).is_equal(mines)
	_reload()
	var cold := _minesweeper()
	assert_bool(cold.reveal(12)).is_true()
	assert_array(cold.get_mine_indices()).is_equal(mines)


func test_memory_flip_click_keyboard_and_lock_prevent_double_flips() -> void:
	_start_at_event(33, MEMORY_EVENT, FLOOR_TWO)
	var panel := _memory_flip()
	var pairs := panel.get_pair_ids()
	var partner := _partner_index(pairs, 0)
	assert_int(partner).is_greater_equal(0)

	# 只抬起不按下：什么都不发生（结束一局后的抬手同样不会翻牌）。
	_push_mouse(panel.get_node("Card0") as Control, MOUSE_BUTTON_LEFT, false)
	assert_array(panel.get_face_up_indices()).is_empty()
	# 左键按下翻第一张。
	_press_only(panel.get_node("Card0") as Control)
	assert_array(panel.get_face_up_indices()).is_equal([0])
	_push_mouse(panel.get_node("Card0") as Control, MOUSE_BUTTON_LEFT, false)
	assert_array(panel.get_face_up_indices()).is_equal([0])

	# 方向键移动焦点到配对的另一张，Enter 等价于点击。
	_move_focus_by_keys(panel, partner)
	assert_int(panel.get_focus_index()).is_equal(partner)
	_press_key(KEY_ENTER)
	assert_int(panel.get_matched_count()).is_equal(2)
	assert_int(panel.get_moves()).is_equal(1)
	# 翻开两张后短暂锁输入：锁内第三次翻牌被吞掉，锁结束后恢复。
	assert_bool(panel.is_input_locked()).is_true()
	var third := _untouched_index(panel)
	assert_int(third).is_greater_equal(0)
	assert_bool(panel.flip(third)).is_false()
	assert_bool(panel.flip(third)).is_false()
	await _ticks(MemoryFlipPanel.MATCH_LOCK_TICKS + 1)
	assert_bool(panel.is_input_locked()).is_false()
	assert_bool(panel.flip(third)).is_true()
	assert_array(panel.get_face_up_indices()).has_size(3)

	# 触屏与左键等价。
	var touch_index := _untouched_index(panel)
	_tap(panel.get_node("Card%d" % touch_index) as Control)
	assert_array(panel.get_face_up_indices()).has_size(4)


func _move_focus_by_keys(panel: MemoryFlipPanel, target: int) -> void:
	var columns := MemoryFlipPanel.COLUMNS
	for _guard in MemoryFlipPanel.CELL_COUNT * 2:
		var current := panel.get_focus_index()
		if current == target:
			return
		var current_column := current % columns
		var target_column := target % columns
		if current_column != target_column:
			_press_key(KEY_RIGHT if target_column > current_column else KEY_LEFT)
		else:
			_press_key(KEY_DOWN if target / columns > current / columns else KEY_UP)


## 开局 16 张必须统一显示背面「牌」，配对成功后两张要立刻切到变暗的已配对态。
func test_memory_flip_starts_face_down_and_dims_matched_pairs() -> void:
	_start_at_event(33, MEMORY_EVENT, FLOOR_TWO)
	var panel := _memory_flip()
	for index in MemoryFlipPanel.CELL_COUNT:
		assert_str(_face_text(panel, index)).override_failure_message(
			"第 %d 张牌开局不是背面文字" % index
		).is_equal(MemoryFlipPanel.BACK_TEXT)
		assert_bool(_card_color(panel, index).is_equal_approx(MinigameUi.CARD_BACK_COLOR))\
			.override_failure_message("第 %d 张牌开局不是背面配色" % index).is_true()
	var pairs := panel.get_pair_ids()
	var partner := _partner_index(pairs, 0)
	assert_int(partner).is_greater_equal(0)
	assert_bool(panel.flip(0)).is_true()
	assert_bool(panel.flip(partner)).is_true()
	assert_int(panel.get_matched_count()).is_equal(2)
	for index in [0, partner]:
		assert_bool(_card_color(panel, index).is_equal_approx(MinigameUi.CARD_MATCH_COLOR))\
			.override_failure_message("第 %d 张牌配对后没有变暗" % index).is_true()
		assert_str(_face_text(panel, index)).is_equal(str(pairs[index] + 1))
		assert_bool(panel.get_face_up_indices().has(index)).is_true()
	# 其余牌仍是背面，不泄露牌面。
	assert_str(_face_text(panel, _untouched_index(panel))).is_equal(MemoryFlipPanel.BACK_TEXT)


func _card_color(panel: MemoryFlipPanel, index: int) -> Color:
	return (panel.get_node("Card%d" % index) as ColorRect).color


func _face_text(panel: MemoryFlipPanel, index: int) -> String:
	return (panel.get_node("Card%d/Face" % index) as Label).text


func test_memory_flip_perfect_clear_reaches_top_tier_and_blocks_the_release_click() -> void:
	_start_at_event(41, MEMORY_EVENT, FLOOR_TWO)
	var panel := _memory_flip()
	await _clear_board(panel)
	assert_bool(panel.is_finished()).is_true()
	assert_int(panel.get_moves()).is_equal(MemoryFlipPanel.PAIR_COUNT)
	assert_int(panel.score()).is_equal(MemoryFlipPanel.MAX_SCORE)

	var view := _run.get_event_minigame_view()
	assert_bool(view.is_showing_top()).is_true()
	assert_str(view.get_cash_text()).contains("标称 40 G")
	assert_str(view.get_cash_text()).contains("实际到账 40 G")
	assert_str(view.get_contract_text()).contains("36 G")
	# 结束瞬间的抬手不会顺带确认下一屏：宽限期内点现金仍留在二选一。
	_click(view.get_node("Top/Cash") as Control)
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_str(_run.get_event_minigame_session().top_branch).is_equal("")
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.is_awaiting_minigame()).is_true()

	# 契约分支：选定后才出示三张匹配当前武器且互不重复的候选。
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	assert_bool(_run.is_awaiting_event_contract()).is_true()
	var candidates := _run.get_event_contracts()
	assert_int(candidates.size()).is_equal(ContractDraft.DRAW_SIZE)
	var expected := MinigameSession.draw_contracts_for(
		_last_seed, _last_floor, _last_node, MEMORY_EVENT, "play", "longsword"
	)
	assert_array(_ids(candidates)).is_equal(_ids(expected))
	assert_bool(_run.get_node("ContractView").get_node("ConflictDialog").visible).is_false()


func test_blackjack_settles_once_and_maps_hands_to_fallback_tiers() -> void:
	# 键盘：方向键在两个宽按钮间切换焦点，Enter 出招（等价于点击「要牌」）。
	_start_at_event(51, BLACKJACK_EVENT, FLOOR_TWO)
	var panel := _blackjack()
	_press_key(KEY_RIGHT)
	assert_int(panel.get_focus_button()).is_equal(1)
	_press_key(KEY_LEFT)
	assert_int(panel.get_focus_button()).is_zero()
	_press_key(KEY_ENTER)
	assert_int(panel.get_player_cards().size()).is_equal(3)

	# 鼠标/触屏：按下「要牌」多一张牌，抬起不再触发第二张。
	_start_at_event(51, BLACKJACK_EVENT, FLOOR_TWO)
	panel = _blackjack()
	_press_only(panel.get_node("Hit") as Control)
	assert_int(panel.get_player_cards().size()).is_equal(3)
	_push_mouse(panel.get_node("Hit") as Control, MOUSE_BUTTON_LEFT, false)
	assert_int(panel.get_player_cards().size()).is_equal(3)

	# 「停牌」宽按钮直接点击即结算，庄家亮牌并按 17 点停牌。
	_start_at_event(52, BLACKJACK_EVENT, FLOOR_TWO)
	var stander := _blackjack()
	_press_only(stander.get_node("Stand") as Control)
	_push_mouse(stander.get_node("Stand") as Control, MOUSE_BUTTON_LEFT, false)
	assert_bool(stander.is_finished()).is_true()
	assert_bool(stander.is_dealer_revealed()).is_true()
	assert_bool(stander.are_buttons_enabled()).is_false()

	# 一路要牌到 17 点再停牌：结算只发生一次。
	_start_at_event(51, BLACKJACK_EVENT, FLOOR_TWO)
	panel = _blackjack()
	while not panel.is_finished() and panel.get_player_total() < 17:
		assert_bool(panel.hit()).is_true()
	if not panel.is_finished():
		assert_bool(panel.stand()).is_true()
	assert_bool(panel.is_finished()).is_true()
	var outcome := panel.get_outcome()
	assert_int(outcome).is_greater_equal(BlackjackPanel.OUTCOME_BUST)
	assert_int(outcome).is_less_equal(BlackjackPanel.OUTCOME_BLACKJACK)
	assert_bool(panel.is_dealer_revealed()).is_true()
	if panel.get_player_total() > 21:
		assert_int(outcome).is_equal(BlackjackPanel.OUTCOME_BUST)
	elif panel.get_dealer_total() > 21 or panel.get_player_total() > panel.get_dealer_total():
		assert_int(outcome).is_equal(BlackjackPanel.OUTCOME_WIN)
	elif panel.get_player_total() == panel.get_dealer_total():
		assert_int(outcome).is_equal(BlackjackPanel.OUTCOME_PUSH)
	else:
		assert_int(outcome).is_equal(BlackjackPanel.OUTCOME_LOSE)
	# 结算只会发生一次：两个宽按钮都不再出招。
	assert_bool(panel.hit()).is_false()
	assert_bool(panel.stand()).is_false()
	var view := _run.get_event_minigame_view()
	if outcome == BlackjackPanel.OUTCOME_BLACKJACK:
		# 天生 21 点落在顶档二选一。
		assert_bool(view.is_showing_top()).is_true()
		await _ticks(MinigameView.GRACE_TICKS + 1)
		assert_bool(_run.choose_event_top_reward("cash")).is_true()
	else:
		assert_bool(view.is_showing_reward()).is_true()
		assert_str(view.get_reward_text()).contains("成绩 %d 分" % outcome)
		assert_bool(_run.confirm_event_minigame_reward()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_equal(outcome)
	assert_int(int(receipt["minigame"]["tier"])).is_equal(outcome)
	assert_str(receipt["minigame"]["id"]).is_equal(MinigameRegistry.BLACKJACK_ID)


func test_blackjack_natural_21_reaches_the_top_tier_two_choice() -> void:
	var seed_value := _natural_blackjack_seed()
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, BLACKJACK_EVENT, FLOOR_TWO)
	var panel := _blackjack()
	assert_bool(BlackjackPanel.is_natural(panel.get_player_cards())).is_true()
	assert_bool(panel.stand()).is_true()
	assert_int(panel.get_outcome()).is_equal(BlackjackPanel.OUTCOME_BLACKJACK)
	var view := _run.get_event_minigame_view()
	assert_bool(view.is_showing_top()).is_true()
	assert_str(view.get_cash_text()).contains("实际到账 40 G")
	await _ticks(MinigameView.GRACE_TICKS + 1)
	var before := _run.get_run_state().currency
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	var state := _run.get_run_state()
	assert_int(state.currency).is_equal(before + 40)
	assert_int(state.event_income_this_floor).is_equal(40)
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.get_event_view().get_node("Result").visible).is_true()
	# 顶档现金仍受每层 70 G / 本局 150 G 截断，这里只记录本次到账。
	assert_int(int(_read()["payload"]["run_state"]["current_event_state"]["result"]["currency_granted"])).is_equal(40)


func test_top_tier_cash_preview_shows_floor_and_run_cap_before_choice() -> void:
	var seed_value := _natural_blackjack_seed()
	assert_int(seed_value).is_greater(0)
	# 同层已收 50 G：标称 40 G 只能实际到账 20 G。
	_start_at_event(seed_value, BLACKJACK_EVENT, FLOOR_TWO, {
		"event_income_this_floor": 50, "event_income_total": 50,
	})
	var panel := _blackjack()
	assert_bool(panel.stand()).is_true()
	var view := _run.get_event_minigame_view()
	assert_bool(view.is_showing_top()).is_true()
	assert_str(view.get_cash_text()).contains("标称 40 G")
	assert_str(view.get_cash_text()).contains("实际到账 20 G")

	# 本层额度用尽：选择前显示 0 G，确认后不发货币。
	_start_at_event(seed_value, BLACKJACK_EVENT, FLOOR_TWO, {
		"event_income_this_floor": 70, "event_income_total": 70,
	})
	panel = _blackjack()
	assert_bool(panel.stand()).is_true()
	view = _run.get_event_minigame_view()
	assert_str(view.get_cash_text()).contains("实际到账 0 G")
	var before := _run.get_run_state().currency
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	assert_int(_run.get_run_state().currency).is_equal(before)
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["currency_granted"])).is_zero()
	assert_bool(receipt["income_capped"]).is_true()


func test_minesweeper_flag_mode_switches_tap_between_flag_and_reveal() -> void:
	_start_at_event(61, MINESWEEPER_EVENT, FLOOR_THREE)
	var panel := _minesweeper()
	assert_bool(panel.is_flag_mode()).is_false()
	# 桌面右键插旗，不揭格、也不布雷。
	_right_press(panel.get_node("Cell0") as Control)
	assert_array(panel.get_flagged_indices()).is_equal([0])
	assert_bool(panel.has_placed_mines()).is_false()
	# 触屏标旗模式：点一下开关（触屏走同一个按下入口），之后点击只插旗不再揭格。
	_tap(panel.get_node("FlagMode") as Control)
	assert_bool(panel.is_flag_mode()).is_true()
	assert_str((panel.get_node("FlagMode/Label") as Label).text).contains("开")
	_tap(panel.get_node("Cell1") as Control)
	assert_array(panel.get_flagged_indices()).is_equal([0, 1])
	_tap(panel.get_node("Cell2") as Control)
	assert_array(panel.get_flagged_indices()).is_equal([0, 1, 2])
	# 旗数上限等于雷数：第四面旗被拒。
	_tap(panel.get_node("Cell3") as Control)
	assert_int(panel.flag_count()).is_equal(MinesweeperPanel.MINE_COUNT)
	assert_bool(panel.is_revealed(3)).is_false()
	# 关掉标旗模式后点击恢复揭格；插旗的格子仍然拒绝揭格。
	_click(panel.get_node("FlagMode") as Control)
	assert_bool(panel.is_flag_mode()).is_false()
	_tap(panel.get_node("Cell1") as Control)
	assert_bool(panel.is_revealed(1)).is_false()
	_tap(panel.get_node("Cell4") as Control)
	assert_bool(panel.is_revealed(4)).is_true()
	assert_bool(panel.has_placed_mines()).is_true()
	assert_int(panel.get_mine_indices().size()).is_equal(MinesweeperPanel.MINE_COUNT)
	# 撤旗后再揭格。
	_right_press(panel.get_node("Cell1") as Control)
	assert_array(panel.get_flagged_indices()).is_equal([0, 2])
	_tap(panel.get_node("Cell1") as Control)
	assert_bool(panel.is_revealed(1)).is_true()


func test_minesweeper_mine_hit_is_fallback_and_full_clear_is_top_tier() -> void:
	# 踩雷：进保底档（0 分），立刻停下不再接受点击。
	_start_at_event(62, MINESWEEPER_EVENT, FLOOR_THREE)
	var panel := _minesweeper()
	assert_bool(panel.reveal(12)).is_true()
	var mines := panel.get_mine_indices()
	assert_int(mines.size()).is_equal(MinesweeperPanel.MINE_COUNT)
	var mine: int = mines[0]
	assert_bool(panel.reveal(mine)).is_true()
	assert_bool(panel.is_finished()).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	assert_str(_run.get_event_minigame_view().get_reward_text()).contains("成绩 0 分")
	assert_bool(panel.reveal(0)).is_false()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_zero()
	assert_int(int(receipt["minigame"]["tier"])).is_zero()

	# 全揭安全格：进顶档二选一（22 分）。
	_start_at_event(62, MINESWEEPER_EVENT, FLOOR_THREE)
	var clean := _minesweeper()
	assert_bool(clean.reveal(12)).is_true()
	var pattern := clean.get_mine_indices()
	for index in MinesweeperPanel.CELL_COUNT:
		if not pattern.has(index):
			clean.reveal(index)
	assert_bool(clean.is_finished()).is_true()
	assert_int(clean.get_revealed_count()).is_equal(MinesweeperPanel.SAFE_COUNT)
	var view := _run.get_event_minigame_view()
	assert_bool(view.is_showing_top()).is_true()
	assert_str(view.get_cash_text()).contains("实际到账 40 G")
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	assert_int(_run.get_event_contracts().size()).is_equal(ContractDraft.DRAW_SIZE)


func test_interrupted_board_and_pending_contract_replay_the_same_seed() -> void:
	_start_at_event(71, MEMORY_EVENT, FLOOR_TWO)
	var panel := _memory_flip()
	var pairs := panel.get_pair_ids()
	assert_bool(panel.flip(0)).is_true()
	# 中途放弃：回到同一事件选项，不消耗选项、不写档。
	assert_bool(_run.abandon_event_minigame()).is_true()
	assert_bool(_run.get_event_view().visible).is_true()
	assert_bool(_run.get_run_state().is_node_option_pending()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	var reopened := _memory_flip()
	assert_array(reopened.get_pair_ids()).is_equal(pairs)
	# 棋盘进度不跨会话：重开是同一副牌的全新一局。
	assert_array(reopened.get_face_up_indices()).is_empty()
	assert_int(reopened.get_moves()).is_zero()

	# 确认前冷启：回到同一 `event_choice`，同一种子重玩同一副牌。
	_reload()
	var cold := _memory_flip()
	assert_array(cold.get_pair_ids()).is_equal(pairs)
	cold.flip(0)
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)

	# 冷启后要重玩到同一奖励分支，才能再见到同一组三张候选。
	assert_bool(_run.abandon_event_minigame()).is_true()
	var replay := _memory_flip()
	await _clear_board(replay)
	assert_bool(_run.get_event_minigame_view().is_showing_top()).is_true()
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	var candidates := _run.get_event_contracts()
	assert_int(candidates.size()).is_equal(ContractDraft.DRAW_SIZE)
	# 待领牌留在会话内，不写 `contract_draft` 相位，也不写候选。
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	assert_array(_read()["payload"]["offered_contracts"]).is_empty()

	# 待领牌中断：冷启后回到事件选项，重玩到同一分支得到同一组候选。
	_reload()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	var again := _memory_flip()
	await _clear_board(again)
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	assert_array(_ids(_run.get_event_contracts())).is_equal(_ids(candidates))

	# 最终确认只提交一次：写 `event_result`，候选清空，印记恰好一枚。
	var contract_view := _run.get_node("ContractView")
	assert_bool(contract_view.choose(0)).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	assert_array(_read()["payload"]["offered_contracts"]).is_empty()
	assert_int(_run.get_run_state().positive_marks.size()).is_equal(1)
	assert_int(int(_read()["schema_version"])).is_equal(3)


func test_stage4_v2_archives_still_decode_after_migration() -> void:
	assert_int(RunSaveCodec.RUN_SLOT_SCHEMA_VERSION).is_equal(3)
	var route := RouteGenerator.generate(11)
	var node_index := _event_node(route, FLOOR_TWO)
	assert_int(node_index).is_greater_equal(0)
	# 阶段 4 的 v2 存档没有小游戏字段：第 2 层的共享事件照样可读、选项顺序不变。
	var snapshot := {
		"seed_value": 11, "floor_index": FLOOR_TWO, "node_index": node_index,
		"weapon_id": "longsword", "initial_weapon_id": "longsword",
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": "rain_well"},
		"seen_event_ids": ["blood_scale", "rain_well"],
		"node_option_pending": true, "option_consumed": true,
		"floors_cleared": FLOOR_TWO, "health": 30, "currency": 99,
	}
	var state := RunState.from_snapshot(snapshot, route)
	var record := RunSaveCodec.encode(
		SLOT, "stage4-run", RunSaveCodec.EVENT_CHOICE, 7, state, [], _timing()
	)
	record.schema_version = 2
	var decoded := RunSaveCodec.decode(record, SLOT)
	assert_int(decoded["error"]).is_equal(OK)
	var restored: RunState = decoded["state"]
	assert_str(restored.current_event()["id"]).is_equal("rain_well")
	assert_array(restored.event_choices().map(
		func(choice: Dictionary) -> String: return choice["id"]
	)).is_equal(["drink", "draw", "leave"])

	# 阶段 4 的 event_result 回执（无 minigame 键）仍可解码并保留资源。
	var result_snapshot := snapshot.duplicate(true)
	result_snapshot["node_option_pending"] = false
	result_snapshot["node_settled"] = true
	result_snapshot["current_event_state"] = {
		"event_id": "rain_well", "choice_index": 0,
		"result": {
			"currency_granted": 0, "currency_spent": 10, "health_delta": 10,
			"income_capped": false, "result": {"heal": 10}, "cost": {"currency": 10},
		},
	}
	var result_state := RunState.from_snapshot(result_snapshot, route)
	var result_record := RunSaveCodec.encode(
		SLOT, "stage4-run", RunSaveCodec.EVENT_RESULT, 8, result_state, [], _timing()
	)
	result_record.schema_version = 2
	var result_decoded := RunSaveCodec.decode(result_record, SLOT)
	assert_int(result_decoded["error"]).is_equal(OK)
	assert_bool((result_decoded["state"] as RunState).has_event_result()).is_true()

	# 小游戏提交后按当前版本保存回执。
	_start_at_event(71, MEMORY_EVENT, FLOOR_TWO)
	var panel := _memory_flip()
	await _clear_board(panel)
	await _ticks(MinigameView.GRACE_TICKS + 1)
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	var envelope := _read()
	assert_int(int(envelope["schema_version"])).is_equal(3)
	assert_str(envelope["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	var receipt: Dictionary = envelope["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_equal(MemoryFlipPanel.MAX_SCORE)
	assert_str(receipt["minigame"]["top_choice"]).is_equal("cash")


func test_panels_stay_inside_the_640x360_viewport_and_the_240px_board_limit() -> void:
	var view := _run.get_event_minigame_view()
	var host := view.get_node("Board/PanelHost") as Control
	var host_rect := host.get_global_rect()
	var viewport := (view.get_node("Background") as Control).get_global_rect()
	var abandon_rect := (view.get_node("Board/Abandon") as Control).get_global_rect()
	assert_bool(host_rect.is_equal_approx(Rect2(20, 112, 600, 240))).is_true()
	assert_bool(viewport.is_equal_approx(Rect2(0, 0, 640, 360))).is_true()
	assert_bool(abandon_rect.is_equal_approx(Rect2(480, 12, 140, 36))).is_true()
	assert_bool(viewport.encloses(host_rect)).is_true()
	assert_bool(not host_rect.intersects(abandon_rect)).is_true()

	for event_id: String in [MEMORY_EVENT, BLACKJACK_EVENT, MINESWEEPER_EVENT, "stack_sort_stall", "klotski_box"]:
		var floor_index := FLOOR_THREE if event_id == MINESWEEPER_EVENT else FLOOR_TWO
		_start_at_event(11, event_id, floor_index)
		var panel_rect := _open_choice().get_global_rect()
		assert_bool(panel_rect.has_area() and host_rect.encloses(panel_rect))\
			.override_failure_message("%s 面板超出小游戏宿主" % event_id).is_true()
		assert_bool(_run.abandon_event_minigame()).is_true()
		await get_tree().process_frame

	assert_float(_board_extent(MemoryFlipPanel.COLUMNS, MemoryFlipPanel.CARD_SIZE, MemoryFlipPanel.CARD_GAP))\
		.is_less_equal(240.0)
	assert_float(_board_extent(MinesweeperPanel.COLUMNS, MinesweeperPanel.CELL_SIZE, MinesweeperPanel.CELL_GAP))\
		.is_less_equal(240.0)


func _board_extent(columns: int, cell_size: float, gap: float) -> float:
	return columns * cell_size + (columns - 1) * gap
