class_name CoyoteTimer
extends RefCounted

## 土狼时间（coyote time）的纯逻辑单元。
##
## 不依赖 Node、场景树与物理：调用方在真实物理更新后告知「着地」与
## 「由着地变为离地」，本类只负责窗口的开启、查询、消费与复位。
## tick 为调用方提供的递增整数；离地的那一 tick 记为 T，下一次动作轮询
## 是离地后第 1 tick，窗口在 tick T+1 到 T+window_ticks 之间可用。

const DEFAULT_WINDOW_TICKS := 6

var parameters: FeelParameters
var _window_ticks: int
var _grounded: bool = false
var _left_tick: int = -1
var _consumed: bool = false


func _init(window_ticks: int = DEFAULT_WINDOW_TICKS) -> void:
	_window_ticks = maxi(window_ticks, 0)


## 构造时给定的宽限帧数。
func window_ticks() -> int:
	return parameters.read("player.coyote_window_ticks") if parameters else _window_ticks


## 告知「已着地」：下一次离地会重新开启完整窗口。
func notify_grounded() -> void:
	_grounded = true
	_left_tick = -1
	_consumed = false


## 回到初始状态，下一次真实着地后才允许开启窗口。
func reset() -> void:
	_grounded = false
	_left_tick = -1
	_consumed = false


## 告知「在 tick 这一刻由着地变为离地」，返回这次是否开启了窗口。
##
## 只有先收到过 notify_grounded 的离地才开启窗口；初始就在空中、或已在
## 空中时的重复告知都返回 false，避免把出生在空中或普通起跳误当成走出边缘。
func notify_left_ground(tick: int) -> bool:
	if not _grounded:
		return false
	_grounded = false
	_left_tick = tick
	_consumed = false
	return true


## 查询 tick 这一刻是否仍可借宽限起跳。
##
## 离地当 tick 不开放（那一 tick 仍走着地路径），第 1..window_ticks tick 开放；
## 窗口用尽或被消费后失效。
func can_jump(tick: int) -> bool:
	if _left_tick < 0 or _consumed:
		return false
	var elapsed := tick - _left_tick
	return elapsed >= 1 and elapsed <= window_ticks()


## 消费这次可起跳机会，返回是否真的消费到了。
##
## 只消费一次；窗口本就不可用时返回 false。调用方应先通过 can_jump 确认。
func consume() -> bool:
	if _left_tick < 0 or _consumed:
		return false
	_consumed = true
	return true


func remaining(tick: int) -> int:
	if _consumed or _left_tick < 0:
		return 0
	return maxi(0, window_ticks() - maxi(tick - _left_tick, 0))
