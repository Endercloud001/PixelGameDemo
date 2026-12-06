extends GdUnitTestSuite

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _room: BattleRoom
var _player: Player
var _enemy: Enemy
var _combat: RoomCombat
var _camera: FollowCamera
var _probe: PhysicsProbe


func before_test() -> void:
	_room = scene_runner(ROOM_SCENE).scene() as BattleRoom
	_player = _room.get_player()
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_camera = _room.get_node("Camera") as FollowCamera
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 10
	_room.add_child(_probe)


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _drive(frames: Array[ActionState]) -> void:
	var source := ScriptedInputSource.new()
	source.set_frames(frames)
	_player.set_input_source(source)


func _place_bodies(enemy_x: float) -> void:
	_player.position = Vector2(300.0, 150.0)
	_player.velocity = Vector2.ZERO
	_enemy.position = Vector2(enemy_x, 154.0)
	_enemy.velocity = Vector2.ZERO


## 前摇留在接触范围外；需要同帧接触时，只在首个有效帧前挪近。
func _land_hit(lethal: bool, contact_overlap: bool = false) -> void:
	_place_bodies(338.0)
	if lethal:
		assert_bool(_enemy.take_damage(_enemy.get_health() - 1, _player.position)).is_true()
	var attack := ActionState.of_axis(1.0)
	attack.attack_pressed = true
	var frames: Array[ActionState] = [attack]
	for i in _player.attack_anticipation_ticks + 1:
		frames.append(ActionState.of_axis(1.0))
	_drive(frames)
	await _advance(_player.attack_anticipation_ticks)
	if contact_overlap:
		_enemy.position.x = _player.position.x + 10.0
	await _advance(1)
	assert_int(_combat.get_hit_count()).is_equal(1)


func _drive_jump_and_attack_on(frozen_tick: int) -> void:
	var frames: Array[ActionState] = []
	for i in frozen_tick - 1:
		frames.append(ActionState.new())
	var pressed := ActionState.new()
	pressed.jump_pressed = true
	pressed.attack_pressed = true
	frames.append(pressed)
	_drive(frames)


func test_contact_holds_both_bodies_and_blink_while_invulnerability_counts_down() -> void:
	_place_bodies(312.0)
	await _advance(1)
	assert_int(_combat.get_contact_hit_count()).is_equal(1)
	var ticks := _room.hit_stop_table.ticks_for(HitStopTable.Level.LIGHT)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(ticks)
	var player_position := _player.position
	var enemy_position := _enemy.position
	var visual := _player.get_node("Visual") as Node2D
	var visibility := visual.visible
	for i in ticks:
		await _advance(1)
		assert_bool(_room.is_hit_stop_active()).is_true()
		assert_vector(_player.position).is_equal(player_position)
		assert_vector(_enemy.position).is_equal(enemy_position)
		assert_bool(visual.visible).is_equal(visibility)
		assert_int(_player.get_invulnerable_ticks()).is_equal(_player.invulnerability_ticks - i - 1)
		assert_int(_player.get_hitstun_ticks()).is_equal(_player.hitstun_ticks)
	await _advance(1)
	assert_bool(_room.is_hit_stop_active()).is_false()
	assert_float(_player.position.x).is_less(player_position.x)


func test_regular_hit_freezes_slash_flash_movement_and_camera_for_six_ticks() -> void:
	await _land_hit(false)
	var ticks := _room.hit_stop_table.ticks_for(HitStopTable.Level.MEDIUM)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(ticks)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ACTIVE)
	var player_position := _player.position
	var enemy_position := _enemy.position
	var camera_position := _camera.position
	var attack_frame := _player.get_slash_phase_frame()
	var frames: Array[ActionState] = []
	for i in ticks + 2:
		frames.append(ActionState.of_axis(1.0))
	_drive(frames)
	for i in ticks:
		await _advance(1)
		assert_bool(_room.is_hit_stop_active()).is_true()
		assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(ticks - i - 1)
		assert_vector(_player.position).is_equal(player_position)
		assert_vector(_enemy.position).is_equal(enemy_position)
		assert_vector(_camera.position).is_equal(camera_position)
		assert_int(_player.get_slash_phase_frame()).is_equal(attack_frame)
		assert_float(_enemy.get_visual_flash()).is_equal(1.0)
		assert_int(_enemy.get_hitstun_ticks()).is_equal(_enemy.hitstun_ticks)
	await _advance(1)
	assert_bool(_room.is_hit_stop_active()).is_false()
	assert_int(_player.get_slash_phase_frame()).is_equal(attack_frame + 1)
	assert_float(_player.position.x).is_greater(player_position.x)
	assert_float(_enemy.position.x).is_greater(enemy_position.x)
	assert_int(_combat.get_hit_count()).is_equal(1)


func test_attack_and_contact_both_settle_before_a_shared_medium_stop() -> void:
	var event_order: Array[String] = []
	_combat.enemy_hit.connect(func(_damage: int, _direction: int, _lethal: bool) -> void:
		event_order.append("attack")
	)
	_combat.contact_damage_dealt.connect(func(_damage: int) -> void:
		event_order.append("contact")
	)
	await _land_hit(false, true)
	assert_array(event_order).is_equal(["attack", "contact"])
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(
		_room.hit_stop_table.ticks_for(HitStopTable.Level.MEDIUM)
	)


func test_lethal_hit_holds_death_fade_and_replays_eligible_jump_and_attack() -> void:
	await _land_hit(true, true)
	assert_int(_combat.get_contact_hit_count()).is_equal(0)
	assert_bool(_enemy.is_dying()).is_true()
	var ticks := _room.hit_stop_table.ticks_for(HitStopTable.Level.HEAVY)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(ticks)
	_drive_jump_and_attack_on(ticks)
	await _advance(ticks)
	assert_bool(_room.is_hit_stop_active()).is_true()
	assert_bool(_player.is_on_floor()).is_true()
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(0)
	assert_float(_enemy.get_visual_alpha()).is_equal(1.0)
	await _advance(1)
	assert_bool(_room.is_hit_stop_active()).is_false()
	assert_float(_player.velocity.y).is_less(0.0)
	assert_int(_enemy.get_death_fade_elapsed_ticks()).is_equal(1)
	assert_float(_enemy.get_visual_alpha()).is_less(1.0)
	await _advance(_player.attack_active_ticks - 1 + _player.attack_recovery_ticks)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)


func test_jump_and_attack_at_the_start_of_a_heavy_stop_expire_in_real_ticks() -> void:
	await _land_hit(true)
	var ticks := _room.hit_stop_table.ticks_for(HitStopTable.Level.HEAVY)
	assert_int(ticks).is_greater(_player.jump_buffer_ticks)
	assert_int(ticks).is_greater(InputBuffer.DEFAULT_ATTACK_WINDOW_TICKS)
	_drive_jump_and_attack_on(1)
	await _advance(ticks + 1)
	assert_bool(_player.is_on_floor()).is_true()
	assert_float(_player.velocity.y).is_equal(0.0)
	await _advance(_player.attack_active_ticks - 1 + _player.attack_recovery_ticks)
	assert_bool(_player.is_slashing()).is_false()


func test_external_stop_skips_combat_and_can_be_cancelled_after_live_tuning() -> void:
	_place_bodies(312.0)
	_room.parameters.edit("stop.light_ticks", 4)
	_room.request_hit_stop(HitStopTable.Level.LIGHT)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(4)
	await _advance(1)
	assert_int(_combat.get_contact_hit_count()).is_equal(0)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(3)
	_room.cancel_hit_stop()
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(0)
	_room.parameters.edit("stop.light_ticks", 2)
	await _advance(1)
	assert_int(_combat.get_contact_hit_count()).is_equal(1)
	assert_int(_room.get_hit_stop_remaining_ticks()).is_equal(2)
