extends GdUnitTestSuite

## 战斗向印记接入测试：玩家有效值缓存 + 房间真实命中结算。
## 只断言外部可观察值：有效倍率/有效帧数/攻击框/生命与命中事件伤害。

const ROOM_SCENE := "res://scenes/rooms/room_01.tscn"
const GROUND_Y := 150.0
const ENEMY_GROUND_Y := 154.0
const ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS
const EPSILON := 0.0001


class PhysicsProbe extends Node:
	signal ticked

	func _physics_process(_delta: float) -> void:
		ticked.emit()


var _runner: GdUnitSceneRunner
var _room: BattleRoom
var _player: Player
var _enemy: Enemy
var _combat: RoomCombat
var _probe: PhysicsProbe
var _events: Array[Dictionary] = []


func before_test() -> void:
	_runner = scene_runner(ROOM_SCENE)
	_room = _runner.scene() as BattleRoom
	_player = _room.get_player()
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_probe = PhysicsProbe.new()
	_combat.add_child(_probe)
	_events.clear()
	_combat.enemy_hit.connect(func(damage: int, _direction: int, _lethal: bool) -> void:
		_events.append({"damage": damage})
	)


func after_test() -> void:
	_probe = null
	_combat = null
	_enemy = null
	_player = null
	_room = null
	_runner = null


func _mark(id: String, effect: String, amount: float, kind: String = "sword") -> Dictionary:
	return {"id": id, "kind": kind, "effect": effect, "amount": amount}


func _advance(ticks: int) -> void:
	for i in ticks:
		await _probe.ticked


func _neutral() -> ActionState:
	return ActionState.of_axis(0.0)


func _attack() -> ActionState:
	var state := ActionState.of_axis(0.0)
	state.attack_pressed = true
	return state


func test_attack_damage_mark_scales_damage_without_writing_parameters() -> void:
	var base_damage: int = Player.DEFAULT_ATTACK_DAMAGE
	_player.apply_run_marks([_mark("attack_damage_up", "player.attack_damage", 0.2)])

	assert_int(_player.get_attack_damage()).is_equal(12)
	assert_int(int(_player.get_run_effective_values()["player.attack_damage"])).is_equal(12)
	assert_int(_player._slash.damage).is_equal(12)
	assert_int(int(_player.parameters.read("player.attack_damage"))).is_equal(base_damage)


func test_attack_speed_marks_reduce_ticks_and_never_go_below_one() -> void:
	_player.apply_run_marks([
		_mark("attack_anticipation_down", "player.attack_anticipation_ticks", -0.5),
		_mark("attack_recovery_down", "player.attack_recovery_ticks", -0.75),
	])
	var values := _player.get_run_effective_values()
	assert_int(int(values["player.attack_anticipation_ticks"])).is_equal(2)
	assert_int(int(values["player.attack_recovery_ticks"])).is_equal(2)
	assert_int(_player.attack_anticipation_ticks).is_equal(4)
	assert_int(_player.attack_recovery_ticks).is_equal(8)

	_player.apply_run_marks([
		_mark("attack_anticipation_down", "player.attack_anticipation_ticks", -5.0),
		_mark("attack_recovery_down", "player.attack_recovery_ticks", -5.0),
	])
	values = _player.get_run_effective_values()
	assert_int(int(values["player.attack_anticipation_ticks"])).is_equal(1)
	assert_int(int(values["player.attack_recovery_ticks"])).is_equal(1)


func test_attack_box_mark_scales_offset_and_size_and_reaches_the_slash() -> void:
	_player.apply_run_marks([_mark("attack_range_up", "player.attack_box", 0.25)])

	var expected := Rect2(10.0, -15.0, 40.0, 30.0)
	assert_that(_player.get_run_effective_values()["player.attack_box"]).is_equal(expected)
	assert_that(_player.get_attack_base_box()).is_equal(expected)
	assert_that(_player._slash.base_attack_box()).is_equal(expected)
	# 基值仍由调参表保存，印记不改写共享参数。
	assert_that(_player.attack_box).is_equal(LongswordSlash.DEFAULT_ATTACK_BOX)


func test_crit_chance_is_additive_clamped_and_fully_deterministic_at_bounds() -> void:
	_player.apply_run_marks([
		_mark("crit_chance_up", "player.crit_chance", 0.6),
		_mark("crit_chance_more", "player.crit_chance", 0.6),
	])
	assert_float(_player.get_crit_chance()).is_equal_approx(1.0, EPSILON)
	assert_bool(_player.roll_crit()).is_true()

	_player.apply_run_marks([_mark("crit_chance_up", "player.crit_chance", 0.15)])
	assert_float(_player.get_crit_chance()).is_equal_approx(0.15, EPSILON)

	_player.apply_run_marks([])
	assert_float(_player.get_crit_chance()).is_equal_approx(0.0, EPSILON)
	assert_bool(_player.roll_crit()).is_false()


func test_invulnerability_mark_extends_the_actual_hit_invulnerability() -> void:
	_player.apply_run_marks([_mark("invulnerability_up", "player.invulnerability_ticks", 0.5, "general")])
	assert_int(int(_player.get_run_effective_values()["player.invulnerability_ticks"])).is_equal(90)
	assert_bool(_player.take_damage(10, Vector2.ZERO)).is_true()
	assert_int(_player.get_invulnerable_ticks()).is_equal(90)


func test_max_health_mark_increases_current_health_equally_and_updates_the_hud() -> void:
	var hud := _room.get_node("HealthHud") as HealthHud
	_player.set_health(18)
	_player.apply_run_marks([_mark("max_health_up", "player.max_health", 0.2, "general")])

	assert_int(_player.get_max_health()).is_equal(36)
	assert_int(_player.get_health()).is_equal(24)
	assert_bool(hud.is_using_text()).is_true()
	assert_int(hud.get_displayed_max_health()).is_equal(36)
	assert_str(hud.get_health_text()).is_equal("24 / 36")
	var health_count := hud.get_node("Lives/HealthCount") as Label
	assert_object(health_count.get_theme_font("font")).is_same(UiFont.FONT)
	assert_int(health_count.get_theme_font_size("font_size")).is_equal(UiFont.SIZE_NORMAL)

	# 重复应用同一印记不会再叠加一次等量加血。
	_player.apply_run_marks([_mark("max_health_up", "player.max_health", 0.2, "general")])
	assert_int(_player.get_health()).is_equal(24)

	# 清空印记只收紧上限，不反向扣血。
	_player.apply_run_marks([])
	assert_int(_player.get_max_health()).is_equal(30)
	assert_int(_player.get_health()).is_equal(24)


func _place_and_slash() -> void:
	_player.position = Vector2(300.0, GROUND_Y)
	_player.velocity = Vector2.ZERO
	_enemy.position = Vector2(330.0, ENEMY_GROUND_Y)
	_enemy.velocity = Vector2.ZERO
	var source := ScriptedInputSource.new()
	var frames: Array[ActionState] = [_attack()]
	for i in 40:
		frames.append(_neutral())
	source.set_frames(frames)
	_player.set_input_source(source)
	await _advance(ANTICIPATION_TICKS + 1)


func test_room_combat_applies_scaled_attack_damage_from_marks() -> void:
	_player.apply_run_marks([_mark("attack_damage_up", "player.attack_damage", 0.2)])
	await _place_and_slash()

	assert_int(_enemy.get_health()).is_equal(18)
	assert_int(_events.size()).is_equal(1)
	assert_int(_events[0]["damage"]).is_equal(12)


func test_room_combat_applies_deterministic_crit_damage_at_full_probability() -> void:
	_player.apply_run_marks([
		_mark("crit_chance_up", "player.crit_chance", 0.6),
		_mark("crit_chance_more", "player.crit_chance", 0.6),
	])
	await _place_and_slash()

	assert_float(_player.get_crit_chance()).is_equal_approx(1.0, EPSILON)
	assert_int(_enemy.get_health()).is_equal(15)
	assert_int(_events.size()).is_equal(1)
	assert_int(_events[0]["damage"]).is_equal(15)


func _general_mark(id: String) -> Dictionary:
	for entry: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if entry.id == id:
			return entry.mark
	return {}


func test_full_health_strike_and_critical_damage_stack_after_base_cap() -> void:
	_player.apply_run_marks([
		_general_mark("opening_strike_common"), _general_mark("crit_damage_common"),
		_mark("crit", "player.crit_chance", 1.0),
		_mark("power", "player.attack_damage", 0.8), _mark("extra", "player.attack_damage", 0.8),
	])
	assert_int(_player.get_attack_damage()).is_equal(20)
	await _place_and_slash()
	# 20 × 1.2 × 1.5 × 1.2，最后取整。
	assert_int(_events[0].damage).is_equal(43)


func test_opening_strike_does_not_apply_to_wounded_enemy() -> void:
	_player.apply_run_marks([_general_mark("opening_strike_epic")])
	_enemy.take_damage(1, Vector2.ZERO)
	await _place_and_slash()
	assert_int(_events[0].damage).is_equal(10)


func test_defensive_marks_modify_actual_hit_and_slow() -> void:
	_player.apply_run_marks([
		_general_mark("hitstun_rare"), _general_mark("knockback_speed_rare"),
		_general_mark("slow_strength_epic"), _general_mark("low_guard_common"),
	])
	_player.apply_slow(&"ice", 0.5, 60)
	assert_float(_player.get_slow_ratio()).is_equal_approx(0.2, EPSILON)
	_player.set_health(15)
	assert_bool(_player.take_damage(10, Vector2.ZERO)).is_true()
	assert_int(_player.get_health()).is_equal(7)
	assert_int(_player.get_hitstun_ticks()).is_equal(4)
	await _advance(1)
	assert_float(absf(_player.velocity.x)).is_equal_approx(72.0, EPSILON)
