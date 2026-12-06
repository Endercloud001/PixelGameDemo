class_name TouchControlLayout
extends Resource

## 布局使用触屏 CanvasLayer 的逻辑像素。按钮矩形同时用于绘制和命中。
@export var joystick_center: Vector2
@export_range(1.0, 90.0) var joystick_radius: float = 26.0
@export_range(0.0, 0.99, 0.01) var joystick_deadzone: float = 0.2
@export var jump_button: Rect2
@export var attack_button: Rect2
@export var move_left_button: Rect2
@export var move_right_button: Rect2


func uses_direction_buttons() -> bool:
	return move_left_button.has_area() and move_right_button.has_area()
