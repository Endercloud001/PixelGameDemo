class_name ContractSelection
extends RefCounted

const RAPID := "mechanic.rapid_shot"
const CHARGE_DEPENDENT: Array[String] = [
	"mechanic.scatter_shot", "mechanic.heavy_shot", "mechanic.bloom_shot",
	"mechanic.blast_shot", "mechanic.hunter_mark", "mechanic.split_echo",
]


static func group_for(mark: Dictionary) -> String:
	var mechanic := str(mark.get("effect", "")).trim_prefix("mechanic.")
	return ContractDraft.MECHANICS.get(mechanic, {}).get("group", "")


static func claim_key(mark: Dictionary) -> Variant:
	return mark.get("claim_id", mark.get("source_contract_id", mark["effect"]))

## 同一槽位里的相同契约已生效时，保留原领取实例及其强化、净化状态。
static func is_held_exclusive_contract(contract: Dictionary, positive: Array) -> bool:
	return not str(contract.get("exclusive_group", "")).is_empty() \
		and ShopInventory.contract_is_value_unchanged(contract, positive)


static func replacements(contract: Dictionary, positive: Array) -> Array:
	var group: String = contract.get("exclusive_group", "")
	if group.is_empty() or is_held_exclusive_contract(contract, positive):
		return []
	return positive.filter(func(mark: Dictionary) -> bool: return group_for(mark) == group)


## 快速射击的负面印记在净化后不再禁用蓄力。
static func bow_conflicts(contract: Dictionary, positive: Array, negative: Array) -> Array[String]:
	var mark: Dictionary = contract.get("mark", {})
	var effect: String = mark.get("effect", "")
	var lost: Array[String] = []
	if effect == RAPID:
		for held: Dictionary in positive:
			if held.get("effect") in CHARGE_DEPENDENT:
				var title := _mechanic_name(held)
				if title not in lost:
					lost.append(title)
	elif effect in CHARGE_DEPENDENT:
		if negative.any(func(held: Dictionary) -> bool: return held.get("effect") == RAPID):
			lost.append(_mechanic_name(mark))
	return lost


static func _mechanic_name(mark: Dictionary) -> String:
	return str(mark.get("description", mark["id"])).get_slice("：", 0)


## 在局内状态及换武器草稿中共用，按领取实例移除旧来源，再加入新来源。
static func apply(contract: Dictionary, positive: Array, negative: Array, selected: Array, claim_id: int) -> bool:
	if is_held_exclusive_contract(contract, positive):
		return false
	var removed := replacements(contract, positive)
	var retired := {}
	for mark: Dictionary in removed:
		retired[claim_key(mark)] = true
		positive.erase(mark)
		remove_selected(selected, mark)
	for index in range(negative.size() - 1, -1, -1):
		var mark: Dictionary = negative[index]
		if retired.has(claim_key(mark)):
			negative.remove_at(index)
			remove_selected(selected, mark)
	append_mark(contract, "mark", positive, selected, claim_id)
	append_mark(contract, "negative_mark", negative, selected, claim_id)
	return true


static func append_mark(
	contract: Dictionary, key: String, marks: Array, selected: Array, claim_id: int,
	positive_only: bool = false,
) -> void:
	var mark: Variant = contract.get(key)
	if not mark is Dictionary:
		return
	var tracked: Dictionary = mark.duplicate(true)
	ContractDraft.normalize_mark(tracked)
	selected.append(tracked.duplicate(true))
	tracked["rarity"] = str(contract.get("rarity", ""))
	tracked["source_contract_id"] = str(contract.get("id", ""))
	tracked["claim_id"] = claim_id
	if key == "mark":
		tracked["negative_purified"] = positive_only and contract.get("negative_mark") is Dictionary
	marks.append(tracked)


static func remove_selected(selected: Array, removed: Dictionary) -> void:
	for index in selected.size():
		var mark: Variant = selected[index]
		if mark is Dictionary and mark.get("id") == removed.get("id") \
				and is_equal_approx(float(mark.get("amount", 0.0)), float(removed.get("amount", 0.0))):
			selected.remove_at(index)
			return
