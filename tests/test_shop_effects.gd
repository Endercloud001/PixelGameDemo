extends GdUnitTestSuite

## 商店补给物与赐福在 Player 上的真实战斗期效果（无房间敌群干扰）。

const PLAYER_SCENE := "res://scenes/actors/player.tscn"

var _player: Player


func before_test() -> void:
	_player = auto_free(load(PLAYER_SCENE).instantiate()) as Player
	add_child(_player)


func after_test() -> void:
	_player = null


func _supplement(effect: String, amount: float) -> Dictionary:
	return {"id": "test_" + effect, "effect": effect, "amount": amount, "scope": "next_battle"}


func test_attack_and_crit_supplements_change_the_effective_combat_values() -> void:
	var base_damage := EconomyRules.base_attack_damage()
	_player.apply_battle_supplements([
		_supplement("next_attack_damage", 0.2),
		_supplement("next_crit_chance", 0.15),
	])

	assert_int(_player.get_attack_damage()).is_equal(roundi(float(base_damage) * 1.2))
	assert_float(_player.get_crit_chance()).is_equal_approx(0.15, 0.0001)
	assert_float(float(_player.get_battle_supplement_bonuses()["attack_damage"]))\
		.is_equal_approx(0.2, 0.0001)
	assert_float(float(_player.get_battle_supplement_bonuses()["crit_chance"]))\
		.is_equal_approx(0.15, 0.0001)


func test_floor_damage_reduction_supplement_reduces_incoming_damage() -> void:
	_player.apply_battle_supplements([_supplement("floor_damage_reduction", 0.2)])
	var max_health := _player.get_max_health()
	_player.set_health(max_health)
	_player._invulnerable_ticks = 0

	assert_bool(_player.take_damage(10, Vector2.ZERO)).is_true()

	assert_int(_player.get_health()).is_equal(max_health - 8)


func test_opening_guard_benediction_halves_only_the_first_hit() -> void:
	_player.apply_run_benedictions([RunState.BENEDICTION_OPENING_SURGE])
	_player.set_opening_guard_damage_multiplier(0.5)
	assert_float(_player.get_opening_guard_damage_multiplier()).is_equal_approx(0.5, 0.0001)
	var max_health := _player.get_max_health()
	_player.set_health(max_health)
	_player._invulnerable_ticks = 0

	assert_bool(_player.take_damage(10, Vector2.ZERO)).is_true()
	assert_int(_player.get_health()).is_equal(max_health - 5)

	_player._invulnerable_ticks = 0
	assert_bool(_player.take_damage(10, Vector2.ZERO)).is_true()
	assert_int(_player.get_health()).is_equal(max_health - 15)


func test_clearing_supplements_restores_the_base_values() -> void:
	var baseline := _player.get_attack_damage()
	_player.apply_battle_supplements([_supplement("next_attack_damage", 0.2)])
	assert_int(_player.get_attack_damage()).is_greater(baseline)

	_player.apply_battle_supplements([])
	assert_int(_player.get_attack_damage()).is_equal(baseline)
	assert_float(_player.get_crit_chance()).is_equal_approx(0.0, 0.0001)
