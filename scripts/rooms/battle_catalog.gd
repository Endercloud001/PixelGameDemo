class_name BattleCatalog
extends RefCounted

## 每局各持一份策略。只传种子和节点坐标，不共享路线或奖励的随机数生成器。
var _strategies := {
	"l1": preload("res://scripts/rooms/floors/l1/battle.gd").plan,
	"l2a": preload("res://scripts/rooms/floors/l2a/battle.gd").plan,
	"l2b": preload("res://scripts/rooms/floors/l2b/battle.gd").plan,
	"l3": preload("res://scripts/rooms/floors/l3/battle.gd").plan,
}


func _init(overrides: Dictionary = {}) -> void:
	_strategies.merge(overrides, true)


func plan(seed_value: int, floor_index: int, node_index: int, node_type: String, variant: String) -> Dictionary:
	var key := "l1"
	if floor_index == 1:
		key = "l2b" if variant == RouteGenerator.VARIANT_ROBOT else "l2a"
	elif floor_index == 2:
		key = "l3"
	var result: Dictionary = _strategies[key].call(seed_value, node_index, node_type)
	result = result.duplicate(true)
	result["theme"] = RoomTheme.for_node(floor_index, variant, node_type)
	return result
