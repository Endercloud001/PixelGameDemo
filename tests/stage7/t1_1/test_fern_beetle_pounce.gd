extends GdUnitTestSuite

const ROOM_2X := "res://scenes/rooms/room_01_scale2x.tscn"
const L1Profiles := preload("res://scripts/rooms/floors/l1/profiles.gd")


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


func _advance(probe: PhysicsProbe, ticks := 1) -> void:
	for _i in ticks:
		await probe.ticked


func test_fern_beetle_crouches_before_pouncing_and_bites_only_in_the_lunge() -> void:
	var room := auto_free(preload(ROOM_2X).instantiate()) as BattleRoom
	add_child(room)
	room.set_node_mode(true)
	var profile := L1Profiles.profile("fern_beetle")
	assert_str(EnemyProfile.validate(profile)).is_empty()
	room.configure_wave([Enemy.KIND_CHASER], [160.0], [profile])
	var probe := PhysicsProbe.new()
	probe.process_physics_priority = 10
	room.add_child(probe)
	var player := room.get_player()
	player.global_position = Vector2(480.0, 314.0)
	player.velocity = Vector2.ZERO
	var neutral: Array[ActionState] = []
	for _i in 120:
		neutral.append(ActionState.new())
	var source := ScriptedInputSource.new()
	source.set_frames(neutral)
	player.set_input_source(source)
	await _advance(probe, 1)
	var enemy := room.get_enemy()
	assert_object(enemy).is_not_null()
	assert_float(absf(player.global_position.x - enemy.global_position.x)).is_greater(
		enemy.get_stop_distance()
	)
	var sprite := enemy.get_node("Visual/EnemySprite") as AnimatedSprite2D
	var start_health := player.get_health()
	var windup_ticks := 0
	var windup_frames := {}
	var saw_charge_anim := false
	var damage_state := ""
	var damage_after_windup := false
	var saw_stun := false
	for _tick in 120:
		await probe.ticked
		var state := enemy.get_behavior_state()
		if state == Enemy.BEHAVIOR_WINDUP:
			windup_ticks += 1
			if str(sprite.animation) == "windup":
				windup_frames[sprite.frame] = true
			assert_bool(enemy.can_contact_attack()).is_false()
			assert_int(player.get_health()).is_equal(start_health)
		elif state == Enemy.BEHAVIOR_CHARGE:
			if str(sprite.animation) == "attack":
				saw_charge_anim = true
		elif state == Enemy.BEHAVIOR_STUN:
			saw_stun = true
		if player.get_health() < start_health and damage_state.is_empty():
			damage_state = state
			damage_after_windup = windup_ticks >= int(profile.attack.windup_ticks) \
				and not windup_frames.is_empty()
		if not damage_state.is_empty() and saw_stun:
			break
	assert_int(windup_ticks).is_greater_equal(int(profile.attack.windup_ticks))
	assert_int(windup_frames.size()).is_greater_equal(2)
	assert_bool(saw_charge_anim).is_true()
	assert_str(damage_state).is_equal(Enemy.BEHAVIOR_CHARGE)
	assert_bool(damage_after_windup).is_true()
	assert_int(start_health - player.get_health()).is_equal(10)
	assert_bool(saw_stun).is_true()
