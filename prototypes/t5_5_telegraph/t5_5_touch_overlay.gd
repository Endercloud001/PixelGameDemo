extends Node2D

## 模拟触屏控件遮盖层（抛弃式原型，640×360 屏幕坐标）。
##
## 布局与画法直接取真实 `TouchControls` 的实现：
##   - 几何来自 `res://scenes/ui/touch_control_layout.tres`（摇杆中心/半径、跳跃键、攻击键）；
##   - 配色与笔画粗细来自 `TouchControls.IDLE_COLOR / HELD_COLOR / MARK_COLOR` 与
##     `_draw_controls()`，因此遮盖层与真机屏幕位置逐像素一致，不是另画一套。
## 本节点只是遮挡物，不接受输入；`T` 键或 HUD 上的「触屏」按钮开关它，
## 默认打开，因为 G1-A Q2 要求对照必须覆盖触屏控件遮盖条件。

const LAYOUT_PATH := "res://scenes/ui/touch_control_layout.tres"

var layout: TouchControlLayout


func _ready() -> void:
	layout = load(LAYOUT_PATH) as TouchControlLayout


func _process(_delta: float) -> void:
	queue_redraw()


## 屏幕（640×360）坐标下的遮盖矩形，供验证脚本换算到世界坐标做遮盖测量。
func get_screen_rects() -> Dictionary:
	if layout == null:
		return {}
	return {
		"joystick": Rect2(
			layout.joystick_center - Vector2(layout.joystick_radius, layout.joystick_radius),
			Vector2(layout.joystick_radius, layout.joystick_radius) * 2.0
		),
		"jump": layout.jump_button,
		"attack": layout.attack_button,
	}


func _draw() -> void:
	if layout == null or not visible:
		return
	# 摇杆：静止态，摇杆头居中（与真机上「没在推」的状态一致）。
	var center := layout.joystick_center
	var radius := layout.joystick_radius
	draw_circle(center, radius, TouchControls.IDLE_COLOR)
	draw_circle(center.round(), roundf(radius * 0.28), TouchControls.MARK_COLOR)

	_draw_button(layout.jump_button)
	_draw_button(layout.attack_button)

	var jump := layout.jump_button.get_center()
	draw_polyline(PackedVector2Array([
		jump + Vector2(-14, 2), jump + Vector2(0, -12), jump + Vector2(14, 2),
	]), TouchControls.MARK_COLOR, 4.0)
	draw_line(jump + Vector2(0, -12), jump + Vector2(0, 16), TouchControls.MARK_COLOR, 4.0)

	var attack := layout.attack_button.get_center()
	draw_line(attack + Vector2(-14, 14), attack + Vector2(14, -14), TouchControls.MARK_COLOR, 6.0)
	draw_line(attack + Vector2(-16, -2), attack + Vector2(2, 16), TouchControls.MARK_COLOR, 4.0)


func _draw_button(rect: Rect2) -> void:
	draw_rect(rect, TouchControls.IDLE_COLOR)
	draw_rect(rect, TouchControls.MARK_COLOR, false, 2.0)
