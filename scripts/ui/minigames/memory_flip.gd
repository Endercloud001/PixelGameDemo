class_name MemoryFlipPanel
extends MinigamePanel

## 4x4 记忆翻牌（阶段 5 T4a，事件 choice 内的原子子步骤）。
##
## 16 张牌 = 8 对，全部牌面按 `session.puzzle_seed` 确定性洗牌；同一会话重玩同一副牌。
## 输入三通道等价：左键/触屏点牌、方向键移动焦点、Enter 翻牌。每次翻开第二张后短暂锁输入，
## 抬起手指或松开左键一律不触发第二次翻牌。
##
## 成绩 = `40 - 步数`（夹在 0..32）：8 步全对为 32 分，步数越多分越低；
## 分档阈值写在 `data/economy/events.json` 的小游戏 tiers 里，本面板只上报分数。

const COLUMNS := 4
const ROWS := 4
const PAIR_COUNT := COLUMNS * ROWS / 2
const CELL_COUNT := COLUMNS * ROWS
const CARD_SIZE := 52.0
const CARD_GAP := 4.0
const MATCH_LOCK_TICKS := 12
const MISS_LOCK_TICKS := 42
const MAX_SCORE := 40 - PAIR_COUNT
const BACK_TEXT := "牌"

var _pair_ids: Array[int] = []
var _face_up: Array[bool] = []
var _matched: Array[bool] = []
var _cells: Array[ColorRect] = []
var _faces: Array[Label] = []
var _moves := 0
var _first := -1
var _second := -1
var _lock_ticks := 0
var _focus := 0
var _status: Label
var _progress: Label
var _moves_label: Label
var _score_label: Label


func _build() -> void:
	name = "MemoryFlipPanel"
	size = MinigameUi.PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pair_ids = shuffled_pairs(session.puzzle_seed if session != null else 0)
	for _index in CELL_COUNT:
		_face_up.append(false)
		_matched.append(false)
	_build_board()
	_build_sidebar()
	_refresh()
	set_physics_process(true)


## 确定性洗牌：同一谜题种子必得同一副牌（Fisher-Yates + 固定种子 RNG）。
static func shuffled_pairs(puzzle_seed: int) -> Array[int]:
	var deck: Array[int] = []
	for pair in PAIR_COUNT:
		deck.append(pair)
		deck.append(pair)
	var rng := RandomNumberGenerator.new()
	rng.seed = puzzle_seed
	for index in range(deck.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var swap := deck[index]
		deck[index] = deck[other]
		deck[other] = swap
	return deck


func _build_board() -> void:
	for index in CELL_COUNT:
		var cell := MinigameUi.block(self, "Card%d" % index, _card_rect(index), MinigameUi.CARD_BACK_COLOR)
		var face := MinigameUi.block_label(cell, "Face")
		cell.gui_input.connect(_on_card_input.bind(index))
		_cells.append(cell)
		_faces.append(face)
		# 开局 16 张统一画成背面，既不留空白也不泄露任何牌面。
		_paint_cell(index)


func _build_sidebar() -> void:
	var left := MinigameUi.SIDEBAR_LEFT
	MinigameUi.label(
		self, "Rules", "翻开两张相同的牌。步数越少，分档越高。", Rect2(left, 2, MinigameUi.SIDEBAR_WIDTH, 56), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	_progress = MinigameUi.label(self, "Progress", "", Rect2(left, 66, MinigameUi.SIDEBAR_WIDTH, 20))
	_moves_label = MinigameUi.label(self, "Moves", "", Rect2(left, 88, MinigameUi.SIDEBAR_WIDTH, 20))
	_score_label = MinigameUi.label(self, "Score", "", Rect2(left, 110, MinigameUi.SIDEBAR_WIDTH, 20))
	_status = MinigameUi.label(
		self, "Status", "", Rect2(left, 140, MinigameUi.SIDEBAR_WIDTH, 44), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	MinigameUi.label(
		self, "Controls", "方向键选择，Enter 翻牌", Rect2(left, 192, MinigameUi.SIDEBAR_WIDTH, 20)
	)


func _card_rect(index: int) -> Rect2:
	var column := index % COLUMNS
	var row := index / COLUMNS
	return Rect2(
		MinigameUi.BOARD_ORIGIN + Vector2(
			column * (CARD_SIZE + CARD_GAP), row * (CARD_SIZE + CARD_GAP)
		),
		Vector2(CARD_SIZE, CARD_SIZE)
	)


## 翻一张牌；锁输入期间、已配对或已翻开的牌返回 false。
func flip(index: int) -> bool:
	if _finished or _lock_ticks > 0 or index < 0 or index >= CELL_COUNT:
		return false
	if _face_up[index] or _matched[index]:
		return false
	_focus = index
	_face_up[index] = true
	_paint_cell(index)
	if _first < 0:
		_first = index
		_status.text = "再翻一张找同一对"
		_refresh()
		return true
	_second = index
	_moves += 1
	if _pair_ids[index] == _pair_ids[_first]:
		_matched[_first] = true
		_matched[index] = true
		# 先按变暗的配对态重绘这两张，再清空本次配对记录。
		_paint_cell(_first)
		_paint_cell(index)
		_first = -1
		_second = -1
		_lock_ticks = MATCH_LOCK_TICKS
		_status.text = "配对成功"
	else:
		_lock_ticks = MISS_LOCK_TICKS
		_status.text = "记住这两张牌"
	_refresh()
	return true


func is_input_locked() -> bool:
	return _lock_ticks > 0


func get_moves() -> int:
	return _moves


func get_pair_ids() -> Array[int]:
	return _pair_ids.duplicate()


func get_face_up_indices() -> Array[int]:
	var result: Array[int] = []
	for index in CELL_COUNT:
		if _face_up[index]:
			result.append(index)
	return result


func get_matched_count() -> int:
	var count := 0
	for index in CELL_COUNT:
		if _matched[index]:
			count += 1
	return count


func get_focus_index() -> int:
	return _focus


## 当前成绩：8 步全对 32 分，步数越多分越低，最低 0 分。
func score() -> int:
	return clampi(40 - _moves, 0, MAX_SCORE)


func _physics_process(_delta: float) -> void:
	if _lock_ticks <= 0:
		return
	_lock_ticks -= 1
	if _lock_ticks == 0:
		_resolve_attempt()


func _resolve_attempt() -> void:
	if _first >= 0 and _second >= 0:
		_face_up[_first] = false
		_face_up[_second] = false
		_paint_cell(_first)
		_paint_cell(_second)
	_first = -1
	_second = -1
	if not _finished:
		_status.text = "再翻一张找同一对"
	_refresh()


func _refresh() -> void:
	var matched := get_matched_count() / 2
	_progress.text = "配对 %d/%d" % [matched, PAIR_COUNT]
	_moves_label.text = "步数 %d" % _moves
	_score_label.text = ("成绩 %d" % score()) if _moves > 0 else "成绩 --"
	for index in CELL_COUNT:
		_cells[index].modulate = (
			Color(1.25, 1.25, 1.0) if index == _focus and not _finished else Color.WHITE
		)
	if matched == PAIR_COUNT and not _finished:
		_status.text = "全部配对完成"
		finish(score())


func _paint_cell(index: int) -> void:
	var cell := _cells[index]
	var face := _faces[index]
	if _matched[index]:
		cell.color = MinigameUi.CARD_MATCH_COLOR
		face.text = str(_pair_ids[index] + 1)
		face.add_theme_color_override("font_color", MinigameUi.MUTED_COLOR)
	elif _face_up[index]:
		cell.color = MinigameUi.CARD_FACE_COLOR
		face.text = str(_pair_ids[index] + 1)
		face.add_theme_color_override("font_color", MinigameUi.TEXT_COLOR)
	else:
		cell.color = MinigameUi.CARD_BACK_COLOR
		face.text = BACK_TEXT
		face.add_theme_color_override("font_color", MinigameUi.HIGHLIGHT_COLOR)


func _on_card_input(event: InputEvent, index: int) -> void:
	if not MinigameUi.is_press(event):
		return
	get_viewport().set_input_as_handled()
	flip(index)


## 方向键移动焦点、Enter/Space 翻当前格；与鼠标/触屏走同一个 `flip()` 入口。
func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or _finished:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var target := MinigameUi.grid_move(_focus, (event as InputEventKey).keycode, COLUMNS, ROWS)
	if target != _focus:
		_focus = target
		get_viewport().set_input_as_handled()
		_refresh()
		return
	if MinigameUi.is_activate_key(event):
		get_viewport().set_input_as_handled()
		flip(_focus)
