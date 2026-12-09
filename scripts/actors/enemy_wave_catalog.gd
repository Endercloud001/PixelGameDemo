class_name EnemyWaveCatalog
extends RefCounted

## 阶段 5 T1b（#94）：第 2、3 层三大家族（幻想生物 / 机器人 / 类人种族）的
## 普通追击、普通远程与精英冲撞敌群目录，以及按节点坐标的确定性波次计划。
##
## 复用 T1a 的 `EnemyProfile` 接缝与既有 `chaser / plant / elite` 行为骨架：
## 目录只描述单个实例的外观与参数，不新增 KIND、不引入按层乘数字段
## （ADR-0003 的绝对数值口径）。每个家族都至少覆盖三种战术角色：
##   chase  → `Enemy.KIND_CHASER`（追击）
##   ranged → `Enemy.KIND_PLANT`（保持距离、前摇后发射水平弹）
##   elite  → `Enemy.KIND_ELITE`（蓄力预警 → 冲撞 → 暴露窗口，保留 A+B 预警）
##
## 波次计划只依赖 `(seed, floor_index, node_index, node_type, route.variant)`，
## 同一输入永远得到同一份 kinds / profiles；首层（`floor_index == 0`）不进入本
## 目录。幻想生物与类人家族的 Boss 复用 `Enemy.KIND_CHIMERA_BOSS`。
##
## 所有配置都是常量表，取用时一律深拷贝，调用方修改不会污染目录本身。

const FAMILY_FANTASY_BEAST := "fantasy_beast"
const FAMILY_ROBOT := "robot"
const FAMILY_HUMANOID := "humanoid"

const FAMILIES: Array[String] = [
	FAMILY_FANTASY_BEAST,
	FAMILY_ROBOT,
	FAMILY_HUMANOID,
]

const ROLE_CHASE := "chase"
const ROLE_RANGED := "ranged"
const ROLE_ELITE := "elite"
const ROLE_BOSS := "boss"

const ROLES: Array[String] = [
	ROLE_CHASE,
	ROLE_RANGED,
	ROLE_ELITE,
]

## 三大家族的实例配置。键必须是 `EnemyProfile.FIELDS` 的子集，由
## `EnemyProfile.validate()` 在 `validate_catalog()` 与 `Enemy.apply_profile()`
## 两处严格校验；任何按层放大的键都会被当成未知字段拒绝。
const PROFILES := {
	FAMILY_FANTASY_BEAST: {
		# 宽身、铜角，撞墙后留出一段完整的反击时间。
		ROLE_BOSS: {
			"id": "fantasy_beast_boss",
			"body_size": Vector2(56.0, 36.0),
			"body_color": Color(0.18, 0.41, 0.31),
			"outline_color": Color(0.70, 0.82, 0.42),
			"phase2_outline_color": Color(1.0, 0.57, 0.25),
			"outline_margin": 3.0,
			"patch_color": Color(0.87, 0.65, 0.33),
			"patch_size": Vector2(16.0, 12.0),
			"patch_offset": Vector2(10.0, -24.0),
			"max_health": 88,
			"move_speed": 31.0,
			"stop_distance": 43.0,
			"contact_damage": 12,
			"charge_telegraph": true,
			"attack": {
				"opening_cooldown_ticks": 48,
				"windup_ticks": 32,
				"charge_speed": 206.0,
				"stun_ticks": 78,
				"charge_cooldown_ticks": 104,
				"opening_volley_cooldown_ticks": 105,
				"volley_windup_ticks": 25,
				"volley_cooldown_ticks": 96,
				"phase2_windup_ticks": 23,
				"phase2_charge_cooldown_ticks": 84,
				"phase2_volley_windup_ticks": 21,
				"phase2_volley_cooldown_ticks": 73,
				"projectile_speed": 95.0,
				"projectile_damage": 8,
			},
		},
		# 苔林幻兽：低矮苔绿追猎者、紫色孢囊远程与树皮重角的冲锋精英。
		ROLE_CHASE: {
			"id": "fantasy_beast_moss_stalker",
			"body_size": Vector2(24.0, 22.0),
			"body_color": Color(0.34, 0.62, 0.30, 1.0),
			"outline_color": Color(0.68, 0.92, 0.45, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.16, 0.32, 0.15, 1.0),
			"patch_size": Vector2(9.0, 7.0),
			"patch_offset": Vector2(8.0, -15.0),
			"max_health": 26,
			"move_speed": 44.0,
			"stop_distance": 24.0,
			"contact_damage": 9,
		},
		ROLE_RANGED: {
			"id": "fantasy_beast_spore_spitter",
			"body_size": Vector2(20.0, 28.0),
			"body_color": Color(0.56, 0.40, 0.74, 1.0),
			"outline_color": Color(0.84, 0.66, 0.96, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.88, 0.72, 0.34, 1.0),
			"patch_size": Vector2(12.0, 10.0),
			"patch_offset": Vector2(8.0, -20.0),
			"max_health": 22,
			"move_speed": 34.0,
			"stop_distance": 26.0,
			"contact_damage": 8,
			"attack": {
				"opening_cooldown_ticks": 28,
				"windup_ticks": 22,
				"fire_cooldown_ticks": 165,
				"projectile_speed": 105.0,
				"projectile_damage": 6,
				"projectile_size": Vector2(8.0, 5.0),
				"stand_min_distance": 120.0,
				"stand_max_distance": 210.0,
			},
		},
		ROLE_ELITE: {
			"id": "fantasy_beast_thorn_charger",
			"body_size": Vector2(34.0, 28.0),
			"body_color": Color(0.62, 0.28, 0.16, 1.0),
			"outline_color": Color(0.97, 0.80, 0.30, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.36, 0.20, 0.12, 1.0),
			"patch_size": Vector2(14.0, 10.0),
			"patch_offset": Vector2(10.0, -19.0),
			"max_health": 56,
			"move_speed": 40.0,
			"stop_distance": 26.0,
			"contact_damage": 14,
			"attack": {
				"opening_cooldown_ticks": 55,
				"windup_ticks": 30,
				"charge_speed": 205.0,
				"charge_max_ticks": 180,
				"stun_ticks": 42,
				"charge_cooldown_ticks": 72,
			},
		},
	},
	FAMILY_ROBOT: {
		# 维修舱机兵：宽扁锈色爬行者、竖立蓝钢炮台与灰色攻城冲车。
		ROLE_CHASE: {
			"id": "robot_scrap_crawler",
			"body_size": Vector2(28.0, 18.0),
			"body_color": Color(0.42, 0.56, 0.70, 1.0),
			"outline_color": Color(0.35, 0.85, 0.95, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.74, 0.32, 0.22, 1.0),
			"patch_size": Vector2(10.0, 6.0),
			"patch_offset": Vector2(9.0, -13.0),
			"max_health": 28,
			"move_speed": 46.0,
			"stop_distance": 24.0,
			"contact_damage": 9,
		},
		ROLE_RANGED: {
			"id": "robot_turret_drone",
			"body_size": Vector2(24.0, 32.0),
			"body_color": Color(0.26, 0.36, 0.50, 1.0),
			"outline_color": Color(0.30, 0.80, 0.92, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.90, 0.78, 0.25, 1.0),
			"patch_size": Vector2(12.0, 8.0),
			"patch_offset": Vector2(10.0, -22.0),
			"max_health": 24,
			"move_speed": 32.0,
			"stop_distance": 28.0,
			"contact_damage": 8,
			"attack": {
				"opening_cooldown_ticks": 24,
				"windup_ticks": 18,
				"fire_cooldown_ticks": 150,
				"projectile_speed": 115.0,
				"projectile_damage": 6,
				"projectile_size": Vector2(8.0, 5.0),
				"stand_min_distance": 130.0,
				"stand_max_distance": 220.0,
			},
		},
		ROLE_ELITE: {
			"id": "robot_siege_ram",
			"body_size": Vector2(32.0, 24.0),
			"body_color": Color(0.50, 0.55, 0.60, 1.0),
			"outline_color": Color(0.98, 0.72, 0.22, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.72, 0.22, 0.18, 1.0),
			"patch_size": Vector2(13.0, 8.0),
			"patch_offset": Vector2(9.0, -16.0),
			"max_health": 60,
			"move_speed": 38.0,
			"stop_distance": 26.0,
			"contact_damage": 14,
			"attack": {
				"opening_cooldown_ticks": 48,
				"windup_ticks": 28,
				"charge_speed": 218.0,
				"charge_max_ticks": 180,
				"stun_ticks": 38,
				"charge_cooldown_ticks": 66,
			},
		},
	},
	FAMILY_HUMANOID: {
		# 直身、斜挂饰带，半血后以亮色边框提示齐射加快。
		ROLE_BOSS: {
			"id": "humanoid_boss",
			"body_size": Vector2(30.0, 48.0),
			"body_color": Color(0.23, 0.28, 0.48),
			"outline_color": Color(0.63, 0.72, 0.92),
			"phase2_outline_color": Color(1.0, 0.43, 0.67),
			"outline_margin": 2.0,
			"patch_color": Color(0.85, 0.62, 0.36),
			"patch_size": Vector2(7.0, 22.0),
			"patch_offset": Vector2(5.0, -7.0),
			"max_health": 96,
			"move_speed": 34.0,
			"stop_distance": 66.0,
			"contact_damage": 11,
			"attack": {
				"opening_cooldown_ticks": 220,
				"windup_ticks": 37,
				"charge_speed": 183.0,
				"stun_ticks": 42,
				"charge_cooldown_ticks": 156,
				"opening_volley_cooldown_ticks": 19,
				"volley_windup_ticks": 18,
				"volley_cooldown_ticks": 53,
				"phase2_windup_ticks": 27,
				"phase2_charge_cooldown_ticks": 116,
				"phase2_volley_windup_ticks": 13,
				"phase2_volley_cooldown_ticks": 39,
				"projectile_speed": 140.0,
				"phase2_projectile_speed": 167.0,
				"projectile_damage": 8,
			},
		},
		# 三层类人：窄高绯红剑客、紫袍咒术师与金甲冲锋武士。
		ROLE_CHASE: {
			"id": "humanoid_blade_raider",
			"body_size": Vector2(18.0, 30.0),
			"body_color": Color(0.56, 0.22, 0.30, 1.0),
			"outline_color": Color(0.94, 0.82, 0.55, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.78, 0.62, 0.42, 1.0),
			"patch_size": Vector2(8.0, 10.0),
			"patch_offset": Vector2(7.0, -21.0),
			"max_health": 27,
			"move_speed": 42.0,
			"stop_distance": 24.0,
			"contact_damage": 9,
		},
		ROLE_RANGED: {
			"id": "humanoid_hex_caster",
			"body_size": Vector2(18.0, 34.0),
			"body_color": Color(0.32, 0.24, 0.56, 1.0),
			"outline_color": Color(0.72, 0.62, 0.95, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.88, 0.82, 0.36, 1.0),
			"patch_size": Vector2(8.0, 10.0),
			"patch_offset": Vector2(8.0, -24.0),
			"max_health": 23,
			"move_speed": 30.0,
			"stop_distance": 26.0,
			"contact_damage": 8,
			"attack": {
				"opening_cooldown_ticks": 26,
				"windup_ticks": 20,
				"fire_cooldown_ticks": 158,
				"projectile_speed": 110.0,
				"projectile_damage": 7,
				"projectile_size": Vector2(9.0, 5.0),
				"stand_min_distance": 125.0,
				"stand_max_distance": 215.0,
			},
		},
		ROLE_ELITE: {
			"id": "humanoid_templar_charger",
			"body_size": Vector2(30.0, 32.0),
			"body_color": Color(0.70, 0.54, 0.24, 1.0),
			"outline_color": Color(0.98, 0.90, 0.60, 1.0),
			"outline_margin": 2.0,
			"patch_color": Color(0.55, 0.20, 0.22, 1.0),
			"patch_size": Vector2(12.0, 12.0),
			"patch_offset": Vector2(9.0, -22.0),
			"max_health": 58,
			"move_speed": 36.0,
			"stop_distance": 28.0,
			"contact_damage": 14,
			"attack": {
				"opening_cooldown_ticks": 52,
				"windup_ticks": 30,
				"charge_speed": 210.0,
				"charge_max_ticks": 180,
				"stun_ticks": 44,
				"charge_cooldown_ticks": 74,
			},
		},
	},
}


## 行为骨架映射：角色 → 既有 KIND，不改写 `Enemy` 的分派表。
static func kind_for_role(role: String) -> String:
	match role:
		ROLE_CHASE:
			return Enemy.KIND_CHASER
		ROLE_RANGED:
			return Enemy.KIND_PLANT
		ROLE_ELITE:
			return Enemy.KIND_ELITE
		ROLE_BOSS:
			return Enemy.KIND_CHIMERA_BOSS
	return Enemy.KIND_CHASER


## 第 2 层按 `route.variant` 绑定幻想生物 / 机器人；第 3 层固定类人种族。
## 首层与其他越界层返回空串，表示不接管波次。
##
## 未知或空变体（手工构造的路线、旧数据）回落幻想生物，保持确定性且不抛错；
## 主题侧同样回落默认主题，两者都只影响视觉与敌群，不改存档格式。
static func family_for(floor_index: int, route_variant: String) -> String:
	if floor_index == RouteGenerator.FLOOR_2_INDEX:
		match route_variant:
			RouteGenerator.VARIANT_ROBOT:
				return FAMILY_ROBOT
			_:
				return FAMILY_FANTASY_BEAST
	if floor_index == RouteGenerator.FLOOR_COUNT - 1:
		return FAMILY_HUMANOID
	return ""


## 取一份家族 / 角色的实例配置深拷贝；家族或角色未知时返回空字典。
static func profile(family: String, role: String) -> Dictionary:
	var family_table: Variant = PROFILES.get(family)
	if not family_table is Dictionary:
		return {}
	var entry: Variant = family_table.get(role)
	return entry.duplicate(true) if entry is Dictionary else {}


## 确定性波次计划：`family` + 与 kinds 槽位对齐的 `profiles`。
##
## 普通战与首层一致地只生成 1–2 只，三种组合都同时覆盖追击与远程；
## 精英战固定一只冲撞精英，直接战斗 Boss 固定一只 Boss。
static func wave_for(
	seed_value: int, floor_index: int, node_index: int, node_type: String,
	route_variant: String = "",
) -> Dictionary:
	var family := family_for(floor_index, route_variant)
	if family.is_empty():
		return {}
	if node_type == RouteGenerator.TYPE_BOSS:
		if family == FAMILY_HUMANOID or route_variant == RouteGenerator.VARIANT_FANTASY_BEAST:
			return _plan(family, [ROLE_BOSS])
		return {}
	if node_type == RouteGenerator.TYPE_ELITE:
		return _plan(family, [ROLE_ELITE])
	if node_type != RouteGenerator.TYPE_COMBAT:
		return {}
	# 命名空间与首层的 `"%d:battle:%d:%d"` 分开，避免两层共用同一 roll 序列。
	var roll := absi(hash("%d:wave:%d:%d:%s" % [seed_value, floor_index, node_index, node_type]))
	match roll % 3:
		0:
			return _plan(family, [ROLE_CHASE])
		1:
			return _plan(family, [ROLE_CHASE, ROLE_RANGED])
		_:
			return _plan(family, [ROLE_RANGED, ROLE_CHASE])


static func _plan(family: String, roles: Array) -> Dictionary:
	var kinds: Array[String] = []
	var profiles: Array[Dictionary] = []
	for role: Variant in roles:
		var role_id := str(role)
		kinds.append(kind_for_role(role_id))
		profiles.append(profile(family, role_id))
	return {"family": family, "roles": roles.duplicate(), "kinds": kinds, "profiles": profiles}


## 目录自检：合法返回空串，否则返回第一条具体错误。
##
## 校验项：
##   1. 三大家族各有三种敌人角色，幻想与类人各有一个 Boss 配置，配置均合法；
##   2. 配置键全部落在 `EnemyProfile.FIELDS` 内（任何按层乘数字段都会失败）；
##   3. 每个配置都给出外形、主色、边框与饰块，且 id 全局唯一；
##   4. 同一家族内三种角色的外形尺寸与主色互不相同；
##   5. 同一角色在三个家族之间的外形尺寸与主色互不相同，保证轮廓可辨；
##   6. 精英配置不得关闭 A+B 组合冲锋预警。
static func validate_catalog() -> String:
	var ids := {}
	for family: String in FAMILIES:
		var family_table: Variant = PROFILES.get(family)
		if not family_table is Dictionary:
			return "缺少家族 %s" % family
		var sizes := {}
		var colors := {}
		var roles := ROLES.duplicate()
		if family != FAMILY_ROBOT:
			roles.append(ROLE_BOSS)
		for role: String in roles:
			var entry: Variant = family_table.get(role)
			if not entry is Dictionary:
				return "缺少 %s/%s 配置" % [family, role]
			var profile_dict: Dictionary = entry
			var error := EnemyProfile.validate(profile_dict)
			if not error.is_empty():
				return "%s/%s 配置无效：%s" % [family, role, error]
			for key: Variant in profile_dict:
				if not key is String or not EnemyProfile.FIELDS.has(key):
					return "%s/%s 含非法字段 %s" % [family, role, str(key)]
			for required: String in [
				"id", "body_size", "body_color", "outline_color", "patch_color",
				"patch_size", "patch_offset",
			]:
				if not profile_dict.has(required):
					return "%s/%s 缺少外观字段 %s" % [family, role, required]
			var id := str(profile_dict["id"])
			if id.is_empty():
				return "%s/%s 的 id 为空" % [family, role]
			if ids.has(id):
				return "配置 id 重复：%s" % id
			ids[id] = true
			var size: Vector2 = profile_dict["body_size"]
			if sizes.has(size):
				return "%s 内角色外形重复：%s" % [family, str(size)]
			sizes[size] = role
			var color: Color = profile_dict["body_color"]
			if colors.has(color):
				return "%s 内角色主色重复：%s" % [family, str(color)]
			colors[color] = role
			if role == ROLE_ELITE and not bool(profile_dict.get("charge_telegraph", true)):
				return "%s 精英关闭了 A+B 冲锋预警" % family
	for role: String in ROLES + [ROLE_BOSS]:
		var sizes := {}
		var colors := {}
		for family: String in FAMILIES:
			if not PROFILES[family].has(role):
				continue
			var entry: Dictionary = PROFILES[family][role]
			var size: Vector2 = entry["body_size"]
			if sizes.has(size):
				return "角色 %s 跨家族外形重复：%s 与 %s" % [
					role, str(sizes[size]), family
				]
			sizes[size] = family
			var color: Color = entry["body_color"]
			if colors.has(color):
				return "角色 %s 跨家族主色重复：%s 与 %s" % [
					role, str(colors[color]), family
				]
			colors[color] = family
	return ""
