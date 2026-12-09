class_name RunBuild
extends RefCounted

## 局内印记合并与有效倍率计算（纯逻辑）。

const MIN_MULTIPLIER := 0.0
const MAX_MULTIPLIER := 2.0
const MAX_MECHANIC_MULTIPLIER := 3.0
static var _mechanic_catalog: Dictionary = {}


static func mechanic_damage_limit(base_damage: float, multiplier: float) -> int:
	return floori(maxf(0.0, base_damage) * clampf(multiplier, 0.0, MAX_MECHANIC_MULTIPLIER))


## 正负印记可分别获得或净化。强化只覆盖正面参数所在档位。
static func mechanic_parameters(marks: Array, weapon_id: String) -> Dictionary:
	var selected := {}
	for mark: Dictionary in marks:
		var effect := str(mark.get("effect", ""))
		if mark.get("kind") != weapon_id or not effect.begins_with("mechanic."):
			continue
		if _mechanic_catalog.is_empty():
			for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
				if contract.has("mechanic_id"):
					_mechanic_catalog[contract.mark.id] = contract
					if contract.get("negative_mark") is Dictionary:
						_mechanic_catalog[contract.negative_mark.id] = contract
		var contract: Dictionary = _mechanic_catalog.get(mark.get("id"), {})
		if contract.get("mechanic_id") != effect.trim_prefix("mechanic."):
			continue
		var positive: bool = mark.id == contract.mark.id
		var params: Dictionary = contract.params.duplicate()
		if positive and mark.get("enhanced", false):
			params.merge(contract.enhanced, true)
		selected[contract.mechanic_id if positive else "-" + contract.mechanic_id] = params
	return selected


## 合并一组新印记到已有印记中。同一 id 取幅度（绝对值）较大者，相等时保留原有。
static func merge(existing: Array, incoming: Array) -> Array:
	var result: Array = []
	var index_by_id := {}
	for entry in existing:
		_merge_entry(result, index_by_id, entry)
	for entry in incoming:
		_merge_entry(result, index_by_id, entry)
	return result


## 由印记数组算出每个 effect 键的倍率（1.0 + 同键 amount 之和，钳制在 0..2）。
static func multipliers(marks: Array) -> Dictionary:
	var sums := {}
	for entry in marks:
		if not (entry is Dictionary):
			continue
		var effect: Variant = entry.get("effect")
		if not (effect is String) or effect.is_empty() or effect.begins_with("mechanic."):
			continue
		sums[effect] = float(sums.get(effect, 0.0)) + float(entry.get("amount", 0.0))
	var result := {}
	for effect in sums:
		result[effect] = clampf(1.0 + float(sums[effect]), MIN_MULTIPLIER, MAX_MULTIPLIER)
	return result


## base * multipliers(marks)[effect]，缺少该键时返回 base 本身。
static func apply_to(base: float, effect: String, marks: Array) -> float:
	var table := multipliers(marks)
	if not table.has(effect):
		return base
	return base * float(table[effect])


static func _merge_entry(result: Array, index_by_id: Dictionary, entry: Variant) -> void:
	if not (entry is Dictionary):
		return
	var id: Variant = entry.get("id")
	if not (id is String) or id.is_empty():
		return
	if not index_by_id.has(id):
		index_by_id[id] = result.size()
		result.append(entry)
		return
	var existing_index: int = index_by_id[id]
	var current: Dictionary = result[existing_index]
	if _magnitude(entry) > _magnitude(current):
		result[existing_index] = entry


static func _magnitude(mark: Dictionary) -> float:
	return absf(float(mark.get("amount", 0.0)))
