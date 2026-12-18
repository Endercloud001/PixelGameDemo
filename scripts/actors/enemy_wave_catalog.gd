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
	FAMILY_FANTASY_BEAST: preload("res://scripts/rooms/floors/l2a/profiles.gd").PROFILES,
	FAMILY_ROBOT: preload("res://scripts/rooms/floors/l2b/profiles.gd").PROFILES,
	FAMILY_HUMANOID: preload("res://scripts/rooms/floors/l3/profiles.gd").PROFILES,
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
