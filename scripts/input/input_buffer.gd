class_name InputBuffer
extends RefCounted

## 输入预存（input buffer）的纯逻辑单元。
##
## 只记录每个逻辑动作「最后一次新按下」发生在哪个物理 tick，不记录按住状态。
## 窗口按 tick 计算：按下发生在 T，则 T 到 T+window_ticks 之间可查询/消费，
## T+window_ticks+1 起失效。不同动作的窗口长度各自独立，由构造参数给定。
## 不依赖 Node、场景树与物理：调用方每 tick 告知当前 tick。

const JUMP := &"jump"
const ATTACK := &"attack"

const DEFAULT_JUMP_WINDOW_TICKS := 8
const DEFAULT_ATTACK_WINDOW_TICKS := 6
const DEFAULT_WINDOWS := {
	JUMP: DEFAULT_JUMP_WINDOW_TICKS,
	ATTACK: DEFAULT_ATTACK_WINDOW_TICKS,
}

var parameters: FeelParameters
var _windows: Dictionary = {}
var _pressed_ticks: Dictionary = {}
var _consumed: Dictionary = {}


## windows 为「动作名 → 窗口 tick 数」；为空时使用参数表默认值（跳跃 8、攻击 6）。
func _init(windows: Dictionary = {}) -> void:
	var resolved: Dictionary = windows if not windows.is_empty() else DEFAULT_WINDOWS
	for action in resolved:
		_windows[action] = maxi(int(resolved[action]), 0)


## 该动作配置的窗口长度；未配置的动作返回 0。
func window_ticks(action: StringName) -> int:
	if parameters and action in [JUMP, ATTACK]:
		return parameters.read("player.%s_buffer_ticks" % action)
	return int(_windows.get(action, 0))


## 记录一次新的按下。动作未配置时忽略，不报错。
func record(action: StringName, tick: int) -> void:
	if not _windows.has(action):
		return
	_pressed_ticks[action] = tick
	_consumed[action] = false


## tick 这一刻窗口内是否有未消费的按下。
func has_buffered(action: StringName, tick: int) -> bool:
	if not _windows.has(action):
		return false
	if bool(_consumed.get(action, false)):
		return false
	if not _pressed_ticks.has(action):
		return false
	var age := tick - int(_pressed_ticks[action])
	return age >= 0 and age <= window_ticks(action)


## 消费窗口内的按下；成功返回真，并把这次按下标记为已消费。
func consume(action: StringName, tick: int) -> bool:
	if not has_buffered(action, tick):
		return false
	_consumed[action] = true
	return true


## 清空某个动作的预存（更早的按下与消费标记都作废）。
func clear(action: StringName) -> void:
	_pressed_ticks.erase(action)
	_consumed.erase(action)


## 清理所有动作的预存，用于场景重置。
func clear_all() -> void:
	_pressed_ticks.clear()
	_consumed.clear()


## 推进到 tick：丢弃已经超出各自动作窗口的按下，窗口内的按下保持原样。
## 查询与消费本身仍以传入的 tick 为准，本方法是让预存不无限累积的清理点。
func advance(tick: int) -> void:
	for action in _pressed_ticks.keys():
		var age := tick - int(_pressed_ticks[action])
		if age < 0 or age > window_ticks(action):
			_pressed_ticks.erase(action)
			_consumed.erase(action)


func remaining(action: StringName, tick: int) -> int:
	if not has_buffered(action, tick):
		return 0
	return window_ticks(action) - (tick - int(_pressed_ticks[action]))
