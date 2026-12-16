class_name MinigameSession
extends RefCounted

## 事件 choice 内小游戏的一次会话状态（ADR-0007 决策 2）。
##
## 会话只活在进程内：棋盘、成绩、顶档二选一与待领契约都不写存档相位。
## 确认前杀进程冷启回到 `event_choice`，用同一确定性种子重玩；
## 确认后由 `RunState.commit_event_minigame` 一次提交写 `event_result`。
##
## 两个派生种子彼此独立：
## - 谜题种子：整局种子 + 节点坐标 + 事件 ID + 选项 ID，保证同一存档重玩同一题。
## - 契约种子：整局种子 + 节点坐标 + 事件 ID + 选项 ID，且与战斗怜悯域完全隔离。

var event_id := ""
var event_title := ""
var choice_id := ""
var choice_label := ""
var choice_index := -1
var minigame_id := ""
var seed_value := 0
var floor_index := -1
var node_index := -1
var weapon_id := ""
var tiers: Array = []
var top: Dictionary = {}
var puzzle_seed := 0
var contract_seed := 0
var score := -1
var tier_index := -1
var top_branch := ""
var contract_candidates: Array = []
var chosen_contract: Dictionary = {}

static var _contract_catalog: Array = []


static func create(
	event: Dictionary,
	choice: Dictionary,
	choice_index: int,
	seed_value: int,
	floor_index: int,
	node_index: int,
	weapon_id: String,
) -> MinigameSession:
	var session := MinigameSession.new()
	session.event_id = str(event.get("id", ""))
	session.event_title = str(event.get("title", ""))
	session.choice_id = str(choice.get("id", ""))
	session.choice_label = str(choice.get("label", ""))
	session.choice_index = choice_index
	var minigame: Variant = choice.get("minigame", {})
	if minigame is Dictionary:
		session.minigame_id = str(minigame.get("id", ""))
		var tiers: Variant = minigame.get("tiers", [])
		session.tiers = (tiers as Array).duplicate(true) if tiers is Array else []
		for tier: Variant in session.tiers:
			if tier is Dictionary and tier.get("top") is Dictionary:
				session.top = (tier["top"] as Dictionary).duplicate(true)
				break
	session.seed_value = seed_value
	session.floor_index = floor_index
	session.node_index = node_index
	session.weapon_id = weapon_id
	session.puzzle_seed = derive_puzzle_seed(
		seed_value, floor_index, node_index, session.event_id, session.choice_id
	)
	session.contract_seed = derive_contract_seed(
		seed_value, floor_index, node_index, session.event_id, session.choice_id
	)
	return session


static func derive_puzzle_seed(
	seed_value: int, floor_index: int, node_index: int, event_id: String, choice_id: String
) -> int:
	return hash("%d:event_minigame:%d:%d:%s:%s" % [
		seed_value, floor_index, node_index, event_id, choice_id,
	])


static func derive_contract_seed(
	seed_value: int, floor_index: int, node_index: int, event_id: String, choice_id: String
) -> int:
	return hash("%d:event_contract:%d:%d:%s:%s" % [
		seed_value, floor_index, node_index, event_id, choice_id,
	])


## 顶档契约三选一：基础稀有度权重（偏移 0）、独立确定性种子、不读写战斗怜悯。
static func draw_contracts(session: MinigameSession, snapshot: Dictionary = {}) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = session.contract_seed
	return ContractDraft.draw(_contracts(), 0, rng, session.weapon_id, snapshot)


static func draw_contracts_for(
	seed_value: int, floor_index: int, node_index: int, event_id: String, choice_id: String, weapon_id: String
) -> Array:
	var session := MinigameSession.new()
	session.seed_value = seed_value
	session.floor_index = floor_index
	session.node_index = node_index
	session.event_id = event_id
	session.choice_id = choice_id
	session.weapon_id = weapon_id
	session.contract_seed = derive_contract_seed(
		seed_value, floor_index, node_index, event_id, choice_id
	)
	return draw_contracts(session)


## 成绩已上报；之后只等待分支选择与最终提交。
func resolved() -> bool:
	return score >= 0


func contract_by_id(contract_id: String) -> Dictionary:
	for contract: Dictionary in contract_candidates:
		if contract.get("id") == contract_id:
			return contract
	return {}


static func _contracts() -> Array:
	if _contract_catalog.is_empty():
		_contract_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	return _contract_catalog


## 测试替换契约目录后清理缓存。
static func clear_contract_cache() -> void:
	_contract_catalog = []
