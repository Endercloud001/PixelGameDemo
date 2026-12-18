class_name ChargeTelegraph
extends Node2D

## A 通道（T5-5 定案）：冲锋前的**地面方向标记**。
##
## 三段式表现：高对比预警带（暗底 + 金描边 + 斜纹）→ 随预警推进的亮色进度填充
## → 位于冲锋终点方向的末端箭头。挂在冲锋精英脚下，只画在场景地面层。
##
## 本节点是纯视觉：不参与移动、判定框或任何状态推进；开关窗口与进度都由
## `Enemy` 的预警状态每 tick 驱动，冲锋数值与锁向时机不在这里维护第二份。

## 预警带高度与敌人原点（身体中心）到脚下地面的偏移。
const BAND_HEIGHT := 10.0
const BAND_GROUND_OFFSET := 10.0
const ARROW_LENGTH := 9.0
const ARROW_TIP_OVERSHOOT := 2.0

const BAND_COLOR := Color(0.12, 0.05, 0.05, 0.88)
const EDGE_COLOR := Color("#240d2c")
const OUTLINE_COLOR := Color("#fff464")
const FILL_COLOR := Color(1.0, 0.30, 0.10, 0.95)
const ARROW_COLOR := OUTLINE_COLOR
const HATCH_COLOR := Color(1.0, 0.50, 0.20, 0.35)

var _active := false
var _origin_x := 0.0
var _ground_y := 0.0
var _direction := -1
var _field_min_x := 0.0
var _field_max_x := 0.0
var _progress := 0.0
var _world_scale := 1.0


## 打开地面带。origin 为敌人视觉锚点；field bounds 与敌人共用同一份参数。
func show_telegraph(origin: Vector2, direction: int, field_min_x: float, field_max_x: float,
		world_scale := 1.0) -> void:
	var next_direction := -1 if direction < 0 else 1
	var next_ground_y := origin.y + BAND_GROUND_OFFSET * world_scale
	if _active and is_equal_approx(_origin_x, origin.x) \
			and _direction == next_direction \
			and is_equal_approx(_field_min_x, field_min_x) \
			and is_equal_approx(_field_max_x, field_max_x) \
			and is_equal_approx(_ground_y, next_ground_y) and is_equal_approx(_world_scale, world_scale):
		return
	_active = true
	_origin_x = origin.x
	_ground_y = next_ground_y
	_direction = next_direction
	_field_min_x = field_min_x
	_field_max_x = field_max_x
	_world_scale = world_scale
	queue_redraw()


func set_progress(progress: float) -> void:
	var clamped := clampf(progress, 0.0, 1.0)
	if is_equal_approx(clamped, _progress):
		return
	_progress = clamped
	queue_redraw()


func hide_telegraph() -> void:
	if not _active and is_zero_approx(_progress):
		return
	_active = false
	_progress = 0.0
	queue_redraw()


func is_active() -> bool:
	return _active


func get_direction() -> int:
	return _direction


func get_progress() -> float:
	return _progress


## 地面预警带的世界矩形：从敌人当前位置铺到该朝向的场地边界。
func get_band_rect() -> Rect2:
	if not _active:
		return Rect2()
	var end_x := _field_max_x if _direction > 0 else _field_min_x
	var left := minf(_origin_x, end_x)
	return Rect2(left, _ground_y, absf(end_x - _origin_x), BAND_HEIGHT * _world_scale)


## 预警带内由敌人一侧向终点推进的亮色填充（世界矩形，进度 0 时为空）。
##
## 锚点始终在敌人一侧：向左冲锋时锚定 `band.end.x`（敌人位置），向右冲锋时
## 锚定 `band.position.x`；只有另一侧随进度向终点推进。
func get_fill_rect() -> Rect2:
	if not _active:
		return Rect2()
	var band := get_band_rect()
	var anchor_x := band.end.x if _direction < 0 else band.position.x
	if _progress <= 0.0:
		return Rect2(anchor_x, band.position.y, 0.0, band.size.y)
	var fill_width := band.size.x * _progress
	var fill_left := band.end.x - fill_width if _direction < 0 else band.position.x
	return Rect2(fill_left, band.position.y, fill_width, band.size.y)


## 末端箭头三角（世界坐标）：尖端超出终点 2 px，底边缩回带内。
func get_arrow_points() -> PackedVector2Array:
	var points := PackedVector2Array()
	if not _active:
		return points
	var band := get_band_rect()
	var end_x := _field_max_x if _direction > 0 else _field_min_x
	var base_x := end_x - float(_direction) * ARROW_LENGTH * _world_scale
	var tip_x := end_x + float(_direction) * ARROW_TIP_OVERSHOOT * _world_scale
	var top := band.position.y
	var bottom := band.end.y
	var middle := band.position.y + band.size.y * 0.5
	points.append(Vector2(base_x, top))
	points.append(Vector2(tip_x, middle))
	points.append(Vector2(base_x, bottom))
	return points


func _draw() -> void:
	if not _active:
		return
	# 本节点是敌人子节点，用敌人原点作为局部原点绘制世界几何。
	var local_offset := -global_position
	var band := get_band_rect()
	band.position += local_offset
	if band.size.x <= 0.0:
		return
	draw_rect(band.grow(2.0), EDGE_COLOR)
	draw_rect(band, BAND_COLOR)

	var fill := get_fill_rect()
	if fill.size.x > 0.0:
		fill.position += local_offset
		draw_rect(fill, FILL_COLOR)

	var hatch_width := 4.0 * _world_scale
	var hatch_x := band.position.x + hatch_width
	while hatch_x < band.end.x:
		draw_line(
			Vector2(hatch_x, band.position.y),
			Vector2(hatch_x - hatch_width, band.end.y),
			HATCH_COLOR, _world_scale
		)
		hatch_x += hatch_width * 2.0

	draw_line(
		band.position,
		Vector2(band.end.x, band.position.y),
		OUTLINE_COLOR, _world_scale
	)
	draw_line(
		Vector2(band.position.x, band.end.y),
		band.end,
		OUTLINE_COLOR, _world_scale
	)

	var arrow := get_arrow_points()
	for index in arrow.size():
		arrow[index] += local_offset
	var closed_arrow := arrow.duplicate()
	closed_arrow.append(arrow[0])
	draw_polyline(closed_arrow, EDGE_COLOR, 4.0)
	draw_colored_polygon(arrow, ARROW_COLOR)
