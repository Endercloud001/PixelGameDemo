extends RefCounted
## 局内集成测试与导出烟测共用的清场契约。

const MAX_WAIT_TICKS := 240


static func defeat_all(room: BattleRoom) -> void:
	for enemy in room.get_enemies():
		if not enemy.is_targetable():
			continue
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), room.get_player().position)


static func wait_for_win(
	room, run: RunController, settled: Callable, defeat_reinforcements := false,
) -> bool:
	for tick in range(MAX_WAIT_TICKS + 1):
		# 终局 Boss 的胜利回调会释放房间。
		if (not is_instance_valid(room) or room.get_enemies().is_empty()) and settled.call():
			return true
		if tick < MAX_WAIT_TICKS:
			if defeat_reinforcements and is_instance_valid(room):
				defeat_all(room)
			await run.get_tree().physics_frame
	var enemies: Array[String] = []
	if is_instance_valid(room):
		for enemy in room.get_enemies():
			enemies.append("%s hp=%d/%d state=%s" % [
				enemy.get_kind(), enemy.get_health(), enemy.get_max_health(), enemy.get_behavior_state(),
			])
	print("CLEAR_WAIT_TIMEOUT remaining=%d [%s] phase=%s expected=%s" % [
		enemies.size(), ", ".join(enemies), _phase(run), settled.get_method(),
	])
	return false


static func win_node(room: BattleRoom, run: RunController, node_type: String, floor: int) -> bool:
	var settled: Callable = run.is_awaiting_contract
	if node_type == RouteGenerator.TYPE_BOSS:
		if floor == RouteGenerator.FLOOR_COUNT - 1:
			settled = func() -> bool:
				return run.is_awaiting_restart() and run.get_run_state().is_run_completed()
		else:
			settled = run.is_awaiting_weapon_reselect
	return await wait_for_win(room, run, settled, true)


static func _phase(run: RunController) -> String:
	for check in [run.is_awaiting_contract, run.is_awaiting_weapon_reselect,
		run.is_awaiting_restart, run.is_awaiting_shop, run.is_awaiting_rest, run.is_awaiting_event]:
		if check.call():
			return str(check.get_method())
	return "no_room" if run.get_current_room() == null else "battle"
