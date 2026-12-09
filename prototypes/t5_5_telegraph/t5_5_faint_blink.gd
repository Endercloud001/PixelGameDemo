extends Node2D

## 对照 X：条件失败对照（抛弃式原型）。
##
## 只保留本体上极低对比的整块闪动：没有地面带、没有朝向提示、没有轮廓，
## 用来反证「在敌弹与触屏控件遮盖下，弱本体闪动是否足以让人在起冲前指出方向」。
## 闪动节奏与基线 shader 相同（4/4 tick），但对比度按设计压到最低。

const BODY_RECT := Rect2(-13.0, -13.0, 26.0, 26.0)
const MIN_ALPHA := 0.08
const MAX_ALPHA := 0.20
const COLOR_BLINK := Color(0.95, 0.78, 0.60, 1.0)

## 由展示控制器写入的状态（验证脚本直接读取这些字段）。
var blink_alpha := MIN_ALPHA
var pulse := 0.45


func set_state(_warning_progress: float, tick_pulse: float) -> void:
	pulse = tick_pulse
	# pulse 取 1.0 时更亮，0.45 时更暗；两端都刻意留在低对比区。
	var intensity := clampf((pulse - 0.45) / 0.55, 0.0, 1.0)
	blink_alpha = lerpf(MIN_ALPHA, MAX_ALPHA, intensity)
	queue_redraw()


func _draw() -> void:
	draw_rect(BODY_RECT, Color(COLOR_BLINK, blink_alpha))
