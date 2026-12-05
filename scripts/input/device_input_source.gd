class_name DeviceInputSource
extends InputSource

## 唯一读取原始设备输入的实现。按键绑定集中在 project.godot 的 Input Map。
## 每个物理 tick 由 Player 轮询一次，按下沿按上一 tick 的按住状态计算。
var _jump_was_held: bool = false
var _attack_was_held: bool = false


func poll(_tick: int) -> ActionState:
	var state := ActionState.of_axis(Input.get_axis("move_left", "move_right"))
	state.jump_held = Input.is_action_pressed("jump")
	state.jump_pressed = state.jump_held and not _jump_was_held
	_jump_was_held = state.jump_held
	var attack_held := Input.is_action_pressed("attack")
	state.attack_pressed = attack_held and not _attack_was_held
	_attack_was_held = attack_held
	return state
