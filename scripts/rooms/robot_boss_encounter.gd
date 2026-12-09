extends Node2D

## 大型电脑只绘制遭遇状态。房间持有召唤物及其对象池。
const BATCH_ROLES := [
	[EnemyWaveCatalog.ROLE_CHASE, EnemyWaveCatalog.ROLE_RANGED],
	[EnemyWaveCatalog.ROLE_RANGED, EnemyWaveCatalog.ROLE_CHASE],
	[EnemyWaveCatalog.ROLE_ELITE, EnemyWaveCatalog.ROLE_RANGED],
]
const POSITION := Vector2(584, 164)
const SIEGE_CHARGE_TICKS := 42

var _segments := BATCH_ROLES.size()


func get_segments() -> int:
	return _segments


func get_batch_roles() -> Array:
	if _segments <= 0:
		return []
	return BATCH_ROLES[BATCH_ROLES.size() - _segments]


static func summon_profile(role: String) -> Dictionary:
	var profile := EnemyWaveCatalog.profile(EnemyWaveCatalog.FAMILY_ROBOT, role)
	match role:
		EnemyWaveCatalog.ROLE_CHASE:
			profile["max_health"] = 16
			profile["contact_damage"] = 8
		EnemyWaveCatalog.ROLE_RANGED:
			profile["max_health"] = 14
			profile["attack"]["projectile_damage"] = 5
		EnemyWaveCatalog.ROLE_ELITE:
			profile["max_health"] = 36
			profile["contact_damage"] = 10
			var attack: Dictionary = profile["attack"]
			attack["charge_max_ticks"] = SIEGE_CHARGE_TICKS
			attack["charge_cooldown_ticks"] = 96
			attack["stun_ticks"] = 48
	return profile


func lose_segment() -> void:
	_segments = maxi(_segments - 1, 0)
	queue_redraw()


func _draw() -> void:
	var light := Color("#81f7df")
	draw_rect(Rect2(-41, -4, 82, 4), Color("#19233a"))
	draw_rect(Rect2(-37, -61, 74, 57), Color("#34455e"))
	draw_rect(Rect2(-33, -65, 66, 6), Color("#708499"))
	draw_rect(Rect2(-34, -58, 68, 43), Color("#536d86"))
	draw_rect(Rect2(-30, -54, 47, 35), Color("#19283b"))
	draw_rect(Rect2(-26, -50, 39, 27), Color("#234b58"))
	draw_rect(Rect2(-23, -47, 31, 2), light)
	for row in 3:
		draw_rect(Rect2(-22, -41 + row * 5, 14 + row * 5, 2), light)
		draw_rect(Rect2(22, -50 + row * 9, 8, 4),
			Color("#fac069") if row < _segments else Color("#253549"))
	draw_rect(Rect2(-29, -11, 58, 4), Color("#26384f"))
	draw_rect(Rect2(-37, -77, 74, 10), Color("#17233a"))
	for segment in BATCH_ROLES.size():
		draw_rect(Rect2(-34 + segment * 23, -75, 22, 6),
			light if segment < _segments else Color("#485268"))
