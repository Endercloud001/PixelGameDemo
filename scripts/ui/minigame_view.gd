class_name MinigameView
extends CanvasLayer

## 事件内小游戏与顶档二选一的展示层（ADR-0007 决策 2）。
##
## 只负责显示与输入：棋盘/成绩来自 `MinigamePanel`，奖励数值由控制器按当前局内
## 现金上限算好后传入（顶档现金在选择前就显示实际到账）。整层接管焦点并挡住下层
## 事件选项，避免结束一局小游戏的抬手顺带确认事件选项或免费离开。
##
## 三个界面互斥：
## - 棋盘：承载 `MinigamePanel` 子类，可主动放弃回事件选项（不消耗选项）。
## - 保底/中档奖励：显示奖励明细与「确认领取」。
## - 顶档二选一：同时展示现金标称/实际到账与契约三选一说明。

signal score_finished(score: int)
signal reward_confirmed
signal top_reward_chosen(branch: String)
signal abandoned

const GRACE_TICKS := 6
const BACKGROUND_COLOR := Color(0.07, 0.06, 0.1, 0.96)
const BUTTON_COLOR := Color(0.19, 0.25, 0.30)
const FOCUS_COLOR := Color(1.0, 0.95, 0.55)

var _session: MinigameSession
var _panel: MinigamePanel
var _grace := 0

@onready var _board: Control = $Board
@onready var _title: Label = $Board/Title
@onready var _subtitle: Label = $Board/Subtitle
@onready var _body: Label = $Board/Body
@onready var _panel_host: Control = $Board/PanelHost
@onready var _abandon: ColorRect = $Board/Abandon
@onready var _reward: Control = $Reward
@onready var _reward_text: Label = $Reward/Text
@onready var _confirm: ColorRect = $Reward/Confirm
@onready var _top: Control = $Top
@onready var _top_title: Label = $Top/Title
@onready var _cash: ColorRect = $Top/Cash
@onready var _cash_label: Label = $Top/Cash/Label
@onready var _contract: ColorRect = $Top/Contract
@onready var _contract_label: Label = $Top/Contract/Label
@onready var _top_note: Label = $Top/Note


func _ready() -> void:
	UiFont.apply_tree(self)
	for label: Label in [_title, _top_title]:
		UiFont.apply_emphasis(label)
	_abandon.gui_input.connect(_on_abandon_input)
	_confirm.gui_input.connect(_on_confirm_input)
	_cash.gui_input.connect(_on_cash_input)
	_contract.gui_input.connect(_on_contract_input)
	visible = false


## 打开棋盘界面；`panel` 由 `MinigameRegistry.create()` 创建且尚未入树。
##
## 挂载前先释放旧面板（断信号、移出树、排队释放），避免中途重置或重复打开时
## 残留多个子面板，也避免旧面板的 `finished` 回调串到新会话。
func show_minigame(session: MinigameSession, panel: MinigamePanel) -> void:
	_clear_panel()
	_session = session
	_panel = panel
	if panel != null:
		if panel.get_parent() != null:
			panel.get_parent().remove_child(panel)
		_panel_host.add_child(panel)
		panel.finished.connect(_on_panel_finished)
		panel.setup(session)
	UiFont.apply_tree(self)
	_title.text = session.event_title
	_subtitle.text = session.choice_label
	_body.text = "完成小游戏后按成绩分档领取奖励；顶档出现二选一时现金按事件收入上限实际到账。"
	_board.show()
	_reward.hide()
	_top.hide()
	visible = true
	_grace = GRACE_TICKS


## 保底/中档：展示明细并等待一次最终确认。
func show_reward(lines: PackedStringArray) -> void:
	_board.hide()
	_top.hide()
	_reward_text.text = "成绩 %d 分\n%s" % [
		_session.score if _session != null else 0,
		"无变化" if lines.is_empty() else "\n".join(lines),
	]
	_reward.show()
	_grace = GRACE_TICKS


## 顶档二选一：选择前明示现金实际到账，余额用尽显示 0 G。
func show_top_choice(cash_nominal: int, cash_actual: int) -> void:
	_board.hide()
	_reward.hide()
	_top.show()
	_cash_label.text = "现金：标称 %d G，实际到账 %d G" % [cash_nominal, cash_actual]
	_contract_label.text = "契约三选一（36 G 名义估值）"
	_top_note.text = (
		"事件现金已达上限，本次现金实际到账 0 G；契约分支不受现金上限影响，也不读写战斗怜悯。"
		if cash_actual == 0
		else "选定现金立即结算；契约分支选定后才展示三张匹配当前武器的候选。"
	)
	_grace = GRACE_TICKS


func hide_all() -> void:
	visible = false
	_session = null
	_clear_panel()


## 释放当前面板：先断开结束信号再移出树并排队释放，重置/重开后不留孤儿面板。
func _clear_panel() -> void:
	if _panel == null or not is_instance_valid(_panel):
		_panel = null
		return
	if _panel.finished.is_connected(_on_panel_finished):
		_panel.finished.disconnect(_on_panel_finished)
	var parent := _panel.get_parent()
	if parent != null:
		parent.remove_child(_panel)
	_panel.queue_free()
	_panel = null


func get_cash_text() -> String:
	return _cash_label.text


func get_contract_text() -> String:
	return _contract_label.text


func get_note_text() -> String:
	return _top_note.text


func get_reward_text() -> String:
	return _reward_text.text


func is_showing_top() -> bool:
	return visible and _top.visible


func is_showing_reward() -> bool:
	return visible and _reward.visible


func get_panel() -> MinigamePanel:
	return _panel


func _physics_process(_delta: float) -> void:
	if _grace > 0:
		_grace -= 1


func _on_panel_finished(score: int) -> void:
	score_finished.emit(score)


func _on_abandon_input(event: InputEvent) -> void:
	if _is_press(event):
		get_viewport().set_input_as_handled()
		if _grace == 0:
			abandoned.emit()


func _on_confirm_input(event: InputEvent) -> void:
	if _is_press(event):
		get_viewport().set_input_as_handled()
		if _grace == 0:
			reward_confirmed.emit()


func _on_cash_input(event: InputEvent) -> void:
	if _is_press(event):
		get_viewport().set_input_as_handled()
		if _grace == 0:
			top_reward_chosen.emit("cash")


func _on_contract_input(event: InputEvent) -> void:
	if _is_press(event):
		get_viewport().set_input_as_handled()
		if _grace == 0:
			top_reward_chosen.emit("contract")


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not event.double_click
	return event is InputEventScreenTouch and event.pressed and not event.double_tap
