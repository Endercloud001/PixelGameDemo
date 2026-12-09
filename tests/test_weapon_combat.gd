extends GdUnitTestSuite

const ROOM := "res://scenes/rooms/room_01.tscn"

class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()

var _room: BattleRoom
var _player: Player
var _combat: RoomCombat
var _enemy: Enemy
var _source: ScriptedInputSource
var _probe: PhysicsProbe


func before_test() -> void:
	_room = scene_runner(ROOM).scene() as BattleRoom
	_player = _room.get_player()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_enemy = _room.get_enemy()
	_enemy.set_physics_process(false)
	_enemy.position = Vector2(225, 150)
	_player.position = Vector2(200, 150)
	_source = ScriptedInputSource.new()
	_player.set_input_source(_source)
	_probe = PhysicsProbe.new()
	_probe.process_physics_priority = 50
	_room.add_child(_probe)


func _advance(ticks: int) -> void:
	for tick in ticks:
		await _probe.ticked


func _equip(id: String) -> void:
	assert_bool(_player.equip_weapon(id)).is_true()


func _hold(ticks: int, jump_tick := -1) -> Array[ActionState]:
	var frames: Array[ActionState] = []
	for tick in ticks:
		var frame := ActionState.new()
		frame.attack_pressed = tick == 0
		frame.attack_held = true
		frame.jump_pressed = tick == jump_tick
		frame.jump_held = frame.jump_pressed
		frames.append(frame)
	return frames


func test_dual_blades_press_hits_twice_while_held() -> void:
	_equip("dual_blades")
	await _advance(5)
	var attack_ids: Array[int] = []
	_combat.damage_resolved.connect(func(id: int, _source_node: Player, _target: Enemy, _loss: int) -> void:
		attack_ids.append(id))
	_source.set_frames(_hold(35))
	await _advance(35)
	assert_int(_combat.get_hit_count()).is_equal(2)
	assert_int(attack_ids.size()).is_equal(2)
	if attack_ids.size() == 2:
		assert_bool(attack_ids[0] != attack_ids[1]).is_true()


func test_dual_blades_only_cancels_on_accepted_jump() -> void:
	_equip("dual_blades")
	await _advance(5)
	_source.set_frames(_hold(30, 6))
	await _advance(30)
	assert_int(_combat.get_hit_count()).is_equal(1)

func test_dual_blades_landing_buffered_jump_cancels_second_slash() -> void:
	_equip("dual_blades")
	_enemy.position.x = 400.0
	_player.reset_for_room(Vector2(200, 128))
	_source.set_frames(_hold(20, 9))

	await _advance(10)
	assert_bool(_player.is_grounded()).is_false()
	assert_float(_player.velocity.y).is_greater(0.0)
	await _advance(1)
	assert_float(_player.velocity.y).is_less(0.0)
	await _advance(1)
	assert_bool(_player.is_slashing()).is_false()


func test_dual_blades_second_slash_waits_until_hitstun_ends() -> void:
	_equip("dual_blades")
	_enemy.position.x = 400.0
	_source.set_frames(_hold(30))

	await _advance(10)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.RECOVERY)
	assert_bool(_player.take_damage(1, _enemy.position)).is_true()
	await _advance(2)
	assert_bool(_player.is_in_hitstun()).is_true()
	assert_bool(_player.is_slashing()).is_false()

	await _advance(_player.get_hitstun_ticks())
	assert_bool(_player.is_slashing()).is_false()
	await _advance(1)
	assert_int(_player.get_slash_phase()).is_equal(LongswordSlash.Phase.ANTICIPATION)
	assert_int(_player.get_slash_phase_frame()).is_equal(1)


func _release() -> ActionState:
	var frame := ActionState.new()
	frame.attack_released = true
	return frame


func test_bow_freezes_target_and_cues_perfect_release_once() -> void:
	_equip("bow")
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [240, 300])
	_thin_wall(Vector2(265, 120))
	var first := _room.get_enemies()[0]
	var second := _room.get_enemies()[1]
	for enemy in [first, second]:
		enemy.set_physics_process(false)
		enemy.position.y = 150
	var cues: Array[int] = []
	_combat.bow_perfect_cue.connect(func() -> void: cues.append(1))
	var frames := _hold(44)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(2)
	second.position.x = 215
	first.position.x = 285
	await _advance(42)
	var aim: Dictionary = _combat.get_bow_preview()
	assert_object(aim.get("target")).is_same(first)
	assert_bool(aim.get("blocked")).is_true()
	assert_int(cues.size()).is_equal(1)
	await _advance(1)
	var shots: Array = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_equal(2)
	assert_object(_combat.get_bow_preview().target).is_same(second)


func test_staff_release_before_threshold_and_holding() -> void:
	_equip("staff")
	_room.set_node_mode(true)
	_room.configure_wave([])
	var kinds: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: kinds.append(kind))
	var frames := _hold(3)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(4)
	assert_array(kinds).is_equal(["tap"])
	_source.set_frames(_hold(36))
	await _advance(36)
	assert_array(kinds).is_equal(["tap", "hold", "hold", "hold"])

func test_same_tick_overflow_and_full_pool_bonus() -> void:
	var missiles: Array = []
	for index in 9:
		missiles.append({"origin": Vector2(400, 100), "velocity": Vector2(15, 0),
			"damage": 80, "lifetime_ticks": 1 if index == 0 else 30, "primary": index == 0})
	_combat.request_player_volley(missiles.slice(0, 2))
	_combat.request_player_volley(missiles.slice(2))
	await _advance(1)
	var shots: Array = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(8)
	if shots.size() != 8:
		return
	assert_int(shots[0].damage).is_equal(86)
	assert_int(shots.back().damage).is_equal(86)
	assert_int(_combat.get_player_projectile_stats().capacity).is_equal(8)
	_combat.request_player_volley([missiles[0]])
	await _advance(1)
	assert_int(_combat.get_player_projectiles().size()).is_equal(7)
	_combat.request_player_volley([missiles[0]])
	await _advance(1)
	shots = _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(8)
	if shots.size() == 8:
		assert_int(shots.back().damage).is_equal(108)


func _thin_wall(at: Vector2) -> void:
	var wall := StaticBody2D.new()
	wall.position = at
	var collision := CollisionShape2D.new()
	var rectangle := RectangleShape2D.new()
	rectangle.size = Vector2(2, 100)
	collision.shape = rectangle
	wall.add_child(collision)
	_room.add_child(wall)


func test_rejected_jump_does_not_cancel_second_slash() -> void:
	_equip("dual_blades")
	await _advance(5)
	var first_jump := ActionState.new()
	first_jump.jump_pressed = true
	first_jump.jump_held = true
	_source.set_frames([first_jump])
	await _advance(2)
	assert_bool(_player.is_grounded()).is_false()
	_probe.ticked.connect(func() -> void: _enemy.position.y = _player.position.y)
	_source.set_frames(_hold(23, 6))
	await _advance(19)
	assert_int(_combat.get_hit_count()).is_equal(2)


func test_bow_overload_fires_once_and_rearms_after_release() -> void:
	_equip("bow")
	var kinds: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: kinds.append(kind))
	var frames := _hold(96)
	frames.append(_release())
	frames.append_array(_hold(1))
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(87)
	assert_array(kinds).is_empty()
	await _advance(1)
	assert_array(kinds).is_equal(["overload"])
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_zero()
	await _advance(9)
	assert_array(kinds).is_equal(["overload"])
	await _advance(2)
	assert_array(kinds).is_equal(["overload", "tap"])


func test_bow_cancel_in_perfect_window_does_not_fire() -> void:
	_equip("bow")
	var frames := _hold(43)
	var canceled := ActionState.new()
	canceled.attack_canceled = true
	canceled.attack_released = true
	frames.append(canceled)
	_source.set_frames(frames)
	await _advance(43)
	assert_float(_combat.get_bow_preview().charge).is_greater(0.72)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()
	assert_float(_combat.get_bow_preview().charge).is_equal(0.0)


func test_cone_filters_behind_and_omni_uses_stable_spawn_order_on_ties() -> void:
	_equip("bow")
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [160, 240])
	var enemies := _room.get_enemies()
	for enemy in enemies:
		enemy.position.y = 150
		enemy.set_physics_process(false)
	_player.aim_mode = TouchSettings.CONE_60
	await _advance(1)
	assert_object(_combat.get_bow_preview().target).is_same(enemies[1])
	_player.aim_mode = TouchSettings.OMNI
	await _advance(1)
	assert_object(_combat.get_bow_preview().target).is_same(enemies[0])


func test_projectile_crosses_platform_then_stops_at_floor_without_enemies() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	_combat.request_player_volley([{"origin": Vector2(140, 102), "velocity": Vector2(0, 2400), "damage": 5}])
	await _advance(2)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_float(shots[0].position.y).is_greater(128.0)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_projectile_reflects_and_uses_remaining_motion_then_expires() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([])
	_combat.request_player_volley([{"origin": Vector2(610, 100), "velocity": Vector2(2400, 0),
		"damage": 5, "bounces": 1, "lifetime_ticks": 2}])
	await _advance(2)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_float(shots[0].velocity.x).is_equal(-2400.0)
		assert_float(shots[0].position.x).is_less(620.0)
	await _advance(1)
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_sweep_hits_nearer_enemy_but_wall_stops_shot_before_far_enemy() -> void:
	_room.set_node_mode(true)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [300, 260])
	var enemies := _room.get_enemies()
	for enemy in enemies:
		enemy.position.y = 130
		enemy.set_physics_process(false)
	_thin_wall(Vector2(280, 130))
	var origin := Vector2(340, 130)
	var shot := {"origin": origin, "velocity": Vector2(-6000, 0), "damage": 5, "penetration": 2}
	_combat.request_player_volley([shot])
	await _advance(2)
	assert_bool(enemies[0].get_health() < enemies[0].get_max_health()).is_true()
	assert_int(enemies[1].get_health()).is_equal(enemies[1].get_max_health())
	assert_array(_combat.get_player_projectiles()).is_empty()


func test_bow_charge_and_release_wait_for_room_hit_stop() -> void:
	_equip("bow")
	var frames := _hold(43)
	frames.append(_release())
	_source.set_frames(frames)
	await _advance(43)
	var charge: float = _combat.get_bow_preview().charge
	_room.request_hit_stop(HitStopTable.Level.HEAVY)
	var frozen := _room.get_hit_stop_remaining_ticks()
	await _advance(frozen)
	assert_float(_combat.get_bow_preview().charge).is_equal(charge)
	assert_array(_combat.get_player_projectiles()).is_empty()
	await _advance(1)
	var shots := _combat.get_player_projectiles()
	assert_int(shots.size()).is_equal(1)
	if not shots.is_empty():
		assert_int(shots[0].penetration).is_equal(2)


func test_opening_settings_cancels_keyboard_charge_until_new_press() -> void:
	_equip("bow")
	_player.set_input_source(DeviceInputSource.new())
	var clicks: Array[String] = []
	_combat.player_volley_fired.connect(func(_id: int, kind: String, _count: int) -> void: clicks.append(kind))
	Input.action_press("attack")
	await _advance(43)
	var charge: float = _combat.get_bow_preview().charge
	# 仍按着攻击键时，打开和关上菜单都不会泄漏一个新的按下沿。
	var open_button := _room.get_node("TouchControls/Settings/Open") as Button
	var close_button := _room.get_node("TouchControls/Settings/Menu/Done") as Button
	open_button.pressed.emit()
	close_button.pressed.emit()
	await _advance(1)
	Input.action_release("attack")
	await _advance(2)
	assert_float(charge).is_greater(0.72)
	assert_array(clicks).is_empty()
	Input.action_press("attack")
	await _advance(1)
	Input.action_release("attack")
	await _advance(1)
	assert_array(clicks).is_equal(["tap"])
