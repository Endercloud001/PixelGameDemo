extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"
const SETTLE_TICKS := 8


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _room: BattleRoom
var _player: Player
var _enemies: Node2D
var _probe: PhysicsProbe
var _wins: int
var _losses: int
var _births: int


func before_test() -> void:
	_room = scene_runner(ROOM).scene() as BattleRoom
	_player = _room.get_player()
	_enemies = _room.get_node("Enemies")
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)
	_wins = 0
	_losses = 0
	_births = 0
	_room.battle_won.connect(func(): _wins += 1)
	_room.battle_lost.connect(func(): _losses += 1)
	_enemies.child_entered_tree.connect(func(_child: Node): _births += 1)
	_room.parameters.edit("spawn.respawn_delay_ticks", 0)
	_room.parameters.edit("enemy.death_fade_ticks", 2)


func _ticks(count: int) -> void:
	for i in count:
		await _probe.ticked


func _kill_enemy_and_wait_for_fade() -> Enemy:
	var enemy := _room.get_enemy()
	enemy.notify_contact_landed()
	enemy.take_damage(enemy.get_max_health(), _player.position)
	await _enemies.child_exiting_tree
	# 退出信号在归还途中发出，等探针跑完本 tick 再观察回调结果。
	await _probe.ticked
	return enemy


func test_node_mode_win_emits_once_without_respawn() -> void:
	_room.set_node_mode(true)
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	assert_int(_wins).is_equal(1)
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_equal(1)
	assert_int(_losses).is_zero()
	assert_int(_births).is_zero()
	assert_int(_enemies.get_child_count()).is_zero()
	assert_that(_room.get_enemy()).is_null()
	assert_bool((_room.get_node("EnemySpawn") as EnemySpawnPoint).is_physics_processing()).is_false()
	assert_int(_room.get_pool_stats()["enemy"]["active"]).is_zero()


func test_default_mode_still_respawns_after_kill() -> void:
	assert_bool(_room.is_node_mode()).is_false()
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_zero()
	assert_int(_births).is_equal(1)
	assert_int(_enemies.get_child_count()).is_equal(1)
	assert_that(_room.get_enemy()).is_not_null()
	assert_bool(_room.get_enemy().is_targetable()).is_true()


func test_node_mode_loss_emits_after_last_heavy_tick_without_reset() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 3)
	await _probe.ticked
	var enemy := _room.get_enemy()
	assert_bool(_player.take_damage(_player.get_health(), enemy.global_position)).is_true()
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(3)
	await _ticks(2)
	assert_int(_losses).is_zero()
	assert_bool(_room.is_combat_tick_frozen()).is_true()
	await _probe.ticked
	assert_int(_losses).is_equal(1)
	await _ticks(SETTLE_TICKS)
	assert_int(_losses).is_equal(1)
	assert_int(_wins).is_zero()
	assert_int(_player.get_health()).is_zero()
	assert_int(_room.process_mode).is_not_equal(Node.PROCESS_MODE_DISABLED)
	assert_bool(_room.is_debug_paused()).is_false()
	assert_that(_room.get_enemy()).is_same(enemy)
	assert_int(_births).is_zero()


func test_zero_heavy_ticks_loss_emits_in_the_lethal_tick() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 0)
	await _probe.ticked
	_player.take_damage(_player.get_health(), _room.get_enemy().global_position)
	assert_int(_losses).is_equal(1)
	await _ticks(SETTLE_TICKS)
	assert_int(_losses).is_equal(1)
	assert_int(_player.get_health()).is_zero()


func test_repeated_fade_completion_emits_win_once() -> void:
	_room.set_node_mode(true)
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	_room._on_enemy_fade_finished()
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_equal(1)
	assert_int(_births).is_zero()
	assert_int(_room.get_pool_stats()["enemy"]["active"]).is_zero()


func test_repeated_depletion_emits_loss_once() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 2)
	await _probe.ticked
	_player.take_damage(_player.get_health(), Vector2.ZERO)
	await _probe.ticked
	_player.health_depleted.emit()
	await _ticks(SETTLE_TICKS)
	assert_int(_losses).is_equal(1)
	_player.health_depleted.emit()
	await _ticks(SETTLE_TICKS)
	assert_int(_losses).is_equal(1)
	assert_int(_wins).is_zero()


func test_win_and_loss_never_both_emit() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 1)
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	_player.take_damage(_player.get_health(), Vector2.ZERO)
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_equal(1)
	assert_int(_losses).is_zero()


func test_loss_blocks_a_later_win() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 1)
	await _probe.ticked
	_player.take_damage(_player.get_health(), Vector2.ZERO)
	await _ticks(SETTLE_TICKS)
	assert_int(_losses).is_equal(1)
	await _kill_enemy_and_wait_for_fade()
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_zero()
	assert_int(_losses).is_equal(1)
	assert_int(_births).is_zero()


func test_reset_battle_state_allows_the_next_node_to_resolve() -> void:
	_room.set_node_mode(true)
	_room.parameters.edit("stop.heavy_ticks", 7)
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	var capacity: int = _room.get_pool_stats()["enemy"]["capacity"]
	_room.reset_battle_state()
	assert_int(_room.hit_stop_table.heavy_ticks).is_equal(7)
	assert_int(_room.get_pool_stats()["enemy"]["capacity"]).is_equal(capacity)
	_room.respawn_enemy_now()
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_equal(2)
	assert_int(_births).is_equal(1)


func test_turning_node_mode_off_restores_respawn() -> void:
	_room.set_node_mode(true)
	assert_bool(_room.is_node_mode()).is_true()
	_room.set_node_mode(false)
	assert_bool(_room.is_node_mode()).is_false()
	await _probe.ticked
	await _kill_enemy_and_wait_for_fade()
	await _ticks(SETTLE_TICKS)
	assert_int(_wins).is_zero()
	assert_int(_births).is_equal(1)
	assert_that(_room.get_enemy()).is_not_null()


func test_editing_enemy_max_health_updates_active_enemy_for_elite_and_boss() -> void:
	_room.set_node_mode(true)
	await _probe.ticked
	var enemy := _room.get_enemy()
	assert_int(enemy.get_max_health()).is_equal(30)
	assert_int(enemy.get_health()).is_equal(30)

	_room.parameters.edit("enemy.max_health", 50)
	assert_int(enemy.get_max_health()).is_equal(50)
	assert_int(enemy.get_health()).is_equal(50)

	_room.parameters.edit("enemy.max_health", 90)
	assert_int(enemy.get_max_health()).is_equal(90)
	assert_int(enemy.get_health()).is_equal(90)

	enemy.take_damage(50, _player.position)
	assert_int(enemy.get_health()).is_equal(40)
	assert_int(_wins).is_zero()

	enemy.take_damage(40, _player.position)
	await _enemies.child_exiting_tree
	await _probe.ticked
	assert_int(_wins).is_equal(1)
