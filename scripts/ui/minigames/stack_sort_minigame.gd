class_name StackSortMinigame
extends MinigamePanel

## 三列堆叠排序（阶段 5 T4b，ADR-0007 决策 2 + G1-B Q3 拖动手势卫生）。
##
## 按 `session.puzzle_seed` 确定性地把 3 种颜色各 2 块分到 3 列；每列最多 3 块，
## 只能移动最上方的色块，叠到有空位的列顶端，摆成「每列同色」即完成。
## 只要还有空位就一定能靠有限次移动摆好，因此生成的题面天然可解。
##
## 输入等价路径：
## - 单指/鼠标左键拖动：越 `DRAG_THRESHOLD` 才视为拖动；松手只解析一次落点。
## - 点源再点目的：按下到抬起未越阈值时选中该列，再点目标列移动。
## - 方向键移动列光标 + 回车/空格：第一次选中源列，第二次放下。
##
## 手势卫生（G1-B Q3 硬要求）：
## - 按下即绑定单一指针 ID，拖动期间忽略其他指针。
## - 非法落点（列已满、空白区、同一列）不改变棋局并显示回退提示。
## - 前后台暂停或失焦时立即清理进行中手势并让跟随指针的色块回弹。
## - 完成最后一拖只触发一次 `finish()`，抬手不会命中下一屏的奖励确认。

const COLUMN_COUNT := 3
const CAPACITY := 3
const COLOR_COUNT := 3
const BLOCKS_PER_COLOR := 2
const DRAG_THRESHOLD := 6.0
const MOUSE_POINTER := -2
const COLUMN_LEFT := 6.0
const COLUMN_STEP := 98.0
const COLUMN_WIDTH := 90.0
const COLUMN_TOP := 40.0
const COLUMN_BOTTOM := 236.0
const BLOCK_SIZE := 44.0
const BLOCK_GAP := 8.0
const PANEL_SIZE := Vector2(480, 240)
const PANEL_INK := Color("232b36")
const COLUMN_INK := Color("37424f")
const BLOCK_INK := Color("14111a")
const FOCUS_COLOR := Color("ffe8a3")
const COLORS: Array = [Color("e05a5a"), Color("5ab6e0"), Color("e0c25a")]
const COLOR_ASSIGNMENTS: Array = [
	[0, 1, 2], [0, 2, 1], [1, 0, 2], [1, 2, 0], [2, 0, 1], [2, 1, 0],
]

var columns: Array = []
var moves := 0
var par := 0

var _cursor := 0
var _selected := -1
var _pointer_id := -1
var _press_pos := Vector2.ZERO
var _pointer_pos := Vector2.ZERO
var _dragging := false
var _drag_column := -1
var _flash := ""
var _status: Label
var _hint: Label
var _flash_label: Label
var _give_up: Button


func _build() -> void:
	name = "StackSortMinigame"
	size = PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build_board()
	par = _par_moves()
	_build_hud()
	grab_focus()
	queue_redraw()


## 同一种子重玩必须得到完全相同的题面。
func _build_board() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = session.puzzle_seed
	for _attempt in 64:
		var blocks: Array = []
		for color in COLOR_COUNT:
			for _copy in BLOCKS_PER_COLOR:
				blocks.append(color)
		for index in range(blocks.size() - 1, 0, -1):
			var swap := rng.randi_range(0, index)
			var hold: Variant = blocks[index]
			blocks[index] = blocks[swap]
			blocks[swap] = hold
		var deal: Array = []
		for column in COLUMN_COUNT:
			var stack: Array = []
			for slot in BLOCKS_PER_COLOR:
				stack.append(int(blocks[column * BLOCKS_PER_COLOR + slot]))
			deal.append(stack)
		columns = deal
		if not is_solved():
			return
	# 理论上不会走到这里；退化为固定且未完成的确定性题面。
	columns = [[0, 1], [1, 2], [2, 0]]


func _build_hud() -> void:
	_status = Label.new()
	_status.name = "Status"
	_status.position = Vector2(300, 6)
	_status.size = Vector2(176, 40)
	UiFont.apply(_status)
	add_child(_status)
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.position = Vector2(300, 48)
	_hint.size = Vector2(176, 100)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.text = "拖动或点选色块；方向键与回车等价。"
	UiFont.apply(_hint)
	add_child(_hint)
	_flash_label = Label.new()
	_flash_label.name = "Flash"
	_flash_label.position = Vector2(300, 150)
	_flash_label.size = Vector2(176, 44)
	_flash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply(_flash_label)
	add_child(_flash_label)
	_give_up = Button.new()
	_give_up.name = "GiveUp"
	_give_up.position = Vector2(300, 196)
	_give_up.size = Vector2(176, 40)
	_give_up.text = "放弃结算"
	_give_up.pressed.connect(_on_give_up)
	_give_up.gui_input.connect(_accept_give_up_touch)
	UiFont.apply(_give_up)
	add_child(_give_up)
	_update_hud()


## Android 关闭了「触摸模拟鼠标」（project.godot），`Button.pressed` 收不到 ScreenTouch；
## 参照 `save_menu_view._accept_touch` 直接在按下时结算，鼠标/键盘仍走 `pressed`。
func _accept_give_up_touch(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed and not _give_up.disabled:
		_give_up.accept_event()
		_on_give_up()


func _on_give_up() -> void:
	if not _finished:
		finish(get_score())


func _update_hud() -> void:
	if _status == null:
		return
	_status.text = "步数 %d / 标准 %d" % [moves, par]
	_flash_label.text = _flash


# --- 棋盘状态 ---------------------------------------------------------------


func is_solved() -> bool:
	return _state_solved(columns)


func _state_solved(state: Array) -> bool:
	for column: Array in state:
		if column.is_empty():
			return false
		for block: Variant in column:
			if int(block) != int(column[0]):
				return false
	return true


func _state_key(state: Array) -> String:
	var rows := PackedStringArray()
	for column: Array in state:
		var parts := PackedStringArray()
		for block: Variant in column:
			parts.append(str(int(block)))
		rows.append("-".join(parts))
	return "/".join(rows)


## 完成度：在 3! 种「颜色→列」指派里取最多已归位色块数。
func _best_match() -> int:
	var best := 0
	for assignment: Array in COLOR_ASSIGNMENTS:
		var matched := 0
		for column in COLUMN_COUNT:
			for block: Variant in columns[column]:
				if int(block) == int(assignment[column]):
					matched += 1
		best = maxi(best, matched)
	return best


func _completion_percent() -> int:
	return _best_match() * 100 / (COLOR_COUNT * BLOCKS_PER_COLOR)


## 标准步数：用同规则的广度优先搜索求最短解（同色块等价，状态空间很小）。
func _par_moves() -> int:
	var start: Array = []
	for column: Array in columns:
		start.append(column.duplicate())
	if _state_solved(start):
		return 0
	var seen := {_state_key(start): true}
	var queue: Array = [[start, 0]]
	var head := 0
	while head < queue.size():
		var entry: Array = queue[head]
		head += 1
		var state: Array = entry[0]
		var depth: int = int(entry[1])
		for source in COLUMN_COUNT:
			if (state[source] as Array).is_empty():
				continue
			for target in COLUMN_COUNT:
				if target == source:
					continue
				if (state[target] as Array).size() >= CAPACITY:
					continue
				var next: Array = []
				for column: Array in state:
					next.append(column.duplicate())
				(next[target] as Array).append((next[source] as Array).pop_back())
				var key := _state_key(next)
				if seen.has(key):
					continue
				seen[key] = true
				if _state_solved(next):
					return depth + 1
				queue.append([next, depth + 1])
	return COLOR_COUNT * BLOCKS_PER_COLOR


## 已摆好按「标准步数 + 超出步数」扣分；提前结算按完成度给分（顶档留给真正完成）。
func get_score() -> int:
	if is_solved():
		return maxi(50, 100 - 10 * maxi(0, moves - par))
	return mini(90, _completion_percent())


func get_moves() -> int:
	return moves


func get_par() -> int:
	return par


func get_flash_text() -> String:
	return _flash


func get_selected_column() -> int:
	return _selected


func get_pointer_id() -> int:
	return _pointer_id


func is_dragging() -> bool:
	return _dragging


func get_board_snapshot() -> Array:
	return columns.duplicate(true)


## 供确定性测试对照：同一种子必须得到同一签名。
func get_state_key() -> String:
	var rows := PackedStringArray()
	for column: Array in columns:
		var parts := PackedStringArray()
		for block: Variant in column:
			parts.append(str(int(block)))
		rows.append("-".join(parts))
	return "stack_sort|%d|%s" % [session.puzzle_seed, "/".join(rows)]


# --- 手势 -------------------------------------------------------------------


## 按下即绑定单一指针；重复按下在松开前被忽略。
func pointer_down(pos: Vector2, pointer_id: int) -> void:
	if _finished or _pointer_id != -1:
		return
	_pointer_id = pointer_id
	_press_pos = pos
	_pointer_pos = pos
	_dragging = false
	_drag_column = _column_at(pos)
	_flash = ""
	_update_hud()
	queue_redraw()


func pointer_move(pos: Vector2) -> void:
	if _finished or _pointer_id == -1:
		return
	_pointer_pos = pos
	if not _dragging and _drag_column >= 0 \
			and pos.distance_to(_press_pos) > DRAG_THRESHOLD:
		_dragging = true
		_selected = -1
	queue_redraw()


## 松手只解析一次落点：拖过则尝试落子，未拖过则按点选处理。
func pointer_up(pos: Vector2) -> void:
	if _finished or _pointer_id == -1:
		return
	_pointer_pos = pos
	var source := _drag_column
	var was_dragging := _dragging
	_pointer_id = -1
	_dragging = false
	_drag_column = -1
	if was_dragging:
		_try_move(source, _column_at(pos))
	else:
		_tap_column(_column_at(_press_pos))
	_update_hud()
	queue_redraw()


## 暂停/失焦：清空指针绑定并让跟随指针的色块回弹，不改棋局。
func cancel_gesture(reason: String = "") -> void:
	var interrupted := _pointer_id != -1 or _dragging
	_pointer_id = -1
	_dragging = false
	_drag_column = -1
	if interrupted:
		_flash = "手势已清理，请重新按住色块" if reason.is_empty() else reason
		_update_hud()
	queue_redraw()


func _notification(what: int) -> void:
	if what in [
		NOTIFICATION_APPLICATION_PAUSED,
		NOTIFICATION_APPLICATION_FOCUS_OUT,
		NOTIFICATION_WM_WINDOW_FOCUS_OUT,
	]:
		cancel_gesture()


func _gui_input(event: InputEvent) -> void:
	if _finished:
		return
	if event is InputEventScreenTouch:
		# 触控取消（系统回收/手势被打断）必须回弹清理，不能当成正常抬手提交。
		if event.canceled and event.index == _pointer_id:
			cancel_gesture()
			accept_event()
		elif event.pressed and _pointer_id == -1:
			pointer_down(event.position, event.index)
			accept_event()
		elif not event.pressed and event.index == _pointer_id:
			pointer_up(event.position)
			accept_event()
	elif event is InputEventScreenDrag:
		if event.index == _pointer_id:
			pointer_move(event.position)
			accept_event()
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and _pointer_id == -1:
			pointer_down(event.position, MOUSE_POINTER)
			accept_event()
		elif not event.pressed and _pointer_id == MOUSE_POINTER:
			pointer_up(event.position)
			accept_event()
	elif event is InputEventMouseMotion:
		if _pointer_id == MOUSE_POINTER:
			pointer_move(event.position)
	elif event is InputEventKey and event.pressed and not event.echo:
		if handle_key(event.keycode):
			accept_event()


## 点源再点目的；`column` 为 -1（空白区）时取消选择。
func _tap_column(column: int) -> void:
	if column < 0 or column >= COLUMN_COUNT:
		_selected = -1
		return
	if _selected == column:
		_selected = -1
		_flash = "已取消选择"
		return
	if _selected < 0:
		if (columns[column] as Array).is_empty():
			_flash = "该列没有色块"
			_update_hud()
			return
		_selected = column
		_flash = "已选第 %d 列，再点目标列放下" % (column + 1)
		return
	var source := _selected
	_selected = -1
	_try_move(source, column)


## 方向键移动列光标；回车/空格第一次选中源列，第二次放到光标列。
func handle_key(keycode: Key) -> bool:
	if _finished or _dragging:
		return false
	match keycode:
		KEY_LEFT, KEY_UP:
			_cursor = maxi(0, _cursor - 1)
			queue_redraw()
			return true
		KEY_RIGHT, KEY_DOWN:
			_cursor = mini(COLUMN_COUNT - 1, _cursor + 1)
			queue_redraw()
			return true
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if _selected < 0:
				if (columns[_cursor] as Array).is_empty():
					_flash = "该列没有色块"
					return true
				_selected = _cursor
				_flash = "已选第 %d 列，再点目标列放下" % (_cursor + 1)
			else:
				var source := _selected
				_selected = -1
				_try_move(source, _cursor)
			_update_hud()
			queue_redraw()
			return true
	return false


## 尝试把源列顶端色块叠到目标列；非法落点保持棋局并提示回退。
func _try_move(source: int, target: int) -> bool:
	if source < 0 or target < 0 or source >= COLUMN_COUNT or target >= COLUMN_COUNT:
		_flash = "非法落点，已回退原处"
		_update_hud()
		return false
	if source == target:
		_flash = "非法落点，已回退原处"
		_update_hud()
		return false
	var from: Array = columns[source]
	var to: Array = columns[target]
	if from.is_empty() or to.size() >= CAPACITY:
		_flash = "非法落点，已回退原处"
		_update_hud()
		return false
	to.append(from.pop_back())
	moves += 1
	_flash = ""
	_update_hud()
	queue_redraw()
	if is_solved():
		finish(get_score())
	return true


# --- 绘制 -------------------------------------------------------------------


func _column_at(pos: Vector2) -> int:
	for column in COLUMN_COUNT:
		if _column_rect(column).has_point(pos):
			return column
	return -1


func _column_rect(column: int) -> Rect2:
	return Rect2(
		COLUMN_LEFT + column * COLUMN_STEP, COLUMN_TOP,
		COLUMN_WIDTH, COLUMN_BOTTOM - COLUMN_TOP,
	)


func _block_rect(column: int, level: int) -> Rect2:
	var left := COLUMN_LEFT + column * COLUMN_STEP + (COLUMN_WIDTH - BLOCK_SIZE) * 0.5
	var top := COLUMN_BOTTOM - BLOCK_SIZE - level * (BLOCK_SIZE + BLOCK_GAP)
	return Rect2(left, top, BLOCK_SIZE, BLOCK_SIZE)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), PANEL_INK, true)
	for column in COLUMN_COUNT:
		var rect := _column_rect(column)
		draw_rect(rect, COLUMN_INK, true)
		var outline := FOCUS_COLOR if _selected == column or _cursor == column else BLOCK_INK
		draw_rect(rect, outline, false, 2.0)
		var stack: Array = columns[column]
		for level in stack.size():
			if _dragging and _drag_column == column and level == stack.size() - 1:
				continue
			_draw_block(_block_rect(column, level), int(stack[level]))
	if _dragging and _drag_column >= 0 and not (columns[_drag_column] as Array).is_empty():
		var half := BLOCK_SIZE * 0.5
		_draw_block(
			Rect2(_pointer_pos - Vector2(half, half), Vector2(BLOCK_SIZE, BLOCK_SIZE)),
			int((columns[_drag_column] as Array).back()),
		)


func _draw_block(rect: Rect2, color: int) -> void:
	draw_rect(rect, COLORS[clampi(color, 0, COLORS.size() - 1)], true)
	draw_rect(rect, BLOCK_INK, false, 2.0)
