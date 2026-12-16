class_name TechTree
extends RefCounted

const PATH := "res://data/meta/tech_tree.json"
const NODE_COUNT := 25
# Every permitted edge points to a smaller ID, so a valid catalog is acyclic.
const SERIES := {2: [1], 8: [7], 16: [8], 17: [2], 18: [3, 4, 5, 6]}

var _nodes: Array = []


func _init() -> void:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	var errors := validate_catalog(data)
	for message in errors:
		push_error("%s: %s" % [PATH, message])
	if not errors.is_empty():
		return
	for node in data:
		for key in ["id", "tier", "cost"]:
			node[key] = int(node[key])
		node.any_of = node.any_of.map(func(id): return int(id))
	_nodes = data


func catalog() -> Array:
	return _nodes.duplicate(true)


static func validate_catalog(data: Variant) -> Array[String]:
	var errors: Array[String] = []
	if not data is Array or data.size() != NODE_COUNT:
		errors.append("Expected 25 nodes")
		return errors
	var total := 0
	for i in NODE_COUNT:
		var id := i + 1
		var node: Variant = data[i]
		var tier := _tier(id)
		var category := "character" if id in [13, 14, 15] else ("collection" if tier == 3 else "gameplay")
		if not node is Dictionary or node.size() != 6 or not _matches(node.get("id"), id) \
				or not DataValidator.is_non_empty_string(node.get("name")) \
				or not node.get("category") is String or node.category != category \
				or not _matches(node.get("tier"), tier) or not _matches(node.get("cost"), [0, 1, 3, 5][tier]) \
				or not _valid_series(node.get("any_of"), SERIES.get(id, [])):
			errors.append("Invalid node id=%d (fields, tier, price or prerequisites)" % id)
			continue
		total += int(node.cost)
	if total != 55:
		errors.append("Expected total cost 55 M")
	return errors


static func _matches(value: Variant, expected: int) -> bool:
	return (value is int or value is float) and value == expected


static func _valid_series(ids: Variant, expected: Array) -> bool:
	if not ids is Array or ids.size() != expected.size():
		return false
	for i in expected.size():
		if not _matches(ids[i], expected[i]):
			return false
	return true


static func _tier(id: int) -> int:
	return 1 if id <= 14 else (2 if id <= 21 else 3)


static func tier_count(tier: int, owned: Array) -> int:
	var count := 0
	for id in range(1, NODE_COUNT + 1):
		if _tier(id) == tier and id in owned:
			count += 1
	return count


func cost(node_id: int) -> int:
	return _nodes[node_id - 1].cost if node_id > 0 and node_id <= _nodes.size() else 0


func can_purchase(node_id: int, owned: Array, balance: int) -> bool:
	var price := cost(node_id)
	if price == 0 or price > balance or node_id in owned:
		return false
	return meets_prerequisites(node_id, owned)


## Also used by the save validator, which must never perform catalog I/O.
static func meets_prerequisites(node_id: int, owned: Array) -> bool:
	if node_id < 1 or node_id > NODE_COUNT:
		return false
	var tier := _tier(node_id)
	if tier == 2 and tier_count(1, owned) < 5:
		return false
	if tier == 3 and tier_count(2, owned) < 3:
		return false
	var series: Array = SERIES.get(node_id, [])
	return series.is_empty() or series.any(func(id): return id in owned)


func gameplay_snapshot(owned: Array) -> Array[int]:
	var ids: Array[int] = []
	for node in _nodes:
		if node.category == "gameplay" and node.id in owned:
			ids.append(node.id)
	return ids
