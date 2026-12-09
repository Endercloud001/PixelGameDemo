extends Node2D

## 方案 A：地面方向标记（抛弃式原型）。
##
## 沿真实冲锋路径在**地面**画像素风方向带：暗底车道 + 高对比描边 + 斜纹 + 末端箭头，
## 带内亮色填充随 windup 进度从精英脚下向冲锋终点长出去，回答「哪只怪 / 往哪边 / 何时出冲」。
## 起点取精英当前锚点，终点取场地夹取边界并夹进视野内（第二次冲锋的终点在视野外，
## 箭头必须留在画面里才不会丢信息）。本节点只画地面，不改本体外观。

const BAND_TOP := 160.0
const BAND_HEIGHT := 8.0
const FILL_TOP := 161.0
const FILL_HEIGHT := 6.0
const ARROW_INSET := 5.0
## 精英跟前的进度条：放在冲锋方向一侧、地板之上，避免被本体盖住。
const METER_SIZE := Vector2(28.0, 4.0)
const METER_TOP := 146.0
const METER_OFFSET := 22.0

const COLOR_BACKING := Color(0.03, 0.02, 0.04, 0.72)
const COLOR_LANE := Color(0.1, 0.07, 0.05, 0.66)
const COLOR_FILL := Color(1.0, 0.3, 0.1, 0.85)
const COLOR_EDGE := Color(1.0, 0.86, 0.35, 0.92)
const COLOR_DASH := Color(1.0, 0.95, 0.72, 0.55)
const COLOR_SWEEP := Color(1.0, 0.96, 0.78, 1.0)
const COLOR_ARROW := Color(1.0, 0.97, 0.82, 1.0)
const COLOR_METER_BACK := Color(0.04, 0.03, 0.05, 0.9)

## 由展示控制器写入的状态（验证脚本直接读取这些字段）。
var progress := 0.0
var band_dir := -1
var band_rect := Rect2()
var origin_x := 0.0
var far_x := 0.0
var pulse := 1.0


func set_state(elite_anchor_x: float, direction: int, warning_progress: float, tick_pulse: float) -> void:
	origin_x = elite_anchor_x
	band_dir = -1 if direction < 0 else 1
	if band_dir < 0:
		far_x = maxf(Enemy.DEFAULT_FIELD_MIN_X, ARROW_INSET)
	else:
		far_x = minf(Enemy.DEFAULT_FIELD_MAX_X, _view_width() - ARROW_INSET)
	progress = clampf(warning_progress, 0.0, 1.0)
	pulse = tick_pulse
	band_rect = _compute_band()
	queue_redraw()


## 视野宽度取展示场景的世界窗口（320×180）。
func _view_width() -> float:
	return 320.0


func _compute_band() -> Rect2:
	var left := minf(origin_x, far_x)
	return Rect2(left, BAND_TOP, absf(origin_x - far_x), BAND_HEIGHT)


func _draw() -> void:
	if band_rect.size.x < 1.0:
		return
	var band := band_rect
	# 暗底把地面压暗，敌弹与地面配色混战时描边仍然立得住。
	draw_rect(band.grow(1.0), COLOR_BACKING)
	draw_rect(band, COLOR_LANE)

	# 斜纹：提示「这是一条危险车道」，同时不干扰进度读色。
	var x := band.position.x + 2.0
	while x < band.end.x - 2.0:
		draw_line(Vector2(x, band.end.y - 2.0), Vector2(x + 3.0, band.position.y + 2.0),
			COLOR_DASH, 1.0)
		x += 8.0

	# 进度填充：从精英脚下沿冲锋方向长出去，亮的推进线标出「已经走到哪」。
	var fill_len := band.size.x * progress
	if fill_len >= 1.0:
		var fill_rect := Rect2(band.end.x - fill_len, FILL_TOP, fill_len, FILL_HEIGHT) \
			if band_dir < 0 else Rect2(band.position.x, FILL_TOP, fill_len, FILL_HEIGHT)
		draw_rect(fill_rect, COLOR_FILL)
		var front_x := fill_rect.position.x if band_dir < 0 else fill_rect.end.x
		draw_line(Vector2(front_x, band.position.y), Vector2(front_x, band.end.y - 1.0),
			COLOR_SWEEP, 1.0)

	# 上下描边压在最上层，保证带子在任何填充比例下边界都清楚。
	draw_line(band.position, Vector2(band.end.x, band.position.y), COLOR_EDGE, 1.0)
	draw_line(Vector2(band.position.x, band.end.y - 1.0), band.end - Vector2(0.0, 1.0),
		COLOR_EDGE, 1.0)

	# 末端箭头：指向实际冲锋方向，越接近出冲越亮。
	var tip := Vector2(far_x, BAND_TOP + BAND_HEIGHT * 0.5)
	var base_x := tip.x - float(band_dir) * 8.0
	var arrow_color := Color(COLOR_ARROW, 0.6 + 0.4 * pulse)
	draw_colored_polygon(PackedVector2Array([
		tip + Vector2(float(band_dir) * 4.0, 0.0),
		Vector2(base_x, tip.y - 7.0),
		Vector2(base_x, tip.y + 7.0),
	]), arrow_color)
	draw_colored_polygon(PackedVector2Array([
		tip + Vector2(float(band_dir) * 3.0, 0.0),
		Vector2(base_x + float(band_dir) * 1.0, tip.y - 5.0),
		Vector2(base_x + float(band_dir) * 1.0, tip.y + 5.0),
	]), Color(0.06, 0.04, 0.02, 0.9))

	# 精英跟前的进度条：不被本体遮挡，混战中也能单独读到「快出冲了」。
	var meter_x := origin_x + float(band_dir) * METER_OFFSET
	var meter := Rect2(meter_x - METER_SIZE.x * 0.5, METER_TOP, METER_SIZE.x, METER_SIZE.y)
	draw_rect(meter.grow(1.0), COLOR_METER_BACK)
	draw_rect(meter, Color(0.14, 0.1, 0.06, 0.95))
	var meter_fill := Rect2(meter.position, Vector2(meter.size.x * progress, meter.size.y))
	if band_dir < 0:
		meter_fill = Rect2(meter.end.x - meter.size.x * progress, meter.position.y,
			meter.size.x * progress, meter.size.y)
	draw_rect(meter_fill, Color(COLOR_FILL, 0.95))
	draw_rect(meter, Color(COLOR_EDGE, 0.9), false, 1.0)
