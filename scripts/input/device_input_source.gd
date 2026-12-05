class_name DeviceInputSource
extends InputSource

## 唯一读取原始设备输入的实现。按键绑定集中在 project.godot 的 Input Map。
func poll(_tick: int) -> ActionState:
	return ActionState.of_axis(Input.get_axis("move_left", "move_right"))
