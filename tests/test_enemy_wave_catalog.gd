extends GdUnitTestSuite

## 阶段 5 T1b（#94）三大家族敌群目录的独立校验：
## 角色下限、家族轮廓/配色区分、`EnemyProfile` 严格合法、无按层乘数字段，
## 以及按 `(seed, floor_index, node_index, node_type, route.variant)` 的确定性。

const TYPE_COMBAT := "combat"
const TYPE_ELITE := "elite"
const TYPE_BOSS := "boss"


func test_catalog_passes_strict_validation_with_three_families_and_roles() -> void:
	assert_str(EnemyWaveCatalog.validate_catalog()).is_empty()
	assert_array(EnemyWaveCatalog.FAMILIES).is_equal([
		EnemyWaveCatalog.FAMILY_FANTASY_BEAST,
		EnemyWaveCatalog.FAMILY_ROBOT,
		EnemyWaveCatalog.FAMILY_HUMANOID,
	])
	assert_array(EnemyWaveCatalog.ROLES).is_equal([
		EnemyWaveCatalog.ROLE_CHASE,
		EnemyWaveCatalog.ROLE_RANGED,
		EnemyWaveCatalog.ROLE_ELITE,
	])
	var expected_kinds := {
		EnemyWaveCatalog.ROLE_CHASE: Enemy.KIND_CHASER,
		EnemyWaveCatalog.ROLE_RANGED: Enemy.KIND_PLANT,
		EnemyWaveCatalog.ROLE_ELITE: Enemy.KIND_ELITE,
	}
	for role: String in EnemyWaveCatalog.ROLES:
		assert_str(EnemyWaveCatalog.kind_for_role(role)).is_equal(expected_kinds[role])
	for family: String in EnemyWaveCatalog.FAMILIES:
		for role: String in EnemyWaveCatalog.ROLES:
			var profile := EnemyWaveCatalog.profile(family, role)
			assert_bool(profile.is_empty()).is_false()
			assert_str(EnemyProfile.validate(profile)).is_empty()
			assert_bool(str(profile["id"]).begins_with(family)).is_true()
			# 每个实例都必须自带外形、主色、边框与饰块，而不是只靠 KIND 默认。
			for required: String in [
				"body_size", "body_color", "outline_color", "outline_margin",
				"patch_color", "patch_size", "patch_offset",
			]:
				assert_bool(profile.has(required)).is_true()


func test_profiles_are_visually_distinct_within_and_across_families() -> void:
	for family: String in EnemyWaveCatalog.FAMILIES:
		var sizes := {}
		var colors := {}
		for role: String in EnemyWaveCatalog.ROLES:
			var profile := EnemyWaveCatalog.profile(family, role)
			var size: Vector2 = profile["body_size"]
			var color: Color = profile["body_color"]
			assert_bool(sizes.has(size)).is_false()
			assert_bool(colors.has(color)).is_false()
			sizes[size] = role
			colors[color] = role
	for role: String in EnemyWaveCatalog.ROLES:
		var sizes := {}
		var colors := {}
		for family: String in EnemyWaveCatalog.FAMILIES:
			var profile := EnemyWaveCatalog.profile(family, role)
			var size: Vector2 = profile["body_size"]
			var color: Color = profile["body_color"]
			assert_bool(sizes.has(size)).is_false()
			assert_bool(colors.has(color)).is_false()
			sizes[size] = family
			colors[color] = family


func test_parameters_stay_absolute_and_have_no_per_floor_multipliers() -> void:
	for family: String in EnemyWaveCatalog.FAMILIES:
		for role: String in EnemyWaveCatalog.ROLES:
			var profile := EnemyWaveCatalog.profile(family, role)
			for key: Variant in profile:
				assert_bool(key is String).is_true()
				assert_bool(EnemyProfile.FIELDS.has(key)).is_true()
				assert_bool(str(key).contains("floor")).is_false()
				assert_bool(str(key).contains("scale")).is_false()
				assert_bool(str(key).contains("multiplier")).is_false()
			assert_int(int(profile["max_health"])).is_between(20, 70)
			assert_float(float(profile["move_speed"])).is_between(20.0, 60.0)
			assert_float(float(profile["stop_distance"])).is_between(20.0, 40.0)
			assert_int(int(profile["contact_damage"])).is_between(6, 16)
			if role == EnemyWaveCatalog.ROLE_RANGED:
				var attack: Dictionary = profile["attack"]
				assert_int(int(attack["windup_ticks"])).is_between(12, 30)
				assert_float(float(attack["projectile_speed"])).is_between(80.0, 140.0)
				assert_int(int(attack["projectile_damage"])).is_between(4, 10)
			if role == EnemyWaveCatalog.ROLE_ELITE:
				var attack: Dictionary = profile["attack"]
				assert_int(int(attack["windup_ticks"])).is_between(20, 40)
				assert_float(float(attack["charge_speed"])).is_between(190.0, 230.0)
				assert_int(int(attack["stun_ticks"])).is_between(30, 60)
				# A+B 组合冲锋预警对家族精英默认开启。
				assert_bool(bool(profile.get("charge_telegraph", true))).is_true()


func test_family_binding_follows_the_floor_two_variant_and_floor_three() -> void:
	assert_str(EnemyWaveCatalog.family_for(
		1, RouteGenerator.VARIANT_FANTASY_BEAST
	)).is_equal(EnemyWaveCatalog.FAMILY_FANTASY_BEAST)
	assert_str(EnemyWaveCatalog.family_for(
		1, RouteGenerator.VARIANT_ROBOT
	)).is_equal(EnemyWaveCatalog.FAMILY_ROBOT)
	# 未知/空变体（手工路线、旧数据）确定性回落幻想生物。
	assert_str(EnemyWaveCatalog.family_for(1, "")).is_equal(
		EnemyWaveCatalog.FAMILY_FANTASY_BEAST
	)
	assert_str(EnemyWaveCatalog.family_for(1, "bogus")).is_equal(
		EnemyWaveCatalog.FAMILY_FANTASY_BEAST
	)
	assert_str(EnemyWaveCatalog.family_for(2, "")).is_equal(
		EnemyWaveCatalog.FAMILY_HUMANOID
	)
	assert_str(EnemyWaveCatalog.family_for(2, RouteGenerator.VARIANT_ROBOT)).is_equal(
		EnemyWaveCatalog.FAMILY_HUMANOID
	)
	assert_str(EnemyWaveCatalog.family_for(0, RouteGenerator.VARIANT_ROBOT)).is_empty()
	assert_str(EnemyWaveCatalog.family_for(RouteGenerator.FLOOR_COUNT, "")).is_empty()


func test_normal_waves_are_deterministic_and_cover_chase_and_ranged() -> void:
	var sizes := {}
	var role_sets := {}
	for seed_value in range(1, 41):
		for floor_index in [1, 2]:
			var variant := ""
			if floor_index == 1:
				variant = RouteGenerator.VARIANT_ROBOT if seed_value % 2 == 0 \
					else RouteGenerator.VARIANT_FANTASY_BEAST
			for node_index in RouteGenerator.NODES_PER_FLOOR:
				var plan := EnemyWaveCatalog.wave_for(
					seed_value, floor_index, node_index, TYPE_COMBAT, variant
				)
				assert_dict(plan).is_equal(EnemyWaveCatalog.wave_for(
					seed_value, floor_index, node_index, TYPE_COMBAT, variant
				))
				var roles: Array = plan["roles"]
				sizes[roles.size()] = true
				role_sets[str(roles)] = true
				assert_int(plan["profiles"].size()).is_equal(plan["kinds"].size())
				assert_bool(plan["kinds"].has(Enemy.KIND_CHASER)).is_true()
				for index in plan["kinds"].size():
					var kind: String = plan["kinds"][index]
					assert_bool(kind in [Enemy.KIND_CHASER, Enemy.KIND_PLANT]).is_true()
					assert_str(EnemyWaveCatalog.kind_for_role(str(roles[index]))).is_equal(kind)
					assert_str(EnemyProfile.validate(plan["profiles"][index])).is_empty()
	assert_dict(sizes).is_equal({1: true, 2: true})
	assert_bool(role_sets.has(str([EnemyWaveCatalog.ROLE_CHASE]))).is_true()
	assert_bool(role_sets.has(str([
		EnemyWaveCatalog.ROLE_CHASE, EnemyWaveCatalog.ROLE_RANGED,
	]))).is_true()
	assert_bool(role_sets.has(str([
		EnemyWaveCatalog.ROLE_RANGED, EnemyWaveCatalog.ROLE_CHASE,
	]))).is_true()


func test_elite_waves_use_the_family_elite_and_boss_nodes_use_their_own_role() -> void:
	for floor_index in [1, 2]:
		for seed_value in range(1, 6):
			var variant: String = RouteGenerator.VARIANT_ROBOT if seed_value % 2 == 0 \
				else RouteGenerator.VARIANT_FANTASY_BEAST
			var family := EnemyWaveCatalog.family_for(floor_index, variant)
			var plan := EnemyWaveCatalog.wave_for(
				seed_value, floor_index, 3, TYPE_ELITE, variant
			)
			assert_str(str(plan["family"])).is_equal(family)
			assert_array(plan["kinds"]).is_equal([Enemy.KIND_ELITE])
			assert_int(plan["profiles"].size()).is_equal(1)
			assert_dict(plan["profiles"][0]).is_equal(
				EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_ELITE)
			)
			assert_bool(bool(plan["profiles"][0].get("charge_telegraph", true))).is_true()
			var boss := EnemyWaveCatalog.wave_for(
				seed_value, floor_index, 5, TYPE_BOSS, variant
			)
			if family == EnemyWaveCatalog.FAMILY_ROBOT:
				assert_dict(boss).is_empty()
			else:
				assert_array(boss.get("kinds", [])).is_equal([Enemy.KIND_CHIMERA_BOSS])
				assert_array(boss.get("roles", [])).is_equal([EnemyWaveCatalog.ROLE_BOSS])
	# 首层与越界层完全不由本目录接管。
	assert_bool(EnemyWaveCatalog.wave_for(11, 0, 0, TYPE_COMBAT, "").is_empty()).is_true()
	assert_bool(EnemyWaveCatalog.wave_for(
		11, RouteGenerator.FLOOR_COUNT, 0, TYPE_COMBAT, ""
	).is_empty()).is_true()


func test_profile_lookup_returns_an_independent_copy() -> void:
	var reference := EnemyWaveCatalog.profile(
		EnemyWaveCatalog.FAMILY_ROBOT, EnemyWaveCatalog.ROLE_ELITE
	)
	var original_size: Vector2 = reference["body_size"]
	reference["body_size"] = Vector2(1.0, 1.0)
	reference["max_health"] = 1
	var fresh := EnemyWaveCatalog.profile(
		EnemyWaveCatalog.FAMILY_ROBOT, EnemyWaveCatalog.ROLE_ELITE
	)
	assert_vector(fresh["body_size"]).is_equal(original_size)
	assert_int(int(fresh["max_health"])).is_equal(60)
	assert_bool(EnemyWaveCatalog.profile("bogus_family", "elite").is_empty()).is_true()
	assert_bool(EnemyWaveCatalog.profile(
		EnemyWaveCatalog.FAMILY_ROBOT, "bogus_role"
	).is_empty()).is_true()
