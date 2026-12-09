class_name MinigameRegistry
extends RefCounted

## 事件小游戏注册表（ADR-0007 决策 2：可插拔事务底座）。
##
## 数据侧只写小游戏字符串 ID，加载期由 `EventCatalog` 用 `has()` 严格校验；
## 运行期控制器用 `create()` 拿到面板脚本实例，玩家确认成绩后仍走同一
## `event_choice → event_result` 原子提交。T4a 的 3 款点击类小游戏与 T4b 的 2 款拖放类
## 小游戏各注册一个面板即可，不需要改事件数据格式、存档相位或控制器事务代码。

const STUB_ID := "stub"
const MEMORY_FLIP_ID := "memory_flip"
const BLACKJACK_ID := "blackjack"
const MINESWEEPER_ID := "minesweeper"
const STACK_SORT_ID := "stack_sort"
const KLOTSKI_ID := "klotski"
const DEFAULT_PANELS := {
	STUB_ID: preload("res://scripts/ui/minigames/stub_minigame.gd"),
	MEMORY_FLIP_ID: preload("res://scripts/ui/minigames/memory_flip.gd"),
	BLACKJACK_ID: preload("res://scripts/ui/minigames/blackjack.gd"),
	MINESWEEPER_ID: preload("res://scripts/ui/minigames/minesweeper.gd"),
	STACK_SORT_ID: preload("res://scripts/ui/minigames/stack_sort_minigame.gd"),
	KLOTSKI_ID: preload("res://scripts/ui/minigames/klotski_minigame.gd"),
}

static var _panels: Dictionary = {}


## 注册一款小游戏面板脚本；ID 非空、脚本合法且未重复时才接受。
static func register(minigame_id: String, panel: Script) -> bool:
	if not DataValidator.is_non_empty_string(minigame_id) or panel == null:
		return false
	var table := _table()
	if table.has(minigame_id):
		return false
	table[minigame_id] = panel
	return true


static func has(minigame_id: String) -> bool:
	return _table().has(minigame_id)


static func ids() -> Array[String]:
	var result: Array[String] = []
	for key: Variant in _table().keys():
		result.append(str(key))
	result.sort()
	return result


## 实例化面板（未入树）；未知 ID 或面板脚本未继承 `MinigamePanel` 时返回 null。
static func create(minigame_id: String) -> MinigamePanel:
	var panel: Variant = _table().get(minigame_id)
	if not panel is Script:
		return null
	var instance: Variant = (panel as Script).new()
	if not instance is MinigamePanel:
		push_error("MinigameRegistry: %s panel must extend MinigamePanel" % minigame_id)
		if instance is Node:
			(instance as Node).free()
		return null
	return instance as MinigamePanel


## 恢复内置注册表；测试注册临时面板后调用。
static func reset() -> void:
	_panels = DEFAULT_PANELS.duplicate()


static func _table() -> Dictionary:
	if _panels.is_empty():
		_panels = DEFAULT_PANELS.duplicate()
	return _panels
