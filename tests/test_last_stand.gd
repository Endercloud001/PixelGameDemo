extends GdUnitTestSuite

## 阶段 2 T2：每层 1 次锁血保护与「背水增伤」赐福的战斗房接缝测试。
##
## 只断言外部可观察行为：生命、剩余次数、无敌/硬直状态、死亡与专用信号、
## 以及真实攻击命中造成的伤害；训练房默认不注入次数时仍按原逻辑死亡。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0
const ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _enemy: Enemy
var _probe: PhysicsProbe
var _hud: HealthHud
var _depletions: Array[int] = []
var _triggers: Array[int] = []
var _health_events: Array = []


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_player()
	_enemy = _room.get_enemy()
	_hud = _room.get_node("HealthHud") as HealthHud
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)
	_depletions.clear()
	_triggers.clear()
	_health_events.clear()
	_player.health_depleted.connect(func() -> void: _depletions.append(1))
	_player.last_stand_triggered.connect(func() -> void: _triggers.append(1))
	_player.health_changed.connect(func(current: int, maximum: int) -> void:
		_health_events.append([current, maximum])
	)


func after_test() -> void:
	_probe = null
	_hud = null
	_player = null
	_enemy = null
	_room = null
	_runner = null


func _ticks(count: int) -> void:
	for i in count:
		await _probe.ticked


func test_lethal_hit_with_a_charge_keeps_one_health_and_grants_protection() -> void:
	_player.set_last_stand_charges(1)
	_player.set_health(20)
	_health_events.clear()
	assert_str(_hud.get_health_text()).is_equal("20 / %d 锁血1" % _player.get_max_health())
	assert_str(_hud.get_last_stand_status_text()).is_equal("锁血1")

	assert_bool(_player.take_damage(20, _enemy.global_position)).is_true()

	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_last_stand_charges()).is_zero()
	assert_array(_depletions).is_empty()
	assert_int(_triggers.size()).is_equal(1)
	assert_array(_health_events).is_equal([[1, _player.get_max_health()]])
	assert_bool(_player.is_invulnerable()).is_true()
	var expected_invulnerability := maxi(
		int(_player.get_run_effective_values()["player.invulnerability_ticks"]),
		_player.last_stand_invulnerability_ticks
	)
	assert_int(_player.get_invulnerable_ticks()).is_equal(expected_invulnerability)
	assert_bool(_player.is_in_hitstun()).is_true()
	assert_float(absf(_player._knockback_velocity_x)).is_greater(0.0)
	# HUD 同步显示剩余次数，并在触发后清除后缀、短暂高亮。
	assert_str(_hud.get_health_text()).is_equal("1 / %d" % _player.get_max_health())
	assert_str(_hud.get_last_stand_status_text()).is_empty()
	assert_bool(_hud.is_last_stand_flashing()).is_true()
	await _ticks(HealthHud.LAST_STAND_FLASH_TICKS)
	assert_bool(_hud.is_last_stand_flashing()).is_false()
	# 保护帧内再受击被拒绝，不重复消耗次数。
	assert_bool(_player.take_damage(30, _enemy.global_position)).is_false()
	assert_int(_triggers.size()).is_equal(1)


func test_one_health_lethal_hit_still_triggers_last_stand() -> void:
	_player.set_last_stand_charges(1)
	_player.set_health(1)

	assert_bool(_player.take_damage(30, _enemy.global_position)).is_true()

	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_last_stand_charges()).is_zero()
	assert_int(_triggers.size()).is_equal(1)
	assert_array(_depletions).is_empty()


func test_lethal_hit_without_a_charge_still_depletes() -> void:
	# 训练房或未注入局内次数的 Player 默认没有锁血保护，HUD 也保持简洁。
	assert_int(_player.get_last_stand_charges()).is_zero()
	assert_str(_hud.get_health_text()).is_equal(
		"%d / %d" % [_player.get_health(), _player.get_max_health()]
	)
	assert_str(_hud.get_last_stand_status_text()).is_empty()

	assert_bool(_player.take_damage(_player.get_health(), _enemy.global_position)).is_true()

	assert_int(_player.get_health()).is_zero()
	assert_array(_depletions).is_equal([1])
	assert_array(_triggers).is_empty()
	assert_str(_hud.get_health_text()).is_equal("0 / %d" % _player.get_max_health())


func test_node_mode_loss_waits_until_the_last_stand_charge_is_exhausted() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 0)
	_room.parameters.edit("player.invulnerability_ticks", 1)
	_room.parameters.edit("player.last_stand_invulnerability_ticks", 1)
	_player.set_last_stand_charges(1)
	var losses := [0]
	_room.battle_lost.connect(func() -> void: losses[0] += 1)
	await _probe.ticked

	assert_bool(_player.take_damage(_player.get_health(), _enemy.global_position)).is_true()
	assert_int(_player.get_health()).is_equal(1)
	assert_int(losses[0]).is_zero()
	assert_int(_player.get_last_stand_charges()).is_zero()

	await _ticks(2)
	assert_bool(_player.take_damage(30, _enemy.global_position)).is_true()
	assert_int(_player.get_health()).is_zero()
	assert_int(losses[0]).is_equal(1)
	assert_int(_triggers.size()).is_equal(1)
	assert_int(_depletions.size()).is_equal(1)


func test_contact_lethal_hit_triggers_last_stand_in_the_room() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("enemy.contact_damage", 30)
	_room.parameters.edit("player.invulnerability_ticks", 1)
	_room.parameters.edit("player.last_stand_invulnerability_ticks", 1)
	_player.set_last_stand_charges(1)
	var losses := [0]
	_room.battle_lost.connect(func() -> void: losses[0] += 1)
	_player.global_position = _enemy.global_position

	await _probe.ticked

	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_last_stand_charges()).is_zero()
	assert_int(_triggers.size()).is_equal(1)
	assert_int(losses[0]).is_zero()
	assert_bool(_player.is_invulnerable()).is_true()


func test_desperate_power_benediction_boosts_damage_only_at_low_health() -> void:
	_player.apply_run_benedictions([RunState.BENEDICTION_DESPERATE_POWER])
	assert_int(_player.get_attack_damage()).is_equal(Player.DEFAULT_ATTACK_DAMAGE)

	var threshold := ceili(float(_player.get_max_health()) * Player.DESPERATE_POWER_HEALTH_RATIO)
	_player.set_health(threshold)
	assert_int(_player.get_attack_damage()).is_equal(13)

	_player.set_health(threshold + 1)
	assert_int(_player.get_attack_damage()).is_equal(Player.DEFAULT_ATTACK_DAMAGE)


func test_desperate_power_stacks_with_marks_and_respects_the_multiplier_cap() -> void:
	_player.apply_run_marks([
		{"id": "attack_damage_up_a", "kind": "sword", "effect": "player.attack_damage", "amount": 0.5},
		{"id": "attack_damage_up_b", "kind": "sword", "effect": "player.attack_damage", "amount": 0.6},
	])
	_player.apply_run_benedictions([RunState.BENEDICTION_DESPERATE_POWER])
	_player.set_health(ceili(float(_player.get_max_health()) * Player.DESPERATE_POWER_HEALTH_RATIO))

	assert_float(float(_player.get_run_multipliers()["player.attack_damage"])).is_equal_approx(
		RunBuild.MAX_MULTIPLIER, 0.0001
	)
	assert_int(_player.get_attack_damage()).is_equal(roundi(10.0 * RunBuild.MAX_MULTIPLIER))


func test_last_stand_protection_alone_adds_no_damage() -> void:
	_player.set_last_stand_charges(1)
	var base_damage := _player.get_attack_damage()
	_player.set_health(1)

	assert_bool(_player.take_damage(30, _enemy.global_position)).is_true()

	assert_int(_player.get_health()).is_equal(1)
	assert_int(_player.get_attack_damage()).is_equal(base_damage)
	assert_bool(_player.has_benediction(RunState.BENEDICTION_DESPERATE_POWER)).is_false()


func test_room_attack_damage_includes_desperate_power_at_low_health() -> void:
	_player.apply_run_benedictions([RunState.BENEDICTION_DESPERATE_POWER])
	_player.set_health(ceili(float(_player.get_max_health()) * Player.DESPERATE_POWER_HEALTH_RATIO))
	_enemy.set_physics_process(false)
	_player.global_position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_enemy.global_position = Vector2(330.0, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	var hits: Array[int] = []
	var combat := _room.get_node("RoomCombat") as RoomCombat
	combat.enemy_hit.connect(func(damage: int, _direction: int, _lethal: bool) -> void:
		hits.append(damage)
	)
	var source := ScriptedInputSource.new()
	var frames: Array[ActionState] = []
	var attack := ActionState.of_axis(0.0)
	attack.attack_pressed = true
	frames.append(attack)
	for i in 40:
		frames.append(ActionState.of_axis(0.0))
	source.set_frames(frames)
	_player.set_input_source(source)

	await _ticks(ANTICIPATION_TICKS + 1)

	assert_int(_enemy.get_health()).is_equal(_enemy.get_max_health() - 13)
	assert_array(hits).is_equal([13])
