extends GdUnitTestSuite

## 实测事件内小游戏事务（G4 接缝 3）：
## `event_choice → 小游戏会话（含顶档二选一）→ 最终确认一次提交写 event_result`。
##
## 数据侧只给 `lost_knife` 追加一个小游戏 choice（引用注册表中的测试桩），
## 正式目录保持 12 条共享 + 楼层专属内容不变。

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const SLOT := 1
const SLOT_FILE := "run_slot_1.json"
const MINIGAME_EVENT := "lost_knife"
const MINIGAME_CHOICE_ID := "flip"
const MINIGAME_CHOICE_INDEX := 1
const SCORE_FALLBACK := 0
const SCORE_REMOVE_NEGATIVE := 2
const SCORE_MID := 3
const SCORE_UPGRADE_POSITIVE := 4
const SCORE_TOP := 5
const TEMP_CATALOG := "user://test_event_minigame_catalog.json"

var _root: String
var _run: RunController


func before_test() -> void:
	_write_temp_catalog()
	assert_array(EventCatalog.reload_catalog(TEMP_CATALOG)).is_not_empty()
	var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp.is_empty():
		temp = ProjectSettings.globalize_path("res://reports")
	_root = temp.replace("\\", "/").path_join("run-minigame-" + Crypto.new().generate_random_bytes(12).hex_encode())
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)
	_spawn()


func after_test() -> void:
	_run.free()
	for file_name in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_CATALOG))
	EventCatalog.clear_cache()
	MinigameRegistry.reset()


func _spawn() -> void:
	_run = RUN_SCENE.instantiate() as RunController
	_run.set_save_root(_root)
	add_child(_run)


func _write_temp_catalog() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EventCatalog.PATH))
	for event: Dictionary in data["events"]:
		if event["id"] != MINIGAME_EVENT:
			continue
		event["choices"].insert(MINIGAME_CHOICE_INDEX, {
			"id": MINIGAME_CHOICE_ID,
			"label": "翻牌小游戏，按成绩领奖",
			"cost": {},
			"minigame": {
				"id": MinigameRegistry.STUB_ID,
				"tiers": [
					{"min_score": 0, "result": {}},
					{"min_score": 2, "result": {"remove_negative": "move_speed_down"}},
					{"min_score": 3, "result": {"currency": 18}},
					{"min_score": 4, "result": {"upgrade_positive": "attack_damage_rare"}},
					{"min_score": 5, "top": {"cash": 40, "contract": 36}},
				],
			},
			"lethal_warning": false,
			"is_free": false,
		})
	var file := FileAccess.open(TEMP_CATALOG, FileAccess.WRITE)
	assert_that(file).is_not_null()
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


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


func _first_event_node(route: Array) -> int:
	for index in RouteGenerator.NODES_PER_FLOOR:
		if RouteGenerator.node_at(route, 0, index)["type"] == RouteGenerator.TYPE_EVENT:
			return index
	return -1


## 在地图第 1 层事件节点上造一份可冷启的 `event_choice` 存档，避免为每个用例打完整层战斗。
func _start_at_event(
	seed_value: int, event_id: String, weapon_id: String = "longsword", extra: Dictionary = {},
) -> void:
	var route := RouteGenerator.generate(seed_value)
	var node_index := _first_event_node(route)
	assert_int(node_index).is_greater_equal(0)
	var snapshot := {
		"seed_value": seed_value, "floor_index": 0, "node_index": node_index,
		"weapon_id": weapon_id, "initial_weapon_id": weapon_id,
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": event_id},
		"seen_event_ids": [event_id],
		"node_option_pending": true, "option_consumed": true,
		"health": 30, "currency": 99,
	}
	snapshot.merge(extra, true)
	var state := RunState.from_snapshot(snapshot, route)
	var record := RunSaveCodec.encode(
		SLOT, "minigame-run", RunSaveCodec.EVENT_CHOICE, 1, state, [], _timing()
	)
	assert_int(RunSaveCodec.store(_root, SLOT).write(record)).is_equal(OK)
	assert_int(_run.resume_run(SLOT, _read())).is_equal(OK)
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_str(_run.get_run_state().current_event()["id"]).is_equal(event_id)


func _event_seed(event_id: String) -> int:
	var pool := EventCatalog.events().filter(func(entry: Dictionary) -> bool:
		return EventCatalog.in_pool(entry, 1, RunContent.opening())
	)
	for seed_value in range(1, 900):
		var route := RouteGenerator.generate(seed_value)
		for index in RouteGenerator.NODES_PER_FLOOR:
			if RouteGenerator.node_at(route, 0, index)["type"] != RouteGenerator.TYPE_EVENT:
				continue
			var draw_seed := hash("%d:event:0:%d" % [seed_value, index])
			if EventCatalog.pick_weighted(pool, draw_seed)["id"] == event_id:
				return seed_value
			break
	return -1


func _stage_minigame() -> MinigameSession:
	assert_bool(_run.submit_event_choice(MINIGAME_CHOICE_INDEX)).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_true()
	assert_bool(_run.get_event_view().visible).is_false()
	assert_bool(_run.get_event_minigame_view().visible).is_true()
	var session := _run.get_event_minigame_session()
	assert_object(session).is_not_null()
	return session


func _stage_top() -> MinigameSession:
	var session := _stage_minigame()
	assert_bool(_run.finish_event_minigame(SCORE_TOP)).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_top()).is_true()
	return session


func test_minigame_cold_restart_replays_same_puzzle_and_contract_candidates() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	assert_int(seed_value).is_greater(0)
	var route := RouteGenerator.generate(seed_value)
	var node_index := _first_event_node(route)
	_start_at_event(seed_value, MINIGAME_EVENT)
	var session := _stage_minigame()
	var puzzle_seed := session.puzzle_seed
	var contract_seed := session.contract_seed
	# 小游戏期间存档相位仍是 event_choice，不新增断点、也不写 contract_draft。
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	assert_array(_read()["payload"]["offered_contracts"]).is_empty()
	assert_bool(_run.get_run_state().commit_event_minigame(MINIGAME_CHOICE_INDEX, SCORE_TOP, "", {})).is_false()

	# 确认前杀进程：冷启回到同一事件选项，选项与已见集合不变。
	_reload()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_bool(_run.get_event_view().visible).is_true()
	assert_array(_run.get_run_state().seen_event_ids).is_equal([MINIGAME_EVENT])
	assert_bool(_run.submit_event_choice(MINIGAME_CHOICE_INDEX)).is_true()
	var replay := _run.get_event_minigame_session()
	assert_int(replay.puzzle_seed).is_equal(puzzle_seed)
	assert_int(replay.contract_seed).is_equal(contract_seed)
	assert_bool(_run.finish_event_minigame(SCORE_TOP)).is_true()
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	var candidates := _run.get_event_contracts()
	assert_int(candidates.size()).is_equal(ContractDraft.DRAW_SIZE)
	var expected := MinigameSession.draw_contracts_for(
		seed_value, 0, node_index, MINIGAME_EVENT, MINIGAME_CHOICE_ID, "longsword"
	)
	assert_array(_ids(candidates)).is_equal(_ids(expected))


func _ids(contracts: Array) -> Array:
	return contracts.map(func(contract: Dictionary) -> String: return contract["id"])


func test_top_cash_preview_shows_floor_and_run_cap_truncation_before_choice() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	assert_int(seed_value).is_greater(0)

	# 同层已收 50 G：标称 40 G 只能实际到账 20 G。
	_start_at_event(seed_value, MINIGAME_EVENT, "longsword", {
		"event_income_this_floor": 50, "event_income_total": 50,
	})
	_stage_top()
	var view := _run.get_event_minigame_view()
	assert_str(view.get_cash_text()).contains("标称 40 G")
	assert_str(view.get_cash_text()).contains("实际到账 20 G")
	assert_int(_run.get_run_state().event_cash_preview(40)).is_equal(20)

	# 本层余额用尽：选择前显示 0 G，确认后不发货币。
	_start_at_event(seed_value, MINIGAME_EVENT, "longsword", {
		"event_income_this_floor": 70, "event_income_total": 70,
	})
	_stage_top()
	assert_str(_run.get_event_minigame_view().get_cash_text()).contains("实际到账 0 G")
	var before := _run.get_run_state().currency
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	assert_int(_run.get_run_state().currency).is_equal(before)
	assert_int(_run.get_run_state().event_income_this_floor).is_equal(70)
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["currency_granted"])).is_zero()
	assert_bool(receipt["income_capped"]).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)

	# 整局剩余额度不足：即使本层还有空间也只按整局余额到账。
	_start_at_event(seed_value, MINIGAME_EVENT, "longsword", {
		"event_income_this_floor": 0, "event_income_total": 145,
	})
	_stage_top()
	assert_str(_run.get_event_minigame_view().get_cash_text()).contains("实际到账 5 G")
	before = _run.get_run_state().currency
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	assert_int(_run.get_run_state().currency).is_equal(before + 5)
	assert_int(_run.get_run_state().event_income_total).is_equal(150)


func test_top_cash_choice_previews_and_grants_the_actual_amount() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_top()
	assert_str(_run.get_event_minigame_view().get_cash_text()).contains("实际到账 40 G")
	var before := _run.get_run_state().currency
	assert_bool(_run.choose_event_top_reward("cash")).is_true()
	var state := _run.get_run_state()
	assert_int(state.currency).is_equal(before + 40)
	assert_int(state.event_income_this_floor).is_equal(40)
	assert_int(state.event_income_total).is_equal(40)
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.get_event_view().get_node("Result").visible).is_true()
	assert_str(_run.get_event_view().get_node("Result/Text").text).contains("顶档选择现金")
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)


func test_fallback_tier_confirmation_commits_one_result_receipt() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_minigame()
	assert_bool(_run.finish_event_minigame(SCORE_FALLBACK)).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	assert_str(_run.get_event_minigame_view().get_reward_text()).contains("成绩 0 分")
	var before := _run.get_run_state().currency
	# 小游戏会话期间控制器拒绝再次进入事件选项，未确认前不写档、不结算。
	assert_bool(_run.submit_event_choice(0)).is_false()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	assert_int(_run.get_run_state().currency).is_equal(before)
	var receipt: Dictionary = _read()["payload"]["run_state"]["current_event_state"]["result"]
	assert_int(int(receipt["minigame"]["score"])).is_zero()
	assert_int(int(receipt["minigame"]["tier"])).is_zero()
	assert_str(receipt["minigame"]["top_choice"]).is_equal("")
	assert_int(int(receipt["currency_granted"])).is_zero()


func test_contract_branch_draws_three_matching_candidates_without_touching_pity_or_reward_index() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	assert_int(seed_value).is_greater(0)
	_start_at_event(seed_value, MINIGAME_EVENT, "bow")
	var pity := _run.get_run_state().pity_offset_permille
	var reward_index := _run.get_run_state().reward_index
	_stage_top()
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	assert_bool(_run.is_awaiting_event_contract()).is_true()
	assert_bool(_run.get_event_minigame_view().visible).is_false()
	var candidates := _run.get_event_contracts()
	assert_int(candidates.size()).is_equal(3)
	var ids := _ids(candidates)
	assert_int(ids.size()).is_equal(3)
	for index in 3:
		assert_bool(ContractDraft.is_available(candidates[index], "bow")).is_true()
		for other in range(index + 1, 3):
			assert_str(ids[index]).is_not_equal(ids[other])
	# 契约抽牌不读写战斗怜悯、也不推进战斗 reward_index。
	assert_int(_run.get_run_state().pity_offset_permille).is_equal(pity)
	assert_int(_run.get_run_state().reward_index).is_equal(reward_index)
	var contract_view := _run.get_node("ContractView") as ContractView
	assert_bool(contract_view.choose(0)).is_true()
	var state := _run.get_run_state()
	assert_int(state.reward_index).is_equal(reward_index)
	assert_int(state.pity_offset_permille).is_equal(pity)
	assert_int(state.positive_marks.size()).is_equal(1)
	assert_bool(_run.is_awaiting_event_contract()).is_false()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	assert_array(_read()["payload"]["offered_contracts"]).is_empty()
	assert_bool(_run.get_event_view().get_node("Result/Text").text.contains("顶档选择契约三选一")).is_true()


func test_bow_conflict_cancel_returns_to_the_same_three_candidates() -> void:
	var target := _find_bow_rapid_seed()
	assert_int(target.x).is_greater(0)
	var scatter: Dictionary = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH).filter(
		func(entry): return entry.id == "bow_scatter_shot"
	)[0].mark
	_start_at_event(target.x, MINIGAME_EVENT, "bow", {
		"positive_marks": [scatter], "selected_marks": [scatter.duplicate(true)],
	})
	_stage_top()
	assert_bool(_run.choose_event_top_reward("contract")).is_true()
	var candidates := _run.get_event_contracts()
	var rapid_index := -1
	for index in candidates.size():
		if candidates[index]["mark"]["effect"] == "mechanic.rapid_shot":
			rapid_index = index
			break
	assert_int(rapid_index).is_greater_equal(0)
	var before := _ids(candidates)
	var contract_view := _run.get_node("ContractView") as ContractView
	assert_bool(contract_view.choose(rapid_index)).is_true()
	var dialog := _run.get_node("ContractView/ConflictDialog") as ContractConflictDialog
	assert_bool(dialog.visible).is_true()
	assert_str(dialog.get_message()).contains("快速射击")
	# 取消冲突确认：回到同一组三张，不重抽、不提交。
	dialog.dismiss()
	assert_bool(contract_view.is_choosable()).is_true()
	assert_array(_ids(_run.get_event_contracts())).is_equal(before)
	assert_bool(_run.is_awaiting_event_contract()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	assert_int(_run.get_run_state().positive_marks.size()).is_equal(1)
	# 换成不冲突的一张后才一次提交。
	var safe_index := 0 if rapid_index != 0 else 1
	assert_bool(contract_view.choose(safe_index)).is_true()
	assert_bool(_run.is_awaiting_event_contract()).is_false()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)


func _find_bow_rapid_seed() -> Vector2i:
	var pool := EventCatalog.events().filter(func(entry: Dictionary) -> bool:
		return EventCatalog.in_pool(entry, 1, RunContent.opening())
	)
	for seed_value in range(1, 900):
		var route := RouteGenerator.generate(seed_value)
		var node_index := _first_event_node(route)
		if node_index < 0:
			continue
		var draw_seed := hash("%d:event:0:%d" % [seed_value, node_index])
		if EventCatalog.pick_weighted(pool, draw_seed)["id"] != MINIGAME_EVENT:
			continue
		var candidates := MinigameSession.draw_contracts_for(
			seed_value, 0, node_index, MINIGAME_EVENT, MINIGAME_CHOICE_ID, "bow"
		)
		for contract: Dictionary in candidates:
			if contract["mark"]["effect"] == "mechanic.rapid_shot":
				return Vector2i(seed_value, node_index)
	return Vector2i(-1, -1)


func test_failed_write_after_reward_locks_then_retries_without_paying_twice() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	_start_at_event(seed_value, MINIGAME_EVENT)
	var initial := _read()
	var temporary := _root.path_join(SLOT_FILE + ".tmp")
	assert_int(DirAccess.make_dir_absolute(temporary)).is_equal(OK)
	var before := _run.get_run_state().currency
	_stage_minigame()
	assert_bool(_run.finish_event_minigame(SCORE_MID)).is_true()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	assert_int(_run.get_checkpoint_error()).is_not_equal(OK)
	assert_str(_run.get_message_text()).contains("保存失败")
	# 内存只结算一次，磁盘仍是既得的事件选项快照。
	assert_int(_run.get_run_state().currency).is_equal(before + 18)
	assert_bool(_run.get_run_state().is_node_settled()).is_true()
	assert_dict(_read()).is_equal(initial)
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	# 锁定后重复确认不会再次扣费或发奖。
	assert_bool(_run.confirm_event_minigame_reward()).is_false()
	assert_bool(_run.submit_event_choice(MINIGAME_CHOICE_INDEX)).is_false()
	assert_bool(_run.choose_event_top_reward("cash")).is_false()
	assert_int(_run.get_run_state().currency).is_equal(before + 18)
	assert_int(_run.get_run_state().event_income_this_floor).is_equal(18)
	# 解除故障后重试只写既得快照。
	assert_int(DirAccess.remove_absolute(temporary)).is_equal(OK)
	assert_int(_run.retry_checkpoint()).is_equal(OK)
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	assert_int(int(_read()["payload"]["run_state"]["currency"])).is_equal(before + 18)
	_reload()
	assert_bool(_run.is_awaiting_event()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_int(_run.get_run_state().currency).is_equal(before + 18)
	assert_int(_run.get_run_state().event_income_total).is_equal(18)
	assert_bool(_run.get_run_state().is_node_settled()).is_true()
	assert_str(_run.get_event_view().get_node("Result/Text").text).contains("小游戏成绩 3")


func test_abandon_minigame_returns_to_choices_without_spending_the_event() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_minigame()
	assert_bool(_run.abandon_event_minigame()).is_true()
	assert_bool(_run.is_awaiting_minigame()).is_false()
	assert_bool(_run.get_event_view().visible).is_true()
	assert_bool(_run.get_node("EventView/Screen/Choices").visible).is_true()
	assert_bool(_run.get_run_state().is_node_option_pending()).is_true()
	assert_array(_run.get_run_state().seen_event_ids).is_equal([MINIGAME_EVENT])
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	assert_bool(_run.submit_node_option_leave()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.MAP)


func test_legacy_v2_event_archives_still_decode_against_layered_catalog() -> void:
	assert_int(RunSaveCodec.RUN_SLOT_SCHEMA_VERSION).is_equal(3)
	var route := RouteGenerator.generate(11)
	var node_index := -1
	for index in RouteGenerator.NODES_PER_FLOOR:
		if RouteGenerator.node_at(route, 1, index)["type"] == RouteGenerator.TYPE_EVENT:
			node_index = index
			break
	assert_int(node_index).is_greater_equal(0)
	# 阶段 4 的 v2 存档没有小游戏字段：第 2 层的共享事件照样可读、选项顺序不变。
	var snapshot := {
		"seed_value": 11, "floor_index": 1, "node_index": node_index,
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": "rain_well"},
		"seen_event_ids": ["blood_scale", "rain_well"],
		"node_option_pending": true, "option_consumed": true,
		"floors_cleared": 1, "health": 30, "currency": 99,
	}
	var state := RunState.from_snapshot(snapshot, route)
	var record := RunSaveCodec.encode(
		SLOT, "stage4-run", RunSaveCodec.EVENT_CHOICE, 7, state, [], _timing()
	)
	record.schema_version = 2
	var decoded := RunSaveCodec.decode(record, SLOT)
	assert_int(decoded["error"]).is_equal(OK)
	assert_str(decoded["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)
	var restored: RunState = decoded["state"]
	assert_str(restored.current_event()["id"]).is_equal("rain_well")
	var choices: Array = restored.event_choices()
	assert_array(choices.map(func(choice: Dictionary) -> String: return choice["id"])).is_equal(
		["drink", "draw", "leave"]
	)
	assert_int(restored.event_free_choice_index()).is_equal(2)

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
	var result_restored: RunState = result_decoded["state"]
	assert_bool(result_restored.has_event_result()).is_true()
	assert_int(result_restored.event_receipt()["currency_spent"]).is_equal(10)
	assert_int(result_restored.event_receipt()["health_delta"]).is_equal(10)


func test_runtime_commit_is_rejected_before_the_minigame_reports_a_score() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_minigame()
	# 未上报成绩前控制器与运行期都不接受任何最终确认。
	assert_bool(_run.confirm_event_minigame_reward()).is_false()
	assert_bool(_run.choose_event_top_reward("cash")).is_false()
	var state := _run.get_run_state()
	# 小游戏 choice 不能走普通按权重抽样的结算入口。
	assert_int(state.submit_event_choice(MINIGAME_CHOICE_INDEX)).is_equal(
		RunState.EventChoiceStatus.REJECTED
	)
	# 顶档未选分支、非顶档乱传分支、契约分支空契约都被拒。
	assert_bool(state.commit_event_minigame(MINIGAME_CHOICE_INDEX, SCORE_TOP, "", {})).is_false()
	assert_bool(state.commit_event_minigame(MINIGAME_CHOICE_INDEX, SCORE_FALLBACK, "cash", {})).is_false()
	assert_bool(state.commit_event_minigame(MINIGAME_CHOICE_INDEX, SCORE_TOP, "contract", {})).is_false()
	assert_bool(state.is_node_settled()).is_false()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_CHOICE)


## 分档结果包含 `remove_negative` / `upgrade_positive`，但玩家没有匹配印记时必须安全降级：
## 不崩溃、不误删最后一个负面印记、不发不存在奖励，仍写成一次合法回执。
func test_tier_remove_negative_and_upgrade_positive_degrade_safely_without_marks() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	var state := RunState.from_snapshot({
		"seed_value": seed_value, "floor_index": 0, "node_index": _first_event_node(
			RouteGenerator.generate(seed_value)
		),
		"current_node_type": RouteGenerator.TYPE_EVENT,
		"current_event_state": {"event_id": MINIGAME_EVENT},
		"seen_event_ids": [MINIGAME_EVENT],
		"node_option_pending": true, "option_consumed": true,
		"weapon_id": "longsword", "initial_weapon_id": "longsword",
		"health": 30, "currency": 99,
	})
	# 空印记状态下直接命中 remove_negative 档：不得用 -1 索引越界。
	assert_int(EventCatalog.minigame_tier_index(
		state.event_choices()[MINIGAME_CHOICE_INDEX], SCORE_REMOVE_NEGATIVE
	)).is_equal(1)
	assert_bool(state.commit_event_minigame(
		MINIGAME_CHOICE_INDEX, SCORE_REMOVE_NEGATIVE, "", {}
	)).is_true()
	assert_array(state.negative_marks).is_empty()
	assert_bool(state.is_node_settled()).is_true()
	assert_int(state.event_receipt()["currency_granted"]).is_zero()

	# 重新进同一个事件，命中 upgrade_positive 档：没有可强化印记时同样安全降级。
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_minigame()
	assert_bool(_run.finish_event_minigame(SCORE_UPGRADE_POSITIVE)).is_true()
	assert_bool(_run.get_event_minigame_view().is_showing_reward()).is_true()
	assert_bool(_run.confirm_event_minigame_reward()).is_true()
	state = _run.get_run_state()
	assert_array(state.positive_marks).is_empty()
	assert_bool(state.is_node_settled()).is_true()
	assert_str(_read()["payload"]["resume_phase"]).is_equal(RunSaveCodec.EVENT_RESULT)
	assert_bool(_run.get_event_view().get_node("Result").visible).is_true()


## 中途重置或重复打开不得残留多个面板，也不得让旧面板的结束信号重复连到新会话。
func test_reopening_or_resetting_minigame_never_leaves_stale_panels() -> void:
	var seed_value := _event_seed(MINIGAME_EVENT)
	_start_at_event(seed_value, MINIGAME_EVENT)
	_stage_minigame()
	var view := _run.get_event_minigame_view()
	var host := view.get_node("Board/PanelHost")
	assert_int(host.get_child_count()).is_equal(1)
	var first: MinigamePanel = view.get_panel()
	assert_object(first).is_not_null()
	assert_int(first.finished.get_connections().size()).is_equal(1)
	var first_id := first.get_instance_id()
	# 放弃回到事件选项：旧面板立即移出宿主并释放。
	assert_bool(_run.abandon_event_minigame()).is_true()
	assert_int(host.get_child_count()).is_zero()
	assert_object(view.get_panel()).is_null()
	# 再次打开同一小游戏：宿主只有一个面板，信号只连一次。
	_stage_minigame()
	assert_int(host.get_child_count()).is_equal(1)
	var second: MinigamePanel = view.get_panel()
	assert_object(second).is_not_null()
	assert_int(second.get_instance_id()).is_not_equal(first_id)
	assert_int(second.finished.get_connections().size()).is_equal(1)
	# 小游戏进行中直接重置/冷启恢复：同样清空宿主与面板引用。
	_start_at_event(seed_value, MINIGAME_EVENT)
	assert_int(host.get_child_count()).is_zero()
	assert_object(view.get_panel()).is_null()
