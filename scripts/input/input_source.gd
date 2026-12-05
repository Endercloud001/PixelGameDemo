class_name InputSource
extends RefCounted

## 设备输入与脚本输入共用的接缝：每个物理 tick 产出一个 ActionState。
func poll(_tick: int) -> ActionState:
	return ActionState.new()
