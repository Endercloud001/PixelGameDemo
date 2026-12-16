class_name RunController
extends Control

signal terminal_receipt_saved(save_record: Dictionary)

## 一局流程：主界面 → 栏位选择 → 地图。结算后可同种子重开或返回主界面。
##
## 每场战斗都实例化新的房间；切换界面或房间时清掉旧触点与鼠标攻击按住，
## 菜单点击不会变成战斗里的攻击按下沿。

const ROOM_SCENE := preload("res://scenes/rooms/room_01_scale2x.tscn")
const CHIMERA_RIG_META := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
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
	RouteGenerator.TYPE_COMBAT: 30,
	RouteGenerator.TYPE_ELITE: 50,
	RouteGenerator.TYPE_BOSS: 90,
}
## 显示失败或结算后先忽略输入这么多 tick，避免触屏补发的模拟鼠标事件立刻触发重开。
const RESTART_GRACE_TICKS := SettlementView.RETURN_TICKS
const DEFEAT_TEXT := "战斗失败"
const VICTORY_TITLE := "通关胜利"
const SUMMARY_TITLE := "本轮试玩结束"
const SUMMARY_MARKS_TITLE := "累计印记："
const SUMMARY_NO_MARKS := "无"
const NORMAL_FRAME_COLOR := Color(0.1, 0.09, 0.13, 1)
const FOCUS_FRAME_COLOR := Color(1.0, 0.95, 0.55, 1)

var _catalog: Array = []
var _route: Array = []
var _run_state: RunState
var _battle_frame_start_usec := 0
var _battle_frame_counts := PackedInt32Array()
var _battle_state_sample_usec := 0
var _room: BattleRoom
var _offered: Array = []
var _awaiting_contract := false
var _awaiting_node_option := false
var _awaiting_shop := false
var _awaiting_rest := false
var _awaiting_event := false
var _awaiting_minigame := false
var _awaiting_event_contract := false
var _minigame_session: MinigameSession
var _minigame_contracts: Array = []
var _awaiting_weapon_reselect := false
var _awaiting_restart := false
var _restart_grace_ticks := 0
var _selection_accepted := false
var _total_run_seconds: float = 0.0
var _battle_seconds: float = 0.0
var _non_battle_seconds: float = 0.0
var _timing_frozen := false
var _background_paused := false
var _advancing_node := false
var _save_root := "user://"
var _save_store: SaveStore
var _slot_index := -1
var _run_id := ""
var _resume_phase := RunSaveCodec.MAP
var _revision := 0
var _checkpoint_dirty := false
var _lifecycle_write_attempted := false
var _checkpoint_error: Error = OK
var _resume_error := ""
var _settlement: SettlementCoordinator
var _settlement_text := ""
var _settlement_view: SettlementView

@onready var _tech_tree_view := TechTreeView.new()

@onready var _title_view: TitleView = $TitleView
@onready var _slot_view: SaveSlotView = $SaveSlotView
@onready var _route_view: RouteView = $RouteView
@onready var _contract_view: ContractView = $ContractView
@onready var _node_option_view: NodeOptionView = $NodeOptionView
@onready var _shop_view: ShopView = $ShopView
@onready var _rest_view: RestView = $RestView
@onready var _event_view: EventView = $EventView
@onready var _minigame_view: MinigameView = $MinigameView
@onready var _weapon_reselect_view: WeaponReselectView = $WeaponReselectView
@onready var _room_slot: Node2D = $RoomSlot
@onready var _message: CanvasLayer = $Message
@onready var _message_label: Label = $Message/Label
@onready var _message_background: ColorRect = $Message/Background
@onready var _restart_same_seed_button: ColorRect = $Message/RestartSameSeedButton
@onready var _restart_button_label: Label = $Message/RestartSameSeedButton/Fill/Label
@onready var _return_title_button: ColorRect = $Message/ReturnTitleButton


func _ready() -> void:
	if OS.has_feature("android") and OS.is_debug_build():
		var marker := "user://staff_load_smoke.once"
		if FileAccess.file_exists(marker) and DirAccess.remove_absolute(marker) == OK:
			# Only the debuggable APK can be armed through adb run-as.
			hide()
			add_sibling.call_deferred(load("res://scripts/demo/staff_load_smoke.gd").new())
			queue_free()
			return
		RenderingServer.frame_post_draw.connect(_record_battle_frame)
	_settlement_view = SettlementView.new()
	_message.add_child(_settlement_view)
	UiFont.apply_tree(_message)
	UiFont.apply_emphasis(_message_label)
	EconomyRules.rules()
	ShopRules.rules()
	ShopItems.items()
	EventCatalog.events()
	_catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	_route_view.node_selected.connect(_on_node_selected)
	_route_view.get_node("SeedInput").hide()
	_route_view.get_node("SeedSubmit").hide()
	_tech_tree_view.name = "TechTreeView"
	_tech_tree_view.layer = _title_view.layer
	_tech_tree_view.hide()
	add_child(_tech_tree_view)
	_tech_tree_view.back_requested.connect(_show_title)
	_title_view.tech_tree_requested.connect(_show_tech_tree)
	_title_view.settings_requested.connect(_show_settings)
	_title_view.start_requested.connect(_show_slots)
	_title_view.reset_confirmed.connect(_on_reset_meta_confirmed)
	_slot_view.back_requested.connect(_show_title)
	_slot_view.start_requested.connect(_on_new_slot_requested)
	_slot_view.resume_requested.connect(_on_resume_slot_requested)
	_slot_view.abandon_requested.connect(_on_abandon_slot_requested)
	_contract_view.contract_chosen.connect(_on_contract_chosen)
	_node_option_view.option_submitted.connect(_on_node_option_submitted)
	_shop_view.purchase_requested.connect(_on_shop_purchase_requested)
	_shop_view.purify_requested.connect(_on_shop_purify_requested)
	_shop_view.refresh_requested.connect(_on_shop_refresh_requested)
	_shop_view.leave_requested.connect(_on_shop_leave_requested)
	_rest_view.draft_requested.connect(submit_rest_draft)
	_rest_view.heal_requested.connect(submit_rest_heal)
	_rest_view.enhance_requested.connect(submit_rest_enhance)
	_rest_view.leave_requested.connect(submit_rest_leave)
	_event_view.choice_requested.connect(submit_event_choice)
	_event_view.lethal_confirmed.connect(confirm_event_lethal)
	_event_view.lethal_cancelled.connect(cancel_event_lethal)
	_event_view.result_closed.connect(leave_event_result)
	_minigame_view.score_finished.connect(finish_event_minigame)
	_minigame_view.reward_confirmed.connect(confirm_event_minigame_reward)
	_minigame_view.top_reward_chosen.connect(choose_event_top_reward)
	_minigame_view.abandoned.connect(abandon_event_minigame)
	_weapon_reselect_view.submitted.connect(_on_weapon_reselect_submitted)
	_restart_same_seed_button.gui_input.connect(_on_restart_same_seed_input)
	_return_title_button.gui_input.connect(_on_return_title_input)
	for button: ColorRect in [_restart_same_seed_button, _return_title_button]:
		button.focus_entered.connect(_update_restart_button_focus_visual.bind(button))
		button.focus_exited.connect(_update_restart_button_focus_visual.bind(button))
	terminal_receipt_saved.connect(_on_terminal_receipt_saved)
	_settlement = SettlementCoordinator.new(_save_root, {}, RunSaveCodec.validation_error)
	_show_title()


func _show_settings() -> void:
	var settings := preload("res://scenes/ui/touch_settings.tscn").instantiate() as TouchSettings
	_title_view.get_node("Main").hide()
	_title_view.add_child(settings)
	settings.bind_codex(_settlement, true)
	settings.menu_toggled.connect(func():
		if not settings.is_menu_open():
			settings.hide()
			settings.queue_free()
			_title_view.get_node("Main").show()
			_title_view.get_node("Main/SettingsButton").grab_focus()
			_title_view.arm_input_grace()
	)
	settings.open_menu()


func _show_tech_tree() -> void:
	_title_view.hide()
	_tech_tree_view.show_tree(_settlement)


func _show_title() -> void:
	_settlement.reconcile()
	_present_title()


func _present_title(error_text: String = "") -> void:
	_reset_run_views()
	_run_state = null
	_save_store = null
	_slot_index = -1
	_run_id = ""
	_route = []
	_tech_tree_view.hide()
	_title_view.coordinator = _settlement
	_title_view.show_title(_settlement.read_meta(), error_text)


func _show_slots() -> void:
	_slot_view.configure_collection(_settlement.read_meta())
	_title_view.hide()
	_slot_view.show_slots(_settlement.reconcile())


func _on_reset_meta_confirmed() -> void:
	var error := _settlement.confirm_reset_meta()
	_settlement.reconcile()
	_present_title("" if error == OK else "重置失败，请重试")


func _on_new_slot_requested(slot_index: int, seed_value: int, weapon_id: String, character: String, skin: String) -> void:
	var slots := _settlement.reconcile()
	if slots[slot_index].status == SettlementCoordinator.SlotStatus.EMPTY:
		var error := start_run(seed_value, slot_index, weapon_id, character, skin)
		if error == OK:
			_route_view.arm_input_grace()
			return
		if _checkpoint_error != OK:
			return
	_slot_view.show_slots(_settlement.reconcile(), "该栏位暂不可用")


func _on_resume_slot_requested(slot_index: int, run_id: String) -> void:
	var slots := _settlement.reconcile()
	var slot := slots[slot_index]
	if slot.status == SettlementCoordinator.SlotStatus.RESUMABLE \
			and slot.archive.envelope["payload"]["run_id"] == run_id \
			and resume_run(slot_index, slot.archive.envelope) == OK:
		return
	_slot_view.show_slots(slots, "读取存档失败，请重试")


func _on_abandon_slot_requested(slot_index: int, run_id: String) -> void:
	var slots := _settlement.reconcile()
	var slot := slots[slot_index]
	var allowed := slot.status == SettlementCoordinator.SlotStatus.CORRUPT and run_id.is_empty()
	if slot.status == SettlementCoordinator.SlotStatus.RESUMABLE:
		allowed = slot.archive.envelope["payload"]["run_id"] == run_id
	if allowed and _settlement.abandon_slot(slot_index) == OK:
		_slot_view.show_slots(_settlement.reconcile())
	else:
		_slot_view.show_slots(_settlement.reconcile(), "清理失败，请重试")


## An unbound run is available for gameplay fixtures.
func start_run(
	seed_value: int, slot_index: int = -1, weapon_id: String = ContractDraft.DEFAULT_WEAPON,
	character: String = "hermo", skin: String = "default",
) -> Error:
	if _checkpoint_error != OK:
		return _checkpoint_error
	if slot_index < -1 or slot_index > 2 or not ContractDraft.is_weapon(weapon_id):
		return ERR_INVALID_PARAMETER
	if slot_index >= 0 and (seed_value < 0 or seed_value > RouteView.MAX_SEED):
		return ERR_INVALID_PARAMETER
	var store := RunSaveCodec.store(_save_root, slot_index) if slot_index >= 0 else null
	var previous: SaveStore.ReadResult = store.read() if store != null else null
	var error := _start_slot_error(previous)
	if error != OK and previous.status != SaveStore.Status.IO_ERROR:
		return error
	var meta := _settlement.read_meta()
	var payload: Dictionary = meta.envelope.get("payload", {})
	var owned: Array = payload.get("unlocked_nodes", [])
	if skin not in CharacterSkinCatalog.available_skins(character, owned):
		return ERR_INVALID_PARAMETER
	var skins: Dictionary = payload.get("collection_prefs", {}).get("character_skins", {}).duplicate()
	if skins.get(character, "default") != skin:
		skins[character] = skin
		var pref_error := _settlement.update_collection_prefs({"character_skins": skins})
		if pref_error != OK:
			return pref_error
	_reset_run_views()
	_slot_index = slot_index
	_save_store = store
	_revision = _start_slot_revision(previous) if error == OK else -1
	_run_id = Crypto.new().generate_random_bytes(16).hex_encode()
	var nodes := TechTree.new().gameplay_snapshot(owned)
	_run_state = RunState.new(seed_value, [], weapon_id, nodes)
	_run_state.character_id = character
	_run_state.skin_id = skin
	_route = _run_state.get_route()
	_route_view.set_seed_text(str(seed_value))
	_resume_phase = RunSaveCodec.MAP
	_show_map()
	_checkpoint(RunSaveCodec.MAP)
	return _checkpoint_error


func _reset_run_views() -> void:
	_discard_room()
	_offered = []
	_awaiting_contract = false
	_awaiting_node_option = false
	_awaiting_shop = false
	_awaiting_rest = false
	_awaiting_event = false
	_awaiting_minigame = false
	_awaiting_event_contract = false
	_minigame_session = null
	_minigame_contracts = []
	_awaiting_weapon_reselect = false
	_awaiting_restart = false
	_restart_grace_ticks = 0
	_total_run_seconds = 0.0
	_battle_seconds = 0.0
	_non_battle_seconds = 0.0
	_timing_frozen = false
	_checkpoint_dirty = false
	_lifecycle_write_attempted = false
	_checkpoint_error = OK
	_resume_error = ""
	_settlement_text = ""
	_title_view.hide()
	_slot_view.hide()
	_hide_run_views()
	_message.visible = false
	_settlement_view.hide()
	_set_restart_buttons_visible(false)


func _hide_run_views() -> void:
	_route_view.visible = false
	_contract_view.visible = false
	_node_option_view.visible = false
	_shop_view.visible = false
	_rest_view.visible = false
	_event_view.visible = false
	_minigame_view.hide_all()
	_weapon_reselect_view.visible = false


## Inject a separate archive directory before entering the scene.
func set_save_root(path: String) -> void:
	_save_root = path
	if _settlement != null:
		_settlement = SettlementCoordinator.new(_save_root, {}, RunSaveCodec.validation_error)


## A terminal receipt belongs to the settlement caller (ERR_BUSY).
## On any failure the running scene remains intact.
func resume_run(slot_index: int, save_record: Dictionary) -> Error:
	if _checkpoint_error != OK:
		return _checkpoint_error
	var decoded := RunSaveCodec.decode(save_record, slot_index)
	if decoded["error"] != OK:
		_resume_error = decoded["field"]
		return decoded["error"]
	var payload: Dictionary = decoded["payload"]
	_reset_run_views()
	_slot_index = slot_index
	_save_store = RunSaveCodec.store(_save_root, slot_index)
	_revision = decoded["revision"]
	_run_id = payload["run_id"]
	_resume_phase = payload["resume_phase"]
	_run_state = decoded["state"]
	_route = _run_state.get_route()
	_offered = payload["offered_contracts"]
	var timing: Dictionary = payload["timing"]
	_total_run_seconds = timing["total_seconds"]
	_battle_seconds = timing["battle_seconds"]
	_non_battle_seconds = timing["non_battle_seconds"]
	_route_view.set_seed_text(str(_run_state.seed_value))
	_show_checkpoint()
	return OK


func _show_checkpoint() -> void:
	match _resume_phase:
		RunSaveCodec.MAP:
			_present_map(true)
		RunSaveCodec.CONTRACT_DRAFT:
			_awaiting_contract = true
			# 恢复旧候选不推定历史遇见，也不在迁移读取时写档。
			_contract_view.show_contracts(_offered, _run_state)
		RunSaveCodec.SHOP, RunSaveCodec.REST, RunSaveCodec.EVENT_CHOICE, \
				RunSaveCodec.EVENT_LETHAL_CONFIRM, RunSaveCodec.EVENT_RESULT:
			_show_node_option(_run_state.current_node_type())
		RunSaveCodec.WEAPON_RESELECT:
			_awaiting_weapon_reselect = true
			_weapon_reselect_view.show_reselect(_run_state)
		RunSaveCodec.TERMINAL_RECEIPT:
			_present_summary()


func get_resume_error() -> String:
	return _resume_error


func get_checkpoint_error() -> Error:
	return _checkpoint_error


func retry_checkpoint() -> Error:
	if _checkpoint_error == OK:
		return OK
	return _flush_checkpoint()


func _checkpoint(phase: String) -> void:
	_resume_phase = phase
	if _save_store == null:
		return
	_checkpoint_dirty = true
	_lifecycle_write_attempted = false
	_flush_checkpoint()


func _flush_checkpoint() -> Error:
	var error := _write_checkpoint()
	var was_blocked := _checkpoint_error != OK
	_checkpoint_error = error
	if error != OK:
		_hide_run_views()
		_show_message("保存失败（%d）" % error)
		_message_background.mouse_filter = Control.MOUSE_FILTER_STOP
		_restart_button_label.text = "重试"
		_restart_same_seed_button.show()
		_restart_same_seed_button.grab_focus()
	elif was_blocked:
		_message_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_restart_button_label.text = "同种子重开"
		_message.hide()
		_set_restart_buttons_visible(false)
		_show_checkpoint()
	return error


func _write_checkpoint() -> Error:
	# Retry the initial read if the archive was inaccessible when the run was created.
	if _revision < 0:
		var previous := _save_store.read()
		var read_error := _start_slot_error(previous)
		if read_error != OK:
			return read_error
		_revision = _start_slot_revision(previous)
	var terminal := _resume_phase == RunSaveCodec.TERMINAL_RECEIPT
	var record := RunSaveCodec.encode(
		_slot_index, _run_id, _resume_phase, _revision + 1,
		_run_state, _offered, get_timing_stats(), get_summary_text() if terminal else "",
	)
	var error := _save_store.write(record)
	if error == OK:
		_revision += 1
		_checkpoint_dirty = false
		if terminal:
			terminal_receipt_saved.emit.call_deferred(record)
	return error


static func _start_slot_error(previous: SaveStore.ReadResult) -> Error:
	if previous == null:
		return OK
	match previous.status:
		SaveStore.Status.OK:
			if previous.envelope["payload"]["resume_phase"] == RunSaveCodec.TERMINAL_RECEIPT:
				return ERR_BUSY
		SaveStore.Status.IO_ERROR:
			return previous.error
		SaveStore.Status.FUTURE_VERSION:
			return ERR_UNAVAILABLE
		SaveStore.Status.CORRUPT:
			return ERR_FILE_CORRUPT
	return OK


static func _start_slot_revision(previous: SaveStore.ReadResult) -> int:
	if previous != null and previous.status == SaveStore.Status.OK:
		return previous.envelope["revision"]
	return 0


## 首层普通战斗按 `hash("seed:battle:floor:node")` 确定性生成 1–2 怪组合，
## 精英/Boss 使用专属原型，行为与参数保持阶段 2 基线 100% 不变。
##
## 第 2、3 层按 `EnemyWaveCatalog` 的三大家族目录生成：普通战 1–2 只覆盖
## 追击与远程组合，精英战一只冲撞精英。幻想与类人 Boss 也由目录下发。
## 机器人 Boss 的召唤批次由房间管理。
static func battle_wave_kinds(
	seed_value: int, floor_index: int, node_index: int, node_type: String,
	route_variant: String = "",
) -> Array[String]:
	if floor_index <= 0:
		return _floor_one_wave_kinds(seed_value, floor_index, node_index, node_type)
	var plan := EnemyWaveCatalog.wave_for(
		seed_value, floor_index, node_index, node_type, route_variant
	)
	if plan.is_empty():
		return _kind_list([Enemy.KIND_CHASER])
	return _kind_list(plan["kinds"])


static func _floor_one_wave_kinds(
	seed_value: int, floor_index: int, node_index: int, node_type: String
) -> Array[String]:
	match node_type:
		RouteGenerator.TYPE_ELITE:
			return _kind_list([Enemy.KIND_ELITE])
		RouteGenerator.TYPE_BOSS:
			return _kind_list([Enemy.KIND_CHIMERA_BOSS])
	var roll := absi(hash("%d:battle:%d:%d" % [seed_value, floor_index, node_index]))
	match roll % 3:
		0:
			return _kind_list([Enemy.KIND_CHASER])
		1:
			return _kind_list([Enemy.KIND_CHASER, Enemy.KIND_PLANT])
		_:
			return _kind_list([Enemy.KIND_PLANT, Enemy.KIND_CHASER])


## 与 `battle_wave_kinds()` 槽位对齐的实例配置；无目录计划时返回空数组。
##
## 第 2、3 层普通/精英战从这里拿到家族外观与参数，随 `configure_wave()` 一次
## 下发给房间；同一次进战的 kinds / profiles 由同一份确定性计划推出。
static func battle_wave_profiles(
	seed_value: int, floor_index: int, node_index: int, node_type: String,
	route_variant: String = "",
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if floor_index <= 0:
		return result
	var plan := EnemyWaveCatalog.wave_for(
		seed_value, floor_index, node_index, node_type, route_variant
	)
	for profile: Variant in plan.get("profiles", []):
		if profile is Dictionary:
			result.append(profile)
	return result


static func battle_contact_damage(floor_index: int, node_type: String) -> int:
	if floor_index == 0 and node_type in [RouteGenerator.TYPE_ELITE, RouteGenerator.TYPE_BOSS]:
		return 15
	return 10


## 进战主题：按当前节点坐标读取既有 `route.variant`。二层映射到
## `fantasy_beast` / `robot` 主题；首层与三层（空变体）以及未知值都使用默认主题。
## 只切换视觉，碰撞布局与存档格式（schema 2 / route 1）都不变。
static func battle_theme_id(route: Array, floor_index: int, node_index: int) -> String:
	var entry := RouteGenerator.node_at(route, floor_index, node_index)
	return RoomTheme.from_variant(str(entry.get("variant", "")))


static func _kind_list(kinds: Array) -> Array[String]:
	var result: Array[String] = []
	for kind: Variant in kinds:
		result.append(str(kind))
	return result


## 只放行地图相邻规则允许、且本轮可进入的节点。
func select_node(floor_index: int, node_index: int) -> bool:
	if _checkpoint_error != OK:
		return false
	var entry := RouteGenerator.node_at(_route, floor_index, node_index)
	if entry.is_empty() or not PLAYABLE_TYPES.has(entry.get("type")):
		return false
	_selection_accepted = false
	if not _route_view.select_node(floor_index, node_index):
		return false
	return _selection_accepted


func choose_contract(index: int) -> bool:
	if _checkpoint_error != OK or not _awaiting_contract:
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


func is_awaiting_shop() -> bool:
	return _awaiting_shop


func get_shop_view() -> ShopView:
	return _shop_view


func is_awaiting_rest() -> bool:
	return _awaiting_rest


func get_rest_view() -> RestView:
	return _rest_view


func is_awaiting_event() -> bool:
	return _awaiting_event


func get_event_view() -> EventView:
	return _event_view


func is_awaiting_minigame() -> bool:
	return _awaiting_minigame


func is_awaiting_event_contract() -> bool:
	return _awaiting_event_contract


func get_event_minigame_view() -> MinigameView:
	return _minigame_view


## 本次事件内小游戏顶档抽到的三张契约（仅进程内，不写存档）。
func get_event_contracts() -> Array:
	return _minigame_contracts.duplicate()


func get_event_minigame_session() -> MinigameSession:
	return _minigame_session


## 事件选项入口：小游戏 choice 在扣费与结算前被分流为进程内原子子步骤。
##
## 普通 choice 仍走 `RunState.submit_event_choice`；小游戏 choice 只打开会话，
## 存档相位保持 `event_choice`，直到玩家最终确认奖励才一次写 `event_result`。
func submit_event_choice(index: int) -> bool:
	if _checkpoint_error != OK or not _awaiting_event or _awaiting_minigame \
			or _awaiting_event_contract:
		return false
	var choices := _run_state.event_choices()
	if index < 0 or index >= choices.size():
		return false
	var choice: Dictionary = choices[index]
	if not _run_state.event_choice_block_reason(choice).is_empty():
		return false
	if not _run_state.event_choice_minigame(choice).is_empty():
		return _start_event_minigame(index)
	match _run_state.submit_event_choice(index):
		RunState.EventChoiceStatus.CONFIRM_LETHAL:
			_event_view.show_lethal_confirmation(index)
			_checkpoint(RunSaveCodec.EVENT_LETHAL_CONFIRM)
		RunState.EventChoiceStatus.SETTLED:
			if choice["is_free"] and not _run_state.event_result_has_effects():
				_finish_event()
			else:
				_event_view.show_result()
				_checkpoint(RunSaveCodec.EVENT_RESULT)
		_:
			return false
	return true


## 打开小游戏会话；不写档、不推进相位，冷启仍是同一 `event_choice`。
func _start_event_minigame(index: int) -> bool:
	var choice: Dictionary = _run_state.event_choices()[index]
	var minigame := _run_state.event_choice_minigame(choice)
	var panel := MinigameRegistry.create(str(minigame.get("id", "")))
	if panel == null:
		return false
	_minigame_session = MinigameSession.create(
		_run_state.current_event(), choice, index, _run_state.seed_value,
		_run_state.floor_index, _run_state.node_index, _run_state.weapon_id,
	)
	_minigame_contracts = []
	_awaiting_event_contract = false
	_awaiting_minigame = true
	_event_view.visible = false
	_minigame_view.show_minigame(_minigame_session, panel)
	return true


## 小游戏面板上报成绩：定档后展示保底/中档奖励或顶档二选一。
func finish_event_minigame(score: int) -> bool:
	if _checkpoint_error != OK or not _awaiting_event or not _awaiting_minigame \
			or _minigame_session == null or _minigame_session.resolved() or score < 0:
		return false
	var choice := _current_minigame_choice()
	if choice.is_empty():
		return false
	var tier_index := EventCatalog.minigame_tier_index(choice, score)
	if tier_index < 0:
		return false
	var minigame := _run_state.event_choice_minigame(choice)
	var tier: Dictionary = minigame["tiers"][tier_index]
	_minigame_session.score = score
	_minigame_session.tier_index = tier_index
	if tier.has("top"):
		var nominal := EventCatalog.minigame_top_cash(choice)
		_minigame_view.show_top_choice(nominal, _run_state.event_cash_preview(nominal))
	else:
		_minigame_view.show_reward(_reward_lines(tier))
	return true


## 保底/中档的最终确认；`core` 提交唯一一次写 `event_result`。
func confirm_event_minigame_reward() -> bool:
	if _checkpoint_error != OK or not _awaiting_minigame or _minigame_session == null \
			or not _minigame_session.resolved():
		return false
	if not _minigame_session.top_branch.is_empty():
		return false
	return _commit_event_minigame("", {})


## 顶档二选一：现金立即结算；契约分支选定后才抽三张并交给 `ContractView`。
func choose_event_top_reward(branch: String) -> bool:
	if _checkpoint_error != OK or not _awaiting_minigame or _minigame_session == null \
			or not _minigame_session.resolved() or not _minigame_session.top_branch.is_empty():
		return false
	var choice := _current_minigame_choice()
	if choice.is_empty():
		return false
	var tier := EventCatalog.minigame_tier(choice, _minigame_session.score)
	if not tier.has("top"):
		return false
	if branch == "cash":
		_minigame_session.top_branch = "cash"
		return _commit_event_minigame("cash", {})
	if branch != "contract":
		return false
	# 复用战后三选一的抽牌与 UI，但不写 `contract_draft` 相位、不读写战斗怜悯。
	_minigame_contracts = MinigameSession.draw_contracts(_minigame_session, _run_state.run_start_snapshot)
	if _minigame_contracts.size() != ContractDraft.DRAW_SIZE:
		_minigame_contracts = []
		return false
	_minigame_session.contract_candidates = _minigame_contracts.duplicate()
	_minigame_session.top_branch = "contract"
	_minigame_view.visible = false
	_awaiting_event_contract = true
	_show_draft(_minigame_contracts)
	return true


## 放弃小游戏：回到同一事件选项，不消耗选项、不写档。
func abandon_event_minigame() -> bool:
	if not _awaiting_minigame or _awaiting_event_contract:
		return false
	_awaiting_minigame = false
	_awaiting_event_contract = false
	_minigame_session = null
	_minigame_contracts = []
	_minigame_view.hide_all()
	_contract_view.visible = false
	_event_view.visible = true
	_event_view.show_choices()
	return true


func _current_minigame_choice() -> Dictionary:
	if _minigame_session == null:
		return {}
	var choices := _run_state.event_choices()
	var index := _minigame_session.choice_index
	return choices[index] if index >= 0 and index < choices.size() else {}


func _commit_event_minigame(top_branch: String, contract: Dictionary) -> bool:
	var session := _minigame_session
	if session == null:
		return false
	var conflict_confirmed := _contract_view.is_conflict_confirmed()
	if not _run_state.commit_event_minigame(
		session.choice_index, session.score, top_branch, contract, conflict_confirmed
	):
		return false
	_awaiting_minigame = false
	_awaiting_event_contract = false
	_minigame_session = null
	_minigame_contracts = []
	_minigame_view.hide_all()
	_contract_view.visible = false
	_event_view.visible = true
	_event_view.show_result()
	_checkpoint(RunSaveCodec.EVENT_RESULT)
	return true


static func _reward_lines(tier: Dictionary) -> PackedStringArray:
	var result: Variant = tier.get("result", {})
	var lines := PackedStringArray()
	if not result is Dictionary or result.is_empty():
		return lines
	var effects: Dictionary = result
	if effects.has("currency"):
		lines.append("货币 +%d" % int(effects["currency"]))
	if effects.has("heal"):
		lines.append("生命 +%d" % int(effects["heal"]))
	for field: String in ["add_positive", "upgrade_positive", "remove_negative"]:
		if effects.has(field):
			lines.append({
				"add_positive": "获得正面印记", "upgrade_positive": "强化正面印记",
				"remove_negative": "净化负面印记",
			}[field])
	return lines


func cancel_event_lethal() -> bool:
	if _checkpoint_error != OK or not _awaiting_event or not _run_state.cancel_event_lethal():
		return false
	_event_view.show_choices()
	_checkpoint(RunSaveCodec.EVENT_CHOICE)
	return true


func confirm_event_lethal() -> bool:
	if _checkpoint_error != OK or not _awaiting_event or not _run_state.confirm_event_lethal():
		return false
	_finish_event()
	return true


func leave_event_result() -> bool:
	if _checkpoint_error != OK or not _awaiting_event or not _run_state.has_event_result():
		return false
	_finish_event()
	return true


func _finish_event() -> void:
	_awaiting_event = false
	_awaiting_node_option = false
	_awaiting_minigame = false
	_awaiting_event_contract = false
	_minigame_session = null
	_minigame_contracts = []
	_minigame_view.hide_all()
	_event_view.visible = false
	if _run_state.is_run_defeated():
		_route_view.arm_input_grace()
		_show_summary()
	else:
		_show_map(true)


func is_awaiting_weapon_reselect() -> bool:
	return _awaiting_weapon_reselect


func continue_weapon_reselect() -> bool:
	if _checkpoint_error != OK or not _awaiting_weapon_reselect:
		return false
	return _weapon_reselect_view.submit_continue() and not _awaiting_weapon_reselect


func submit_node_option_primary() -> bool:
	if _awaiting_shop:
		return submit_shop_purchase(0)
	if _awaiting_rest:
		return submit_rest_heal()
	if not _awaiting_node_option:
		return false
	return _node_option_view.submit_primary() and not _awaiting_node_option


func submit_node_option_leave() -> bool:
	if _awaiting_shop:
		return submit_shop_leave()
	if _awaiting_rest:
		return submit_rest_leave()
	if _awaiting_event:
		if _awaiting_event_contract:
			# 已进入顶档契约三选一：必须先选一张才能结算。
			return false
		if _awaiting_minigame:
			return abandon_event_minigame()
		if leave_event_result():
			return true
		return submit_event_choice(_run_state.event_free_choice_index())
	if not _awaiting_node_option:
		return false
	return _node_option_view.submit_leave() and not _awaiting_node_option


func submit_rest_draft() -> bool:
	if _checkpoint_error != OK or not _awaiting_rest or not _run_state.begin_rest_draft():
		return false
	_checkpoint(RunSaveCodec.REST)
	if _checkpoint_error == OK:
		_present_rest()
	return true


func _present_rest() -> void:
	var offers := _run_state.rest_contracts()
	if offers.is_empty():
		_rest_view.show_rest(_run_state)
	else:
		_rest_view.hide()
		_awaiting_contract = true
		_show_draft(offers)


func submit_rest_heal() -> bool:
	return _checkpoint_error == OK and _awaiting_rest and _finish_rest_submission(_run_state.commit_rest_heal())


func submit_rest_enhance(mark_index: int) -> bool:
	return _checkpoint_error == OK and _awaiting_rest and _finish_rest_submission(_run_state.commit_rest_enhance(mark_index))


func submit_rest_leave() -> bool:
	return _checkpoint_error == OK and _awaiting_rest and _finish_rest_submission(_run_state.commit_node_leave())


func _finish_rest_submission(accepted: bool) -> bool:
	if not accepted:
		return false
	if _run_state.is_node_option_pending():
		_present_rest()
		_checkpoint(RunSaveCodec.REST)
	else:
		_awaiting_rest = false
		_awaiting_node_option = false
		_rest_view.visible = false
		_show_map(true)
	return accepted


## 购买商店槽位（下标或 item_id）；成功后界面保持驻留等待下一次操作。
func submit_shop_purchase(slot: Variant = 0) -> bool:
	if _checkpoint_error != OK or not _awaiting_shop or not _run_state.can_buy_shop_slot(slot):
		return false
	var index := _run_state.shop_slot_index(slot)
	_shop_view.request_purchase(index)
	return bool(_run_state.shop_slots()[index].get("sold", false))


## 自选净化第 negative_index 个负面印记；成功后界面保持驻留。
func submit_shop_purify(negative_index: int = 0) -> bool:
	return _submit_shop_action(
		func() -> bool: return _run_state.commit_shop_purify(negative_index)
	)


## 花 15 G 重抽整架 6 个槽位；成功后界面保持驻留。
func submit_shop_refresh() -> bool:
	if not _submit_shop_action(func() -> bool: return _run_state.commit_shop_refresh()):
		return false
	_record_shelf()
	return true


## 商店操作共用前置校验、失败解锁与成功回灌；离开需要额外收尾，单独处理。
func _submit_shop_action(action: Callable) -> bool:
	if _checkpoint_error != OK or not _awaiting_shop:
		return false
	if not action.call():
		_shop_view.unlock()
		return false
	_shop_view.refresh_view()
	_checkpoint(RunSaveCodec.SHOP)
	return true


## 主动离开商店并结算节点。只有这一步会解除 RunState 选项阶段锁。
func submit_shop_leave() -> bool:
	if _checkpoint_error != OK or not _awaiting_shop:
		return false
	if not _run_state.commit_node_leave():
		_shop_view.unlock()
		return false
	_awaiting_node_option = false
	_awaiting_shop = false
	_shop_view.visible = false
	_show_map(true)
	return true


func get_offered_contracts() -> Array:
	return _run_state.rest_contracts() if _awaiting_rest else _offered.duplicate(true)


func is_awaiting_restart() -> bool:
	return _awaiting_restart


func get_message_text() -> String:
	return _message_label.text if _message.visible else ""


func get_timing_stats() -> Dictionary:
	return {
		"total_seconds": _total_run_seconds,
		"battle_seconds": _battle_seconds,
		"non_battle_seconds": _non_battle_seconds,
	}


func restart_same_seed() -> bool:
	if _checkpoint_error != OK or not _awaiting_restart or _restart_grace_ticks > 0:
		return false
	if _slot_index >= 0:
		var slot := _settlement.reconcile()[_slot_index]
		_refresh_summary_balance()
		if slot.status != SettlementCoordinator.SlotStatus.EMPTY:
			_message_label.text += "\n该栏位暂不可用"
			_settlement_view.update_report(_settlement_report() + "\n该栏位暂不可用")
			return false
	var error := start_run(_run_state.seed_value, _slot_index, _run_state.initial_weapon_id,
		_run_state.character_id, _run_state.skin_id)
	if error != OK and _awaiting_restart:
		_message_label.text = get_summary_text() + "\n该栏位暂不可用"
		_settlement_view.update_report(_settlement_report() + "\n该栏位暂不可用")
	return error == OK


func return_to_title() -> bool:
	if _checkpoint_error != OK or not _awaiting_restart or _restart_grace_ticks > 0:
		return false
	_show_title()
	return true


func _physics_process(delta: float) -> void:
	if _restart_grace_ticks > 0:
		_restart_grace_ticks -= 1
	if _run_state != null and not _background_paused and not _timing_frozen \
			and not _awaiting_restart and _checkpoint_error == OK:
		_total_run_seconds += delta
		if _is_battle_tick_active():
			_battle_seconds += delta
		else:
			_non_battle_seconds += delta
			if _save_store != null:
				_checkpoint_dirty = true


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED:
			_background_paused = true
			_save_on_lifecycle_event()
		NOTIFICATION_APPLICATION_RESUMED:
			_background_paused = false
			_lifecycle_write_attempted = false
		NOTIFICATION_WM_CLOSE_REQUEST:
			_save_on_lifecycle_event()


func _save_on_lifecycle_event() -> void:
	if _save_store == null or not _checkpoint_dirty or _lifecycle_write_attempted:
		return
	if _advancing_node or _run_state.is_battle_in_progress():
		return
	_lifecycle_write_attempted = true
	_flush_checkpoint()


func _is_battle_tick_active() -> bool:
	return (
		_run_state != null
		and _run_state.is_battle_in_progress()
		and _room != null
		and _room.process_mode != Node.PROCESS_MODE_DISABLED
	)


func _on_node_selected(floor_index: int, node_index: int) -> void:
	if _checkpoint_error != OK or _advancing_node:
		return
	var type: String = RouteGenerator.node_at(_route, floor_index, node_index).get("type", "")
	_advancing_node = true
	var accepted := PLAYABLE_TYPES.has(type) and _run_state.advance_to(floor_index, node_index, type)
	if not accepted:
		_advancing_node = false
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
	_advancing_node = false


func _enter_node_option(node_type: String) -> void:
	if not _run_state.begin_node_option():
		_show_map()
		return
	_show_node_option(node_type)
	match node_type:
		RouteGenerator.TYPE_SHOP:
			_record_shelf()
			_checkpoint(RunSaveCodec.SHOP)
		RouteGenerator.TYPE_REST:
			_checkpoint(RunSaveCodec.REST)
		RouteGenerator.TYPE_EVENT:
			_record_seen("events", [_run_state.current_event().id])
			_checkpoint(RunSaveCodec.EVENT_CHOICE)


func _show_node_option(node_type: String) -> void:
	_awaiting_node_option = true
	_awaiting_shop = false
	_awaiting_rest = false
	_awaiting_event = false
	if node_type == RouteGenerator.TYPE_SHOP:
		_awaiting_shop = true
		_shop_view.show_shop(_run_state)
		return
	if node_type == RouteGenerator.TYPE_REST:
		_awaiting_rest = true
		_present_rest()
		return
	if node_type == RouteGenerator.TYPE_EVENT:
		_awaiting_event = true
		_event_view.show_event(_run_state)
		return
	_node_option_view.show_option(node_type, _run_state)


func _on_shop_purchase_requested(slot_index: int, conflict_confirmed: bool) -> void:
	_submit_shop_action(func() -> bool:
		return _run_state.commit_shop_purchase(slot_index, conflict_confirmed)
	)


func _on_shop_purify_requested(negative_index: int) -> void:
	if not _awaiting_shop:
		return
	submit_shop_purify(negative_index)


func _on_shop_refresh_requested() -> void:
	if not _awaiting_shop:
		return
	submit_shop_refresh()


func _on_shop_leave_requested() -> void:
	if not _awaiting_shop:
		return
	submit_shop_leave()


func _on_node_option_submitted(action: String) -> void:
	if _checkpoint_error != OK or not _awaiting_node_option:
		return
	if _awaiting_shop:
		# 旧 NodeOptionView 接口若被外部误用于商店，仍走驻留商店的真实结算。
		match action:
			NodeOptionView.ACTION_BUY:
				submit_shop_purchase(0)
			NodeOptionView.ACTION_LEAVE:
				submit_shop_leave()
		return
	if _awaiting_rest:
		match action:
			NodeOptionView.ACTION_HEAL:
				submit_rest_heal()
			NodeOptionView.ACTION_LEAVE:
				submit_rest_leave()
		return
	if _awaiting_event:
		if action == NodeOptionView.ACTION_LEAVE:
			submit_node_option_leave()
		return
	var accepted := false
	match action:
		NodeOptionView.ACTION_BUY:
			accepted = _run_state.commit_shop_purchase()
		NodeOptionView.ACTION_LEAVE:
			accepted = _run_state.commit_node_leave()
	if not accepted:
		_node_option_view.unlock()
		return
	_awaiting_node_option = false
	_node_option_view.visible = false
	_show_map(true)


func _record_seen(chapter: String, ids: Array) -> void:
	# 无栏位的演示与烟测不写玩家的局外存档。
	if _slot_index >= 0 and not ids.is_empty():
		_settlement.record_encounters({chapter: ids})


func _on_wave_spawned(enemies: Array[Enemy], robot_boss: bool) -> void:
	var ids := []
	if robot_boss:
		ids.append(CodexCatalog.ROBOT_BOSS)
	for enemy in enemies:
		ids.append(enemy.get_profile().get("id", enemy.get_kind()))
	_record_seen("enemies", ids)


func _show_draft(offers: Array) -> void:
	_contract_view.show_contracts(offers, _run_state)
	var ids := []
	for offer: Dictionary in offers:
		ids.append(ContractDraft.tier_family(offer.id))
	_record_seen("contracts", ids)


func _record_shelf() -> void:
	var ids := []
	for slot: Variant in _run_state.shop_slots():
		if slot is Dictionary and slot.category == ShopInventory.CATEGORY_CONTRACT and not slot.sold:
			ids.append(ContractDraft.tier_family(slot.item_id))
	_record_seen("contracts", ids)


func _enter_battle(node_type: String = RouteGenerator.TYPE_COMBAT) -> void:
	_run_state.begin_battle()
	var floor_index := _run_state.floor_index
	var node_index := _run_state.node_index
	# 进战按当前节点坐标读取既有 route.variant：二层决定主题与敌群家族。
	var route_entry := RouteGenerator.node_at(_route, floor_index, node_index)
	var route_variant := str(route_entry.get("variant", ""))
	_room = ROOM_SCENE.instantiate() as BattleRoom
	_room.wave_spawned.connect(_on_wave_spawned)
	_room.set_node_mode(true)
	# 进战按当前节点坐标读取既有 route.variant，切换二层共享地形主题外观。
	_room.configure_scene_theme(battle_theme_id(_route, floor_index, node_index))
	if floor_index == RouteGenerator.FLOOR_2_INDEX and node_type == RouteGenerator.TYPE_BOSS \
			and route_variant == RouteGenerator.VARIANT_ROBOT:
		_room.configure_robot_boss()
	else:
		var kinds := battle_wave_kinds(
			_run_state.seed_value, floor_index, node_index, node_type, route_variant
		)
		var profiles := battle_wave_profiles(
			_run_state.seed_value, floor_index, node_index, node_type, route_variant
		)
		if node_type == RouteGenerator.TYPE_BOSS and floor_index < RouteGenerator.FLOOR_COUNT - 1:
			if profiles.is_empty():
				profiles.append({})
			profiles[0]["modular_rig_meta"] = CHIMERA_RIG_META
		_room.configure_wave(kinds, [], profiles)
	_room_slot.add_child(_room)
	_room.get_node("TouchControls/Settings").bind_codex(_settlement)
	_room.parameters.edit(
		"enemy.max_health", int(ENEMY_MAX_HEALTH_BY_TYPE.get(node_type, 30))
	)
	_room.parameters.edit(
		"enemy.contact_damage", battle_contact_damage(floor_index, node_type)
	)
	_room.battle_won.connect(_on_battle_won)
	_room.battle_lost.connect(_on_battle_lost)
	_clear_room_input()
	var player := _room.get_player()
	player.equip_weapon(_run_state.weapon_id)
	player.apply_character_skin(_run_state.character_id, _run_state.skin_id)
	# 先让印记刷新有效最大生命，再写入跨房间生命，避免新上限提升被旧上限截断。
	player.apply_run_marks(RunBuild.merge([], _run_state.all_marks()))
	player.set_health(_run_state.health)
	# 每层锁血次数与赐福随本场战斗注入，同层下一场由败/胜写回剩余次数。
	player.set_last_stand_charges(_run_state.last_stand_charges)
	player.apply_run_benedictions(_run_state.owned_benedictions)
	var opening_guard_multiplier := 1.0
	if _run_state.has_benediction(RunState.BENEDICTION_OPENING_SURGE):
		var opening_effect := ShopItems.benediction_effect(RunState.BENEDICTION_OPENING_SURGE)
		opening_guard_multiplier = float(opening_effect.get("amount", 1.0))
	player.set_opening_guard_damage_multiplier(opening_guard_multiplier)
	player.apply_battle_supplements(_run_state.active_supplements)
	if OS.has_feature("android") and OS.is_debug_build():
		_battle_frame_counts.clear()
		_battle_frame_start_usec = Time.get_ticks_usec()
		_battle_state_sample_usec = 0


func _record_battle_frame() -> void:
	if _battle_frame_start_usec == 0:
		return
	var now := Time.get_ticks_usec()
	var second := floori((now - _battle_frame_start_usec) / 1000000.0)
	if second >= _battle_frame_counts.size():
		_battle_frame_counts.resize(second + 1)
	_battle_frame_counts[second] += 1
	if now - _battle_state_sample_usec >= 60000 and _room != null:
		_battle_state_sample_usec = now
		_log_battle_state()


func _log_battle_state() -> void:
	var player := _room.get_player()
	var foes := []
	for enemy: Enemy in _room.get_enemies():
		if enemy.is_targetable():
			foes.append([enemy.position.x, enemy.velocity.x, enemy.is_charging()])
	var shots := []
	for projectile: EnemyProjectile in _room.get_active_projectiles():
		shots.append([projectile.position.x, projectile.position.y, projectile.velocity.x])
	print("RUN_BATTLE_STATE " + JSON.stringify({
		"floor": _run_state.floor_index, "node": _run_state.node_index,
		"x": player.position.x, "y": player.position.y, "vx": player.velocity.x,
		"grounded": player.is_on_floor(), "hp": player.get_health(), "foes": foes, "shots": shots,
	}))


func _report_battle_frames() -> void:
	if _battle_frame_start_usec == 0:
		return
	var seconds := floori((Time.get_ticks_usec() - _battle_frame_start_usec) / 1000000.0)
	_battle_frame_counts.resize(seconds)
	print("RUN_BATTLE_FRAMES floor=%d node=%d fps=%s" % [
		_run_state.floor_index, _run_state.node_index, JSON.stringify(Array(_battle_frame_counts)),
	])
	_battle_frame_start_usec = 0


func _on_battle_won() -> void:
	var player := _room.get_player()
	if not _run_state.report_battle_result(
		true, player.get_health(), player.get_last_stand_charges()
	):
		return
	_report_battle_frames()
	_freeze_room()
	if _run_state.is_weapon_reselect_pending():
		_awaiting_weapon_reselect = true
		_weapon_reselect_view.show_reselect(_run_state)
		_checkpoint(RunSaveCodec.WEAPON_RESELECT)
		return
	if _run_state.is_run_completed():
		_discard_room()
		_show_summary()
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:%d" % [_run_state.seed_value, _run_state.reward_index])
	_offered = ContractDraft.draw(
		_catalog, _run_state.pity_offset_permille, rng, _run_state.weapon_id, _run_state.run_start_snapshot
	)
	# 怜悯在玩家选择前结算，重开界面不会重掷或再次累加。
	_run_state.apply_pity_update(ContractDraft.next_offset(_run_state.pity_offset_permille, _offered))
	_awaiting_contract = true
	_show_draft(_offered)
	_checkpoint(RunSaveCodec.CONTRACT_DRAFT)


func _on_contract_chosen(contract_id: String) -> void:
	if _checkpoint_error != OK:
		return
	if _awaiting_rest and _awaiting_contract:
		if _run_state.commit_rest_contract(contract_id, _contract_view.is_conflict_confirmed()):
			_awaiting_contract = false
			_contract_view.hide()
			_finish_rest_submission(true)
		return
	if _awaiting_event_contract:
		var event_contract := _minigame_session.contract_by_id(contract_id) if _minigame_session != null else {}
		if event_contract.is_empty():
			return
		_commit_event_minigame("contract", event_contract)
		return
	if not _awaiting_contract:
		return
	for contract: Dictionary in _offered:
		if contract.get("id") != contract_id:
			continue
		if not _run_state.claim_contract_reward(_run_state.pending_reward_id(), contract, _contract_view.is_conflict_confirmed()):
			return
		_awaiting_contract = false
		_offered = []
		_contract_view.visible = false
		_discard_room()
		_show_map(true)
		return


func _on_weapon_reselect_submitted(
	target: String, candidate_ids: Array[String], confirmed_ids: Array[String],
) -> void:
	if _checkpoint_error != OK or not _awaiting_weapon_reselect:
		return
	if not _run_state.commit_weapon_reselect(target, candidate_ids, confirmed_ids):
		_weapon_reselect_view.unlock()
		return
	_awaiting_weapon_reselect = false
	_weapon_reselect_view.visible = false
	_discard_room()
	_show_map(true)


func _on_battle_lost() -> void:
	var player := _room.get_player()
	if not _run_state.report_battle_result(
		false, player.get_health(), player.get_last_stand_charges()
	):
		return
	_report_battle_frames()
	_freeze_room()
	_timing_frozen = true
	_show_summary()


func _show_map(arm_grace: bool = false) -> void:
	if _is_slice_end():
		_show_summary()
		return
	_present_map(arm_grace)
	if arm_grace:
		_checkpoint(RunSaveCodec.MAP)


func _present_map(arm_grace: bool = false) -> void:
	_route_view.show_route(_route, _run_state.current_position(), PLAYABLE_TYPES)
	if arm_grace:
		_route_view.arm_input_grace()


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
	var outcome := VICTORY_TITLE if _run_state.is_run_completed() else DEFEAT_TEXT
	var marks := RunBuild.merge([], _run_state.all_marks())
	var mark_parts: Array[String] = []
	for mark: Dictionary in marks:
		mark_parts.append(ContractView.describe_mark(mark))
	var marks_line := "%s%s" % [
		SUMMARY_MARKS_TITLE,
		SUMMARY_NO_MARKS if mark_parts.is_empty() else "、".join(mark_parts),
	]
	var lines: Array[String] = [
		"%s · %s" % [SUMMARY_TITLE, outcome],
		"种子：%d  生命：%d/%d  货币：%d" % [
			_run_state.seed_value,
			_run_state.health,
			_run_state.effective_max_health(),
			_run_state.currency,
		],
		"本局获得 M：%d" % _run_state.meta_currency_preview(),
		"阶段1占位基线/取证 总 %.2fs | 战斗 %.2fs | 非战斗 %.2fs" % [
			_total_run_seconds,
			_battle_seconds,
			_non_battle_seconds,
		],
		marks_line,
	]
	if not _settlement_text.is_empty():
		lines.insert(3, _settlement_text)
	return "\n".join(lines)


func _show_summary() -> void:
	if _save_store != null:
		_settlement_text = "待结算"
	_present_summary()
	_checkpoint(RunSaveCodec.TERMINAL_RECEIPT)


func _on_terminal_receipt_saved(record: Dictionary) -> void:
	var receipt: Dictionary = record["payload"]
	_settlement.settle(receipt)
	if receipt["run_id"] != _run_id or not _awaiting_restart:
		return
	_refresh_summary_balance()


func _refresh_summary_balance() -> void:
	var meta := _settlement.read_meta()
	_settlement_text = "累计 M：--  收据已暂存，待结算"
	if meta.status == SaveStore.Status.OK:
		var payload: Dictionary = meta.envelope["payload"]
		_settlement_text = "累计 M：%d" % payload["meta_currency"]
		if payload["settled_run_ids_by_slot"][_slot_index] != _run_id:
			_settlement_text += "  收据已暂存，待结算"
	_message_label.text = get_summary_text()
	_settlement_view.update_report(_settlement_report())


func _settlement_report() -> String:
	var names := {}
	for contract: Dictionary in _catalog:
		names[contract.id] = ContractView.contract_name(contract.mark)
	var choices: Array[String] = []
	for id in _run_state.chosen_contract_ids:
		choices.append(names.get(id, id))
	if choices.is_empty():
		for mark: Dictionary in _run_state.positive_marks:
			choices.append(ContractView.contract_name(mark))
	var lines: Array[String] = [
		VICTORY_TITLE if _run_state.is_run_completed() else "已返回表世界",
		"%s · %s   种子：%d" % [
			SaveSlotView.CHARACTERS[_run_state.character_id],
			ContractView.weapon_name(_run_state.initial_weapon_id), _run_state.seed_value,
		],
		"", "道中契约", "、".join(choices) if not choices.is_empty() else "无",
		"", "收获古币 %d   剩余 %d" % [_run_state.collected_coins, _run_state.currency],
		"勘察手记 · 本局获得 M：%d" % _run_state.meta_currency_preview(), _settlement_text,
	]
	return "\n".join(lines)


func _present_summary() -> void:
	_timing_frozen = true
	_clear_room_input()
	_route_view.visible = false
	_show_message(get_summary_text(), true)
	var portrait: Texture2D = null
	if _room != null:
		portrait = _room.get_player().get_body_frame()
	_settlement_view.begin(_run_state.is_run_completed(), _settlement_report(), portrait, _run_state)
	if OS.has_feature("android") and OS.is_debug_build():
		print("RUN_SUMMARY seed=%d completed=%s" % [
			_run_state.seed_value, str(_run_state.is_run_completed()),
		])
	_awaiting_restart = true
	_restart_grace_ticks = RESTART_GRACE_TICKS


func _show_message(text: String, show_restart_buttons: bool = false) -> void:
	_settlement_view.hide()
	_message_label.visible = not show_restart_buttons
	_message_label.text = text
	_set_restart_buttons_visible(show_restart_buttons)
	_message.visible = true


func _set_restart_buttons_visible(buttons_visible: bool) -> void:
	_restart_same_seed_button.visible = buttons_visible
	_return_title_button.visible = buttons_visible
	if buttons_visible:
		_restart_same_seed_button.grab_focus()
		_update_restart_button_focus_visual(_restart_same_seed_button)
		_update_restart_button_focus_visual(_return_title_button)
	else:
		for button: ColorRect in [_restart_same_seed_button, _return_title_button]:
			if button.has_focus():
				button.release_focus()
			_update_restart_button_focus_visual(button)


func _update_restart_button_focus_visual(button: ColorRect) -> void:
	button.color = FOCUS_FRAME_COLOR if button.has_focus() else NORMAL_FRAME_COLOR


func _on_restart_same_seed_input(event: InputEvent) -> void:
	if _is_button_activate(event):
		get_viewport().set_input_as_handled()
		if _checkpoint_error != OK:
			retry_checkpoint()
		else:
			restart_same_seed()


func _on_return_title_input(event: InputEvent) -> void:
	if _is_button_activate(event):
		get_viewport().set_input_as_handled()
		return_to_title()


## 停住房间推进，菜单期间的按键与触点不会进入玩家输入。
func _freeze_room() -> void:
	_clear_room_input()
	var controls := _room.get_node("TouchControls") as TouchControls
	controls.set_gameplay_enabled(false)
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
	var player := _room.get_player()
	player.cancel_attack_input()
	var source := player.get_input_source() as DeviceInputSource
	if source != null:
		source.clear_touch_state()


static func _is_button_activate(event: InputEvent) -> bool:
	if _is_press(event):
		return true
	if event is InputEventKey:
		return (
			not event.echo
			and (event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_select"))
		)
	return false


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed
