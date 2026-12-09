class_name ActionState
extends RefCounted

## 玩法层唯一可见的动作意图。一次点按可能在同一帧同时报告两个沿。
var move_axis: float = 0.0:
	set(value):
		move_axis = clampf(value, -1.0, 1.0)
var jump_pressed: bool = false
var jump_held: bool = false
var attack_pressed: bool = false
var attack_held: bool = false
var attack_released: bool = false
## 系统中断独立于松开沿，不触发蓄力释放。
var attack_canceled: bool = false


static func of_axis(axis: float) -> ActionState:
	var state := ActionState.new()
	state.move_axis = axis
	return state
