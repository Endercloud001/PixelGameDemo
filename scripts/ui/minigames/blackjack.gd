class_name BlackjackPanel
extends MinigamePanel

## 21 点（阶段 5 T4a，事件 choice 内的原子子步骤）：一手定胜负。
##
## 只有「要牌」「停牌」两个宽按钮（键鼠、方向键 + Enter、触屏都能触发）。
## 整副牌按 `session.puzzle_seed` 确定性洗牌并顺序发牌，同一会话重玩同一手牌。
##
## 成绩就是结算结果，直接对应 `data/economy/events.json` 里的分档：
## 爆牌 0、负 1、平 2、胜 3、天生 21 点 4（顶档二选一）。

const OUTCOME_BUST := 0
const OUTCOME_LOSE := 1
const OUTCOME_PUSH := 2
const OUTCOME_WIN := 3
const OUTCOME_BLACKJACK := 4
const DEALER_STAND := 17
const DECK_SIZE := 52
## 21 点有底部两个宽按钮，右栏从按钮右缘之后才开始，避免文字压住「停牌」。
const SIDEBAR_LEFT := 380.0
const SIDEBAR_WIDTH := 220.0
const RANK_TEXT := ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"]
const OUTCOME_TEXT := {
	OUTCOME_BUST: "爆牌了",
	OUTCOME_LOSE: "庄家赢",
	OUTCOME_PUSH: "平局",
	OUTCOME_WIN: "你赢了",
	OUTCOME_BLACKJACK: "天生 21 点",
}

var _deck: Array[int] = []
var _next_card := 0
var _player: Array[int] = []
var _dealer: Array[int] = []
var _outcome := -1
var _stood := false
var _revealed := false
var _dealer_label: Label
var _player_label: Label
var _status: Label
var _hit_button: ColorRect
var _stand_button: ColorRect
var _focus_button := 0
var _buttons_enabled := true


func _build() -> void:
	name = "BlackjackPanel"
	size = MinigameUi.PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_deck = shuffled_deck(session.puzzle_seed if session != null else 0)
	# 发牌顺序：你、庄家、你、庄家（庄家第二张先扣着）。
	_player = [_deck[0], _deck[2]]
	_dealer = [_deck[1], _deck[3]]
	_next_card = 4
	_build_widgets()
	_refresh()


## 确定性整副牌洗牌；同一谜题种子必得同一发牌顺序。
static func shuffled_deck(puzzle_seed: int) -> Array[int]:
	var deck: Array[int] = []
	for card in DECK_SIZE:
		deck.append(card)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for index in range(deck.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap := deck[index]
		deck[index] = deck[other]
		deck[other] = swap
	return deck


func _draw_card() -> int:
	var card: int = _deck[_next_card]
	_next_card += 1
	return card


func _build_widgets() -> void:
	# 左栏：庄家/你的手牌与结算文案；按钮行压在底部，右栏只放规则（不与按钮抢横向空间）。
	_dealer_label = MinigameUi.label(self, "Dealer", "", Rect2(0, 8, 360, 24))
	_player_label = MinigameUi.label(self, "Player", "", Rect2(0, 44, 360, 24))
	_status = MinigameUi.label(
		self, "Status", "", Rect2(0, 84, 360, 60), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	_hit_button = MinigameUi.wide_button(self, "Hit", "要牌", Rect2(0, 168, 176, 48))
	_stand_button = MinigameUi.wide_button(self, "Stand", "停牌", Rect2(188, 168, 176, 48))
	_hit_button.gui_input.connect(_on_action_input.bind(0))
	_stand_button.gui_input.connect(_on_action_input.bind(1))
	MinigameUi.label(
		self, "Rules", "只比一手。超过 21 点即爆牌，庄家到 17 点停牌。",
		Rect2(SIDEBAR_LEFT, 4, SIDEBAR_WIDTH, 96), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	MinigameUi.label(
		self, "Tiers", "分档：爆牌 / 负 / 平 / 胜 / 天生 21 点",
		Rect2(SIDEBAR_LEFT, 104, SIDEBAR_WIDTH, 60), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	MinigameUi.label(
		self, "Controls", "方向键选择，Enter 出招",
		Rect2(SIDEBAR_LEFT, 172, SIDEBAR_WIDTH, 44), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	_refresh_buttons()


## 要牌：再抽一张，超过 21 点立刻按爆牌结算。
func hit() -> bool:
	if _finished or _stood or _outcome >= 0:
		return false
	_player.append(_draw_card())
	_status.text = "你要了：%s" % _cards_text(_player)
	if hand_total(_player) > 21:
		_settle()
	_refresh()
	return true


## 停牌：庄家补齐到 17 点（以上），然后比大小。
func stand() -> bool:
	if _finished or _stood or _outcome >= 0:
		return false
	_stood = true
	while hand_total(_dealer) < DEALER_STAND:
		_dealer.append(_draw_card())
	_revealed = true
	_settle()
	_refresh()
	return true


static func hand_total(cards: Array) -> int:
	var total := 0
	var aces := 0
	for card: int in cards:
		var rank := card % RANK_TEXT.size()
		if rank == 0:
			aces += 1
			total += 11
		elif rank >= 9:
			total += 10
		else:
			total += rank + 1
	while total > 21 and aces > 0:
		total -= 10
		aces -= 1
	return total


static func rank_text(card: int) -> String:
	return RANK_TEXT[card % RANK_TEXT.size()]


func _cards_text(cards: Array) -> String:
	var parts := PackedStringArray()
	for card: int in cards:
		parts.append(rank_text(card))
	return " ".join(parts)


static func is_natural(cards: Array) -> bool:
	return cards.size() == 2 and hand_total(cards) == 21


func _settle() -> void:
	_revealed = true
	var player_total := hand_total(_player)
	var dealer_total := hand_total(_dealer)
	if player_total > 21:
		_outcome = OUTCOME_BUST
	elif is_natural(_player) and not is_natural(_dealer):
		_outcome = OUTCOME_BLACKJACK
	elif dealer_total > 21 or player_total > dealer_total:
		_outcome = OUTCOME_WIN
	elif player_total == dealer_total:
		_outcome = OUTCOME_PUSH
	else:
		_outcome = OUTCOME_LOSE
	_status.text = "%s：你 %d 点，庄家 %d 点" % [
		OUTCOME_TEXT[_outcome], player_total, dealer_total,
	]
	_buttons_enabled = false
	_refresh_buttons()
	_refresh()
	finish(_outcome)


func _refresh() -> void:
	_player_label.text = "你：%s（%d 点）" % [_cards_text(_player), hand_total(_player)]
	if _revealed:
		_dealer_label.text = "庄家：%s（%d 点）" % [_cards_text(_dealer), hand_total(_dealer)]
	else:
		_dealer_label.text = "庄家：%s 暗牌" % rank_text(_dealer[0])
	if _status.text.is_empty():
		_status.text = "要牌还是停牌？"


func get_outcome() -> int:
	return _outcome


func get_player_cards() -> Array[int]:
	return _player.duplicate()


func get_dealer_cards() -> Array[int]:
	return _dealer.duplicate()


func is_dealer_revealed() -> bool:
	return _revealed


func get_player_total() -> int:
	return hand_total(_player)


func get_dealer_total() -> int:
	return hand_total(_dealer)


func get_deck() -> Array[int]:
	return _deck.duplicate()


## 方向键在两个宽按钮之间切换焦点，Enter/Space 出招；鼠标与触屏按下走同一入口。
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _finished:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := (event as InputEventKey).keycode
	if key in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		get_viewport().set_input_as_handled()
		_focus_button = 1 - _focus_button
		_refresh_buttons()
	elif MinigameUi.is_activate_key(event):
		get_viewport().set_input_as_handled()
		if _buttons_enabled:
			_activate(_focus_button)


func _on_action_input(event: InputEvent, index: int) -> void:
	if not MinigameUi.is_press(event):
		return
	get_viewport().set_input_as_handled()
	if _buttons_enabled:
		_activate(index)


func _activate(index: int) -> void:
	_focus_button = index
	_refresh_buttons()
	if index == 0:
		hit()
	else:
		stand()


func _refresh_buttons() -> void:
	MinigameUi.set_wide_button_style(_hit_button, _focus_button == 0, not _buttons_enabled)
	MinigameUi.set_wide_button_style(_stand_button, _focus_button == 1, not _buttons_enabled)


func get_focus_button() -> int:
	return _focus_button


func are_buttons_enabled() -> bool:
	return _buttons_enabled
