extends Node2D

## 方案 B：角色蓄力动作（抛弃式原型）。
##
## 不画地面长条，只在本体做三件事：
##   1. 后撤 + 沿冲锋轴挤压拉伸（本体 ColorRect 的 scale / position 由控制器写入）；
##   2. 高对比蓄力轮廓（外描边 + 内侧暗环），在暗色地板与敌弹里也立得住；
##   3. 朝向侧的头/身方向提示箭头 + 与基线 shader 同节奏的脉冲闪光。
## 全部画在精英本体的局部坐标里，随本体一起移动，不提供「地面未来路径」信息。

const OUTLINE_RECT := Rect2(-17.0, -17.0, 34.0, 34.0)
const INNER_RECT := Rect2(-14.5, -14.5, 29.0, 29.0)
const HINT_NEAR := 15.0
const HINT_FAR := 24.0
const HINT_HALF := 7.0

const COLOR_OUTLINE := Color(1.0, 0.98, 0.86, 1.0)
const COLOR_OUTLINE_DIM := Color(0.96, 0.55, 0.18, 1.0)
const COLOR_BACKING := Color(0.03, 0.02, 0.05, 0.65)
const COLOR_HINT := Color(1.0, 1.0, 0.94, 1.0)
const COLOR_HINT_BACK := Color(0.05, 0.03, 0.02, 0.95)

## 由展示控制器写入的状态（验证脚本直接读取这些字段）。
var progress := 0.0
var pulse := 1.0
var hint_dir := -1


func set_state(warning_progress: float, direction: int, tick_pulse: float) -> void:
	progress = clampf(warning_progress, 0.0, 1.0)
	hint_dir = -1 if direction < 0 else 1
	pulse = tick_pulse
	queue_redraw()


func _draw() -> void:
	var emphasis := 0.35 + 0.65 * progress
	var outline_color := COLOR_OUTLINE.lerp(COLOR_OUTLINE_DIM, 1.0 - pulse)
	outline_color.a = 0.45 + 0.55 * pulse
	# 暗环把亮描边从地板与敌弹的颜色里分出来。
	draw_rect(OUTLINE_RECT.grow(1.5), Color(COLOR_BACKING, COLOR_BACKING.a * emphasis))
	draw_rect(OUTLINE_RECT, Color(outline_color, outline_color.a * emphasis), false, 2.0)
	draw_rect(INNER_RECT, Color(0.06, 0.04, 0.03, 0.35 * emphasis), false, 1.0)

	# 脉冲扩散框：与基线 shader 的 4/4 tick 节奏同步，靠近出冲时更亮。
	var spread := 16.0 + 3.0 * progress + 1.5 * (1.0 - pulse)
	var ring := Rect2(-spread, -spread, spread * 2.0, spread * 2.0)
	draw_rect(ring, Color(1.0, 0.92, 0.55, 0.22 + 0.28 * pulse), false, 1.0)

	# 朝向侧的高对比箭头：先画黑底再画亮箭头，敌弹扫过时仍可辨认朝向。
	var near := Vector2(float(hint_dir) * HINT_NEAR, 0.0)
	var far := Vector2(float(hint_dir) * (HINT_FAR + 2.0 * progress), 0.0)
	var up := Vector2(float(hint_dir) * (HINT_NEAR + 4.0), -HINT_HALF)
	var down := Vector2(float(hint_dir) * (HINT_NEAR + 4.0), HINT_HALF)
	draw_polyline(PackedVector2Array([up, far, down]), COLOR_HINT_BACK, 4.0)
	draw_polyline(PackedVector2Array([up, far, down]), COLOR_HINT, 2.0)
	draw_line(near, far, COLOR_HINT, 1.0)
