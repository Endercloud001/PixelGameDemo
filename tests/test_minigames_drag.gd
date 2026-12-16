extends GdUnitTestSuite

## 事件内拖动类小游戏专项（阶段 5 T4b，G4 接缝 3）：
## 从正常 `RunController` 事件入口进入 `stack_sort` / `klotski`，覆盖同种子确定性局面、
## 拖放吸附与非法落点回退、前后台暂停清理手势、抬手不误触下一屏奖励、保底与顶档结算、
## 以及确认前冷启同种子重玩。

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const SLOT := 1
const FLOOR_INDEX := 1
const EVENT_CHOICE_INDEX := 0
const STACK_EVENT := "stack_sort_stall"
const KLOTSKI_EVENT := "klotski_box"
const DRAG_STEP := 32.0

var _root: String
var _run: RunController


func before_test() -> void:
	EventCatalog.reload_catalog()
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	_root = temp.replace("\\", "/").path_join("run-drag-" + Crypto.new().generate_random_bytes(12).hex_encode())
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


## 在地图第 2 层事件节点上造一份可冷启的 `event_choice` 存档，避免为用例打完整层战斗。
func _start_at_event(seed_value: int, event_id: String) -> void:
	var route := RouteGenerator.generate(seed_value)
	var node_index := _event_node(route, FLOOR_INDEX)
	assert_int(node_index).is_greater_equal(0)
	var state := RunState.from_snapshot({
		"run_start_snapshot": RunContent.opening([9, 10, 11, 12]),
		"seed_value": seed_value, "floor_index": FLOOR_INDEX, "node_index": node_index,
		"weapon_id": "longsword", "initial_weapon_id": "longsword",
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": event_id},
		"seen_event_ids": [event_id],
		"node_option_pending": true, "option_consumed": true,
		"floors_cleared": 1, "health": 30, "currency": 60,
	}, route)
	var record := RunSaveCodec.encode(
		SLOT, "drag-run", RunSaveCodec.EVENT_CHOICE, 1, state, [], _timing()
	)
	assert_int(RunSaveCodec.store(_root, SLOT).write(record)).is_equal(OK)
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()


func _stage(event_id: String) -> MinigamePanel:
	assert_bool(_run.submit_event_choice(EVENT_CHOICE_INDEX)).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(_run.get_event_view().visible).is_false()
	assert_bool(_run.get_event_minigame_view().visible).is_true()
	var panel := _run.get_event_minigame_view().get_panel()
	assert_object(panel).is_not_null()
	var session := _run.get_event_minigame_session()
	assert_object(session).is_not_null()
	assert_str(session.event_id).is_equal(event_id)
	return panel


## 找一份能让 `klotski` 抽到指定预设局面的种子（局面池按 puzzle_seed 取模）。
func _klotski_seed_for_preset(preset: int) -> int:
	for seed_value in range(1, 400):
		var route := RouteGenerator.generate(seed_value)
		var node_index := _event_node(route, FLOOR_INDEX)
		if node_index < 0:
			continue
		var puzzle_seed := MinigameSession.derive_puzzle_seed(
			seed_value, FLOOR_INDEX, node_index, KLOTSKI_EVENT, "slide"
		)
		if posmod(puzzle_seed, KlotskiMinigame.PRESETS.size()) == preset:
			return seed_value
	return -1


## 从一列顶端按下并拖到目标点；`to` 传列中心即合法落点，传空白区即非法落点。
func _stack_drag(panel: StackSortMinigame, source: int, to: Vector2) -> void:
	var start := panel._column_rect(source).get_center()
	panel.pointer_down(start, 0)
	panel.pointer_move(start + Vector2(0, -DRAG_STEP))
	panel.pointer_up(to)


func _stack_tap(panel: StackSortMinigame, column: int) -> void:
	var point := panel._column_rect(column).get_center()
	panel.pointer_down(point, 0)
	panel.pointer_up(point)


func _stack_key(board: Array) -> String:
	var rows := PackedStringArray()
	for column: Array in board:
		var parts := PackedStringArray()
		for block: Variant in column:
			parts.append(str(int(block)))
		rows.append("-".join(parts))
	return "/".join(rows)


func _stack_solved(board: Array) -> bool:
	for column: Array in board:
		if column.is_empty():
			return false
		for block: Variant in column:
			if int(block) != int(column[0]):
				return false
	return true


## 与面板同规则的广度优先求解；返回最短解法（每次 [源列, 目标列]）。
func _solve_stack(board: Array) -> Array:
	var start: Array = []
	for column: Array in board:
		start.append(column.duplicate())
	if _stack_solved(start):
		return []
	var seen := {_stack_key(start): true}
	var queue: Array = [[start, []]]
	var head := 0
	while head < queue.size():
		var entry: Array = queue[head]
		head += 1
		var state: Array = entry[0]
		var path: Array = entry[1]
		for source in StackSortMinigame.COLUMN_COUNT:
			if (state[source] as Array).is_empty():
				continue
			for target in StackSortMinigame.COLUMN_COUNT:
				if target == source:
					continue
				if (state[target] as Array).size() >= StackSortMinigame.CAPACITY:
					continue
				var next: Array = []
				for column: Array in state:
					next.append(column.duplicate())
				(next[target] as Array).append((next[source] as Array).pop_back())
				var key := _stack_key(next)
				if seen.has(key):
					continue
				seen[key] = true
				var next_path: Array = (path as Array).duplicate()
				next_path.append([source, target])
				if _stack_solved(next):
					return next_path
				queue.append([next, next_path])
	return []


func _move_cursor(panel: StackSortMinigame, column: int) -> void:
	while panel._cursor != column:
		panel.handle_key(KEY_LEFT if panel._cursor > column else KEY_RIGHT)


## 用「方向键移列 + 回车选中/放下」执行一组走法。
func _keyboard_moves(panel: StackSortMinigame, moves: Array) -> void:
	for move: Array in moves:
		_move_cursor(panel, int(move[0]))
		assert_bool(panel.handle_key(KEY_ENTER)).is_true()
		_move_cursor(panel, int(move[1]))
		assert_bool(panel.handle_key(KEY_ENTER)).is_true()


func test_catalog_registers_both_drag_minigames_on_all_floors() -> void:
	assert_bool(MinigameRegistry.has(MinigameRegistry.STACK_SORT_ID)).is_true()
	assert_bool(MinigameRegistry.has(MinigameRegistry.KLOTSKI_ID)).is_true()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EventCatalog.PATH))
	assert_str("\n".join(EventCatalog.validate(data))).is_empty()
	for event_id in [STACK_EVENT, KLOTSKI_EVENT]:
		var event := EventCatalog.find(event_id)
		assert_bool(event.is_empty()).is_false()
		assert_int(int(event["floor_min"])).is_equal(1)
		assert_int(int(event["floor_max"])).is_equal(3)
		var choice: Dictionary = event["choices"][EVENT_CHOICE_INDEX]
		var minigame: Dictionary = choice["minigame"]
		assert_bool(MinigameRegistry.has(str(minigame["id"]))).is_true()
		var top: Dictionary = (minigame["tiers"] as Array)[-1]["top"]
		assert_int(int(top["cash"])).is_equal(40)
		assert_int(int(top["contract"])).is_equal(36)


func test_same_seed_rebuilds_the_same_stack_sort_and_klotski_puzzles_after_cold_restart() -> void:
	_start_at_event(41, STACK_EVENT)
	var stack := _stage(STACK_EVENT) as StackSortMinigame
	assert_object(stack).is_not_null()
	var stack_key := stack.get_state_key()
	assert_bool(stack.is_solved()).is_false()
	assert_int(stack.get_par()).is_greater(0)
	var stack_puzzle_seed := _run.get_event_minigame_session().puzzle_seed

	_reload()
	var replay := _stage(STACK_EVENT) as StackSortMinigame
	assert_int(_run.get_event_minigame_session().puzzle_seed).is_equal(stack_puzzle_seed)
	assert_str(replay.get_state_key()).is_equal(stack_key)

	_start_at_event(73, KLOTSKI_EVENT)
	var klotski := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	assert_object(klotski).is_not_null()
	var klotski_key := klotski.get_state_key()
	assert_int(klotski.get_pieces_snapshot().size()).is_greater_equal(5)
	assert_bool(klotski.is_solved()).is_false()
	_reload()
	var klotski_replay := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	assert_str(klotski_replay.get_state_key()).is_equal(klotski_key)


func test_stack_sort_drag_snaps_to_the_target_column_and_illegal_drops_revert() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	var before := panel.get_board_snapshot()
	assert_int((before[0] as Array).size()).is_equal(StackSortMinigame.BLOCKS_PER_COLOR)

	# 合法拖放：源列顶端色块叠到有空位的目标列。
	var moved_color := int((before[0] as Array).back())
	_stack_drag(panel, 0, panel._column_rect(1).get_center())
	var after := panel.get_board_snapshot()
	assert_int(panel.get_moves()).is_equal(1)
	assert_int((after[0] as Array).size()).is_equal((before[0] as Array).size() - 1)
	assert_int((after[1] as Array).size()).is_equal((before[1] as Array).size() + 1)
	assert_int(int((after[1] as Array).back())).is_equal(moved_color)
	assert_str(panel.get_flash_text()).is_empty()

	# 非法落点：拖到空白区不改变棋局并明确回退。
	var guarded := panel.get_board_snapshot()
	_stack_drag(panel, 2, Vector2(430, 120))
	assert_int(panel.get_moves()).is_equal(1)
	assert_array(panel.get_board_snapshot()).is_equal(guarded)
	assert_str(panel.get_flash_text()).contains("非法落点")

	# 非法落点：目标列已满（3 块）时同样回退。
	_stack_drag(panel, 0, panel._column_rect(1).get_center())
	assert_int((panel.get_board_snapshot()[1] as Array).size()).is_equal(StackSortMinigame.CAPACITY)
	var full_guard := panel.get_board_snapshot()
	var moves_before := panel.get_moves()
	_stack_drag(panel, 2, panel._column_rect(1).get_center())
	assert_int(panel.get_moves()).is_equal(moves_before)
	assert_array(panel.get_board_snapshot()).is_equal(full_guard)
	assert_str(panel.get_flash_text()).contains("非法落点")


func test_stack_sort_tap_source_then_target_and_keyboard_are_equivalent_to_dragging() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame

	# 点源再点目的。
	_stack_tap(panel, 0)
	assert_int(panel.get_selected_column()).is_equal(0)
	_stack_tap(panel, 1)
	assert_int(panel.get_moves()).is_equal(1)
	assert_int(panel.get_selected_column()).is_equal(-1)

	# 方向键移动列光标 + 回车选中、回车放下。
	_move_cursor(panel, 1)
	assert_bool(panel.handle_key(KEY_ENTER)).is_true()
	assert_int(panel.get_selected_column()).is_equal(1)
	_move_cursor(panel, 2)
	assert_bool(panel.handle_key(KEY_ENTER)).is_true()
	assert_int(panel.get_moves()).is_equal(2)
	assert_int(panel.get_selected_column()).is_equal(-1)


func test_stack_sort_pause_clears_the_bound_pointer_and_reverts_the_drag() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	var before := panel.get_board_snapshot()
	var start := panel._column_rect(0).get_center()

	panel.pointer_down(start, 0)
	panel.pointer_move(start + Vector2(0, -DRAG_STEP))
	assert_bool(panel.is_dragging()).is_true()
	# 第二根手指不能顶替已绑定的指针。
	panel.pointer_down(panel._column_rect(2).get_center(), 1)
	assert_int(panel.get_pointer_id()).is_equal(0)

	panel.notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	assert_bool(panel.is_dragging()).is_false()
	assert_int(panel.get_pointer_id()).is_equal(-1)
	assert_array(panel.get_board_snapshot()).is_equal(before)
	assert_str(panel.get_flash_text()).contains("手势已清理")
	# 恢复后迟到的抬手不能补一次落点。
	panel.pointer_up(panel._column_rect(1).get_center())
	assert_int(panel.get_moves()).is_zero()
	assert_array(panel.get_board_snapshot()).is_equal(before)


func test_klotski_drag_snaps_to_grid_blocks_illegal_moves_and_pause_clears_gesture() -> void:
	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var panel := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	assert_int(panel.preset_index).is_zero()
	assert_int(panel.get_main_cell().x).is_equal(1)
	assert_int(panel.get_main_cell().y).is_zero()

	# 非法位移：主块下方被挡，拖 3 格必须原样回弹。
	var main_center := panel._rect_of(0).get_center() * KlotskiMinigame.CELL
	panel.pointer_down(main_center, 0)
	panel.pointer_move(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))
	assert_bool(panel.is_dragging()).is_true()
	panel.pointer_up(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))
	assert_int(panel.get_main_cell().x).is_equal(1)
	assert_int(panel.get_main_cell().y).is_zero()
	assert_int(panel.get_moves()).is_zero()
	assert_str(panel.get_flash_text()).contains("非法位移")

	# 合法拖动小方块左移一格：松手吸附到格网。
	var blocker_center := panel._rect_of(3).get_center() * KlotskiMinigame.CELL
	panel.pointer_down(blocker_center, 0)
	panel.pointer_move(blocker_center + Vector2(-KlotskiMinigame.CELL, 4))
	panel.pointer_up(blocker_center + Vector2(-KlotskiMinigame.CELL, 4))
	assert_int(panel.get_moves()).is_equal(1)
	assert_int(int(panel.get_pieces_snapshot()[3]["x"])).is_zero()
	assert_int(int(panel.get_pieces_snapshot()[3]["y"])).is_equal(2)

	# 失焦立即清理进行中的手势并回弹。
	var right_blocker := panel._rect_of(4).get_center() * KlotskiMinigame.CELL
	var guard := panel.get_pieces_snapshot()
	panel.pointer_down(right_blocker, 1)
	panel.pointer_move(right_blocker + Vector2(KlotskiMinigame.CELL, 0))
	assert_bool(panel.is_dragging()).is_true()
	panel.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	assert_bool(panel.is_dragging()).is_false()
	assert_int(panel.get_pointer_id()).is_equal(-1)
	assert_array(panel.get_pieces_snapshot()).is_equal(guard)
	assert_str(panel.get_flash_text()).contains("手势已清理")


func test_klotski_exit_reaches_top_tier_and_release_does_not_confirm_the_next_screen() -> void:
	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var panel := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	var view := _run.get_event_minigame_view()

	# 清掉两个挡路小方块，再把主块拖到出口。
	for index in [3, 4]:
		var center := panel._rect_of(index).get_center() * KlotskiMinigame.CELL
		var direction := Vector2(-KlotskiMinigame.CELL, 0) if index == 3 else Vector2(KlotskiMinigame.CELL, 0)
		panel.pointer_down(center, 0)
		panel.pointer_move(center + direction)
		panel.pointer_up(center + direction)
	assert_int(panel.get_moves()).is_equal(2)
	var main_center := panel._rect_of(0).get_center() * KlotskiMinigame.CELL
	panel.pointer_down(main_center, 0)
	panel.pointer_move(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))
	panel.pointer_up(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))

	assert_bool(panel.is_solved()).is_true()
	assert_int(panel.get_moves()).is_equal(panel.get_par())
	assert_int(panel.get_score()).is_equal(100)
	assert_bool(view.is_showing_top()).is_true()

	# 收尾那一拖之后的同帧抬手/按下都不能误领下一屏奖励。
	var cash := view.get_node("Top/Cash") as Control
	var release := InputEventScreenTouch.new()
	release.pressed = false
	release.position = cash.get_global_rect().get_center()
	view._on_cash_input(release)
	assert_bool(_run.is_awaiting_minigame()).is_true()
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = cash.get_global_rect().get_center()
	view._on_cash_input(press)
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(view.is_showing_top()).is_true()

	# 越过防误触宽限帧后同一位置才真正结算。
	for _tick in MinigameView.GRACE_TICKS:
		view._physics_process(0.016)
	view._on_cash_input(press)
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_int(_run.get_run_state().currency).is_equal(60 + 40)


func test_klotski_extra_moves_lower_the_tier_before_settlement() -> void:
	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var panel := _stage(KLOTSKI_EVENT) as KlotskiMinigame

	# 把第一个挡路块左右来回多推两次，超过标准步数 2 步。
	for direction in [-1, 1, -1]:
		var center := panel._rect_of(3).get_center() * KlotskiMinigame.CELL
		var step := Vector2(direction * KlotskiMinigame.CELL, 0)
		panel.pointer_down(center, 0)
		panel.pointer_move(center + step)
		panel.pointer_up(center + step)
	var blockers := [
		[4, Vector2(KlotskiMinigame.CELL, 0)],
	]
	for entry: Array in blockers:
		var index := int(entry[0])
		var center := panel._rect_of(index).get_center() * KlotskiMinigame.CELL
		panel.pointer_down(center, 0)
		panel.pointer_move(center + (entry[1] as Vector2))
		panel.pointer_up(center + (entry[1] as Vector2))
	var main_center := panel._rect_of(0).get_center() * KlotskiMinigame.CELL
	panel.pointer_down(main_center, 0)
	panel.pointer_move(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))
	panel.pointer_up(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))

	assert_bool(panel.is_solved()).is_true()
	assert_int(panel.get_moves()).is_equal(panel.get_par() + 2)
	assert_int(panel.get_score()).is_equal(80)
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["tier"])).is_equal(2)
	assert_int(int(receipt["currency_granted"])).is_equal(24)


func test_stack_sort_fallback_confirm_writes_one_receipt_and_cold_restart_replays() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	var puzzle_seed := _run.get_event_minigame_session().puzzle_seed
	var state_key := panel.get_state_key()
	panel.finish(0)
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_zero()
	assert_int(int(receipt["minigame"]["tier"])).is_zero()
	assert_int(int(receipt["currency_granted"])).is_zero()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)

	# 成功写档后冷启直接回结果回执，不再进入小游戏。
	_reload()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_bool(_run.get_run_state().has_event_result()).is_true()

	# 未确认前冷启仍回到同一事件选项，可同种子重玩。
	_start_at_event(41, STACK_EVENT)
	var replay := _stage(STACK_EVENT) as StackSortMinigame
	assert_int(_run.get_event_minigame_session().puzzle_seed).is_equal(puzzle_seed)
	assert_str(replay.get_state_key()).is_equal(state_key)


func test_stack_sort_keyboard_solution_reaches_top_tier_once() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	var solution := _solve_stack(panel.get_board_snapshot())
	assert_array(solution).is_not_empty()
	_keyboard_moves(panel, solution)
	assert_bool(panel.is_solved()).is_true()
	assert_int(panel.get_moves()).is_equal(panel.get_par())
	assert_int(panel.get_score()).is_equal(100)
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_top()).is_true()
	# 完成只上报一次：重复按键不能再次结算。
	assert_bool(panel.handle_key(KEY_ENTER)).is_false()
	assert_int(panel.get_moves()).is_equal(panel.get_par())


func _touch(index: int, position: Vector2, pressed: bool, canceled: bool = false) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	event.canceled = canceled
	return event


## project.godot 关闭了触摸模拟鼠标，Android 上 `Button.pressed` 不响应 ScreenTouch；
## 放弃按钮必须直接吃 `gui_input` 的触屏按下，并在同一帧结算保底档。
func test_touch_tap_on_give_up_button_settles_stack_sort_fallback() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	var give_up := panel.get_node("GiveUp") as Button
	assert_object(give_up).is_not_null()
	var expected := panel.get_score()

	give_up.gui_input.emit(_touch(0, give_up.size * 0.5, true))
	assert_bool(panel.is_finished()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_true()
	var view := _run.get_event_minigame_view()
	assert_bool(view.is_showing_reward()).is_true()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_equal(expected)
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)


func test_touch_tap_on_give_up_button_settles_klotski_fallback() -> void:
	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var panel := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	var give_up := panel.get_node("GiveUp") as Button
	assert_object(give_up).is_not_null()

	give_up.gui_input.emit(_touch(0, give_up.size * 0.5, true))
	assert_bool(panel.is_finished()).is_true()
	assert_int(panel.get_score()).is_zero()
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	give_up.gui_input.emit(_touch(0, give_up.size * 0.5, true))
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_zero()
	assert_int(int(receipt["minigame"]["tier"])).is_zero()
	assert_int(int(receipt["currency_granted"])).is_zero()


## 系统回收/手势被打断的 `canceled` 触控必须回弹清理，不能当作正常抬手落子。
func test_touch_cancel_reverts_in_progress_drag_without_placing() -> void:
	_start_at_event(41, STACK_EVENT)
	var stack := _stage(STACK_EVENT) as StackSortMinigame
	var stack_before := stack.get_board_snapshot()
	var start := stack._column_rect(0).get_center()
	stack.pointer_down(start, 0)
	stack.pointer_move(start + Vector2(0, -DRAG_STEP))
	assert_bool(stack.is_dragging()).is_true()
	stack._gui_input(_touch(0, stack._column_rect(1).get_center(), false, true))
	assert_bool(stack.is_dragging()).is_false()
	assert_int(stack.get_pointer_id()).is_equal(-1)
	assert_int(stack.get_moves()).is_zero()
	assert_array(stack.get_board_snapshot()).is_equal(stack_before)
	assert_str(stack.get_flash_text()).contains("手势已清理")
	# 取消后迟到的正常抬手不能补一次落点。
	stack._gui_input(_touch(0, stack._column_rect(1).get_center(), false))
	assert_int(stack.get_moves()).is_zero()
	assert_array(stack.get_board_snapshot()).is_equal(stack_before)

	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var klotski := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	var klotski_before := klotski.get_pieces_snapshot()
	var main_center := klotski._rect_of(0).get_center() * KlotskiMinigame.CELL
	klotski.pointer_down(main_center, 1)
	klotski.pointer_move(main_center + Vector2(0, 3 * KlotskiMinigame.CELL))
	assert_bool(klotski.is_dragging()).is_true()
	klotski._gui_input(_touch(1, main_center + Vector2(0, 3 * KlotskiMinigame.CELL), false, true))
	assert_bool(klotski.is_dragging()).is_false()
	assert_int(klotski.get_pointer_id()).is_equal(-1)
	assert_int(klotski.get_moves()).is_zero()
	assert_array(klotski.get_pieces_snapshot()).is_equal(klotski_before)
	assert_str(klotski.get_flash_text()).contains("手势已清理")
	klotski._gui_input(_touch(1, main_center + Vector2(0, 3 * KlotskiMinigame.CELL), false))
	assert_int(klotski.get_moves()).is_zero()
	assert_array(klotski.get_pieces_snapshot()).is_equal(klotski_before)


## 末帧拖动可能合并进抬手事件：按最终位移复算格数，不能沿用上一帧的 `_drag_cells`。
func test_klotski_release_recomputes_final_grid_cells_from_release_position() -> void:
	var seed_value := _klotski_seed_for_preset(0)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, KLOTSKI_EVENT)
	var panel := _stage(KLOTSKI_EVENT) as KlotskiMinigame
	var vertical_center := panel._rect_of(1).get_center() * KlotskiMinigame.CELL

	panel.pointer_down(vertical_center, 0)
	# 移动帧只走 1 格（40px），抬手位置实际是 2 格（96px）。
	panel.pointer_move(vertical_center + Vector2(0, 40))
	panel.pointer_up(vertical_center + Vector2(0, 2 * KlotskiMinigame.CELL))
	assert_int(panel.get_moves()).is_equal(1)
	assert_int(int(panel.get_pieces_snapshot()[1]["y"])).is_equal(2)


## 点空列时要同步刷新 HUD，避免提示只留在内存、界面仍显示旧文案。
func test_stack_sort_tap_on_empty_column_updates_flash_label() -> void:
	_start_at_event(41, STACK_EVENT)
	var panel := _stage(STACK_EVENT) as StackSortMinigame
	# 把第 1 列两块都搬走：先搬到第 2 列（满 3），再搬到第 3 列（满 3）。
	_stack_drag(panel, 0, panel._column_rect(1).get_center())
	_stack_drag(panel, 0, panel._column_rect(2).get_center())
	assert_int((panel.get_board_snapshot()[0] as Array).size()).is_zero()
	var moves_before := panel.get_moves()

	panel._tap_column(0)
	assert_str(panel.get_flash_text()).is_equal("该列没有色块")
	assert_str((panel.get_node("Flash") as Label).text).is_equal("该列没有色块")
	assert_int(panel.get_moves()).is_equal(moves_before)
	assert_int(panel.get_selected_column()).is_equal(-1)

