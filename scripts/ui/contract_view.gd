class_name ContractView
extends CanvasLayer

const ContractConflictDialogScript := preload("res://scripts/ui/contract_conflict_dialog.gd")
const ContractSelectionScript := preload("res://scripts/build/contract_selection.gd")

## 战后三选一契约界面：三张卡片并排，显示稀有度、正面印记与负面印记。
##
## 每次 show_contracts 后只接受一次选择，发一次 contract_chosen；
## 重复点击或越界下标返回 false 且不发信号。

signal contract_chosen(contract_id: String)

const CARD_COUNT := 3
const CARD_SIZE := Vector2(192, 256)
const CARD_STEP_X := 208.0
const CARD_ORIGIN := Vector2(16, 64)
const BORDER := 4.0
const MINUS_SIGN := "-"
const NO_NEGATIVE_TEXT := "无负面"

const WEAPON_NAMES := {"longsword": "长剑", "dual_blades": "双刃", "bow": "弓", "staff": "法杖"}
const RARITY_NAMES := {"common": "普通", "rare": "罕见", "epic": "稀有"}
const RARITY_COLORS := {
	"common": Color(0.62, 0.62, 0.66),
	"rare": Color(0.32, 0.56, 0.90),
	"epic": Color(0.90, 0.66, 0.22),
}
const EFFECT_NAMES := {
	"player.max_speed": "移动速度",
	"player.jump_speed": "起跳初速",
	"player.attack_move_speed": "挥砍移速",
	"player.fall_gravity": "下落重力",
	"player.coyote_window_ticks": "土狼窗口",
	"player.attack_damage": "攻击伤害",
	"player.attack_anticipation_ticks": "攻击前摇",
	"player.attack_recovery_ticks": "攻击后摇",
	"player.attack_box": "攻击范围",
	"player.crit_chance": "暴击概率",
	"player.invulnerability_ticks": "受击无敌",
	"player.max_health": "最大生命",
	"player.crit_damage": "暴击伤害",
	"player.opening_strike": "对满血敌人伤害",
	"player.hitstun_ticks": "受击硬直时间",
	"player.low_guard": "半血及以下所受伤害",
	"player.slow_strength": "受到的减速幅度",
	"player.knockback_speed": "受击击退速度",
}
## 这些效果按整数百分比显示，其余保留一位小数。
const INTEGER_PERCENT_EFFECTS: Array[String] = [
	"player.crit_chance",
	"player.max_health",
]
const FILL_COLOR := Color(0.12, 0.11, 0.16)
const CHOSEN_DIM := 0.5

var _cards: Array[ColorRect] = []
var _contracts: Array = []
var _chosen_index := -1
var _state: RunState
var _conflict_confirmed := false
var _conflict := ContractConflictDialogScript.new()

@onready var _container: Control = $Cards


func _ready() -> void:
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Title)
	for index in CARD_COUNT:
		_cards.append(_build_card(index))
	_conflict.name = "ConflictDialog"
	add_child(_conflict)


func show_contracts(contracts: Array, state: RunState = null) -> void:
	_state = state
	$Title.text = "选择一份契约" if state == null or state.rest_contracts().is_empty() else (
		"缔结契约 · " + weapon_name(state.weapon_id)
	)
	_conflict_confirmed = false
	_conflict.dismiss()
	_contracts = contracts.slice(0, CARD_COUNT)
	_chosen_index = -1
	visible = true
	for index in CARD_COUNT:
		_render_card(index)


func get_card_rect(index: int) -> Control:
	return _cards[index] if index >= 0 and index < _cards.size() else null


func choose(index: int) -> bool:
	if not visible or _conflict.visible or _chosen_index >= 0 or index < 0 or index >= _contracts.size():
		return false
	if _state != null:
		var lost := _state.contract_conflicts(_contracts[index])
		if not lost.is_empty():
			_conflict.prompt(lost, _commit_choice.bind(index, true))
			return true
	_commit_choice(index, false)
	return true


func is_conflict_confirmed() -> bool:
	return _conflict_confirmed


func _commit_choice(index: int, conflict_confirmed: bool) -> void:
	if not visible or _chosen_index >= 0:
		return
	_conflict_confirmed = conflict_confirmed
	_chosen_index = index
	for card_index in _cards.size():
		_cards[card_index].modulate = Color.WHITE if card_index == index else Color(1, 1, 1, CHOSEN_DIM)
	contract_chosen.emit(str(_contracts[index].get("id", "")))


func is_choosable() -> bool:
	return _chosen_index < 0 and not _conflict.visible and not _contracts.is_empty()


func get_card_text(index: int, part: String) -> String:
	var card := get_card_rect(index)
	var label := card.get_node_or_null("Fill/" + part) as Label if card != null else null
	return label.text if label != null else ""


static func weapon_name(weapon_id: String) -> String:
	return WEAPON_NAMES.get(weapon_id, weapon_id)


static func rarity_name(rarity: String) -> String:
	return RARITY_NAMES.get(rarity, rarity)


static func contract_name(mark: Dictionary) -> String:
	return describe_mark(mark).get_slice("：", 0)


static func replacement_text(contract: Dictionary, positive: Array) -> String:
	var names: Array[String] = []
	for mark: Dictionary in ContractSelectionScript.replacements(contract, positive):
		var title := contract_name(mark)
		if title not in names:
			names.append(title)
	return "" if names.is_empty() else "将替换 " + "、".join(names)


static func describe_mark(mark: Variant) -> String:
	if not mark is Dictionary:
		return NO_NEGATIVE_TEXT
	if mark.get("enhanced", false) and mark.has("enhanced_description"):
		return str(mark.enhanced_description)
	if mark.has("description"):
		return str(mark["description"])
	var effect: String = str(mark.get("effect", ""))
	var amount := float(mark.get("amount", 0.0))
	var prefix := "+" if amount >= 0.0 else MINUS_SIGN
	var percent := absf(amount) * 100.0
	if INTEGER_PERCENT_EFFECTS.has(effect):
		return "%s %s%d%%" % [EFFECT_NAMES.get(effect, effect), prefix, roundi(percent)]
	return "%s %s%s%%" % [EFFECT_NAMES.get(effect, effect), prefix, String.num(percent, 1)]


func _build_card(index: int) -> ColorRect:
	var card := ColorRect.new()
	card.name = "Card%d" % index
	card.position = CARD_ORIGIN + Vector2(index * CARD_STEP_X, 0)
	card.size = CARD_SIZE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.gui_input.connect(_on_card_input.bind(index))
	var fill := ColorRect.new()
	fill.name = "Fill"
	fill.position = Vector2(BORDER, BORDER)
	fill.size = CARD_SIZE - Vector2(BORDER, BORDER) * 2.0
	fill.color = FILL_COLOR
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(fill)
	fill.add_child(_make_label("Rarity", 8.0, 28.0, fill.size.x))
	fill.add_child(_make_label("Replacement", 36.0, 36.0, fill.size.x))
	fill.add_child(_make_label("Positive", 74.0, 80.0, fill.size.x))
	fill.add_child(_make_label("Negative", 156.0, 80.0, fill.size.x))
	_container.add_child(card)
	return card


func _make_label(label_name: String, top: float, height: float, width: float) -> Label:
	var label := Label.new()
	label.name = label_name
	UiFont.apply(label)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	label.clip_text = true
	label.position = Vector2(6, top)
	label.size = Vector2(width - 12.0, height)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _render_card(index: int) -> void:
	var card := _cards[index]
	card.visible = index < _contracts.size()
	card.modulate = Color.WHITE
	if not card.visible:
		return
	var contract: Dictionary = _contracts[index]
	var rarity: String = str(contract.get("rarity", ""))
	card.color = RARITY_COLORS.get(rarity, RARITY_COLORS["common"])
	var fill := card.get_node("Fill")
	(fill.get_node("Rarity") as Label).text = rarity_name(rarity)
	var replacement := fill.get_node("Replacement") as Label
	replacement.text = ""
	if _state != null:
		replacement.text = "数值不变" if ContractSelectionScript.is_held_exclusive_contract(
			contract, _state.positive_marks
		) else replacement_text(contract, _state.positive_marks)
	(fill.get_node("Positive") as Label).text = "正面：\n" + describe_mark(contract.get("mark"))
	var negative: Variant = contract.get("negative_mark")
	(fill.get_node("Negative") as Label).text = \
			"负面：\n" + describe_mark(negative) if negative is Dictionary else NO_NEGATIVE_TEXT


func _on_card_input(event: InputEvent, index: int) -> void:
	if _is_press(event):
		choose(index)
		get_viewport().set_input_as_handled()


static func _is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	return event is InputEventScreenTouch and event.pressed
