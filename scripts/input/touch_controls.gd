class_name TouchControls
extends CanvasLayer

signal touch_input(event: InputEvent)

const NO_TOUCH := -1
const IDLE_COLOR := Color(0.09, 0.13, 0.19, 0.62)
const HELD_COLOR := Color(0.21, 0.32, 0.43, 0.82)
const MARK_COLOR := Color(0.92, 0.96, 1.0, 0.78)

@export var layout: TouchControlLayout
@export var player: Player

var _source: DeviceInputSource
var _active_touches: Dictionary = {}
var _joystick_touch := NO_TOUCH
var _jump_touch := NO_TOUCH
var _attack_touch := NO_TOUCH
var _stick_offset := Vector2.ZERO
var _gameplay_enabled := true
var _touchscreen_available := false

@onready var _visual: Node2D = $Visual


func _ready() -> void:
	_touchscreen_available = DisplayServer.is_touchscreen_available()
	_visual.visible = _gameplay_enabled and _touchscreen_available
	_visual.draw.connect(_draw_controls)
	if player != null:
		player.input_source_changed.connect(_bind_input_source)
		_bind_input_source(player.get_input_source())


func _bind_input_source(source: InputSource) -> void:
	if _source != null:
		_source.clear_touch_state()
	_source = source as DeviceInputSource
	_publish()


## 含未分配给摇杆或按钮的触点，暂停操作时也可用于识别长按手势。
func get_active_touch_count() -> int:
	return _active_touches.size()


## 调试面板可停用玩法控件，同时继续追踪触点。恢复后只捕获新按下的触点。
func set_gameplay_enabled(enabled: bool) -> void:
	_gameplay_enabled = enabled
	if not enabled:
		_clear_captures()
	if is_node_ready():
		_visual.visible = enabled and _touchscreen_available


func _input(event: InputEvent) -> void:
	# Window 已处理整数缩放与黑边，这里只把视口坐标换成控件画布坐标。
	if event is InputEventScreenTouch:
		if event.canceled or not event.pressed:
			if not _active_touches.has(event.index):
				return
			_release_touch(event.index)
		elif get_viewport().get_visible_rect().has_point(event.position):
			_press_touch(event.index, get_final_transform().affine_inverse() * event.position)
		else:
			return
		touch_input.emit(event)
	elif event is InputEventScreenDrag and _active_touches.has(event.index):
		if event.index == _joystick_touch:
			_update_stick(get_final_transform().affine_inverse() * event.position)
		touch_input.emit(event)


func _press_touch(index: int, point: Vector2) -> void:
	if _active_touches.has(index):
		return
	_active_touches[index] = true
	_touchscreen_available = true
	if not _gameplay_enabled:
		return
	_visual.show()
	if _joystick_touch == NO_TOUCH and point.distance_to(layout.joystick_center) <= layout.joystick_radius:
		_joystick_touch = index
		_update_stick(point)
	elif _jump_touch == NO_TOUCH and layout.jump_button.has_point(point):
		_jump_touch = index
		_publish()
	elif _attack_touch == NO_TOUCH and layout.attack_button.has_point(point):
		_attack_touch = index
		_publish()


func _update_stick(point: Vector2) -> void:
	_stick_offset = ((point - layout.joystick_center) / layout.joystick_radius).limit_length()
	_publish()


func _release_touch(index: int) -> void:
	if not _active_touches.erase(index):
		return
	if index == _joystick_touch:
		_joystick_touch = NO_TOUCH
		_stick_offset = Vector2.ZERO
	elif index == _jump_touch:
		_jump_touch = NO_TOUCH
	elif index == _attack_touch:
		_attack_touch = NO_TOUCH
	_publish()


func _clear_captures() -> void:
	_joystick_touch = NO_TOUCH
	_jump_touch = NO_TOUCH
	_attack_touch = NO_TOUCH
	_stick_offset = Vector2.ZERO
	if _source != null:
		_source.clear_touch_state()
	if is_node_ready():
		_visual.queue_redraw()


func _publish() -> void:
	if _source != null:
		var strength := _stick_offset.length()
		var axis := 0.0
		if strength > layout.joystick_deadzone and not is_equal_approx(strength, layout.joystick_deadzone):
			var scaled := inverse_lerp(layout.joystick_deadzone, 1.0, strength)
			axis = _stick_offset.x / strength * scaled
		_source.set_touch_state(axis, _jump_touch != NO_TOUCH, _attack_touch != NO_TOUCH)
	if is_node_ready():
		_visual.queue_redraw()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			_active_touches.clear()
			_clear_captures()


func _exit_tree() -> void:
	if is_instance_valid(player) and player.input_source_changed.is_connected(_bind_input_source):
		player.input_source_changed.disconnect(_bind_input_source)
	_active_touches.clear()
	_clear_captures()
	_source = null


func _draw_controls() -> void:
	var center := layout.joystick_center
	var radius := layout.joystick_radius
	_visual.draw_circle(center, radius, IDLE_COLOR if _joystick_touch == NO_TOUCH else HELD_COLOR)
	_visual.draw_circle(center + _stick_offset * radius * 0.65, radius * 0.28, MARK_COLOR)
	_draw_button(layout.jump_button, _jump_touch)
	_draw_button(layout.attack_button, _attack_touch)

	var jump := layout.jump_button.get_center()
	_visual.draw_polyline(PackedVector2Array([
		jump + Vector2(-7, 1), jump + Vector2(0, -6), jump + Vector2(7, 1),
	]), MARK_COLOR, 2.0)
	_visual.draw_line(jump + Vector2(0, -6), jump + Vector2(0, 8), MARK_COLOR, 2.0)

	var attack := layout.attack_button.get_center()
	_visual.draw_line(attack + Vector2(-7, 7), attack + Vector2(7, -7), MARK_COLOR, 3.0)
	_visual.draw_line(attack + Vector2(-8, -1), attack + Vector2(1, 8), MARK_COLOR, 2.0)


func _draw_button(rect: Rect2, touch: int) -> void:
	_visual.draw_rect(rect, IDLE_COLOR if touch == NO_TOUCH else HELD_COLOR)
	_visual.draw_rect(rect, MARK_COLOR, false, 1.0)
