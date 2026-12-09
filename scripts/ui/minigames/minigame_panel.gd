class_name MinigamePanel
extends Control

## 小游戏面板的可插拔基类（ADR-0007 决策 2）。
##
## `EventCatalog` 只认 `MinigameRegistry` 里注册的字符串 ID；
## 每款小游戏实现一个本类子类，在 `MinigameRegistry.register()` 里登记面板脚本即可接入
## 事件选择、顶档二选一与 `event_result` 原子提交，不需要改动事件数据格式或存档相位。
##
## 子类约定：
## - `_build()` 里用 `session.puzzle_seed` 构造确定性的棋盘/牌局；同一会话种子重玩同一题。
## - 结束时调用 `finish(score)` 上报成绩；面板只在第一次上报时发信号。

signal finished(score: int)

var session: MinigameSession
var _finished := false


## 控制器在 `add_child` 之后调用一次；子类在此读取会话并搭界面。
func setup(next_session: MinigameSession) -> void:
	session = next_session
	_finished = false
	_build()


## 子类覆写：根据 `session` 建立确定性面板。
func _build() -> void:
	pass


## 上报成绩；重复调用或负分被忽略，避免结束瞬间的重复输入重复结算。
func finish(score: int) -> void:
	if _finished or score < 0:
		return
	_finished = true
	finished.emit(score)


func is_finished() -> bool:
	return _finished
