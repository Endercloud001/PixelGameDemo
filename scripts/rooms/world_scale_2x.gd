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

	# 玩家碰撞盒与攻击框等比放大：底边保持与原碰撞盒一致（y=+14），避免改动地面站立锚点。
	var base_body: Rect2 = Player.BODY_BASE_BOX
	_set_rect_if_present(result, "player.body_box", Rect2(
		base_body.position.x * scale,
		base_body.end.y - base_body.size.y * scale,
		base_body.size.x * scale,
		base_body.size.y * scale
	))
	var base_atk: Rect2 = Player.DEFAULT_ATTACK_BOX
	_set_rect_if_present(result, "player.attack_box", Rect2(base_atk.position * scale, base_atk.size * scale))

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

	# 敌人默认接触/受击基准框与移动、重力、场地左右边界。
	var base_contact: Rect2 = Enemy.CONTACT_BASE_BOX
	_set_rect_if_present(result, "enemy.contact_box", Rect2(base_contact.position * scale, base_contact.size * scale))
	var base_hurt: Rect2 = Enemy.HURT_BASE_BOX
	_set_rect_if_present(result, "enemy.hurt_box", Rect2(base_hurt.position * scale, base_hurt.size * scale))
	_set_if_present(result, "enemy.move_speed", Enemy.DEFAULT_MOVE_SPEED * scale)
	_set_if_present(result, "enemy.stop_distance", Enemy.DEFAULT_STOP_DISTANCE * scale)
	_set_if_present(result, "enemy.fall_gravity", Enemy.DEFAULT_FALL_GRAVITY * scale)
	_set_if_present(result, "enemy.knockback_speed", Enemy.DEFAULT_KNOCKBACK_SPEED * scale)
	_set_if_present(result, "enemy.contact_inset_pixels", roundi(Enemy.DEFAULT_CONTACT_INSET_PIXELS * scale))
	_set_if_present(result, "enemy.hurtbox_outset_pixels", roundi(Enemy.DEFAULT_HURTBOX_OUTSET_PIXELS * scale))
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
	var player := room.get_player()
	if player != null:
		player.sync_collision_shape_to_body_box()
		if scale >= 2.0 and not player.is_catgirl_sprite_enabled():
			player.enable_catgirl_sprite()
	for enemy: Enemy in room.get_enemies():
		if is_instance_valid(enemy):
			enemy.set_world_scale(scale)
	var camera := room.get_node_or_null("Camera") as FollowCamera
	if camera != null:
		camera.zoom = Vector2.ONE
		camera.reset_for_room()
	return ok


static func _set_if_present(target: Dictionary, key: String, value: Variant) -> void:
	if target.has(key):
		target[key] = value


static func _set_rect_if_present(target: Dictionary, key: String, rect: Rect2) -> void:
	_set_if_present(target, key + ".x", rect.position.x)
	_set_if_present(target, key + ".y", rect.position.y)
	_set_if_present(target, key + ".width", rect.size.x)
	_set_if_present(target, key + ".height", rect.size.y)
