class_name RunState
extends RefCounted

## 一局肉鸽流程的纯逻辑状态。
##
## 不加载场景、不读写文件：地图界面只通过 advance_to 推进游标，战斗房间只
## 上报 begin_battle / report_battle_result，契约界面只提交奖励 ID 与已选印记。
## 任何被接受的状态变化恰好发出一次 changed；被拒绝的调用不改字段也不发信号。

signal changed

const ContractSelectionScript := preload("res://scripts/build/contract_selection.gd")
const WeaponCarryoverScript := preload("res://scripts/build/weapon_carryover.gd")

## 新开一局的满血，对应玩家默认最大生命。
const INITIAL_HEALTH := 30
## 新开一局的初始局内货币。
const INITIAL_CURRENCY := 99
## 普通战斗胜利后一次性发放的局内货币。
const COMBAT_CURRENCY_REWARD := 12
## 精英战斗胜利后一次性发放的局内货币。
const ELITE_CURRENCY_REWARD := 28
## Boss 战斗胜利后一次性发放的局内货币。
const BOSS_CURRENCY_REWARD := 20
## 阶段 1 商店占位价格；阶段 2 起仅保留常量兼容旧调用，真实价格读取 ShopInventory。
const SHOP_PLACEHOLDER_PRICE := 25
## 休息处恢复最大生命的比例（向上取整）。
const REST_HEAL_RATIO := 0.3
## 怜悯偏移以万分比存储，初始为 -500（见任务 2B 的抽取出率表）。
const INITIAL_PITY_OFFSET_PERMILLE := -500
## 局外货币 M 单局预览上限（见科技树 v1 公式）。
const META_CURRENCY_CAP := 12

const EVENT_FLOOR_INCOME_CAP := 70
const EVENT_RUN_INCOME_CAP := 150
enum EventChoiceStatus { REJECTED, CONFIRM_LETHAL, SETTLED }

## 阶段 2 赐福 ID：纯正面机制效果，单局唯一，供商店/休息处等下游系统消费。
const BENEDICTION_DESPERATE_POWER := "benediction_desperate_power"
const BENEDICTION_REST_ANY := "benediction_rest_any"
const BENEDICTION_SHOP_DISCOUNT := "benediction_shop_discount"
const BENEDICTION_BATTLE_BOUNTY := "benediction_battle_bounty"
const BENEDICTION_OPENING_SURGE := "benediction_opening_surge"

const COMBAT_NODE_TYPES: Array[String] = [
	RouteGenerator.TYPE_COMBAT,
	RouteGenerator.TYPE_ELITE,
	RouteGenerator.TYPE_BOSS,
]
const NON_COMBAT_NODE_TYPES: Array[String] = [
	RouteGenerator.TYPE_SHOP,
	RouteGenerator.TYPE_REST,
	RouteGenerator.TYPE_EVENT,
]
const ALL_NODE_TYPES: Array[String] = [
	RouteGenerator.TYPE_COMBAT,
	RouteGenerator.TYPE_ELITE,
	RouteGenerator.TYPE_SHOP,
	RouteGenerator.TYPE_REST,
	RouteGenerator.TYPE_EVENT,
	RouteGenerator.TYPE_BOSS,
]

var seed_value: int = 0
## 尚未开始一局时为 -1。
var floor_index: int = -1
## 尚未开始一局时为 -1。
var node_index: int = -1
var health: int = INITIAL_HEALTH
## 当前持有的局内货币。
var currency: int = INITIAL_CURRENCY
## 本层剩余的锁血保护次数；开局与进入新层时重置为经济规则的每层初值。
var last_stand_charges: int = 0
## 本局已持有的赐福 ID，按获得顺序追加，单局唯一。
var owned_benedictions: Array[String] = []
## 整局累计使用净化的次数；价格 = min(25 + 25 × 次数, 100)。
var purify_count: int = 0
## 当前商店货架状态；进店首次生成后持久化，离开后清空。
var shop_state: Dictionary = {}
var seen_event_ids: Array[String] = []
var event_income_this_floor: int = 0
var event_income_total: int = 0
var current_event_state: Dictionary = {}
## 已购买、尚未到期的补给物临时效果：
## {id, effect, amount, scope: "next_battle" | "current_floor"}。
var active_supplements: Array = []
## 已领取的印记字典数组，按领取顺序追加（兼容旧接口；正负印记另见下两列）。
var selected_marks: Array = []
## 正面持有项以 claim_id 关联原领取，source_contract_id 随数值档位更新。
## 机制强化单独用 enhanced 标记，净化状态在负面条目移除后由正面持有项记录。
var positive_marks: Array = []
## 负面持有项保留领取时的目录 ID 和 claim_id。
var negative_marks: Array = []
## 下一个奖励序号，从 0 开始。
var reward_index: int = 0
var character_id := "hermo"
var skin_id := "default"
var collected_coins := 0
var chosen_contract_ids: Array[String] = []
var _opening := RunContent.opening()
var run_start_snapshot: Dictionary:
	get:
		return _opening.duplicate(true)
var initial_weapon_id: String = ContractDraft.DEFAULT_WEAPON
var weapon_id: String = ContractDraft.DEFAULT_WEAPON
## 当前怜悯偏移，单位万分比。
var pity_offset_permille: int = INITIAL_PITY_OFFSET_PERMILLE
## 本局累计击败的精英节点数。
var elite_wins: int = 0
## 本局已通过的层数（击败对应层 Boss 计 1）。
var floors_cleared: int = 0

static var _carryover: WeaponCarryoverScript
static var _enhance_catalog: Array = []

var _next_claim_id: int = 1
var _route: Array[Dictionary] = []
var _current_node_type: String = ""
var _battle_in_progress: bool = false
var _reward_pending: bool = false
var _battle_consumed: bool = false
var _node_option_pending: bool = false
var _option_consumed: bool = false
var _rest_heal_used: bool = false
var _rest_enhance_used: bool = false
var _rest_draft_used := false
var _rest_contracts: Array = []
var _weapon_reselect_pending: bool = false
var _node_settled: bool = false
var _run_completed: bool = false
var _run_defeated: bool = false


func _init(
	run_seed: int = 0, saved_route: Array[Dictionary] = [],
	starting_weapon: String = ContractDraft.DEFAULT_WEAPON, gameplay_nodes: Array = [],
) -> void:
	reset(run_seed, saved_route, starting_weapon, gameplay_nodes)


## 回到一局开始前的初始状态，并记住新的种子。
func reset(run_seed: int, saved_route: Array[Dictionary] = [], starting_weapon: String = ContractDraft.DEFAULT_WEAPON, gameplay_nodes: Array = []) -> void:
	seed_value = run_seed
	character_id = "hermo"
	skin_id = "default"
	collected_coins = 0
	chosen_contract_ids.clear()
	_opening = RunContent.opening(gameplay_nodes)
	weapon_id = ContractDraft.DEFAULT_WEAPON if starting_weapon == "sword" else starting_weapon
	initial_weapon_id = weapon_id
	_route = RouteGenerator.generate(run_seed) if saved_route.is_empty() else saved_route
	floor_index = -1
	node_index = -1
	health = EconomyRules.initial_health()
	currency = EconomyRules.start_currency()
	last_stand_charges = EconomyRules.last_stand_per_floor()
	owned_benedictions.clear()
	purify_count = 0
	shop_state = {}
	seen_event_ids.clear()
	event_income_this_floor = 0
	event_income_total = 0
	current_event_state = {}
	active_supplements = []
	selected_marks = []
	positive_marks = []
	negative_marks = []
	_next_claim_id = 1
	reward_index = 0
	pity_offset_permille = INITIAL_PITY_OFFSET_PERMILLE
	elite_wins = 0
	floors_cleared = 0
	_current_node_type = ""
	_battle_in_progress = false
	_reward_pending = false
	_battle_consumed = false
	_node_option_pending = false
	_option_consumed = false
	_rest_heal_used = false
	_rest_enhance_used = false
	_rest_draft_used = false
	_rest_contracts = []
	_weapon_reselect_pending = false
	_node_settled = false
	_run_completed = false
	_run_defeated = false
	changed.emit()


## 当前游标；未开始时两项均为 -1。
func get_route() -> Array[Dictionary]:
	return _route


func current_node_type() -> String:
	return _current_node_type


func current_position() -> Dictionary:
	return {"floor_index": floor_index, "node_index": node_index}


## 正负印记合并后的全量印记，保持与 RunBuild 计算接口兼容。
func all_marks() -> Array:
	var merged: Array = []
	merged.append_array(positive_marks)
	merged.append_array(negative_marks)
	return merged


## 本局是否已持有指定赐福。
func has_benediction(benediction_id: String) -> bool:
	return owned_benedictions.has(benediction_id)


## 是否已持有赐福池中的全部赐福；空池按未集齐处理，避免 UI 误报。
func all_benedictions_owned() -> bool:
	var ids := ShopItems.benediction_ids()
	if ids.is_empty():
		return false
	for benediction_id in ids:
		if not owned_benedictions.has(benediction_id):
			return false
	return true


## 授予一个赐福：开局前、空 ID、重复授予或本局已结束时拒绝；
## 接受时恰好发出一次 changed。
func grant_benediction(benediction_id: String) -> bool:
	if benediction_id.is_empty() or floor_index < 0 or _run_completed or _run_defeated:
		return false
	if owned_benedictions.has(benediction_id):
		return false
	owned_benedictions.append(benediction_id)
	changed.emit()
	return true


## 基础生命经 `player.max_health` 印记倍率缩放后的有效最大生命。
##
## 先按 RunBuild 的覆盖规则合并同 id 印记，再取倍率，保证与 Player 读入结果一致。
func effective_max_health() -> int:
	return max_health_for_marks(positive_marks, negative_marks)


static func max_health_for_marks(positive: Array, negative: Array) -> int:
	var merged := RunBuild.merge([], positive + negative)
	var multiplier := float(RunBuild.multipliers(merged).get("player.max_health", 1.0))
	return maxi(1, roundi(float(EconomyRules.initial_health()) * multiplier))


## 把游标推进到下一位置，并使用权威种子路线的节点类型作为阶段动作边界。
##
## 仅在未开局或当前节点已完全结算时，允许严格按路线顺序推进到下一节点：
## 未开局只能进入 (0, 0)；同层只能 node_index + 1；跨层只能在当前层第 8 节点后进入下一层第 1 节点。
## 若传入 node_type 且与权威路线类型不一致，则拒绝并返回 false。
func advance_to(next_floor: int, next_node: int, node_type: String = "") -> bool:
	if _battle_in_progress or _reward_pending or _node_option_pending or _weapon_reselect_pending:
		return false
	if _run_completed or _run_defeated:
		return false
	if floor_index >= 0 and not _node_settled:
		return false
	var entry := RouteGenerator.node_at(_route, next_floor, next_node)
	if entry.is_empty():
		return false
	var actual_type: String = entry.get("type", "")
	if not ALL_NODE_TYPES.has(actual_type):
		return false
	if not node_type.is_empty() and node_type != actual_type:
		return false
	if floor_index < 0:
		if next_floor != 0 or next_node != 0:
			return false
	elif node_index < RouteGenerator.NODES_PER_FLOOR - 1:
		if next_floor != floor_index or next_node != node_index + 1:
			return false
	else:
		if next_floor != floor_index + 1 or next_node != 0:
			return false
	var drawn_event: Dictionary = {}
	if actual_type == RouteGenerator.TYPE_EVENT:
		drawn_event = _draw_event(next_floor, next_node)
		if drawn_event.is_empty():
			return false
	var previous_floor := floor_index
	floor_index = next_floor
	node_index = next_node
	if next_floor > previous_floor:
		event_income_this_floor = 0
		last_stand_charges = EconomyRules.last_stand_per_floor()
		_clear_supplements_with_scope("current_floor")
	_current_node_type = actual_type
	_battle_consumed = false
	_option_consumed = false
	_rest_heal_used = false
	_rest_enhance_used = false
	_rest_draft_used = false
	_rest_contracts = []
	_node_settled = false
	current_event_state = {}
	if not drawn_event.is_empty():
		var event_id: String = drawn_event["id"]
		seen_event_ids.append(event_id)
		current_event_state["event_id"] = event_id
	if actual_type != RouteGenerator.TYPE_SHOP:
		shop_state = {}
	changed.emit()
	return true


## 按战斗节点类型返回胜利后发放的局内货币；数值由 EconomyRules.node_income 提供。
static func currency_reward_for_node_type(node_type: String) -> int:
	match node_type:
		RouteGenerator.TYPE_ELITE:
			return EconomyRules.node_income("elite")
		RouteGenerator.TYPE_BOSS:
			return EconomyRules.node_income("boss")
		_:
			return EconomyRules.node_income("combat")


## 标记当前战斗节点的战斗开始。每个战斗节点仅接受一次，直到推进到下一节点或重置一局。
func begin_battle() -> void:
	if floor_index < 0 or not COMBAT_NODE_TYPES.has(_current_node_type):
		return
	if _battle_in_progress or _reward_pending or _battle_consumed or _node_option_pending or _weapon_reselect_pending:
		return
	if _run_completed or _run_defeated:
		return
	_battle_in_progress = true
	_battle_consumed = true
	changed.emit()


## 当前是否处于战斗进行中。
func is_battle_in_progress() -> bool:
	return _battle_in_progress


## 上报当前战斗结果，并在发出 changed 前原子写入生命（当 new_health >= 0）与
## 剩余锁血次数（当 remaining_last_stand_charges >= 0）。
##
## 仅在战斗进行中才接受上报：
## - 普通/精英胜利：发放对应货币（精英额外累加 elite_wins）并打开待领契约；
## - Boss 胜利：发放货币并累加 floors_cleared，第 1/2 层打开重选武器，第 3 层标记通关；
## - 失败：不发放奖励，清空待领状态并标记败北。
func report_battle_result(
	won: bool, new_health: int = -1, remaining_last_stand_charges: int = -1
) -> bool:
	if not _battle_in_progress:
		return false
	_battle_in_progress = false
	if new_health >= 0:
		health = clampi(new_health, 0, effective_max_health())
	if remaining_last_stand_charges >= 0:
		last_stand_charges = clampi(
			remaining_last_stand_charges, 0, EconomyRules.last_stand_per_floor()
		)
	# 下场战斗补给物在战斗结算时到期；本层补给物等到跨层才清理。
	_clear_supplements_with_scope("next_battle")
	if won:
		var income := currency_reward_for_node_type(_current_node_type) + _benediction_battle_bounty()
		currency += income
		collected_coins += income
		if _current_node_type == RouteGenerator.TYPE_ELITE:
			elite_wins += 1
			_reward_pending = true
		elif _current_node_type == RouteGenerator.TYPE_BOSS:
			floors_cleared += 1
			_reward_pending = false
			if floor_index < RouteGenerator.FLOOR_COUNT - 1:
				_weapon_reselect_pending = true
			else:
				_weapon_reselect_pending = false
				_node_settled = true
				_run_completed = true
		else:
			_reward_pending = true
	else:
		_reward_pending = false
		_weapon_reselect_pending = false
		_node_settled = false
		_run_defeated = true
	changed.emit()
	return true


## 当前是否处于第 1/2 层 Boss 后的重选主武器阶段。
func is_weapon_reselect_pending() -> bool:
	return _weapon_reselect_pending


## 预览不会更改构筑、货币或层进度。读档后由同一份快照重算。
func preview_weapon_reselect(target: String) -> Dictionary:
	if not _can_reselect() or not ContractDraft.is_weapon(target) or target == weapon_id:
		return {}
	if _carryover == null:
		if _enhance_catalog.is_empty():
			_enhance_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
		var catalog := _enhance_catalog
		var mappings := ContractDraft.load_counterparts(catalog)
		var rules := WeaponCarryoverScript.load_rules()
		if catalog.is_empty() or mappings.is_empty() or rules.is_empty():
			return {}
		_carryover = WeaponCarryoverScript.new(catalog, mappings, rules)
	return _carryover.preview(snapshot(), target)


## 保留 Boss 游标作为已结算检查点，开放下一层首节点。
func commit_weapon_reselect(target := "", candidate_ids: Array = [], confirmed_ids: Array = []) -> bool:
	if not _can_reselect():
		return false
	if target.is_empty() or target == weapon_id:
		if not candidate_ids.is_empty():
			return false
	else:
		var draft := WeaponCarryoverScript.select(preview_weapon_reselect(target), candidate_ids, confirmed_ids)
		if draft.is_empty():
			return false
		for mark: Dictionary in draft.selected_marks:
			if mark.effect.begins_with("mechanic.") and not ContractDraft.can_hold_mechanic(
					mark, _opening, floors_cleared):
				return false
		var old_max := effective_max_health()
		chosen_contract_ids.append_array(candidate_ids)
		weapon_id = target
		positive_marks = draft["positive_marks"]
		negative_marks = draft["negative_marks"]
		selected_marks = draft["selected_marks"]
		_next_claim_id = draft["next_claim_id"]
		_apply_max_health_delta(old_max)
	_weapon_reselect_pending = false
	_node_settled = true
	changed.emit()
	return true


func _can_reselect() -> bool:
	return _weapon_reselect_pending and not _battle_in_progress and not _reward_pending \
		and not _node_option_pending and not _run_completed and not _run_defeated \
		and floor_index >= 0 and floor_index < RouteGenerator.FLOOR_COUNT - 1 \
		and node_index == RouteGenerator.NODES_PER_FLOOR - 1 \
		and _current_node_type == RouteGenerator.TYPE_BOSS


## 第 3 层 Boss 击败后是否已通关。
func is_run_completed() -> bool:
	return _run_completed


## 是否已在本局战斗中败北。
func is_run_defeated() -> bool:
	return _run_defeated


## 按公式 `精英胜场 + 2 × 通过层数 + 3 × 通关`（上限 12）只读计算本局局外货币 M 预览值，不写存档。
func meta_currency_preview() -> int:
	var clear_bonus := 3 if _run_completed else 0
	return mini(META_CURRENCY_CAP, elite_wins + 2 * floors_cleared + clear_bonus)


## 当前所在节点是否已完成全部结算，可推进到下一节点。
func is_node_settled() -> bool:
	return _node_settled


## 当前可领取的奖励 ID；没有待领奖励时为空串。
func pending_reward_id() -> String:
	if not _reward_pending:
		return ""
	return "reward_%d" % reward_index


## 奖励 ID 必须正好是当前待领 ID，且战斗已上报、尚未领取。
func can_claim_reward(reward_id: String) -> bool:
	if not _reward_pending or _battle_in_progress:
		return false
	return reward_id == pending_reward_id()


## 领取奖励：追加印记（旧接口按 polarity 字段归类，默认正面）、奖励序号 +1、清空待领状态。
##
## 重复点击、错误 ID 或战斗尚未上报时返回 false，且不改动任何字段。
func claim_reward(reward_id: String, marks: Array) -> bool:
	if not can_claim_reward(reward_id):
		return false
	var old_max := effective_max_health()
	for entry: Variant in marks:
		if not entry is Dictionary:
			continue
		if entry.get("kind") == "sword":
			entry = entry.duplicate(true)
			ContractDraft.normalize_mark(entry)
		selected_marks.append(entry)
		_track_legacy_mark(entry)
	_apply_max_health_delta(old_max)
	_finish_reward()
	return true


## 领取一份契约奖励：显式记录正面印记与（可选的）负面印记及来源契约 id。
##
## `selected_marks` 仍保存未加来源字段的原始印记，保持旧快照与合并计算的兼容。
func claim_contract_reward(reward_id: String, contract: Dictionary, conflict_confirmed := false) -> bool:
	if not can_claim_reward(reward_id):
		return false
	var positive: Variant = contract.get("mark")
	if not positive is Dictionary or not ContractDraft.in_pool(contract, weapon_id, _opening):
		return false
	if not conflict_confirmed and not contract_conflicts(contract).is_empty():
		return false
	var old_max := effective_max_health()
	_apply_contract_marks(contract)
	_apply_max_health_delta(old_max)
	_finish_reward()
	return true


func _finish_reward() -> void:
	reward_index += 1
	_reward_pending = false
	_battle_in_progress = false
	_node_settled = true
	changed.emit()


## 最大生命变化时当前生命同步调整：仅提升时等量增加；降低时只收紧上限。
func _apply_max_health_delta(old_max: int) -> void:
	var new_max := effective_max_health()
	if new_max > old_max and health > 0:
		health = mini(new_max, health + new_max - old_max)
	elif new_max < old_max:
		health = mini(health, new_max)


## 旧接口按 polarity 字段归类；默认视为正面印记。
func _track_legacy_mark(entry: Dictionary) -> void:
	if str(entry.get("polarity", "positive")) == "negative":
		negative_marks.append(entry)
	else:
		positive_marks.append(entry)


## 写入任务 2B 算出的新怜悯偏移（单位万分比）。值未变化时不发信号。
func apply_pity_update(new_offset_permille: int) -> void:
	if pity_offset_permille == new_offset_permille:
		return
	pity_offset_permille = new_offset_permille
	changed.emit()


## 标记当前非战斗节点进入选项阶段。每个非战斗节点仅接受一次，直到推进到下一节点或重置一局。
func begin_node_option() -> bool:
	if floor_index < 0 or not NON_COMBAT_NODE_TYPES.has(_current_node_type):
		return false
	if _battle_in_progress or _reward_pending or _node_option_pending or _option_consumed or _weapon_reselect_pending:
		return false
	if _run_completed or _run_defeated:
		return false
	if _current_node_type == RouteGenerator.TYPE_EVENT and current_event().is_empty():
		return false
	if _current_node_type == RouteGenerator.TYPE_SHOP and not _ensure_shop_state():
		return false
	_node_option_pending = true
	_option_consumed = true
	changed.emit()
	return true


## 当前是否处于非战斗节点选项阶段。
func is_node_option_pending() -> bool:
	return _node_option_pending


## 当前事件在进入节点时固定，界面只读取已有抽样。
func current_event() -> Dictionary:
	return EventCatalog.find(str(current_event_state.get("event_id", "")))


func event_choices() -> Array:
	return current_event().get("choices", [])


func has_event_result() -> bool:
	return current_event_state.has("result")


func event_receipt() -> Dictionary:
	var receipt: Dictionary = current_event_state.get("result", {})
	return receipt.duplicate(true)


func event_result_has_effects() -> bool:
	var receipt: Dictionary = current_event_state.get("result", {})
	var effects: Dictionary = receipt.get("result", {})
	return not effects.is_empty()


func event_free_choice_index() -> int:
	var choices := event_choices()
	for index in choices.size():
		if choices[index]["is_free"]:
			return index
	return -1


func event_lethal_choice_index() -> int:
	return int(current_event_state.get("lethal_choice_index", -1))


func event_choice_hp_cost(choice: Dictionary) -> int:
	return event_hp_cost(choice["cost"], effective_max_health())


static func event_hp_cost(cost: Dictionary, max_health: int) -> int:
	return int(cost.get("hp", 0)) + ceili(max_health * float(cost.get("hp_ratio", 0.0)))


func event_choice_is_lethal(choice: Dictionary) -> bool:
	var hp_cost := event_choice_hp_cost(choice)
	return hp_cost > 0 and health <= hp_cost


## 事件 choice 级小游戏配置；普通 choice 返回空对象。
func event_choice_minigame(choice: Dictionary) -> Dictionary:
	return EventCatalog.minigame_config(choice)


## 顶档现金在选择前展示的实际到账数：标称受本层 70 G / 本局 150 G 双限截断，最低为 0。
func event_cash_preview(nominal: int) -> int:
	return mini(
		maxi(0, nominal),
		maxi(0, mini(
			EVENT_FLOOR_INCOME_CAP - event_income_this_floor,
			EVENT_RUN_INCOME_CAP - event_income_total,
		)),
	)


## 生命不足走致死确认，只有其他资源缺口会禁用选项。
func event_choice_block_reason(choice: Dictionary) -> String:
	var cost: Dictionary = choice["cost"]
	if currency < int(cost.get("currency", 0)):
		return "货币不足"
	if cost.has("remove_positive") and _event_mark_index(positive_marks, cost["remove_positive"]) < 0:
		return "缺少对应正面印记"
	if cost.has("add_negative"):
		var contract := EventCatalog.contract(cost["add_negative"], weapon_id)
		if contract.is_empty():
			return "缺少对应武器契约"
		var mark: Dictionary = contract["negative_mark"]
		if _event_mark_index(negative_marks, mark["id"]) >= 0:
			return "已有对应负面印记"
	var minigame := event_choice_minigame(choice)
	if not minigame.is_empty():
		if not MinigameRegistry.has(str(minigame.get("id", ""))):
			return "小游戏不可用"
		return ""
	# 先检查全部分支的资源门槛，按钮状态不会泄露这次的概率结果。
	for outcome: Dictionary in choice["outcomes"]:
		var result: Dictionary = outcome["result"]
		if (
			result.has("remove_negative")
			and _event_mark_index(negative_marks, result["remove_negative"]) < 0
		):
			return "缺少对应负面印记"
		if result.has("add_positive") and EventCatalog.contract(result["add_positive"], weapon_id).is_empty():
			return "缺少对应武器契约"
		if result.has("upgrade_positive"):
			var contract := EventCatalog.contract(result["upgrade_positive"], weapon_id)
			if contract.is_empty():
				return "缺少对应武器契约"
			var mark: Dictionary = contract["mark"]
			var index := _event_mark_index(positive_marks, mark["id"])
			if (
				index < 0 or cost.get("remove_positive") == mark["id"]
				or absf(positive_marks[index]["amount"]) >= absf(mark["amount"])
			):
				return "缺少可强化的正面印记"
	return ""


func submit_event_choice(index: int) -> EventChoiceStatus:
	if not _event_action_allowed() or event_lethal_choice_index() >= 0:
		return EventChoiceStatus.REJECTED
	var choices := event_choices()
	if index < 0 or index >= choices.size():
		return EventChoiceStatus.REJECTED
	var choice: Dictionary = choices[index]
	if not event_choice_minigame(choice).is_empty():
		# 小游戏 choice 只能经会话最终确认提交，不能走普通按权重抽样的结算入口。
		return EventChoiceStatus.REJECTED
	if not event_choice_block_reason(choice).is_empty():
		return EventChoiceStatus.REJECTED
	if event_choice_is_lethal(choice):
		current_event_state["lethal_choice_index"] = index
		changed.emit()
		return EventChoiceStatus.CONFIRM_LETHAL
	_settle_event_choice(index, choice)
	return EventChoiceStatus.SETTLED


func cancel_event_lethal() -> bool:
	if not _event_action_allowed() or event_lethal_choice_index() < 0:
		return false
	current_event_state.erase("lethal_choice_index")
	changed.emit()
	return true


func confirm_event_lethal() -> bool:
	if not _event_action_allowed():
		return false
	var index := event_lethal_choice_index()
	var choices := event_choices()
	if index < 0 or index >= choices.size():
		return false
	var choice: Dictionary = choices[index]
	if not event_choice_is_lethal(choice) or not event_choice_block_reason(choice).is_empty():
		return false
	current_event_state.erase("lethal_choice_index")
	current_event_state["choice_index"] = index
	health = 0
	_run_defeated = true
	_node_option_pending = false
	_node_settled = true
	changed.emit()
	return true


func _event_action_allowed() -> bool:
	return (
		_current_node_type == RouteGenerator.TYPE_EVENT and _node_option_pending
		and not _node_settled and not _run_defeated and not _run_completed
		and not _battle_in_progress and not _reward_pending and not _weapon_reselect_pending
	)


func _draw_event(for_floor: int, for_node: int) -> Dictionary:
	var available: Array = []
	for event: Dictionary in EventCatalog.events():
		if not seen_event_ids.has(event["id"]) and EventCatalog.in_pool(event, for_floor + 1, _opening):
			available.append(event)
	var draw_seed := hash("%d:event:%d:%d" % [seed_value, for_floor, for_node])
	return EventCatalog.pick_weighted(available, draw_seed)


func _event_outcome(choice: Dictionary) -> Dictionary:
	var draw_seed := hash("%d:event_choice:%d:%d:%s" % [
		seed_value, floor_index, node_index, choice["id"],
	])
	return EventCatalog.pick_weighted(choice["outcomes"], draw_seed)


func _settle_event_choice(index: int, choice: Dictionary) -> void:
	_apply_event_choice(index, choice, _event_outcome(choice)["result"], {})


## 小游戏 choice 的最终确认：成绩定档 → 顶档二选一（现金截断 / 契约三选一）→
## 一次应用代价、奖励与回执。确认前不写任何状态，冷启回到 `event_choice`。
##
## `top_choice` 只在顶档使用：`cash` 发标称现金（运行时按 70/150 双限截断），
## `contract` 应用玩家已选中的一份完整契约；普通档必须传空。
func commit_event_minigame(
	index: int, score: int, top_choice: String, contract: Dictionary, conflict_confirmed := false
) -> bool:
	if not _event_action_allowed() or event_lethal_choice_index() >= 0:
		return false
	var choices := event_choices()
	if index < 0 or index >= choices.size() or score < 0:
		return false
	var choice: Dictionary = choices[index]
	var minigame := event_choice_minigame(choice)
	if minigame.is_empty() or not event_choice_block_reason(choice).is_empty():
		return false
	var tier_index := EventCatalog.minigame_tier_index(choice, score)
	if tier_index < 0:
		return false
	var tiers: Array = minigame.get("tiers", [])
	var tier: Dictionary = tiers[tier_index]
	var result: Dictionary = {}
	var applied_contract: Dictionary = {}
	if tier.has("top"):
		var top: Dictionary = tier["top"]
		if top_choice == "cash":
			result = {"currency": int(top.get("cash", 0))}
		elif top_choice == "contract":
			var mark: Variant = contract.get("mark")
			if not mark is Dictionary or not ContractDraft.in_pool(contract, weapon_id, _opening):
				return false
			if not conflict_confirmed and not contract_conflicts(contract).is_empty():
				return false
			applied_contract = contract.duplicate(true)
		else:
			return false
	else:
		if not top_choice.is_empty() or not contract.is_empty():
			return false
		var tier_result: Variant = tier.get("result", {})
		if tier_result is Dictionary:
			result = (tier_result as Dictionary).duplicate(true)
	var receipt_extra := {
		"minigame": {
			"id": str(minigame.get("id", "")), "score": score,
			"tier": tier_index, "top_choice": top_choice,
		},
	}
	if not applied_contract.is_empty():
		receipt_extra["contract"] = applied_contract
	_apply_event_choice(index, choice, result, applied_contract, receipt_extra)
	return true


## 普通 choice 与小游戏共用的原子应用：先代价、再契约印记、再分档奖励与回执。
func _apply_event_choice(
	index: int, choice: Dictionary, result: Dictionary, contract: Dictionary,
	extra_receipt: Dictionary = {},
) -> void:
	var cost: Dictionary = choice["cost"]
	var before_hp := health
	var old_max := effective_max_health()
	health -= event_choice_hp_cost(choice)
	currency -= int(cost.get("currency", 0))
	if cost.has("remove_positive"):
		_remove_event_positive(cost["remove_positive"])
	if cost.has("add_negative"):
		_append_contract_mark(EventCatalog.contract(cost["add_negative"], weapon_id), "negative_mark", negative_marks)
	if not contract.is_empty():
		_apply_contract_marks(contract)
	if result.has("remove_negative"):
		var negative_index := _event_mark_index(negative_marks, result["remove_negative"])
		# 小游戏分档可能包含玩家当前没有的负面印记，安全降级为无变化而不是用 -1 越界删除。
		if negative_index >= 0:
			_remove_negative_mark(negative_index)
	if result.has("add_positive"):
		_append_contract_mark(EventCatalog.contract(result["add_positive"], weapon_id), "mark", positive_marks)
	if result.has("upgrade_positive"):
		var upgrade := EventCatalog.contract(result["upgrade_positive"], weapon_id)
		var upgrade_mark: Variant = upgrade.get("mark")
		if upgrade_mark is Dictionary:
			var held := _event_mark_index(positive_marks, upgrade_mark["id"])
			# 契约解析失败或玩家没有可强化的正面印记时安全降级：不强化、不发新印记。
			# 与普通 choice 的准入一致，已持有同级或更高幅度时也不做降级替换。
			if held >= 0 and absf(positive_marks[held]["amount"]) < absf(upgrade_mark["amount"]):
				_remove_event_positive(upgrade_mark["id"])
				_append_contract_mark(upgrade, "mark", positive_marks)
	_apply_max_health_delta(old_max)
	health = mini(effective_max_health(), health + int(result.get("heal", 0)))

	var raw_gain := int(result.get("currency", 0))
	var grant := event_cash_preview(raw_gain)
	if grant < raw_gain:
		push_warning("Event %s choice %s income capped: %d -> %d G" % [
			current_event_state["event_id"], choice["id"], raw_gain, grant,
		])
	currency += grant
	collected_coins += grant
	event_income_this_floor += grant
	event_income_total += grant
	current_event_state["choice_index"] = index
	var receipt := {
		"currency_granted": grant, "currency_spent": int(cost.get("currency", 0)),
		"health_delta": health - before_hp, "income_capped": grant < raw_gain,
		"result": result.duplicate(true), "cost": cost.duplicate(true),
	}
	receipt.merge(extra_receipt, true)
	current_event_state["result"] = receipt
	_node_option_pending = false
	_node_settled = true
	changed.emit()


## 同 id 只保留幅度最大的生效值。交出印记时移除所有同 id 的记录。
func _event_mark_index(marks: Array, mark_id: String) -> int:
	var best := -1
	for index in marks.size():
		var entry: Variant = marks[index]
		if entry is Dictionary and entry.get("id") == mark_id and (best < 0 or absf(entry["amount"]) > absf(marks[best]["amount"])):
			best = index
	return best


func _remove_event_positive(mark_id: String) -> void:
	for index in range(positive_marks.size() - 1, -1, -1):
		var mark: Variant = positive_marks[index]
		if mark is Dictionary and mark.get("id") == mark_id:
			positive_marks.remove_at(index)
			_remove_selected_mark(mark)


func _remove_negative_mark(index: int) -> void:
	var removed: Dictionary = negative_marks[index]
	negative_marks.remove_at(index)
	_remove_selected_mark(removed)
	var claim_id: Variant = removed.get("claim_id")
	if claim_id != null:
		for positive: Dictionary in positive_marks:
			if positive.get("claim_id") == claim_id:
				positive["negative_purified"] = true
				break



## 休息处单次恢复量：有效最大生命的比例向上取整；比例来自 EconomyRules。
static func rest_heal_amount(max_health: int = -1) -> int:
	var effective_max := max_health if max_health >= 0 else EconomyRules.initial_health()
	return maxi(0, ceili(float(effective_max) * EconomyRules.rest_heal_ratio()))


## 净化价格公式：`min(25 + 25 × 本局已用次数, 100)`，数值全部来自 ShopRules。
static func purify_price(used_count: int) -> int:
	return mini(
		ShopRules.purify_base() + ShopRules.purify_step() * maxi(used_count, 0),
		ShopRules.purify_cap()
	)


## 当前商店货架槽位；未进店时为空数组。
func shop_slots() -> Array:
	var slots: Variant = shop_state.get("slots", [])
	return slots if slots is Array else []


func get_shop_state() -> Dictionary:
	return shop_state.duplicate(true)


func shop_refresh_count() -> int:
	return int(shop_state.get("shop_refresh_count", 0))


func shop_purified_here() -> bool:
	return bool(shop_state.get("shop_purified_here", false))


## 当前本店净化价格（按整局已用次数递增，封顶读取 ShopRules）。
func current_shop_purify_price() -> int:
	return purify_price(purify_count)


## 商店折扣叠加后的最终价格乘数，钳制在 EconomyRules.discount_floor()..1。
func shop_discount_multiplier() -> float:
	return ShopInventory.discount_multiplier(owned_benedictions)


## 该契约的正面印记是否已被当前正面印记同级或更高幅度覆盖（UI 显示「数值不变」）。
func is_contract_value_unchanged(contract: Dictionary) -> bool:
	return ShopInventory.contract_is_value_unchanged(contract, positive_marks)


## 净化按钮是否可用；0 个负面印记、本店已净化或货币不足时为 false。
func shop_can_purify() -> bool:
	return (
		_shop_action_allowed()
		and not shop_purified_here()
		and not negative_marks.is_empty()
		and currency >= current_shop_purify_price()
	)


## 刷新按钮是否可用；本店已刷新、数据表禁用或货币不足时为 false。
func shop_can_refresh() -> bool:
	return (
		_shop_action_allowed()
		and shop_refresh_count() < ShopRules.refresh_max_per_shop()
		and currency >= ShopRules.refresh_cost()
	)


## 货架槽位是否可购买。UI 与结算共用同一准入规则，且本方法不改动货架。
##
## slot 可以是槽位下标或 item_id；已售、余额不足、即时回血满血、赐福重复持有或
## 条目结构损坏时返回 false。
func can_buy_shop_slot(slot: Variant = 0) -> bool:
	if not _shop_action_allowed():
		return false
	var slots := shop_slots()
	var slot_index := shop_slot_index(slot)
	if slot_index < 0 or slot_index >= slots.size():
		return false
	var entry: Variant = slots[slot_index]
	if not entry is Dictionary or bool((entry as Dictionary).get("sold", false)):
		return false
	var price := int((entry as Dictionary).get("price", 0))
	if price <= 0 or currency < price:
		return false
	match str((entry as Dictionary).get("category", "")):
		ShopInventory.CATEGORY_CONTRACT:
			var contract: Variant = (entry as Dictionary).get("contract")
			return contract is Dictionary \
					and ContractDraft.in_pool(contract, weapon_id, _opening)
		ShopInventory.CATEGORY_SUPPLEMENT:
			var item: Variant = (entry as Dictionary).get("item")
			return item is Dictionary and _supplement_applicable(item as Dictionary)
		ShopInventory.CATEGORY_BENEDICTION:
			var item_id := str((entry as Dictionary).get("item_id", ""))
			return not item_id.is_empty() and not owned_benedictions.has(item_id)
	return false


## 购买货架槽位：slot 可以是槽位下标，也可以是条目的 item_id。
##
## 扣费、应用效果、标记已售，但保持店内驻留；只有 commit_node_leave() 才结算。
## 重复购买同一槽位、余额不足、满血时购买即时回血或赐福重复持有都会返回 false
## 且不改动任何字段。
func commit_shop_purchase(slot: Variant = 0, conflict_confirmed := false) -> bool:
	if not _shop_action_allowed() or not _ensure_shop_state():
		return false
	var slots := shop_slots()
	var slot_index := shop_slot_index(slot)
	if slot_index < 0 or slot_index >= slots.size():
		return false
	if not can_buy_shop_slot(slot_index):
		return false
	var entry: Dictionary = slots[slot_index]
	var price := int(entry.get("price", 0))
	var category := str(entry.get("category", ""))
	var old_max := effective_max_health()
	match category:
		ShopInventory.CATEGORY_CONTRACT:
			var contract: Dictionary = entry["contract"]
			if not conflict_confirmed and not contract_conflicts(contract).is_empty():
				return false
			_apply_contract_marks(contract)
		ShopInventory.CATEGORY_SUPPLEMENT:
			_apply_supplement(entry.get("item"))
		ShopInventory.CATEGORY_BENEDICTION:
			owned_benedictions.append(str(entry.get("item_id", "")))
	currency -= price
	entry["sold"] = true
	_apply_max_health_delta(old_max)
	if category == ShopInventory.CATEGORY_BENEDICTION:
		_reprice_shop_slots()
	changed.emit()
	return true


## 净化第 negative_index 个负面印记：只移除该负面印记，保留原契约正面印记。
##
## 价格按整局已用次数递增，每店限 1 次；0 个负面印记时拒绝。
func commit_shop_purify(negative_index: int = 0) -> bool:
	if not _shop_action_allowed() or not _ensure_shop_state():
		return false
	if shop_purified_here() or ShopRules.purify_max_per_shop() <= 0:
		return false
	if negative_index < 0 or negative_index >= negative_marks.size():
		return false
	var removed: Variant = negative_marks[negative_index]
	if not removed is Dictionary:
		return false
	var price := current_shop_purify_price()
	if price <= 0 or currency < price:
		return false
	var old_max := effective_max_health()
	_remove_negative_mark(negative_index)
	currency -= price
	purify_count += 1
	shop_state["shop_purified_here"] = true
	_apply_max_health_delta(old_max)
	changed.emit()
	return true


## 花 refresh_cost 重抽全部 6 个槽位，排除刷新前本店在售条目 id 与已持有赐福。
## 刷新后已售状态归零；每店限 1 次，货币不足或重复刷新返回 false 且零改动。
func commit_shop_refresh() -> bool:
	if not _shop_action_allowed() or not _ensure_shop_state():
		return false
	if shop_refresh_count() >= ShopRules.refresh_max_per_shop():
		return false
	var cost := ShopRules.refresh_cost()
	if cost < 0 or currency < cost:
		return false
	var excluded: Array = []
	for entry: Variant in shop_slots():
		if entry is Dictionary:
			var item_id := str((entry as Dictionary).get("item_id", ""))
			if not item_id.is_empty():
				excluded.append(item_id)
	var next_count := shop_refresh_count() + 1
	var slots := ShopInventory.build_slots(
		seed_value, floor_index, node_index, next_count,
		owned_benedictions, positive_marks, excluded, weapon_id, _opening
	)
	if slots.size() != ShopInventory.slot_count(_opening):
		return false
	currency -= cost
	shop_state["slots"] = slots
	shop_state["shop_refresh_count"] = next_count
	changed.emit()
	return true


func shop_slot_index(slot: Variant) -> int:
	var slots := shop_slots()
	if slot is int or slot is float:
		return int(slot)
	if slot is String:
		for index in slots.size():
			if slots[index] is Dictionary \
					and str((slots[index] as Dictionary).get("item_id", "")) == str(slot):
				return index
	return -1


func _shop_action_allowed() -> bool:
	if _current_node_type != RouteGenerator.TYPE_SHOP:
		return false
	if not _node_option_pending or _battle_in_progress or _reward_pending \
			or _weapon_reselect_pending:
		return false
	return not (_run_completed or _run_defeated)


## 首次进店或进入新商店时生成并持久化货架；已有本节点货架时直接复用。
func _ensure_shop_state() -> bool:
	if _current_node_type != RouteGenerator.TYPE_SHOP:
		return false
	var node_key := "%d:%d" % [floor_index, node_index]
	var slots: Variant = shop_state.get("slots")
	var existing_key := str(shop_state.get("node_key", ""))
	if slots is Array and (slots as Array).size() == ShopInventory.slot_count(_opening) \
			and (existing_key.is_empty() or existing_key == node_key):
		shop_state["node_key"] = node_key
		return true
	if ShopRules.rules().is_empty() or ShopItems.items().is_empty():
		push_error("商店数据表未通过校验，无法生成货架")
		return false
	var generated := ShopInventory.build_slots(
		seed_value, floor_index, node_index, 0, owned_benedictions, positive_marks, [], weapon_id, _opening
	)
	if generated.size() != ShopInventory.slot_count(_opening):
		push_error("商店货架生成失败：槽位不足")
		return false
	shop_state = {
		"node_key": node_key,
		"slots": generated,
		"shop_refresh_count": 0,
		"shop_purified_here": false,
	}
	return true


## 购买折扣赐福后，本店未售商品立即按新折扣重新标价。
func _reprice_shop_slots() -> void:
	var discount := shop_discount_multiplier()
	var slots := shop_slots()
	for entry: Variant in slots:
		if entry is Dictionary:
			var base_price := int((entry as Dictionary).get(
				"base_price", (entry as Dictionary).get("price", 0)
			))
			(entry as Dictionary)["price"] = ShopInventory.discounted_price(base_price, discount)
	shop_state["slots"] = slots


## 购买和战斗奖励应用整份契约，事件可单独应用其中一枚印记。
func _apply_contract_marks(contract: Dictionary) -> void:
	chosen_contract_ids.append(contract["id"])
	if ContractSelectionScript.apply(contract, positive_marks, negative_marks, selected_marks, _next_claim_id):
		_next_claim_id += 1


func contract_conflicts(contract: Dictionary) -> Array[String]:
	return ContractSelectionScript.bow_conflicts(contract, positive_marks, negative_marks)


func _allocate_claim_id() -> int:
	var claim_id := _next_claim_id
	_next_claim_id += 1
	return claim_id


func _append_contract_mark(contract: Dictionary, key: String, marks: Array, claim_id: int = 0) -> void:
	if contract.get(key) is Dictionary:
		var instance_id := claim_id if claim_id > 0 else _allocate_claim_id()
		ContractSelectionScript.append_mark(contract, key, marks, selected_marks, instance_id, claim_id == 0)


## 购买补给物：即时回血直接结算；临时增益写入 active_supplements 并带生命周期。
func _apply_supplement(item: Dictionary) -> bool:
	if not _supplement_applicable(item):
		return false
	var effect: Dictionary = item.get("effect")
	var effect_type := str(effect.get("type", ""))
	if effect_type == "heal":
		health = mini(effective_max_health(), health + int(round(float(effect.get("amount", 0.0)))))
		return true
	active_supplements.append({
		"id": str(item.get("id", "")),
		"effect": effect_type,
		"amount": float(effect.get("amount", 0.0)),
		"scope": str(effect.get("scope", "")),
	})
	return true


## 补给物是否可在当前状态购买/应用；与购买准入共用，避免 UI 与结算规则漂移。
func _supplement_applicable(item: Dictionary) -> bool:
	var effect: Variant = item.get("effect")
	if not effect is Dictionary or str(item.get("id", "")).is_empty():
		return false
	var effect_type := str((effect as Dictionary).get("type", ""))
	var amount := float((effect as Dictionary).get("amount", 0.0))
	if effect_type == "heal":
		return amount > 0.0 and health < effective_max_health()
	if ["next_attack_damage", "next_crit_chance", "floor_damage_reduction"].has(effect_type):
		var scope := str((effect as Dictionary).get("scope", ""))
		return amount > 0.0 and ["next_battle", "current_floor"].has(scope)
	return false


## 移除 selected_marks 中与已净化负面印记对应的原始条目（按 id + amount 匹配）。
func _remove_selected_mark(removed: Dictionary) -> void:
	ContractSelectionScript.remove_selected(selected_marks, removed)


func _clear_supplements_with_scope(scope: String) -> void:
	var kept: Array = []
	for entry: Variant in active_supplements:
		if entry is Dictionary and str((entry as Dictionary).get("scope", "")) == scope:
			continue
		kept.append(entry)
	active_supplements = kept


func _benediction_battle_bounty() -> int:
	return maxi(0, roundi(ShopInventory.benediction_total(owned_benedictions, "battle_bounty")))


func can_draft_at_rest() -> bool:
	return _rest_action_allowed() and not _rest_draft_used and RunContent.unlocked(_opening, 20)


func rest_contracts() -> Array:
	return _rest_contracts.duplicate(true)


func begin_rest_draft() -> bool:
	if not can_draft_at_rest():
		return false
	if _enhance_catalog.is_empty():
		_enhance_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:rest:%d:%d" % [seed_value, floor_index, node_index])
	var offers := ContractDraft.draw(_enhance_catalog, 0, rng, weapon_id, _opening)
	if offers.size() != ContractDraft.DRAW_SIZE:
		return false
	_rest_draft_used = true
	_rest_contracts = offers
	changed.emit()
	return true


func commit_rest_contract(contract_id: String, conflict_confirmed := false) -> bool:
	for contract: Dictionary in _rest_contracts:
		if contract.id != contract_id:
			continue
		if not conflict_confirmed and not contract_conflicts(contract).is_empty():
			return false
		var old_max := effective_max_health()
		_apply_contract_marks(contract)
		_apply_max_health_delta(old_max)
		_rest_contracts = []
		_finish_rest_action()
		return true
	return false


func rest_heal_used() -> bool:
	return _rest_heal_used


func rest_enhance_used() -> bool:
	return _rest_enhance_used


func rest_enhance_options() -> Array[Dictionary]:
	var options: Array[Dictionary] = []
	if not _rest_action_allowed() or _rest_enhance_used or positive_marks.is_empty():
		return options
	if _enhance_catalog.is_empty():
		_enhance_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var catalog := _enhance_catalog
	var capped_ids := {}
	for mark: Dictionary in RunBuild.merge([], positive_marks):
		if ContractDraft.next_mark_contract(catalog, mark).is_empty():
			capped_ids[mark.get("id")] = true
	for index in positive_marks.size():
		var mark: Variant = positive_marks[index]
		if not mark is Dictionary or capped_ids.has(mark.get("id")):
			continue
		var next := ContractDraft.next_mark_contract(catalog, mark)
		if not next.is_empty():
			# 只读缓存里的合同不能泄漏给调用方；每次返回独立深拷贝。
			options.append({"index": index, "contract": next.duplicate(true)})
	return options


func commit_rest_heal() -> bool:
	var max_health := effective_max_health()
	if not _rest_action_allowed() or _rest_heal_used or health >= max_health:
		return false
	health = mini(max_health, health + rest_heal_amount(max_health))
	_rest_heal_used = true
	_finish_rest_action()
	return true


func commit_rest_enhance(mark_index: int) -> bool:
	for option in rest_enhance_options():
		if option["index"] != mark_index:
			continue
		var contract: Dictionary = option["contract"]
		var next_mark: Dictionary = contract["mark"]
		var old_max := effective_max_health()
		var upgraded: Dictionary = positive_marks[mark_index].duplicate(true)
		upgraded.merge(next_mark, true)
		if contract.has("mechanic_id"):
			upgraded["enhanced"] = true
		upgraded["rarity"] = contract["rarity"]
		upgraded["source_contract_id"] = contract["id"]
		_replace_selected_positive(mark_index, upgraded)
		positive_marks[mark_index] = upgraded
		_apply_max_health_delta(old_max)
		_rest_enhance_used = true
		_finish_rest_action()
		return true
	return false


## 两列都保留领取顺序，以同 id 的第几条正面印记定位对应项。
func _replace_selected_positive(mark_index: int, upgraded: Dictionary) -> void:
	var mark_id: String = upgraded["id"]
	var occurrence := 0
	for index in mark_index:
		var mark: Variant = positive_marks[index]
		if mark is Dictionary and mark.get("id") == mark_id:
			occurrence += 1
	for index in selected_marks.size():
		var mark: Variant = selected_marks[index]
		if not mark is Dictionary or mark.get("id") != mark_id:
			continue
		if mark.get("polarity", "positive") == "negative":
			continue
		if occurrence == 0:
			var updated: Dictionary = mark.duplicate(true)
			updated["amount"] = upgraded["amount"]
			for key in ["rarity", "source_contract_id", "description"]:
				if updated.has(key):
					updated[key] = upgraded[key]
			selected_marks[index] = updated
			return
		occurrence -= 1
	selected_marks.append(upgraded.duplicate(true))


func _rest_action_allowed() -> bool:
	return (
		_current_node_type == RouteGenerator.TYPE_REST and _rest_contracts.is_empty()
		and _node_option_pending and not _battle_in_progress and not _reward_pending
	)


func _finish_rest_action() -> void:
	if not has_benediction(BENEDICTION_REST_ANY):
		_node_option_pending = false
		_node_settled = true
	changed.emit()


## 提交离开非战斗节点：仅限非战斗节点，解除选项阶段锁。
func commit_node_leave() -> bool:
	if not _rest_contracts.is_empty():
		return false
	if _current_node_type == RouteGenerator.TYPE_EVENT:
		return submit_event_choice(event_free_choice_index()) == EventChoiceStatus.SETTLED
	if not NON_COMBAT_NODE_TYPES.has(_current_node_type):
		return false
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	_node_option_pending = false
	_node_settled = true
	if _current_node_type == RouteGenerator.TYPE_SHOP:
		# 离开后货架作废；下次进店按新节点与种子重新抽样。
		shop_state = {}
	changed.emit()
	return true


## 可序列化的完整状态。selected_marks 深拷贝，修改返回值不会影响本对象。
##
## 战斗中的瞬时标记也一并写入，保证任意时刻重建后行为一致。
func snapshot() -> Dictionary:
	return {
		"character_id": character_id,
		"skin_id": skin_id,
		"collected_coins": collected_coins,
		"chosen_contract_ids": chosen_contract_ids.duplicate(),
		"run_start_snapshot": _opening.duplicate(true),
		"seed_value": seed_value,
		"weapon_id": weapon_id,
		"initial_weapon_id": initial_weapon_id,
		"next_claim_id": _next_claim_id,
		"floor_index": floor_index,
		"node_index": node_index,
		"current_node_type": _current_node_type,
		"health": health,
		"currency": currency,
		"last_stand_charges": last_stand_charges,
		"owned_benedictions": owned_benedictions.duplicate(),
		"purify_count": purify_count,
		"shop_state": shop_state.duplicate(true),
		"seen_event_ids": seen_event_ids.duplicate(),
		"event_income_this_floor": event_income_this_floor,
		"event_income_total": event_income_total,
		"current_event_state": current_event_state.duplicate(true),
		"active_supplements": active_supplements.duplicate(true),
		"selected_marks": selected_marks.duplicate(true),
		"positive_marks": positive_marks.duplicate(true),
		"negative_marks": negative_marks.duplicate(true),
		"reward_index": reward_index,
		"pity_offset_permille": pity_offset_permille,
		"elite_wins": elite_wins,
		"floors_cleared": floors_cleared,
		"battle_in_progress": _battle_in_progress,
		"reward_pending": _reward_pending,
		"battle_consumed": _battle_consumed,
		"node_option_pending": _node_option_pending,
		"option_consumed": _option_consumed,
		"rest_draft_used": _rest_draft_used,
		"rest_contracts": rest_contracts(),
		"rest_heal_used": _rest_heal_used,
		"rest_enhance_used": _rest_enhance_used,
		"weapon_reselect_pending": _weapon_reselect_pending,
		"node_settled": _node_settled,
		"run_completed": _run_completed,
		"run_defeated": _run_defeated,
	}


## 恢复新旧两种快照的正负印记：新快照直接读两列，旧快照按 polarity 回退归类。
func _restore_marks(data: Dictionary) -> void:
	var positive: Variant = data.get("positive_marks")
	var negative: Variant = data.get("negative_marks")
	if positive is Array or negative is Array:
		positive_marks = (positive as Array).duplicate(true) if positive is Array else []
		negative_marks = (negative as Array).duplicate(true) if negative is Array else []
		for marks in [positive_marks, negative_marks]:
			for mark: Variant in marks:
				ContractDraft.normalize_mark(mark)
				if mark is Dictionary and mark.has("claim_id"):
					mark["claim_id"] = int(mark["claim_id"])
		return
	positive_marks = []
	negative_marks = []
	for entry: Variant in selected_marks:
		if entry is Dictionary:
			_track_legacy_mark(entry)


## 从 snapshot() 的结果重建一局状态。缺失的字段回落到初始值。
static func from_snapshot(data: Dictionary, saved_route: Array[Dictionary] = []) -> RunState:
	var state := RunState.new(
		int(data.get("seed_value", 0)), saved_route, str(data.get("weapon_id", ContractDraft.DEFAULT_WEAPON))
	)

	state.collected_coins = int(data.get("collected_coins", 0))
	state.chosen_contract_ids.assign(data.get("chosen_contract_ids", []))
	state.skin_id = str(data.get("skin_id", "default"))
	state.character_id = str(data.get("character_id", "hermo"))
	state._opening = data.get("run_start_snapshot", RunContent.opening()).duplicate(true)
	state._opening.unlocked_gameplay_nodes = state._opening.unlocked_gameplay_nodes.map(
		func(id): return int(id)
	)
	state.initial_weapon_id = str(data.get("initial_weapon_id", state.weapon_id))
	state._next_claim_id = int(data.get("next_claim_id", 1))
	state.floor_index = int(data.get("floor_index", -1))
	state.node_index = int(data.get("node_index", -1))
	var explicit_type := str(data.get("current_node_type", ""))
	if not explicit_type.is_empty():
		state._current_node_type = explicit_type
	elif state.floor_index >= 0:
		var entry := RouteGenerator.node_at(state._route, state.floor_index, state.node_index)
		state._current_node_type = str(entry.get("type", RouteGenerator.TYPE_COMBAT))
	else:
		state._current_node_type = ""
	state.health = int(data.get("health", EconomyRules.initial_health()))
	state.currency = int(data.get("currency", EconomyRules.start_currency()))
	state.last_stand_charges = clampi(
		int(data.get("last_stand_charges", EconomyRules.last_stand_per_floor())),
		0,
		EconomyRules.last_stand_per_floor()
	)
	state.owned_benedictions.clear()
	var benedictions: Variant = data.get("owned_benedictions", [])
	if benedictions is Array:
		for entry: Variant in benedictions:
			var benediction_id := str(entry)
			if benediction_id.is_empty() or state.owned_benedictions.has(benediction_id):
				continue
			state.owned_benedictions.append(benediction_id)
	state.reward_index = int(data.get("reward_index", 0))
	state.purify_count = maxi(0, int(data.get("purify_count", 0)))
	var shop: Variant = data.get("shop_state", {})
	state.shop_state = shop.duplicate(true) if shop is Dictionary else {}
	var seen: Variant = data.get("seen_event_ids", [])
	if seen is Array:
		for event_id: Variant in seen:
			if DataValidator.is_non_empty_string(event_id) and not state.seen_event_ids.has(event_id):
				state.seen_event_ids.append(event_id)
	state.event_income_total = clampi(int(data.get("event_income_total", 0)), 0, EVENT_RUN_INCOME_CAP)
	state.event_income_this_floor = clampi(
		int(data.get("event_income_this_floor", 0)), 0, mini(EVENT_FLOOR_INCOME_CAP, state.event_income_total)
	)
	var event: Variant = data.get("current_event_state", {})
	if event is Dictionary:
		state.current_event_state = event.duplicate(true)
	var supplements: Variant = data.get("active_supplements", [])
	state.active_supplements = []
	if supplements is Array:
		for entry: Variant in supplements:
			if not entry is Dictionary:
				continue
			var supplement_id := str((entry as Dictionary).get("id", ""))
			var supplement_effect := str((entry as Dictionary).get("effect", ""))
			var supplement_scope := str((entry as Dictionary).get("scope", ""))
			if supplement_id.is_empty() or supplement_effect.is_empty():
				continue
			if not ["next_battle", "current_floor"].has(supplement_scope):
				continue
			state.active_supplements.append({
				"id": supplement_id,
				"effect": supplement_effect,
				"amount": float((entry as Dictionary).get("amount", 0.0)),
				"scope": supplement_scope,
			})
	state.pity_offset_permille = int(
		data.get("pity_offset_permille", INITIAL_PITY_OFFSET_PERMILLE)
	)
	state.elite_wins = int(data.get("elite_wins", 0))
	state.floors_cleared = int(data.get("floors_cleared", 0))
	var marks: Variant = data.get("selected_marks", [])
	if marks is Array:
		state.selected_marks = marks.duplicate(true)
		for mark: Variant in state.selected_marks:
			ContractDraft.normalize_mark(mark)
	else:
		state.selected_marks = []
	state._restore_marks(data)
	state._battle_in_progress = bool(data.get("battle_in_progress", false))
	state._reward_pending = bool(data.get("reward_pending", false))
	state._battle_consumed = bool(
		data.get("battle_consumed", state._battle_in_progress or state._reward_pending)
	)
	state._node_option_pending = bool(data.get("node_option_pending", false))
	state._rest_draft_used = bool(data.get("rest_draft_used", false))
	state._rest_contracts = data.get("rest_contracts", []).duplicate(true)
	state._rest_heal_used = bool(data.get("rest_heal_used", false))
	state._rest_enhance_used = bool(data.get("rest_enhance_used", false))
	state._option_consumed = bool(
		data.get("option_consumed", state._node_option_pending)
	)
	state._weapon_reselect_pending = bool(data.get("weapon_reselect_pending", false))
	state._run_completed = bool(data.get("run_completed", false))
	state._run_defeated = bool(data.get("run_defeated", false))
	# 旧快照可能没有 shop_state；进入店内待选阶段时补齐货架，保证重入不会刷货。
	if state._node_option_pending and state._current_node_type == RouteGenerator.TYPE_SHOP:
		state._ensure_shop_state()
	var any_pending := (
		state._battle_in_progress
		or state._reward_pending
		or state._node_option_pending
		or state._weapon_reselect_pending
		or state._run_defeated
	)
	var inferred_settled := (
		not any_pending
		and (state._battle_consumed or state._option_consumed or state._run_completed)
	)
	state._node_settled = bool(data.get("node_settled", inferred_settled))
	# 阶段 1 快照可能已进入占位事件，但尚未记录抽样。
	if state._current_node_type == RouteGenerator.TYPE_EVENT and not state._node_settled \
			and not state._run_defeated and state.current_event_state.is_empty():
		var drawn := state._draw_event(state.floor_index, state.node_index)
		if not drawn.is_empty():
			var event_id: String = drawn["id"]
			state.current_event_state["event_id"] = event_id
			state.seen_event_ids.append(event_id)
	return state
