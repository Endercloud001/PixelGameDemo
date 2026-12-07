extends GdUnitTestSuite

## 阶段 2 T2：真实 run.tscn 主流程接缝。
##
## 验证 RunState → Player 的锁血次数与赐福注入、战斗结束后的剩余次数写回、
## 同层下一场战斗共享消耗，以及「背水增伤」在局内低生命条件下生效。

const RUN_SCENE := "res://scenes/run/run.tscn"
const SEED := 11
const MAX_WAIT_TICKS := 240

var _run: RunController


func before_test() -> void:
	_run = scene_runner(RUN_SCENE).scene() as RunController
	_run.start_run(SEED)


func after_test() -> void:
	Input.action_release("attack_mouse")
	_run = null


func _wait_until(condition: Callable) -> bool:
	for i in MAX_WAIT_TICKS:
		if condition.call():
			return true
		await get_tree().physics_frame
	return condition.call()


func _kill_enemy(room: BattleRoom) -> void:
	# 首层普通战斗可能同场 1–2 只敌人；全部击杀后房间才会判定胜利。
	for enemy in room.get_enemies():
		enemy.notify_contact_landed()
		enemy.take_damage(enemy.get_max_health(), room.get_player().position)


func _settle_combat_node(floor_index: int, node_index: int, node_type: String) -> void:
	assert_bool(_run.select_node(floor_index, node_index)).is_true()
	var room := _run.get_current_room()
	room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(room)
	if node_type == RouteGenerator.TYPE_BOSS:
		assert_bool(await _wait_until(_run.is_awaiting_weapon_reselect)).is_true()
		assert_bool(_run.continue_weapon_reselect()).is_true()
	else:
		assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
		assert_bool(_run.choose_contract(0)).is_true()


func _settle_non_combat_node(floor_index: int, node_index: int) -> void:
	assert_bool(_run.select_node(floor_index, node_index)).is_true()
	assert_bool(_run.submit_node_option_leave()).is_true()


func test_run_injects_last_stand_and_benedictions_and_writes_back_remaining() -> void:
	var state := _run.get_run_state()
	assert_int(state.last_stand_charges).is_equal(EconomyRules.last_stand_per_floor())
	assert_bool(state.grant_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()

	assert_bool(_run.select_node(0, 0)).is_true()
	var first_room := _run.get_current_room()
	var first_player := first_room.get_player()
	var first_hud := first_room.get_node("HealthHud") as HealthHud
	assert_int(first_player.get_last_stand_charges()).is_equal(state.last_stand_charges)
	assert_bool(first_player.has_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()
	assert_int(first_player.get_attack_damage()).is_equal(Player.DEFAULT_ATTACK_DAMAGE)
	assert_str(first_hud.get_health_text()).contains("锁血1")

	# 本层保护触发后生命保底 1、次数归零，且不进入败北。
	first_room.parameters.edit("player.invulnerability_ticks", 1)
	first_room.parameters.edit("player.last_stand_invulnerability_ticks", 1)
	first_room.parameters.edit("stop.heavy_ticks", 0)
	var losses := [0]
	first_room.battle_lost.connect(func() -> void: losses[0] += 1)
	assert_bool(first_player.take_damage(
		first_player.get_health(), first_room.get_enemy().global_position
	)).is_true()
	assert_int(first_player.get_health()).is_equal(1)
	assert_int(first_player.get_last_stand_charges()).is_zero()
	assert_int(losses[0]).is_zero()
	assert_bool(_run.is_awaiting_restart()).is_false()
	assert_str(first_hud.get_last_stand_status_text()).is_empty()
	assert_bool(first_hud.is_last_stand_flashing()).is_true()

	first_room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(first_room)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
	assert_int(state.last_stand_charges).is_zero()
	assert_bool(_run.choose_contract(0)).is_true()

	# 已开局，可在商店/节点间授予赐福；下一场战斗应注入同一份持有一览。
	assert_bool(state.grant_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_true()
	assert_bool(_run.select_node(0, 1)).is_true()
	var next := _run.get_current_room().get_player()
	assert_int(next.get_last_stand_charges()).is_zero()
	assert_bool(next.has_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_true()

	# 上一场以 1 血结束；先回满读取未增伤基准，再压到阈值内验证独立增伤。
	next.set_health(next.get_max_health())
	var base_damage := next.get_attack_damage()
	var threshold := ceili(float(next.get_max_health()) * Player.DESPERATE_POWER_HEALTH_RATIO)
	next.set_health(threshold)
	assert_int(next.get_attack_damage()).is_greater(base_damage)


func test_floor_boss_advance_resets_last_stand_charges_and_hud() -> void:
	# 第 1 层首战消耗本层唯一一次锁血，HUD 从「锁血1」回到无后缀并高亮。
	assert_bool(_run.select_node(0, 0)).is_true()
	var first_room := _run.get_current_room()
	var player := first_room.get_player()
	var hud := first_room.get_node("HealthHud") as HealthHud
	assert_int(player.get_last_stand_charges()).is_equal(1)
	assert_str(hud.get_health_text()).contains("锁血1")

	first_room.parameters.edit("player.invulnerability_ticks", 1)
	first_room.parameters.edit("player.last_stand_invulnerability_ticks", 1)
	first_room.parameters.edit("stop.heavy_ticks", 0)
	assert_bool(player.take_damage(
		player.get_health(), first_room.get_enemy().global_position
	)).is_true()
	assert_int(player.get_health()).is_equal(1)
	assert_str(hud.get_last_stand_status_text()).is_empty()
	assert_bool(hud.is_last_stand_flashing()).is_true()

	first_room.parameters.edit("enemy.death_fade_ticks", 2)
	await get_tree().physics_frame
	_kill_enemy(first_room)
	assert_bool(await _wait_until(_run.is_awaiting_contract)).is_true()
	assert_bool(_run.choose_contract(0)).is_true()
	assert_int(_run.get_run_state().last_stand_charges).is_zero()

	# 走完第 1 层剩余节点，过程中剩余次数始终保持 0。
	var route := _run.get_route()
	for node_index in range(1, RouteGenerator.NODES_PER_FLOOR):
		var node_type: String = RouteGenerator.node_at(route, 0, node_index)["type"]
		if node_type in RunController.COMBAT_TYPES:
			await _settle_combat_node(0, node_index, node_type)
		else:
			_settle_non_combat_node(0, node_index)
		assert_int(_run.get_run_state().last_stand_charges).is_zero()

	# 击败第 1 层 Boss 并进入第 2 层第 1 节点后，次数按经济规则重置并注入新房间。
	assert_bool(_run.select_node(1, 0)).is_true()
	assert_int(_run.get_run_state().last_stand_charges).is_equal(
		EconomyRules.last_stand_per_floor()
	)
	var floor_two_room := _run.get_current_room()
	assert_object(floor_two_room).is_not_null()
	var next_player := floor_two_room.get_player()
	var next_hud := floor_two_room.get_node("HealthHud") as HealthHud
	assert_int(next_player.get_last_stand_charges()).is_equal(1)
	assert_str(next_hud.get_health_text()).contains("锁血1")
