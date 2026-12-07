class_name RunState
extends RefCounted

## 一局肉鸽流程的纯逻辑状态。
##
## 不加载场景、不读写文件：地图界面只通过 advance_to 推进游标，战斗房间只
## 上报 begin_battle / report_battle_result，契约界面只提交奖励 ID 与已选印记。
## 任何被接受的状态变化恰好发出一次 changed；被拒绝的调用不改字段也不发信号。

signal changed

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
## 商店占位购买项价格。
const SHOP_PLACEHOLDER_PRICE := 25
## 休息处恢复最大生命的比例（向上取整）。
const REST_HEAL_RATIO := 0.3
## 怜悯偏移以万分比存储，初始为 -500（见任务 2B 的抽取出率表）。
const INITIAL_PITY_OFFSET_PERMILLE := -500
## 局外货币 M 单局预览上限（见科技树 v1 公式）。
const META_CURRENCY_CAP := 12

## 阶段 2 赐福 ID：纯正面机制效果，单局唯一，供商店/休息处等下游系统消费。
const BENEDICTION_DESPERATE_POWER := "benediction_desperate_power"
const BENEDICTION_REST_ANY := "benediction_rest_any"
const BENEDICTION_SHOP_DISCOUNT := "benediction_shop_discount"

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
## 已领取的印记字典数组，按领取顺序追加（兼容旧接口；正负印记另见下两列）。
var selected_marks: Array = []
## 显式追踪的正面印记：id、kind、effect、amount、rarity、source_contract_id。
var positive_marks: Array = []
## 显式追踪的负面印记：id、kind、effect、amount、source_contract_id。
var negative_marks: Array = []
## 下一个奖励序号，从 0 开始。
var reward_index: int = 0
## 当前怜悯偏移，单位万分比。
var pity_offset_permille: int = INITIAL_PITY_OFFSET_PERMILLE
## 本局累计击败的精英节点数。
var elite_wins: int = 0
## 本局已通过的层数（击败对应层 Boss 计 1）。
var floors_cleared: int = 0

var _route: Array[Dictionary] = []
var _current_node_type: String = ""
var _battle_in_progress: bool = false
var _reward_pending: bool = false
var _battle_consumed: bool = false
var _node_option_pending: bool = false
var _option_consumed: bool = false
var _weapon_reselect_pending: bool = false
var _node_settled: bool = false
var _run_completed: bool = false
var _run_defeated: bool = false


func _init(run_seed: int = 0) -> void:
	reset(run_seed)


## 回到一局开始前的初始状态，并记住新的种子。
func reset(run_seed: int) -> void:
	seed_value = run_seed
	_route = RouteGenerator.generate(run_seed)
	floor_index = -1
	node_index = -1
	health = EconomyRules.initial_health()
	currency = EconomyRules.start_currency()
	last_stand_charges = EconomyRules.last_stand_per_floor()
	owned_benedictions.clear()
	selected_marks = []
	positive_marks = []
	negative_marks = []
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
	_weapon_reselect_pending = false
	_node_settled = false
	_run_completed = false
	_run_defeated = false
	changed.emit()


## 当前游标；未开始时两项均为 -1。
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
	var merged := RunBuild.merge([], all_marks())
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
	var previous_floor := floor_index
	floor_index = next_floor
	node_index = next_node
	if next_floor > previous_floor:
		last_stand_charges = EconomyRules.last_stand_per_floor()
	_current_node_type = actual_type
	_battle_consumed = false
	_option_consumed = false
	_node_settled = false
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
## - Boss 胜利：发放货币并累加 floors_cleared，第 1/2 层打开重选武器占位，第 3 层标记通关；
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
	if won:
		currency += currency_reward_for_node_type(_current_node_type)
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


## 当前是否处于第 1/2 层 Boss 后的重选主武器占位阶段。
func is_weapon_reselect_pending() -> bool:
	return _weapon_reselect_pending


## 提交第 1/2 层 Boss 后的重选主武器占位确认：解除阶段锁，允许推进到下一层。
func commit_weapon_reselect() -> bool:
	if not _weapon_reselect_pending or _battle_in_progress or _reward_pending or _node_option_pending:
		return false
	if _run_completed or _run_defeated:
		return false
	_weapon_reselect_pending = false
	_node_settled = true
	changed.emit()
	return true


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
		selected_marks.append(entry)
		_track_legacy_mark(entry)
	_apply_max_health_delta(old_max)
	_finish_reward()
	return true


## 领取一份契约奖励：显式记录正面印记与（可选的）负面印记及来源契约 id。
##
## `selected_marks` 仍保存未加来源字段的原始印记，保持旧快照与合并计算的兼容。
func claim_contract_reward(reward_id: String, contract: Dictionary) -> bool:
	if not can_claim_reward(reward_id):
		return false
	var positive: Variant = contract.get("mark")
	if not positive is Dictionary:
		return false
	var rarity := str(contract.get("rarity", ""))
	var source_id := str(contract.get("id", ""))
	var old_max := effective_max_health()

	selected_marks.append(positive.duplicate(true))
	var tracked_positive: Dictionary = positive.duplicate(true)
	tracked_positive["rarity"] = rarity
	tracked_positive["source_contract_id"] = source_id
	positive_marks.append(tracked_positive)

	var negative: Variant = contract.get("negative_mark")
	if negative is Dictionary:
		selected_marks.append(negative.duplicate(true))
		var tracked_negative: Dictionary = negative.duplicate(true)
		tracked_negative["rarity"] = rarity
		tracked_negative["source_contract_id"] = source_id
		negative_marks.append(tracked_negative)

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
	_node_option_pending = true
	_option_consumed = true
	changed.emit()
	return true


## 当前是否处于非战斗节点选项阶段。
func is_node_option_pending() -> bool:
	return _node_option_pending


## 休息处单次恢复量：有效最大生命的比例向上取整；比例来自 EconomyRules。
static func rest_heal_amount(max_health: int = -1) -> int:
	var effective_max := max_health if max_health >= 0 else EconomyRules.initial_health()
	return maxi(0, ceili(float(effective_max) * EconomyRules.rest_heal_ratio()))


## 提交商店占位购买：仅限商店节点，余额足够时扣费并解除选项阶段锁；余额不足或非选项阶段返回 false。
func commit_shop_purchase(price: int = SHOP_PLACEHOLDER_PRICE) -> bool:
	if _current_node_type != RouteGenerator.TYPE_SHOP:
		return false
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	if price <= 0 or currency < price:
		return false
	currency -= price
	_node_option_pending = false
	_node_settled = true
	changed.emit()
	return true


## 提交休息处恢复：仅限休息处节点，缺血时恢复有效最大生命 30%（向上取整并截断）并解除锁；满血返回 false。
func commit_rest_heal() -> bool:
	if _current_node_type != RouteGenerator.TYPE_REST:
		return false
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	var max_health := effective_max_health()
	if health >= max_health:
		return false
	health = mini(max_health, health + rest_heal_amount(max_health))
	_node_option_pending = false
	_node_settled = true
	changed.emit()
	return true


## 提交离开非战斗节点：仅限非战斗节点，解除选项阶段锁。
func commit_node_leave() -> bool:
	if not NON_COMBAT_NODE_TYPES.has(_current_node_type):
		return false
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	_node_option_pending = false
	_node_settled = true
	changed.emit()
	return true


## 可序列化的完整状态。selected_marks 深拷贝，修改返回值不会影响本对象。
##
## 战斗中的瞬时标记也一并写入，保证任意时刻重建后行为一致。
func snapshot() -> Dictionary:
	return {
		"seed_value": seed_value,
		"floor_index": floor_index,
		"node_index": node_index,
		"current_node_type": _current_node_type,
		"health": health,
		"currency": currency,
		"last_stand_charges": last_stand_charges,
		"owned_benedictions": owned_benedictions.duplicate(),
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
		"weapon_reselect_pending": _weapon_reselect_pending,
		"node_settled": _node_settled,
		"run_completed": _run_completed,
		"run_defeated": _run_defeated,
	}


## 恢复新旧两种快照的正负印记：新快照直接读两列，旧快照按 polarity 回退归类。
func _restore_marks(data: Dictionary) -> void:
	var positive: Variant = data.get("positive_marks")
	var negative: Variant = data.get("negative_marks")
	if positive is Array and negative is Array:
		positive_marks = positive.duplicate(true)
		negative_marks = negative.duplicate(true)
		return
	positive_marks = []
	negative_marks = []
	for entry: Variant in selected_marks:
		if entry is Dictionary:
			_track_legacy_mark(entry)


## 从 snapshot() 的结果重建一局状态。缺失的字段回落到初始值。
static func from_snapshot(data: Dictionary) -> RunState:
	var state := RunState.new(int(data.get("seed_value", 0)))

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
	state.pity_offset_permille = int(
		data.get("pity_offset_permille", INITIAL_PITY_OFFSET_PERMILLE)
	)
	state.elite_wins = int(data.get("elite_wins", 0))
	state.floors_cleared = int(data.get("floors_cleared", 0))
	var marks: Variant = data.get("selected_marks", [])
	if marks is Array:
		state.selected_marks = marks.duplicate(true)
	else:
		state.selected_marks = []
	state._restore_marks(data)
	state._battle_in_progress = bool(data.get("battle_in_progress", false))
	state._reward_pending = bool(data.get("reward_pending", false))
	state._battle_consumed = bool(
		data.get("battle_consumed", state._battle_in_progress or state._reward_pending)
	)
	state._node_option_pending = bool(data.get("node_option_pending", false))
	state._option_consumed = bool(
		data.get("option_consumed", state._node_option_pending)
	)
	state._weapon_reselect_pending = bool(data.get("weapon_reselect_pending", false))
	state._run_completed = bool(data.get("run_completed", false))
	state._run_defeated = bool(data.get("run_defeated", false))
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
	return state
