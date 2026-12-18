class_name TouchDangerCues
extends Node2D

## 两条固定提示轨。动态摇杆移到轨上时只遮掉相交的标记；
## 弹幕经过时也只隐藏相交标记，方向提示不会追着空位跳。
const CUE_ANCHORS := [Vector2(360, 124), Vector2(464, 124)]
const CUE_HALF_SIZE := Vector2(16, 10)
const EDGE_COLOR := Color("#240d2c")
const CORE_COLOR := Color("#fff464")

var room: BattleRoom
var stick_occlusion := Rect2()
var _directions: Array[int] = []
var _last_directions: Array[int] = []


func _process(_delta: float) -> void:
	if not visible or not is_instance_valid(room):
		return
	var left := false
	var right := false
	for enemy: Enemy in room.get_enemies():
		if enemy.is_charge_telegraph_active():
			var direction := enemy.get_charge_telegraph_direction()
			left = left or direction < 0
			right = right or direction > 0
	if not left and not right and _last_directions.is_empty():
		return
	var occupied: Array[Rect2] = []
	if left or right:
		var to_cue := get_global_transform_with_canvas().affine_inverse()
		for projectile: EnemyProjectile in room.get_active_projectiles():
			# 与弹心所在的世界画布做一次坐标换算，再在提示层比较。
			occupied.append((to_cue * projectile.get_canvas_transform()) * projectile.get_hurt_box())
	show_directions(left, right, occupied)


func get_active_directions() -> Array[int]:
	return _directions.duplicate()


static func get_cue_rect(index: int) -> Rect2:
	if index < 0 or index >= CUE_ANCHORS.size():
		return Rect2()
	return Rect2(CUE_ANCHORS[index] - CUE_HALF_SIZE, CUE_HALF_SIZE * 2.0)


func show_directions(left: bool, right: bool, occupied: Array[Rect2]) -> void:
	_directions.clear()
	if left or right:
		for index in CUE_ANCHORS.size():
			var reserved := Rect2(CUE_ANCHORS[index] - CUE_HALF_SIZE, CUE_HALF_SIZE * 2)
			var direction := -1 if left and (not right or index == 0) else 1
			_directions.append(0 if _is_occluded(reserved, occupied) else direction)
	if _last_directions != _directions:
		_last_directions.assign(_directions)
		queue_redraw()


func _is_occluded(reserved: Rect2, occupied: Array[Rect2]) -> bool:
	if reserved.intersects(stick_occlusion):
		return true
	for box in occupied:
		if reserved.intersects(box.grow(2.0)):
			return true
	return false


func _draw() -> void:
	for index in _directions.size():
		var direction := _directions[index]
		if direction == 0:
			continue
		for offset in [-5, 5]:
			var center: Vector2 = CUE_ANCHORS[index] + Vector2(offset, 0)
			var points := PackedVector2Array([
				center + Vector2(-4 * direction, -6), center + Vector2(3 * direction, 0),
				center + Vector2(-4 * direction, 6),
			])
			draw_polyline(points, EDGE_COLOR, 6.0)
			draw_polyline(points, CORE_COLOR, 2.0)
