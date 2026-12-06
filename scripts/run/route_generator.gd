class_name RouteGenerator
extends RefCounted

## 固定种子路线生成器（无状态纯逻辑）。
##
## 为单次流程生成 3 层 × 8 节点的确定性路线。每层在固定骨架序列中插入 2 个
## 不相邻的 event 节点，并为第 2 层统一指派变体。

const FLOOR_COUNT := 3
const NODES_PER_FLOOR := 8
const FLOOR_2_INDEX := 1

const TYPE_COMBAT := "combat"
const TYPE_SHOP := "shop"
const TYPE_ELITE := "elite"
const TYPE_REST := "rest"
const TYPE_BOSS := "boss"
const TYPE_EVENT := "event"

const VARIANT_FANTASY_BEAST := "fantasy_beast"
const VARIANT_ROBOT := "robot"

const BASE_SEQUENCE: Array[String] = [
	TYPE_COMBAT,
	TYPE_COMBAT,
	TYPE_SHOP,
	TYPE_ELITE,
	TYPE_REST,
	TYPE_BOSS,
]

const FLOOR_2_VARIANTS: Array[String] = [
	VARIANT_FANTASY_BEAST,
	VARIANT_ROBOT,
]

const EVENT_MIN_INDEX := 1
const EVENT_MAX_INDEX := 6
const EVENT_MIN_GAP := 2


## 按给定种子生成完整路线（3 层 × 8 节点，共 24 个节点）。
static func generate(seed_value: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var event_pairs := _valid_event_pairs()
	var floor_2_variant := FLOOR_2_VARIANTS[rng.randi_range(0, FLOOR_2_VARIANTS.size() - 1)]

	var route: Array[Dictionary] = []
	for floor_index in range(FLOOR_COUNT):
		var pair: Array = event_pairs[rng.randi_range(0, event_pairs.size() - 1)]
		var variant := floor_2_variant if floor_index == FLOOR_2_INDEX else ""
		var types := _build_floor_types(pair[0], pair[1])
		for node_index in range(NODES_PER_FLOOR):
			route.append({
				"floor_index": floor_index,
				"node_index": node_index,
				"type": types[node_index],
				"variant": variant,
			})
	return route


## 按层下标与节点下标查找节点；越界或找不到时返回空字典。
static func node_at(route: Array, floor_index: int, node_index: int) -> Dictionary:
	if floor_index < 0 or floor_index >= FLOOR_COUNT:
		return {}
	if node_index < 0 or node_index >= NODES_PER_FLOOR:
		return {}
	for entry in route:
		if entry is Dictionary and entry.get("floor_index", -1) == floor_index and entry.get("node_index", -1) == node_index:
			return entry
	return {}


## 枚举单层内所有合法的双 event 下标对（不相邻，且限于 1..6）。
static func _valid_event_pairs() -> Array:
	var pairs: Array = []
	for first in range(EVENT_MIN_INDEX, EVENT_MAX_INDEX + 1):
		for second in range(first + EVENT_MIN_GAP, EVENT_MAX_INDEX + 1):
			pairs.append([first, second])
	return pairs


## 按两个 event 下标与固定骨架拼接单层的 8 个节点类型。
static func _build_floor_types(first_event: int, second_event: int) -> Array[String]:
	var types: Array[String] = []
	var base_cursor := 0
	for node_index in range(NODES_PER_FLOOR):
		if node_index == first_event or node_index == second_event:
			types.append(TYPE_EVENT)
		else:
			types.append(BASE_SEQUENCE[base_cursor])
			base_cursor += 1
	return types
