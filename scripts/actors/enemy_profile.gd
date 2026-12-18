class_name EnemyProfile
extends RefCounted

## 实例级敌人配置：把「行为骨架」与「实例外观 / 参数」拆开。
##
## 行为骨架仍由 `Enemy.KIND_*`（chaser / plant / elite / chimera_boss）决定；
## 本配置只描述单个实例的外观与可覆盖参数。所有字段可选，缺省键回落到
## 共享参数表（`FeelParameters`）与 KIND 常量，因此未配置实例时四种首层原型
## 的行为、数值与判定框全部零漂移。
##
## 允许字段（未知字段与类型错误一律拒绝，避免配置写错时静默回落）：
##   id                    String     便于日志与测试辨认的配置 ID
##   body_size             Vector2    外形尺寸；给出后接触/受击基准框同步为该矩形
##   body_color            Color
##   outline_color         Color      给出才显示边框
##   phase2_outline_color  Color      Boss 半血后的边框色
##   outline_margin        float      边框相对外形的外扩像素（默认 2）
##   patch_color           Color      给出才显示拼合部件
##   patch_size            Vector2    默认 14×14
##   patch_offset          Vector2    默认 (9, -17)
##   max_health            int
##   move_speed            float
##   stop_distance         float
##   contact_damage        int
##   contact_inset_pixels  int
##   hurtbox_outset_pixels int
##   charge_telegraph      bool       是否启用 A+B 组合预警（精英默认开，Boss 默认关）
##   attack                Dictionary 攻击时序 / 弹道参数，见 ATTACK_* 表
##
## 判定框同步规则：给出 `body_size` 时，朝右的接触/受击基准框都取外形矩形；
## 再叠加共享表里的 `contact_inset_pixels`（向内收）与 `hurtbox_outset_pixels`
## （向外扩）。默认 20×20 外形因此仍然得到 16×16 接触框与 20×20 受击基准框，
## 与首层原型的既有数值完全一致。

const FIELDS: Array[String] = [
	"id",
	"body_size",
	"body_color",
	"outline_color",
	"phase2_outline_color",
	"outline_margin",
	"patch_color",
	"patch_size",
	"patch_offset",
	"max_health",
	"move_speed",
	"stop_distance",
	"contact_damage",
	"contact_inset_pixels",
	"hurtbox_outset_pixels",
	"charge_telegraph",
	"attack",
	"contact_box",
	"hurtbox_rects",
	"attack_box",
	"modular_rig_meta",
	"sprite_meta",
]

const INTEGER_FIELDS := {
	"max_health": 1,
	"contact_damage": 0,
	"contact_inset_pixels": 0,
	"hurtbox_outset_pixels": 0,
}

const REAL_FIELDS: Array[String] = [
	"move_speed",
	"stop_distance",
	"outline_margin",
]

const COLOR_FIELDS: Array[String] = [
	"body_color",
	"outline_color",
	"phase2_outline_color",
	"patch_color",
]

## 攻击参数按 KIND 取用；只为该原型实际存在的键提供回落常量。
const ATTACK_INTEGER_FIELDS := {
	"windup_ticks": 1,
	"opening_cooldown_ticks": 0,
	"fire_cooldown_ticks": 0,
	"charge_max_ticks": 1,
	"stun_ticks": 0,
	"charge_cooldown_ticks": 0,
	"opening_volley_cooldown_ticks": 0,
	"volley_windup_ticks": 1,
	"volley_cooldown_ticks": 0,
	"phase2_windup_ticks": 1,
	"phase2_volley_windup_ticks": 1,
	"phase2_charge_cooldown_ticks": 0,
	"phase2_volley_cooldown_ticks": 0,
	"projectile_damage": 0,
}

const ATTACK_REAL_FIELDS: Array[String] = [
	"charge_speed",
	"projectile_speed",
	"phase2_projectile_speed",
	"stand_min_distance",
	"stand_max_distance",
]

const ATTACK_VECTOR_FIELDS: Array[String] = [
	"projectile_size",
]


## 校验一份实例配置。合法返回空串，否则返回具体错误；空字典恒合法（全部回落）。
static func validate(profile: Variant) -> String:
	if not profile is Dictionary:
		return "实例配置必须是 Dictionary"
	for key: Variant in profile:
		if not key is String or not FIELDS.has(key):
			return "未知字段 %s" % str(key)
	if profile.has("id") and not profile["id"] is String:
		return "id 必须是 String"
	for key: String in INTEGER_FIELDS:
		if profile.has(key):
			if not _is_integer(profile[key]) or int(profile[key]) < int(INTEGER_FIELDS[key]):
				return "%s 必须是不小于 %d 的整数" % [key, int(INTEGER_FIELDS[key])]
	for key: String in REAL_FIELDS:
		if profile.has(key):
			if not _is_number(profile[key]) or float(profile[key]) < 0.0:
				return "%s 必须是非负有限数" % key
	if profile.has("body_size") and not _is_positive_size(profile["body_size"]):
		return "body_size 必须是正尺寸 Vector2"
	if profile.has("patch_size") and not _is_positive_size(profile["patch_size"]):
		return "patch_size 必须是正尺寸 Vector2"
	if profile.has("patch_offset") and not profile["patch_offset"] is Vector2:
		return "patch_offset 必须是 Vector2"
	for key: String in COLOR_FIELDS:
		if profile.has(key) and not profile[key] is Color:
			return "%s 必须是 Color" % key
	if profile.has("charge_telegraph") and not profile["charge_telegraph"] is bool:
		return "charge_telegraph 必须是 bool"
	if profile.has("contact_box") and not _is_valid_rect(profile["contact_box"]):
		return "contact_box 必须是正尺寸有限 Rect2"
	if profile.has("attack_box") and not _is_valid_rect(profile["attack_box"]):
		return "attack_box 必须是正尺寸有限 Rect2"
	if profile.has("hurtbox_rects"):
		var rects: Variant = profile["hurtbox_rects"]
		if not (rects is Array) or rects.is_empty():
			return "hurtbox_rects 必须是非空 Rect2 数组"
		for r: Variant in rects:
			if not _is_valid_rect(r):
				return "hurtbox_rects 元素必须是正尺寸有限 Rect2"
	if profile.has("modular_rig_meta") and profile.has("sprite_meta"):
		return "sprite_meta 与 modular_rig_meta 互斥"
	for field in ["sprite_meta", "modular_rig_meta"]:
		if profile.has(field):
			var path: Variant = profile[field]
			var label := "%s.%s [%s]" % [profile.get("id", "EnemyProfile"), field, path]
			if not path is String or not path.begins_with("res://"):
				return label + " 路径必须以 res:// 开头"
			var meta := ArtMetadata.read(path.trim_prefix("res://"))
			if meta.is_empty():
				return label + " 缺失或非法元数据"
			var error := ArtMetadata.validate_sprite(meta) if field == "sprite_meta" else ArtMetadata.validate_rig(meta)
			if not error.is_empty():
				return label + " " + error
	if profile.has("attack"):
		return _validate_attack(profile["attack"])
	return "" 


static func _validate_attack(attack: Variant) -> String:
	if not attack is Dictionary:
		return "attack 必须是 Dictionary"
	for key: Variant in attack:
		if not key is String:
			return "attack 的键必须是 String"
		if ATTACK_INTEGER_FIELDS.has(key):
			if not _is_integer(attack[key]) or int(attack[key]) < int(ATTACK_INTEGER_FIELDS[key]):
				return "attack.%s 必须是不小于 %d 的整数" % [key, int(ATTACK_INTEGER_FIELDS[key])]
		elif ATTACK_REAL_FIELDS.has(key):
			if not _is_number(attack[key]) or float(attack[key]) < 0.0:
				return "attack.%s 必须是非负有限数" % key
		elif ATTACK_VECTOR_FIELDS.has(key):
			if not _is_positive_size(attack[key]):
				return "attack.%s 必须是正尺寸 Vector2" % key
		else:
			return "attack 未知字段 %s" % str(key)
	return ""


static func _is_number(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value)


static func _is_integer(value: Variant) -> bool:
	if value is int:
		return true
	return value is float and is_finite(value) and is_equal_approx(value, roundf(value))


static func _is_positive_size(value: Variant) -> bool:
	if not value is Vector2:
		return false
	return is_finite(value.x) and is_finite(value.y) and value.x > 0.0 and value.y > 0.0


## 朝右的外形矩形：以角色原点为中心，与 `Visual/Body` 的绘制矩形一致。
static func body_box(body_size: Vector2) -> Rect2:
	return Rect2(-body_size * 0.5, body_size)
static func _is_valid_rect(value: Variant) -> bool:
	if not value is Rect2:
		return false
	var r: Rect2 = value
	return is_finite(r.position.x) and is_finite(r.position.y) and _is_positive_size(r.size)


## 解析接触框：若实例显式配置 `contact_box` 则优先使用（巨型敌人防空气伤人），否则回落 `body_box`。
static func resolve_contact_box(profile: Dictionary, fallback_size: Vector2) -> Rect2:
	if profile.has("contact_box") and profile["contact_box"] is Rect2:
		return profile["contact_box"]
	var sz: Vector2 = profile["body_size"] if profile.has("body_size") and profile["body_size"] is Vector2 else fallback_size
	return body_box(sz)


## 解析受击框数组：支持巨型 Boss 多部位（躯干/头部）独立受击框，未配置时回落单矩形 `body_box`。
static func resolve_hurtboxes(profile: Dictionary, fallback_size: Vector2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if profile.has("hurtbox_rects") and profile["hurtbox_rects"] is Array:
		for item: Variant in profile["hurtbox_rects"]:
			if item is Rect2:
				out.append(item)
		if not out.is_empty():
			return out
	var sz: Vector2 = profile["body_size"] if profile.has("body_size") and profile["body_size"] is Vector2 else fallback_size
	out.append(body_box(sz))
	return out


## 解析独立近战/砸地攻击框；未配置时返回空 Rect2()。
static func resolve_attack_box(profile: Dictionary) -> Rect2:
	if profile.has("attack_box") and profile["attack_box"] is Rect2:
		return profile["attack_box"]
	return Rect2()
