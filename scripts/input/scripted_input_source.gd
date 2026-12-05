class_name ScriptedInputSource
extends InputSource

## 按物理 tick 回放帧表；帧表耗尽后保持中立输入。
var _frames: Array[ActionState] = []
var _index: int = 0


func set_frames(frames: Array[ActionState]) -> void:
	_frames = frames.duplicate()
	_index = 0


func poll(_tick: int) -> ActionState:
	if _index >= _frames.size():
		return ActionState.new()
	var frame := _frames[_index]
	_index += 1
	return frame
