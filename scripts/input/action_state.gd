class_name ActionState
extends RefCounted

## 玩法层唯一可见的动作意图。后续按钮语义按 spec 预留，本票不产出。
var move_axis: float = 0.0:
	set(value):
		move_axis = clampf(value, -1.0, 1.0)
var jump_pressed: bool = false
var jump_held: bool = false
var attack_pressed: bool = false


static func of_axis(axis: float) -> ActionState:
	var state := ActionState.new()
	state.move_axis = axis
	return state
