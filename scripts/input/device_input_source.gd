class_name DeviceInputSource
extends InputSource

## 汇合 Input Map 与触屏控件的动作输入，各后端独立维护按住状态。
## 每个物理 tick 由 Player 轮询一次，按下沿按上一 tick 的按住状态计算。
var _jump_was_held: bool = false
var _attack_was_held: bool = false
var _touch_axis: float = 0.0
var _touch_jump_held: bool = false
var _touch_attack_held: bool = false
var _touch_jump_pressed: bool = false
var _touch_attack_pressed: bool = false
var _touch_state_cleared: bool = false
var mouse_attack_enabled := true
var mouse_attack_requires_release := false


func set_touch_state(axis: float, jump_held: bool, attack_held: bool) -> void:
	# 保留两次物理采样之间完成的点按，同时维持实体按键和触屏的合并状态。
	if jump_held and not _touch_jump_held and not Input.is_action_pressed("jump"):
		_touch_jump_pressed = true
	if attack_held and not _touch_attack_held and not _is_device_attack_held():
		_touch_attack_pressed = true
	_touch_axis = axis
	_touch_jump_held = jump_held
	_touch_attack_held = attack_held


func cancel_touch_press(jump: bool, attack: bool) -> void:
	if jump:
		_touch_jump_pressed = false
	if attack:
		_touch_attack_pressed = false


## 生命周期中断会终止旧触点，即使两次触摸之间没有物理 tick。
func clear_touch_state() -> void:
	set_touch_state(0.0, false, false)
	cancel_touch_press(true, true)
	_jump_was_held = _jump_was_held and Input.is_action_pressed("jump")
	_attack_was_held = _attack_was_held and _is_device_attack_held()
	_touch_state_cleared = true


func poll(_tick: int) -> ActionState:
	var left := maxf(Input.get_action_strength("move_left"), -_touch_axis)
	var right := maxf(Input.get_action_strength("move_right"), _touch_axis)
	var state := ActionState.of_axis(right - left)
	var device_jump_held := Input.is_action_pressed("jump")
	var device_attack_held := _is_device_attack_held()
	var jump_was_held := _jump_was_held and (not _touch_state_cleared or device_jump_held)
	var attack_was_held := _attack_was_held and (not _touch_state_cleared or device_attack_held)
	state.jump_held = device_jump_held or _touch_jump_held
	state.jump_pressed = (state.jump_held and not jump_was_held) or (_touch_jump_pressed and not device_jump_held)
	_jump_was_held = state.jump_held
	var attack_held := device_attack_held or _touch_attack_held
	state.attack_held = attack_held
	state.attack_pressed = (attack_held and not attack_was_held) or (_touch_attack_pressed and not device_attack_held)
	_attack_was_held = attack_held
	_touch_state_cleared = false
	_touch_jump_pressed = false
	_touch_attack_pressed = false
	return state


func _is_device_attack_held() -> bool:
	var mouse_attack := mouse_attack_enabled and not mouse_attack_requires_release and Input.is_action_pressed("attack_mouse")
	return Input.is_action_pressed("attack") or mouse_attack
