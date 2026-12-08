class_name RunSaveCodec
extends RefCounted

const ROUTE_VERSION := 1
const MAP := "map"
const CONTRACT_DRAFT := "contract_draft"
const SHOP := "shop"
const REST := "rest"
const EVENT_CHOICE := "event_choice"
const EVENT_LETHAL_CONFIRM := "event_lethal_confirm"
const EVENT_RESULT := "event_result"
const WEAPON_RESELECT := "weapon_reselect"
const TERMINAL_RECEIPT := "terminal_receipt"
const TIMING_FIELDS := ["total_seconds", "battle_seconds", "non_battle_seconds"]
const LOCK_FIELDS := [
	"battle_in_progress", "reward_pending", "node_option_pending",
	"weapon_reselect_pending", "node_settled", "run_completed", "run_defeated",
	"battle_consumed", "option_consumed", "rest_heal_used", "rest_enhance_used",
]


static func store(save_root: String, slot: int) -> SaveStore:
	var schema := SaveSchema.new(SaveSchema.CURRENT_SCHEMA_VERSION, {}, _accept_payload.bind(slot))
	return SaveStore.new(save_root, SaveSchema.RUN_SLOT, slot, schema)


static func _accept_payload(payload: Dictionary, _version: int, slot: int) -> bool:
	return validation_error(payload, slot).is_empty()


static func encode(
	slot: int, run_id: String, phase: String, revision: int,
	state: RunState, offered: Array, timing: Dictionary, summary: String = "",
) -> Dictionary:
	var lethal_id := ""
	if phase == EVENT_LETHAL_CONFIRM:
		lethal_id = state.event_choices()[state.event_lethal_choice_index()]["id"]
	var payload := {
		"slot_index": slot,
		"run_id": run_id,
		"route_version": ROUTE_VERSION,
		"route": state.get_route().duplicate(true),
		"resume_phase": phase,
		"offered_contracts": offered.duplicate(true),
		"lethal_choice_id": lethal_id,
		"timing": timing.duplicate(),
		"run_state": state.snapshot(),
	}
	if phase == TERMINAL_RECEIPT:
		payload["outcome"] = "victory" if state.is_run_completed() else "defeat"
		payload["meta_currency_earned"] = state.meta_currency_preview()
		payload["summary_snapshot"] = {"text": summary}
	return {
		"archive_kind": SaveSchema.RUN_SLOT,
		"schema_version": SaveSchema.CURRENT_SCHEMA_VERSION,
		"revision": revision,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"payload": payload,
	}


## Returns the first incompatible field. No state is constructed until all checks pass.
static func validation_error(payload: Dictionary, slot: int) -> String:
	if not _integer(slot, 0, 2) or not _integer(payload.get("slot_index"), slot, slot):
		return "slot_index"
	if not DataValidator.is_non_empty_string(payload.get("run_id")):
		return "run_id"
	if not _integer(payload.get("route_version"), ROUTE_VERSION, ROUTE_VERSION):
		return "route_version"
	var state: Variant = payload.get("run_state")
	if not state is Dictionary:
		return "run_state"
	var invalid_state := _state_error(state)
	if not invalid_state.is_empty():
		return "run_state." + invalid_state
	var route: Variant = payload.get("route")
	if not _valid_route(route, int(state["seed_value"])):
		return "route"
	var floor_index := int(state["floor_index"])
	var node_index := int(state["node_index"])
	var is_opening := floor_index == -1 and node_index == -1
	if not is_opening and (floor_index < 0 or node_index < 0):
		return "run_state.position"
	var node_type: String = "" if is_opening else route[
		floor_index * RouteGenerator.NODES_PER_FLOOR + node_index
	]["type"]
	if state.get("current_node_type") != node_type:
		return "run_state.current_node_type"
	var phase: Variant = payload.get("resume_phase")
	if not phase is String or not _valid_phase(phase, state, node_type):
		return "resume_phase"
	if not _valid_timing(payload.get("timing")):
		return "timing"
	if not _valid_offered(payload.get("offered_contracts"), phase):
		return "offered_contracts"
	if not _valid_shop(state, phase):
		return "run_state.shop_state"
	var invalid_event := _event_error(state, payload.get("lethal_choice_id"), phase)
	if not invalid_event.is_empty():
		return invalid_event
	if phase == TERMINAL_RECEIPT and not _valid_terminal(payload, state):
		return "terminal_receipt"
	return ""


static func _state_error(state: Dictionary) -> String:
	var ranges := {
		"seed_value": [0, RouteView.MAX_SEED],
		"floor_index": [-1, RouteGenerator.FLOOR_COUNT - 1],
		"node_index": [-1, RouteGenerator.NODES_PER_FLOOR - 1],
		"health": [0, SaveSchema.MAX_ENVELOPE_INTEGER],
		"currency": [0, SaveSchema.MAX_ENVELOPE_INTEGER],
		"last_stand_charges": [0, EconomyRules.last_stand_per_floor()],
		"purify_count": [0, RouteGenerator.FLOOR_COUNT],
		"event_income_total": [0, RunState.EVENT_RUN_INCOME_CAP],
		"elite_wins": [0, RouteGenerator.FLOOR_COUNT],
		"floors_cleared": [0, RouteGenerator.FLOOR_COUNT],
		"reward_index": [0, 3 * RouteGenerator.FLOOR_COUNT],
		"pity_offset_permille": [ContractDraft.INITIAL_OFFSET_PERMILLE, ContractDraft.OFFSET_CAP_PERMILLE],
	}
	for field: String in ranges:
		if not _integer(state.get(field), ranges[field][0], ranges[field][1]):
			return field
	if not _integer(state.get("event_income_this_floor"), 0, mini(
		RunState.EVENT_FLOOR_INCOME_CAP, int(state["event_income_total"])
	)):
		return "event_income_this_floor"
	for field: String in LOCK_FIELDS:
		if not state.get(field) is bool:
			return field
	if not _unique_strings(state.get("owned_benedictions"), ShopItems.benediction_ids()):
		return "owned_benedictions"
	if not _unique_strings(state.get("seen_event_ids")):
		return "seen_event_ids"
	for field: String in ["selected_marks", "positive_marks", "negative_marks"]:
		var marks: Variant = state.get(field)
		if not marks is Array:
			return field
		for mark: Variant in marks:
			if not _valid_mark(mark):
				return field
	if state["health"] > RunState.max_health_for_marks(state["positive_marks"], state["negative_marks"]):
		return "health"
	var supplements: Variant = state.get("active_supplements")
	if not supplements is Array:
		return "active_supplements"
	for item: Variant in supplements:
		if not item is Dictionary or not DataValidator.is_non_empty_string(item.get("id")) \
				or item.get("effect") not in ShopItems.SUPPLEMENT_EFFECTS \
				or item.get("scope") not in ["next_battle", "current_floor"] \
				or not _number(item.get("amount")) or item["amount"] < 0:
			return "active_supplements"
	return ""


static func _valid_route(route: Variant, seed_value: int) -> bool:
	var expected := RouteGenerator.generate(seed_value)
	if not route is Array or route.size() != expected.size():
		return false
	for index in expected.size():
		var node: Variant = route[index]
		var reference := expected[index]
		if not node is Dictionary or node.size() != reference.size():
			return false
		for field in ["floor_index", "node_index"]:
			if not _integer(node.get(field), reference[field], reference[field]):
				return false
		if node.get("type") != reference["type"] or node.get("variant") != reference["variant"]:
			return false
	return true


## The returned state shares the persisted route once compatibility is verified.
static func decode(record: Dictionary, slot: int) -> Dictionary:
	var envelope := SaveSchema.new().validate_envelope(record, SaveSchema.RUN_SLOT)
	if envelope.is_empty():
		return {"error": ERR_INVALID_DATA, "field": "envelope"}
	if envelope["schema_version"] != SaveSchema.CURRENT_SCHEMA_VERSION:
		return {"error": ERR_UNAVAILABLE, "field": "schema_version"}
	var payload: Dictionary = envelope["payload"]
	var field := validation_error(payload, slot)
	if not field.is_empty():
		return {"error": ERR_INVALID_DATA, "field": field}
	if payload["resume_phase"] == TERMINAL_RECEIPT:
		return {"error": ERR_BUSY, "field": TERMINAL_RECEIPT}
	return {
		"error": OK,
		"revision": envelope["revision"],
		"payload": payload,
		"state": _restore_state(payload),
	}


static func _restore_state(payload: Dictionary) -> RunState:
	var route: Array[Dictionary] = []
	for entry: Dictionary in payload["route"]:
		var node := entry.duplicate()
		node["floor_index"] = int(node["floor_index"])
		node["node_index"] = int(node["node_index"])
		route.append(node)
	var snapshot: Dictionary = payload["run_state"]
	var shop: Dictionary = snapshot["shop_state"]
	if not shop.is_empty():
		shop["shop_refresh_count"] = int(shop["shop_refresh_count"])
		for slot: Variant in shop["slots"]:
			if slot != null:
				slot["base_price"] = int(slot["base_price"])
				slot["price"] = int(slot["price"])
	var event: Dictionary = snapshot["current_event_state"]
	for index in ["lethal_choice_index", "choice_index"]:
		if event.has(index):
			event[index] = int(event[index])
	if event.has("result"):
		for field in ["currency_spent", "currency_granted", "health_delta"]:
			event["result"][field] = int(event["result"][field])
	return RunState.from_snapshot(snapshot, route)


static func _valid_phase(phase: String, state: Dictionary, node_type: String) -> bool:
	var battle_node := node_type in RunState.COMBAT_NODE_TYPES
	var option_node := node_type in RunState.NON_COMBAT_NODE_TYPES
	var pending_option := phase in [SHOP, REST, EVENT_CHOICE, EVENT_LETHAL_CONFIRM]
	var settled := phase in [MAP, EVENT_RESULT] and not node_type.is_empty()
	if phase == TERMINAL_RECEIPT:
		settled = state["run_completed"] or node_type == RouteGenerator.TYPE_EVENT
	if state["battle_in_progress"] or state["battle_consumed"] != battle_node \
			or state["option_consumed"] != option_node or state["node_settled"] != settled \
			or state["node_option_pending"] != pending_option \
			or state["reward_pending"] != (phase == CONTRACT_DRAFT) \
			or state["weapon_reselect_pending"] != (phase == WEAPON_RESELECT):
		return false
	if node_type != RouteGenerator.TYPE_REST and (state["rest_heal_used"] or state["rest_enhance_used"]):
		return false
	if phase == REST and (state["rest_heal_used"] or state["rest_enhance_used"]) \
			and RunState.BENEDICTION_REST_ANY not in state["owned_benedictions"]:
		return false
	if phase != TERMINAL_RECEIPT and (state["run_completed"] or state["run_defeated"] or state["health"] == 0):
		return false
	var final_boss: bool = node_type == RouteGenerator.TYPE_BOSS \
		and state["floor_index"] == RouteGenerator.FLOOR_COUNT - 1
	var cleared := maxi(0, int(state["floor_index"]))
	if node_type == RouteGenerator.TYPE_BOSS and not state["run_defeated"]:
		cleared += 1
	if state["floors_cleared"] != cleared:
		return false
	match phase:
		MAP:
			return not final_boss
		CONTRACT_DRAFT:
			return node_type in [RouteGenerator.TYPE_COMBAT, RouteGenerator.TYPE_ELITE]
		SHOP, REST:
			return node_type == phase
		EVENT_CHOICE, EVENT_LETHAL_CONFIRM, EVENT_RESULT:
			return node_type == RouteGenerator.TYPE_EVENT
		WEAPON_RESELECT:
			return node_type == RouteGenerator.TYPE_BOSS and not final_boss
		TERMINAL_RECEIPT:
			if state["run_completed"]:
				return final_boss and not state["run_defeated"] and state["health"] > 0
			return state["run_defeated"] and state["health"] == 0 and (battle_node or option_node and settled)
	return false


static func _valid_timing(timing: Variant) -> bool:
	if not timing is Dictionary:
		return false
	for field: String in TIMING_FIELDS:
		if not _number(timing.get(field)) or timing[field] < 0:
			return false
	return is_equal_approx(timing["total_seconds"], timing["battle_seconds"] + timing["non_battle_seconds"])


static func _valid_offered(offered: Variant, phase: String) -> bool:
	if not offered is Array:
		return false
	if phase != CONTRACT_DRAFT:
		return offered.is_empty()
	var ids := {}
	if offered.size() != ContractDraft.DRAW_SIZE:
		return false
	for contract: Variant in offered:
		if not _valid_contract(contract) or ids.has(contract["id"]):
			return false
		ids[contract["id"]] = true
	return true


static func _valid_contract(contract: Variant) -> bool:
	return contract is Dictionary and DataValidator.is_non_empty_string(contract.get("id")) \
		and contract.get("rarity") in ContractDraft.RARITIES and contract.has("negative_mark") \
		and _valid_mark(contract.get("mark")) \
		and (contract["negative_mark"] == null or _valid_mark(contract["negative_mark"]) \
			and contract["mark"]["kind"] == contract["negative_mark"]["kind"])


static func _valid_mark(mark: Variant) -> bool:
	return mark is Dictionary and mark.get("kind") in ContractDraft.KINDS \
		and _number(mark.get("amount")) \
		and DataValidator.validate_mark(mark, "mark", ContractDraft.EFFECTS).is_empty()


static func _valid_shop(state: Dictionary, phase: String) -> bool:
	var shop: Variant = state.get("shop_state")
	if not shop is Dictionary:
		return false
	if phase != SHOP:
		return shop.is_empty()
	if shop.get("node_key") != "%d:%d" % [state["floor_index"], state["node_index"]] \
			or not shop.get("shop_purified_here") is bool \
			or not _integer(shop.get("shop_refresh_count"), 0, ShopRules.refresh_max_per_shop()):
		return false
	var slots: Variant = shop.get("slots")
	if not slots is Array or slots.size() != ShopInventory.SLOT_COUNT:
		return false
	var ids := {}
	for index in slots.size():
		var entry: Variant = slots[index]
		if index == ShopInventory.BENEDICTION_SLOT and entry == null:
			continue
		if not entry is Dictionary or not _valid_shop_slot(entry, index) or ids.has(entry["item_id"]):
			return false
		ids[entry["item_id"]] = true
	return true


static func _valid_shop_slot(entry: Dictionary, index: int) -> bool:
	if not DataValidator.is_non_empty_string(entry.get("item_id")) or not entry.get("sold") is bool \
			or not _integer(entry.get("base_price"), 1, SaveSchema.MAX_ENVELOPE_INTEGER) \
			or not _integer(entry.get("price"), 1, int(entry["base_price"])):
		return false
	if index < ShopInventory.CONTRACT_SLOTS:
		var contract: Variant = entry.get("contract")
		return entry.get("category") == ShopInventory.CATEGORY_CONTRACT \
			and _valid_contract(contract) and contract["id"] == entry["item_id"]
	var is_supplement := index < ShopInventory.BENEDICTION_SLOT
	var category := ShopInventory.CATEGORY_SUPPLEMENT if is_supplement else ShopInventory.CATEGORY_BENEDICTION
	var item: Variant = entry.get("item")
	if entry.get("category") != category or not item is Dictionary or item.get("id") != entry["item_id"]:
		return false
	if not is_supplement and ShopItems.find_benediction(item["id"]).is_empty():
		return false
	return ShopItems.validate_slot_item(item, is_supplement)


static func _event_error(state: Dictionary, lethal_id: Variant, phase: String) -> String:
	var event_state: Variant = state.get("current_event_state")
	if not event_state is Dictionary:
		return "run_state.current_event_state"
	if phase != EVENT_LETHAL_CONFIRM and lethal_id != "":
		return "lethal_choice_id"
	if state["current_node_type"] != RouteGenerator.TYPE_EVENT:
		return "" if event_state.is_empty() else "run_state.current_event_state"
	var event_id: Variant = event_state.get("event_id")
	if not DataValidator.is_non_empty_string(event_id) or event_id not in state["seen_event_ids"]:
		return "event_id"
	var event := EventCatalog.find(event_id)
	var floor_number: int = int(state["floor_index"]) + 1
	if event.is_empty() or floor_number < event["floor_min"] or floor_number > event["floor_max"]:
		return "event_id"
	var choices: Array = event["choices"]
	if phase == EVENT_LETHAL_CONFIRM:
		var index: Variant = event_state.get("lethal_choice_index")
		if not _integer(index, 0, choices.size() - 1) or lethal_id != choices[int(index)]["id"]:
			return "lethal_choice_id"
		var cost: Dictionary = choices[int(index)]["cost"]
		var max_health := RunState.max_health_for_marks(state["positive_marks"], state["negative_marks"])
		if state["health"] > RunState.event_hp_cost(cost, max_health):
			return "lethal_choice_id"
	elif event_state.has("lethal_choice_index"):
		return "lethal_choice_id"
	if phase in [MAP, EVENT_RESULT, TERMINAL_RECEIPT]:
		var index: Variant = event_state.get("choice_index")
		if not _integer(index, 0, choices.size() - 1):
			return "run_state.current_event_state.choice_index"
		if phase != TERMINAL_RECEIPT and not _valid_event_receipt(event_state.get("result")):
			return "run_state.current_event_state.result"
	elif event_state.has("choice_index") or event_state.has("result"):
		return "run_state.current_event_state.result"
	return ""


static func _valid_event_receipt(receipt: Variant) -> bool:
	return receipt is Dictionary and receipt.get("income_capped") is bool \
		and receipt.get("result") is Dictionary and receipt.get("cost") is Dictionary \
		and _integer(receipt.get("currency_granted"), 0, RunState.EVENT_FLOOR_INCOME_CAP) \
		and _integer(receipt.get("currency_spent"), 0, SaveSchema.MAX_ENVELOPE_INTEGER) \
		and _integer(receipt.get("health_delta"), -SaveSchema.MAX_ENVELOPE_INTEGER, SaveSchema.MAX_ENVELOPE_INTEGER)


static func _valid_terminal(payload: Dictionary, state: Dictionary) -> bool:
	var outcome := "victory" if state["run_completed"] else "defeat"
	var summary: Variant = payload.get("summary_snapshot")
	var earned: int = mini(RunState.META_CURRENCY_CAP, int(state["elite_wins"]) \
		+ 2 * int(state["floors_cleared"]) + (3 if state["run_completed"] else 0))
	return payload.get("outcome") == outcome and _integer(payload.get("meta_currency_earned"), earned, earned) \
		and summary is Dictionary and DataValidator.is_non_empty_string(summary.get("text"))


static func _unique_strings(values: Variant, allowed: Array = []) -> bool:
	if not values is Array:
		return false
	var seen := {}
	for value: Variant in values:
		if not DataValidator.is_non_empty_string(value) or seen.has(value) \
				or (not allowed.is_empty() and value not in allowed):
			return false
		seen[value] = true
	return true


static func _number(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value))


static func _integer(value: Variant, lower: int, upper: int) -> bool:
	return _number(value) and value >= lower and value <= upper and floorf(value) == value
