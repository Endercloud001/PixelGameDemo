class_name WorldScale2x
extends RefCounted

## ADR-0008 主场景 `zoom = 1` + 世界坐标 2× 迁移的幂等参数映射器。
##
## 设计原则：
## 1. 所有缩放值均以 1× 规范默认常量 × scale 计算，保证幂等，绝不因重复调用而 4× 叠加。
## 2. 速度与重力同乘 scale（v' = s*v, g' = s*g）：起跳滞空时间 t = v/g 严格不变，
##    跳跃高度 h = v^2/(2g) 严格等于 s 倍，手感节奏零漂移。
## 3. 仅当 BattleRoom.world_scale != 1.0 时介入；传统 room_01.tscn（world_scale = 1.0）零改动。

const SCALE_FACTOR := 2.0
const ROOM_WIDTH := 1280.0
const ROOM_HEIGHT := 360.0
const FLOOR_TOP_Y := 328.0
const CAMERA_MIN_X := 320.0
const CAMERA_MAX_X := 960.0
const CAMERA_FIXED_Y := 180.0
const CAMERA_DEADZONE_WIDTH := 48.0
const ENEMY_FIELD_MIN_X := 36.0
const ENEMY_FIELD_MAX_X := 1244.0


static func build_scaled_parameters(base_snapshot: Dictionary, scale: float = SCALE_FACTOR) -> Dictionary:
	var result: Dictionary = base_snapshot.duplicate(true)
	if is_equal_approx(scale, 1.0) or scale <= 0.0:
		return result

	# 玩家水平/跳跃运动学参数（速度与重力同乘 scale，滞空时间恒定）。
	_set_if_present(result, "player.max_speed", Player.DEFAULT_MAX_SPEED * scale)
	_set_if_present(result, "player.acceleration", Player.DEFAULT_ACCELERATION * scale)
	_set_if_present(result, "player.deceleration", Player.DEFAULT_DECELERATION * scale)
	_set_if_present(result, "player.jump_speed", Player.DEFAULT_JUMP_SPEED * scale)
	_set_if_present(result, "player.rise_gravity", Player.DEFAULT_RISE_GRAVITY * scale)
	_set_if_present(result, "player.fall_gravity", Player.DEFAULT_FALL_GRAVITY * scale)
	_set_if_present(result, "player.max_fall_speed", Player.DEFAULT_MAX_FALL_SPEED * scale)
	_set_if_present(result, "player.air_acceleration", Player.DEFAULT_AIR_ACCELERATION * scale)
	_set_if_present(result, "player.air_deceleration", Player.DEFAULT_AIR_DECELERATION * scale)
	_set_if_present(result, "player.attack_move_speed", Player.DEFAULT_ATTACK_MOVE_SPEED * scale)
	_set_if_present(result, "player.knockback_speed", Player.DEFAULT_KNOCKBACK_SPEED * scale)

	# 敌人移动、重力与场地左右边界。
	_set_if_present(result, "enemy.move_speed", Enemy.DEFAULT_MOVE_SPEED * scale)
	_set_if_present(result, "enemy.stop_distance", Enemy.DEFAULT_STOP_DISTANCE * scale)
	_set_if_present(result, "enemy.fall_gravity", Enemy.DEFAULT_FALL_GRAVITY * scale)
	_set_if_present(result, "enemy.knockback_speed", Enemy.DEFAULT_KNOCKBACK_SPEED * scale)
	_set_if_present(result, "enemy.field_min_x", Enemy.DEFAULT_FIELD_MIN_X * scale)
	_set_if_present(result, "enemy.field_max_x", Enemy.DEFAULT_FIELD_MAX_X * scale)

	# 摄像机边界与水平死区。
	_set_if_present(result, "camera.deadzone_width", FollowCamera.DEFAULT_DEADZONE_WIDTH * scale)
	_set_if_present(result, "camera.min_x", FollowCamera.DEFAULT_MIN_X * scale)
	_set_if_present(result, "camera.max_x", FollowCamera.DEFAULT_MAX_X * scale)
	_set_if_present(result, "camera.fixed_y", FollowCamera.DEFAULT_FIXED_Y * scale)

	return result


static func apply_to_room(room: BattleRoom, scale: float = SCALE_FACTOR) -> bool:
	if room == null or is_equal_approx(scale, 1.0) or scale <= 0.0:
		return false
	var scaled: Dictionary = build_scaled_parameters(room.parameters.snapshot(), scale)
	var ok: bool = room.parameters.restore(scaled)
	var camera := room.get_node_or_null("Camera") as FollowCamera
	if camera != null:
		camera.zoom = Vector2.ONE
		camera.reset_for_room()
	return ok


static func _set_if_present(target: Dictionary, key: String, value: Variant) -> void:
	if target.has(key):
		target[key] = value
