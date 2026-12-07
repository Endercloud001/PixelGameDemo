class_name RunController
extends Control

## 一局流程：地图 → 战斗 → 契约 → 地图。失败后按任意键以同一种子重开。
##
## 每场战斗都实例化新的房间；切换界面或房间时清掉旧触点与鼠标攻击按住，
## 菜单点击不会变成战斗里的攻击按下沿。

const ROOM_SCENE := preload("res://scenes/rooms/room_01.tscn")
const PLAYABLE_TYPES: Array = [
	RouteGenerator.TYPE_COMBAT,
	RouteGenerator.TYPE_ELITE,
	RouteGenerator.TYPE_SHOP,
	RouteGenerator.TYPE_REST,
	RouteGenerator.TYPE_EVENT,
	RouteGenerator.TYPE_BOSS,
]
const COMBAT_TYPES: Array = [
	RouteGenerator.TYPE_COMBAT,
	RouteGenerator.TYPE_ELITE,
	RouteGenerator.TYPE_BOSS,
]
const ENEMY_MAX_HEALTH_BY_TYPE := {
	RouteGenerator.TYPE_COMBAT: 3,
	RouteGenerator.TYPE_ELITE: 5,
	RouteGenerator.TYPE_BOSS: 9,
}
## 显示失败或结算后先忽略输入这么多 tick，避免触屏补发的模拟鼠标事件立刻触发重开。
const RESTART_GRACE_TICKS := 30
const DEFEAT_TEXT := "战斗失败\n按任意键以同一种子重开"
const SUMMARY_TITLE := "本轮试玩结束"
const SUMMARY_MARKS_TITLE := "累计印记："
const SUMMARY_NO_MARKS := "无"
const SUMMARY_FOOTER := "按任意键重开"

@export var start_seed: int = 1

var _catalog: Array = []
var _route: Array = []
var _run_state: RunState
var _room: BattleRoom
var _offered: Array = []
var _awaiting_contract := false
var _awaiting_node_option := false
var _awaiting_weapon_reselect := false
var _awaiting_restart := false
var _restart_grace_ticks := 0
var _selection_accepted := false

@onready var _route_view: RouteView = $RouteView
@onready var _contract_view: ContractView = $ContractView
@onready var _node_option_view: NodeOptionView = $NodeOptionView
@onready var _weapon_reselect_view: WeaponReselectView = $WeaponReselectView
@onready var _room_slot: Node2D = $RoomSlot
@onready var _message: CanvasLayer = $Message
@onready var _message_label: Label = $Message/Label


func _ready() -> void:
	UiFont.apply_tree(_message)
	_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	_route_view.node_selected.connect(_on_node_selected)
	_contract_view.contract_chosen.connect(_on_contract_chosen)
	_node_option_view.option_submitted.connect(_on_node_option_submitted)
	_weapon_reselect_view.continued.connect(_on_weapon_reselect_continued)
	start_run(start_seed)


func start_run(seed_value: int) -> void:
	_discard_room()
	_route = RouteGenerator.generate(seed_value)
	_run_state = RunState.new(seed_value)
	_offered = []
	_awaiting_contract = false
	_awaiting_node_option = false
	_awaiting_weapon_reselect = false
	_awaiting_restart = false
	_restart_grace_ticks = 0
	_contract_view.visible = false
	_node_option_view.visible = false
	_weapon_reselect_view.visible = false
	_message.visible = false
	_show_map()


## 只放行地图相邻规则允许、且本轮可进入的节点。
func select_node(floor_index: int, node_index: int) -> bool:
	var entry := RouteGenerator.node_at(_route, floor_index, node_index)
	if entry.is_empty() or not PLAYABLE_TYPES.has(entry.get("type")):
		return false
	_selection_accepted = false
	if not _route_view.select_node(floor_index, node_index):
		return false
	return _selection_accepted


func choose_contract(index: int) -> bool:
	if not _awaiting_contract:
		return false
	return _contract_view.choose(index) and not _awaiting_contract


func get_run_state() -> RunState:
	return _run_state


func get_route() -> Array:
	return _route


func get_current_room() -> BattleRoom:
	return _room


func is_awaiting_contract() -> bool:
	return _awaiting_contract


func is_awaiting_node_option() -> bool:
	return _awaiting_node_option


func is_awaiting_weapon_reselect() -> bool:
	return _awaiting_weapon_reselect


func continue_weapon_reselect() -> bool:
	if not _awaiting_weapon_reselect:
		return false
	return _weapon_reselect_view.submit_continue() and not _awaiting_weapon_reselect


func submit_node_option_primary() -> bool:
	if not _awaiting_node_option:
		return false
	return _node_option_view.submit_primary() and not _awaiting_node_option


func submit_node_option_leave() -> bool:
	if not _awaiting_node_option:
		return false
	return _node_option_view.submit_leave() and not _awaiting_node_option


func get_offered_contracts() -> Array:
	return _offered.duplicate()


func is_awaiting_restart() -> bool:
	return _awaiting_restart


func get_message_text() -> String:
	return _message_label.text if _message.visible else ""


func _physics_process(_delta: float) -> void:
	if _restart_grace_ticks > 0:
		_restart_grace_ticks -= 1


func _input(event: InputEvent) -> void:
	if not _awaiting_restart or _restart_grace_ticks > 0 or not _is_press(event):
		return
	get_viewport().set_input_as_handled()
	start_run(_run_state.seed_value)


func _on_node_selected(floor_index: int, node_index: int) -> void:
	var type: String = RouteGenerator.node_at(_route, floor_index, node_index).get("type", "")
	if not PLAYABLE_TYPES.has(type) or not _run_state.advance_to(floor_index, node_index, type):
		if (
			not _run_state.is_battle_in_progress()
			and not _awaiting_contract
			and not _awaiting_node_option
			and not _awaiting_weapon_reselect
		):
			_show_map()
		return
	_selection_accepted = true
	_route_view.visible = false
	if COMBAT_TYPES.has(type):
		_enter_battle(type)
	else:
		_enter_node_option(type)


func _enter_node_option(node_type: String) -> void:
	if not _run_state.begin_node_option():
		_show_map()
		return
	_awaiting_node_option = true
	_node_option_view.show_option(node_type, _run_state)


func _on_node_option_submitted(action: String) -> void:
	if not _awaiting_node_option:
		return
	var accepted := false
	match action:
		NodeOptionView.ACTION_BUY:
			accepted = _run_state.commit_shop_purchase()
		NodeOptionView.ACTION_HEAL:
			accepted = _run_state.commit_rest_heal()
		NodeOptionView.ACTION_LEAVE:
			accepted = _run_state.commit_node_leave()
	if not accepted:
		_node_option_view.unlock()
		return
	_awaiting_node_option = false
	_node_option_view.visible = false
	_show_map(true)


func _enter_battle(node_type: String = RouteGenerator.TYPE_COMBAT) -> void:
	_run_state.begin_battle()
	_room = ROOM_SCENE.instantiate() as BattleRoom
	_room.set_node_mode(true)
	_room_slot.add_child(_room)
	_room.parameters.edit("enemy.max_health", int(ENEMY_MAX_HEALTH_BY_TYPE.get(node_type, 3)))
	_room.battle_won.connect(_on_battle_won)
	_room.battle_lost.connect(_on_battle_lost)
	_clear_room_input()
	var player := _room.get_player()
	player.apply_run_marks(RunBuild.merge([], _run_state.selected_marks))
	player.set_health(_run_state.health)


func _on_battle_won() -> void:
	if not _run_state.report_battle_result(true, _room.get_player().get_health()):
		return
	_freeze_room()
	if _run_state.is_weapon_reselect_pending():
		_awaiting_weapon_reselect = true
		_weapon_reselect_view.show_reselect(_run_state)
		return
	if _run_state.is_run_completed():
		_discard_room()
		_show_summary()
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d" % [_run_state.seed_value, _run_state.reward_index])
	_offered = ContractDraft.draw(_catalog, _run_state.pity_offset_permille, rng)
	# 怜悯在玩家选择前结算，重开界面不会重掷或再次累加。
	_run_state.apply_pity_update(ContractDraft.next_offset(_run_state.pity_offset_permille, _offered))
	_awaiting_contract = true
	_contract_view.show_contracts(_offered)


func _on_contract_chosen(contract_id: String) -> void:
	if not _awaiting_contract:
		return
	for contract: Dictionary in _offered:
		if contract.get("id") != contract_id:
			continue
		var marks: Array = [contract["mark"].duplicate(true)]
		if contract.get("negative_mark") is Dictionary:
			marks.append(contract["negative_mark"].duplicate(true))
		if not _run_state.claim_reward(_run_state.pending_reward_id(), marks):
			return
		_awaiting_contract = false
		_offered = []
		_contract_view.visible = false
		_discard_room()
		_show_map(true)
		return


func _on_weapon_reselect_continued() -> void:
	if not _awaiting_weapon_reselect:
		return
	if not _run_state.commit_weapon_reselect():
		_weapon_reselect_view.unlock()
		return
	_awaiting_weapon_reselect = false
	_weapon_reselect_view.visible = false
	_discard_room()
	_show_map(true)


func _on_battle_lost() -> void:
	if not _run_state.report_battle_result(false, _room.get_player().get_health()):
		return
	_freeze_room()
	_show_message(DEFEAT_TEXT)
	_awaiting_restart = true
	_restart_grace_ticks = RESTART_GRACE_TICKS


func _show_map(arm_grace: bool = false) -> void:
	_route_view.show_route(_route, _run_state.current_position(), PLAYABLE_TYPES)
	if arm_grace:
		_route_view.arm_input_grace()
	if _is_slice_end():
		_show_summary()


## 下一个可走节点本轮不可玩（或已无节点）时，本轮试玩到此结束。
func _is_slice_end() -> bool:
	var position := _run_state.current_position()
	var next_floor: int = position["floor_index"]
	var next_node: int = position["node_index"] + 1
	if next_floor < 0:
		next_floor = 0
		next_node = 0
	elif next_node >= RouteGenerator.NODES_PER_FLOOR:
		next_floor += 1
		next_node = 0
	var entry := RouteGenerator.node_at(_route, next_floor, next_node)
	return entry.is_empty() or not PLAYABLE_TYPES.has(entry.get("type"))


func get_summary_text() -> String:
	var lines: Array[String] = [SUMMARY_TITLE, "", SUMMARY_MARKS_TITLE]
	var marks := RunBuild.merge([], _run_state.selected_marks)
	if marks.is_empty():
		lines.append(SUMMARY_NO_MARKS)
	for mark: Dictionary in marks:
		lines.append(ContractView.describe_mark(mark))
	lines.append("")
	lines.append(SUMMARY_FOOTER)
	return "\n".join(lines)


func _show_summary() -> void:
	_clear_room_input()
	_route_view.visible = false
	_show_message(get_summary_text())
	_awaiting_restart = true
	_restart_grace_ticks = RESTART_GRACE_TICKS


func _show_message(text: String) -> void:
	_message_label.text = text
	_message.visible = true


## 停住房间推进，菜单期间的按键与触点不会进入玩家输入。
func _freeze_room() -> void:
	_clear_room_input()
	_room.process_mode = Node.PROCESS_MODE_DISABLED


func _discard_room() -> void:
	if _room == null:
		return
	_clear_room_input()
	_room_slot.remove_child(_room)
	_room.queue_free()
	_room = null


func _clear_room_input() -> void:
	if _room == null:
		return
	var source := _room.get_player().get_input_source() as DeviceInputSource
	if source == null:
		return
	source.clear_touch_state()
	# 点菜单的鼠标左键可能仍按着，松开前不算作攻击。
	source.mouse_attack_requires_release = Input.is_action_pressed("attack_mouse")


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		return event.pressed
	return false
