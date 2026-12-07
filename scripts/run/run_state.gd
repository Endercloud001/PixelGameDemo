class_name RunState
extends RefCounted

## 一局肉鸽流程的纯逻辑状态。
##
## 不加载场景、不读写文件：地图界面只通过 advance_to 推进游标，战斗房间只
## 上报 begin_battle / report_battle_result，契约界面只提交奖励 ID 与已选印记。
## 任何被接受的状态变化恰好发出一次 changed；被拒绝的调用不改字段也不发信号。

signal changed

## 新开一局的满血，对应玩家默认最大生命。
const INITIAL_HEALTH := 3
## 新开一局的初始局内货币。
const INITIAL_CURRENCY := 99
## 普通战斗胜利后一次性发放的局内货币。
const COMBAT_CURRENCY_REWARD := 12
## 商店占位购买项价格。
const SHOP_PLACEHOLDER_PRICE := 25
## 休息处恢复最大生命的比例（向上取整）。
const REST_HEAL_RATIO := 0.3
## 怜悯偏移以万分比存储，初始为 -500（见任务 2B 的抽取出率表）。
const INITIAL_PITY_OFFSET_PERMILLE := -500

var seed_value: int = 0
## 尚未开始一局时为 -1。
var floor_index: int = -1
## 尚未开始一局时为 -1。
var node_index: int = -1
var health: int = INITIAL_HEALTH
## 当前持有的局内货币。
var currency: int = INITIAL_CURRENCY
## 已领取的印记字典数组，按领取顺序追加。
var selected_marks: Array = []
## 下一个奖励序号，从 0 开始。
var reward_index: int = 0
## 当前怜悯偏移，单位万分比。
var pity_offset_permille: int = INITIAL_PITY_OFFSET_PERMILLE

var _battle_in_progress: bool = false
var _reward_pending: bool = false
var _battle_consumed: bool = false
var _node_option_pending: bool = false
var _option_consumed: bool = false


func _init(run_seed: int = 0) -> void:
	reset(run_seed)


## 回到一局开始前的初始状态，并记住新的种子。
func reset(run_seed: int) -> void:
	seed_value = run_seed
	floor_index = -1
	node_index = -1
	health = INITIAL_HEALTH
	currency = INITIAL_CURRENCY
	selected_marks = []
	reward_index = 0
	pity_offset_permille = INITIAL_PITY_OFFSET_PERMILLE
	_battle_in_progress = false
	_reward_pending = false
	_battle_consumed = false
	_node_option_pending = false
	_option_consumed = false
	changed.emit()


## 当前游标；未开始时两项均为 -1。
func current_position() -> Dictionary:
	return {"floor_index": floor_index, "node_index": node_index}


## 把游标推进到下一位置。
##
## 仅在未开局或当前节点已结算时，允许严格按路线顺序推进到下一节点：
## 未开局只能进入 (0, 0)；同层只能 node_index + 1；跨层只能在当前层第 8 节点后进入下一层第 1 节点。
## 拒绝时返回 false 且不改任何字段。
func advance_to(next_floor: int, next_node: int) -> bool:
	if _battle_in_progress or _reward_pending or _node_option_pending:
		return false
	if next_floor < 0 or next_floor >= RouteGenerator.FLOOR_COUNT:
		return false
	if next_node < 0 or next_node >= RouteGenerator.NODES_PER_FLOOR:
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
	floor_index = next_floor
	node_index = next_node
	_battle_consumed = false
	_option_consumed = false
	changed.emit()
	return true


## 标记当前节点的战斗开始。每个节点仅接受一次，直到推进到下一节点或重置一局。
func begin_battle() -> void:
	if floor_index < 0 or _battle_in_progress or _reward_pending or _battle_consumed or _node_option_pending:
		return
	_battle_in_progress = true
	_battle_consumed = true
	changed.emit()


## 当前是否处于战斗进行中。
func is_battle_in_progress() -> bool:
	return _battle_in_progress


## 上报当前战斗结果。
##
## 仅在战斗进行中才接受上报：胜利后一次性发放普通战斗货币并打开待领奖励；
## 失败不发放奖励且清空待领状态。非战斗状态调用返回 false，不改字段也不发信号。
func report_battle_result(won: bool) -> bool:
	if not _battle_in_progress:
		return false
	_battle_in_progress = false
	_reward_pending = won
	if won:
		currency += COMBAT_CURRENCY_REWARD
	changed.emit()
	return true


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


## 领取奖励：追加印记、奖励序号 +1、清空待领状态。
##
## 重复点击、错误 ID 或战斗尚未上报时返回 false，且不改动任何字段。
func claim_reward(reward_id: String, marks: Array) -> bool:
	if not can_claim_reward(reward_id):
		return false
	selected_marks.append_array(marks)
	reward_index += 1
	_reward_pending = false
	_battle_in_progress = false
	changed.emit()
	return true


## 写入任务 2B 算出的新怜悯偏移（单位万分比）。值未变化时不发信号。
func apply_pity_update(new_offset_permille: int) -> void:
	if pity_offset_permille == new_offset_permille:
		return
	pity_offset_permille = new_offset_permille
	changed.emit()


## 标记当前非战斗节点进入选项阶段。每个节点仅接受一次，直到推进到下一节点或重置一局。
func begin_node_option() -> bool:
	if floor_index < 0 or _battle_in_progress or _reward_pending or _node_option_pending or _option_consumed:
		return false
	_node_option_pending = true
	_option_consumed = true
	changed.emit()
	return true


## 当前是否处于非战斗节点选项阶段。
func is_node_option_pending() -> bool:
	return _node_option_pending


## 休息处单次恢复量：最大生命的 30% 向上取整。
static func rest_heal_amount(max_health: int = INITIAL_HEALTH) -> int:
	return maxi(0, ceili(float(max_health) * REST_HEAL_RATIO))


## 提交商店占位购买：余额足够时扣费并解除选项阶段锁；余额不足或非选项阶段返回 false。
func commit_shop_purchase(price: int = SHOP_PLACEHOLDER_PRICE) -> bool:
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	if price <= 0 or currency < price:
		return false
	currency -= price
	_node_option_pending = false
	changed.emit()
	return true


## 提交休息处恢复：缺血时恢复 30% 最大生命（向上取整并截断到最大生命）并解除锁；满血返回 false。
func commit_rest_heal() -> bool:
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	if health >= INITIAL_HEALTH:
		return false
	health = mini(INITIAL_HEALTH, health + rest_heal_amount(INITIAL_HEALTH))
	_node_option_pending = false
	changed.emit()
	return true


## 提交离开非战斗节点：解除选项阶段锁。
func commit_node_leave() -> bool:
	if not _node_option_pending or _battle_in_progress or _reward_pending:
		return false
	_node_option_pending = false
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
		"health": health,
		"currency": currency,
		"selected_marks": selected_marks.duplicate(true),
		"reward_index": reward_index,
		"pity_offset_permille": pity_offset_permille,
		"battle_in_progress": _battle_in_progress,
		"reward_pending": _reward_pending,
		"battle_consumed": _battle_consumed,
		"node_option_pending": _node_option_pending,
		"option_consumed": _option_consumed,
	}


## 从 snapshot() 的结果重建一局状态。缺失的字段回落到初始值。
static func from_snapshot(data: Dictionary) -> RunState:
	var state := RunState.new(int(data.get("seed_value", 0)))

	state.floor_index = int(data.get("floor_index", -1))
	state.node_index = int(data.get("node_index", -1))
	state.health = int(data.get("health", INITIAL_HEALTH))
	state.currency = int(data.get("currency", INITIAL_CURRENCY))
	state.reward_index = int(data.get("reward_index", 0))
	state.pity_offset_permille = int(
		data.get("pity_offset_permille", INITIAL_PITY_OFFSET_PERMILLE)
	)
	var marks: Variant = data.get("selected_marks", [])
	if marks is Array:
		state.selected_marks = marks.duplicate(true)
	else:
		state.selected_marks = []
	state._battle_in_progress = bool(data.get("battle_in_progress", false))
	state._reward_pending = bool(data.get("reward_pending", false))
	state._battle_consumed = bool(
		data.get("battle_consumed", state._battle_in_progress or state._reward_pending)
	)
	state._node_option_pending = bool(data.get("node_option_pending", false))
	state._option_consumed = bool(
		data.get("option_consumed", state._node_option_pending)
	)
	return state
