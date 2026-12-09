class_name MinesweeperPanel
extends MinigamePanel

## 5x5 扫雷（3 雷，阶段 5 T4a，事件 choice 内的原子子步骤）。
##
## 布雷在第一次揭格时才发生，且首点那一格必定排除，保证首点安全；随机源固定为
## `session.puzzle_seed`，同一会话、同一首点必得同一张雷图。
##
## 输入：桌面左键揭格、右键/F 插旗；Android 触屏用侧栏「标旗模式」开关切换成插旗，
## 避免手指抖动把插旗变成揭格。踩雷进保底档（0 分），揭开全部安全格进顶档（22 分）。

const COLUMNS := 5
const ROWS := 5
const CELL_COUNT := COLUMNS * ROWS
const MINE_COUNT := 3
const SAFE_COUNT := CELL_COUNT - MINE_COUNT
const CELL_SIZE := 42.0
const CELL_GAP := 3.0
const FLAG_TEXT := "旗"
const MINE_TEXT := "雷"

var _mines: Dictionary = {}
var _placed := false
var _revealed: Array[bool] = []
var _flags: Array[bool] = []
var _cells: Array[ColorRect] = []
var _labels: Array[Label] = []
var _flag_mode := false
var _focus := 0
var _flag_button: ColorRect
var _flag_button_enabled := true
var _remaining_label: Label
var _progress_label: Label
var _status: Label


func _build() -> void:
	name = "MinesweeperPanel"
	size = MinigameUi.PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for _index in CELL_COUNT:
		_revealed.append(false)
		_flags.append(false)
	_build_board()
	_build_sidebar()
	_refresh()


func _build_board() -> void:
	for index in CELL_COUNT:
		var cell := MinigameUi.block(self, "Cell%d" % index, _cell_rect(index), MinigameUi.CARD_BACK_COLOR)
		var face := MinigameUi.block_label(cell, "Face")
		cell.gui_input.connect(_on_cell_input.bind(index))
		_cells.append(cell)
		_labels.append(face)


func _build_sidebar() -> void:
	var left := MinigameUi.SIDEBAR_LEFT
	MinigameUi.label(
		self, "Rules", "左键揭格，右键或 F 插旗。触屏先开标旗模式。",
		Rect2(left, 2, MinigameUi.SIDEBAR_WIDTH, 56), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	_remaining_label = MinigameUi.label(self, "Remaining", "", Rect2(left, 62, MinigameUi.SIDEBAR_WIDTH, 20))
	_progress_label = MinigameUi.label(self, "Progress", "", Rect2(left, 84, MinigameUi.SIDEBAR_WIDTH, 20))
	_flag_button = MinigameUi.wide_button(self, "FlagMode", "标旗模式：关", Rect2(left, 112, 200, 44))
	_flag_button.gui_input.connect(_on_flag_button_input)
	_status = MinigameUi.label(
		self, "Status", "点一格开始，首点安全。",
		Rect2(left, 164, MinigameUi.SIDEBAR_WIDTH, 44), HORIZONTAL_ALIGNMENT_LEFT, true
	)
	MinigameUi.set_wide_button_text(_flag_button, "标旗模式：关")


func _cell_rect(index: int) -> Rect2:
	var column := index % COLUMNS
	var row := index / COLUMNS
	return Rect2(
		MinigameUi.BOARD_ORIGIN + Vector2(
			column * (CELL_SIZE + CELL_GAP), row * (CELL_SIZE + CELL_GAP)
		),
		Vector2(CELL_SIZE, CELL_SIZE)
	)


## 第一次揭格才布雷：只排除首点这一格，保证首点安全；其余靠玩家推断。
##
## 若把整块 3x3 邻域都排除，首点必然是空白格并一次张开大半个盘，五秒就能通关；
## 所以这里只保证“脚下不是雷”，让 3 雷 5x5 仍然需要判断。
func _place_mines(safe_index: int) -> void:
	var candidates: Array[int] = []
	for index in CELL_COUNT:
		if index != safe_index:
			candidates.append(index)
	var rng := RandomNumberGenerator.new()
	rng.seed = session.puzzle_seed if session != null else 0
	for _slot in MINE_COUNT:
		var pick := rng.randi_range(0, candidates.size() - 1)
		_mines[candidates[pick]] = true
		candidates.remove_at(pick)
	_placed = true


## 桌面左键/触屏点击（非标旗模式）揭一格；踩雷立刻按保底档结算。
func reveal(index: int) -> bool:
	if _finished or index < 0 or index >= CELL_COUNT:
		return false
	if _flags[index] or _revealed[index]:
		return false
	if not _placed:
		_place_mines(index)
		_status.text = "继续揭格，别踩雷。"
	if _mines.has(index):
		_lose(index)
		return true
	_flood(index)
	_refresh()
	return true


## 插旗/撤旗；最多插 MINE_COUNT 面旗，防止把安全格全部插满。
func toggle_flag(index: int) -> bool:
	if _finished or index < 0 or index >= CELL_COUNT or _revealed[index]:
		return false
	if not _flags[index] and flag_count() >= MINE_COUNT:
		return false
	_flags[index] = not _flags[index]
	_paint_cell(index)
	_refresh()
	return true


## 触屏标旗模式：开启后点击等于插旗，不再揭格。
func set_flag_mode(enabled: bool) -> void:
	_flag_mode = enabled
	if _flag_button == null:
		return
	MinigameUi.set_wide_button_text(_flag_button, "标旗模式：开" if enabled else "标旗模式：关")
	MinigameUi.set_wide_button_style(_flag_button, enabled, not _flag_button_enabled)


func is_flag_mode() -> bool:
	return _flag_mode


func get_mine_indices() -> Array[int]:
	var result: Array[int] = []
	for index in CELL_COUNT:
		if _mines.has(index):
			result.append(index)
	result.sort()
	return result


func get_revealed_count() -> int:
	var count := 0
	for index in CELL_COUNT:
		if _revealed[index] and not _mines.has(index):
			count += 1
	return count


func get_flagged_indices() -> Array[int]:
	var result: Array[int] = []
	for index in CELL_COUNT:
		if _flags[index]:
			result.append(index)
	result.sort()
	return result


func flag_count() -> int:
	return get_flagged_indices().size()


func get_focus_index() -> int:
	return _focus


func has_placed_mines() -> bool:
	return _placed


func is_revealed(index: int) -> bool:
	return index >= 0 and index < CELL_COUNT and _revealed[index]


## 8 邻域，用于数字格统计与空白格扩张。
func neighbors(index: int) -> Array[int]:
	var result: Array[int] = []
	var column := index % COLUMNS
	var row := index / COLUMNS
	for dy: int in [-1, 0, 1]:
		for dx: int in [-1, 0, 1]:
			if dx == 0 and dy == 0:
				continue
			var next_column: int = column + dx
			var next_row: int = row + dy
			if next_column < 0 or next_column >= COLUMNS or next_row < 0 or next_row >= ROWS:
				continue
			result.append(next_row * COLUMNS + next_column)
	return result


func adjacent_mines(index: int) -> int:
	var count := 0
	for neighbor: int in neighbors(index):
		if _mines.has(neighbor):
			count += 1
	return count


## 从一格向外张开：数字格只揭自己，空白格继续扩邻域。
func _flood(index: int) -> void:
	var stack: Array[int] = [index]
	while not stack.is_empty():
		var current: int = stack.pop_back()
		if _revealed[current] or _flags[current]:
			continue
		_revealed[current] = true
		_paint_cell(current)
		if adjacent_mines(current) == 0:
			for neighbor: int in neighbors(current):
				if not _revealed[neighbor] and not _flags[neighbor]:
					stack.append(neighbor)
	if get_revealed_count() == SAFE_COUNT:
		_win()


func _lose(hit_index: int) -> void:
	_revealed[hit_index] = true
	_cells[hit_index].color = MinigameUi.DANGER_COLOR
	_cells[hit_index].modulate = Color.WHITE
	_labels[hit_index].text = MINE_TEXT
	for mine: int in _mines:
		_cells[mine].color = MinigameUi.DANGER_COLOR
		_labels[mine].text = MINE_TEXT
	_status.text = "踩雷了，按保底档结算"
	_disable_flag_button()
	_refresh()
	finish(0)


func _win() -> void:
	_status.text = "安全格全开"
	for mine: int in _mines:
		_revealed[mine] = true
		_flags[mine] = true
		_cells[mine].color = MinigameUi.ACTIVE_COLOR
		_labels[mine].text = FLAG_TEXT
	_disable_flag_button()
	_refresh()
	finish(SAFE_COUNT)


func _paint_cell(index: int) -> void:
	var cell := _cells[index]
	var face := _labels[index]
	if _revealed[index]:
		if _mines.has(index):
			cell.color = MinigameUi.DANGER_COLOR
			face.text = MINE_TEXT
			return
		cell.color = MinigameUi.SIDE_COLOR
		var count := adjacent_mines(index)
		face.text = "" if count == 0 else str(count)
		face.add_theme_color_override("font_color", _count_color(count))
	elif _flags[index]:
		cell.color = MinigameUi.ACTIVE_COLOR
		face.text = FLAG_TEXT
		face.add_theme_color_override("font_color", MinigameUi.HIGHLIGHT_COLOR)
	else:
		cell.color = MinigameUi.CARD_BACK_COLOR
		face.text = ""


func _count_color(count: int) -> Color:
	match count:
		1:
			return Color(0.62, 0.80, 1.00)
		2:
			return Color(0.55, 0.90, 0.55)
		3:
			return Color(1.00, 0.72, 0.45)
		4:
			return Color(0.85, 0.70, 1.00)
	return Color(0.95, 0.55, 0.55)


func _refresh() -> void:
	_remaining_label.text = "剩余雷数：%d" % maxi(0, MINE_COUNT - flag_count())
	_progress_label.text = "已揭 %d/%d" % [get_revealed_count(), SAFE_COUNT]
	for index in CELL_COUNT:
		_cells[index].modulate = (
			Color(1.25, 1.25, 1.0) if index == _focus and not _finished else Color.WHITE
		)


func _disable_flag_button() -> void:
	_flag_button_enabled = false
	MinigameUi.set_wide_button_style(_flag_button, false, true)


func _on_flag_button_input(event: InputEvent) -> void:
	if not MinigameUi.is_press(event):
		return
	get_viewport().set_input_as_handled()
	_on_flag_button_pressed()


func _on_flag_button_pressed() -> void:
	if _finished or not _flag_button_enabled:
		return
	set_flag_mode(not _flag_mode)
	_status.text = "标旗模式已开：点击插旗" if _flag_mode else "标旗模式已关：点击揭格"


func _on_cell_input(event: InputEvent, index: int) -> void:
	if _finished:
		return
	if MinigameUi.is_secondary_press(event):
		get_viewport().set_input_as_handled()
		_focus = index
		toggle_flag(index)
		return
	if not MinigameUi.is_press(event):
		return
	get_viewport().set_input_as_handled()
	_focus = index
	if _flag_mode:
		toggle_flag(index)
	else:
		reveal(index)


## 方向键移动焦点；Enter/Space 按当前模式揭格或插旗；F 始终插旗。
func _unhandled_input(event: InputEvent) -> void:
	if not visible or _finished:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if MinigameUi.is_flag_key(event):
		get_viewport().set_input_as_handled()
		toggle_flag(_focus)
		return
	var target := MinigameUi.grid_move(_focus, (event as InputEventKey).keycode, COLUMNS, ROWS)
	if target != _focus:
		_focus = target
		get_viewport().set_input_as_handled()
		_refresh()
		return
	if MinigameUi.is_activate_key(event):
		get_viewport().set_input_as_handled()
		if _flag_mode:
			toggle_flag(_focus)
		else:
			reveal(_focus)
