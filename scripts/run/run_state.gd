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
## 怜悯偏移以万分比存储，初始为 -500（见任务 2B 的抽取出率表）。
const INITIAL_PITY_OFFSET_PERMILLE := -500

var seed_value: int = 0
## 尚未开始一局时为 -1。
var floor_index: int = -1
## 尚未开始一局时为 -1。
var node_index: int = -1
var health: int = INITIAL_HEALTH
## 已领取的印记字典数组，按领取顺序追加。
var selected_marks: Array = []
## 下一个奖励序号，从 0 开始。
var reward_index: int = 0
## 当前怜悯偏移，单位万分比。
var pity_offset_permille: int = INITIAL_PITY_OFFSET_PERMILLE

var _battle_in_progress: bool = false
var _reward_pending: bool = false


func _init(run_seed: int = 0) -> void:
	reset(run_seed)


## 回到一局开始前的初始状态，并记住新的种子。
func reset(run_seed: int) -> void:
	seed_value = run_seed
	floor_index = -1
	node_index = -1
	health = INITIAL_HEALTH
	selected_marks = []
	reward_index = 0
	pity_offset_permille = INITIAL_PITY_OFFSET_PERMILLE
	_battle_in_progress = false
	_reward_pending = false
	changed.emit()


## 当前游标；未开始时两项均为 -1。
func current_position() -> Dictionary:
	return {"floor_index": floor_index, "node_index": node_index}


## 把游标推进到下一位置。
##
## 只允许前进：层号不得回退、不得跨层；同层时节点号必须严格变大。
## 拒绝时返回 false 且不改任何字段。
func advance_to(next_floor: int, next_node: int) -> bool:
	if next_floor < 0 or next_node < 0:
		return false
	if next_floor < floor_index or next_floor > floor_index + 1:
		return false
	if next_floor == floor_index and next_node <= node_index:
		return false
	floor_index = next_floor
	node_index = next_node
	changed.emit()
	return true


## 标记当前节点的战斗开始。未开始一局时不做任何事。
func begin_battle() -> void:
	if floor_index < 0 or _battle_in_progress:
		return
	_battle_in_progress = true
	changed.emit()


## 上报当前战斗结果。
##
## 胜利后 pending_reward_id() 才开始返回非空；失败不会留下可领奖励。
## 重复上报同一结果不改变字段，因此也不会再次发出 changed。
func report_battle_result(won: bool) -> void:
	var was_in_progress := _battle_in_progress
	var was_pending := _reward_pending
	_battle_in_progress = false
	_reward_pending = won
	if was_in_progress or was_pending != _reward_pending:
		changed.emit()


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


## 可序列化的完整状态。selected_marks 深拷贝，修改返回值不会影响本对象。
##
## 战斗中的瞬时标记也一并写入，保证任意时刻重建后行为一致。
func snapshot() -> Dictionary:
	return {
		"seed_value": seed_value,
		"floor_index": floor_index,
		"node_index": node_index,
		"health": health,
		"selected_marks": selected_marks.duplicate(true),
		"reward_index": reward_index,
		"pity_offset_permille": pity_offset_permille,
		"battle_in_progress": _battle_in_progress,
		"reward_pending": _reward_pending,
	}


## 从 snapshot() 的结果重建一局状态。缺失的字段回落到初始值。
static func from_snapshot(data: Dictionary) -> RunState:
	var state := RunState.new(int(data.get("seed_value", 0)))

	state.floor_index = int(data.get("floor_index", -1))
	state.node_index = int(data.get("node_index", -1))
	state.health = int(data.get("health", INITIAL_HEALTH))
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
	return state
