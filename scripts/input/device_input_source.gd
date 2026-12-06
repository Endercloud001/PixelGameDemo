class_name DeviceInputSource
extends InputSource

## 汇合 Input Map 与触屏控件的动作输入，各后端独立维护按住状态。
## 每个物理 tick 由 Player 轮询一次，按下沿按上一 tick 的按住状态计算。
var _jump_was_held: bool = false
var _attack_was_held: bool = false
var _touch_axis: float = 0.0
var _touch_jump_held: bool = false
var _touch_attack_held: bool = false
var mouse_attack_enabled := true
var mouse_attack_requires_release := false


func set_touch_state(axis: float, jump_held: bool, attack_held: bool) -> void:
	_touch_axis = axis
	_touch_jump_held = jump_held
	_touch_attack_held = attack_held


func poll(_tick: int) -> ActionState:
	var left := maxf(Input.get_action_strength("move_left"), -_touch_axis)
	var right := maxf(Input.get_action_strength("move_right"), _touch_axis)
	var state := ActionState.of_axis(right - left)
	state.jump_held = Input.is_action_pressed("jump") or _touch_jump_held
	state.jump_pressed = state.jump_held and not _jump_was_held
	_jump_was_held = state.jump_held
	var mouse_attack := mouse_attack_enabled and not mouse_attack_requires_release and Input.is_action_pressed("attack_mouse")
	var attack_held := Input.is_action_pressed("attack") or _touch_attack_held or mouse_attack
	state.attack_pressed = attack_held and not _attack_was_held
	_attack_was_held = attack_held
	return state
