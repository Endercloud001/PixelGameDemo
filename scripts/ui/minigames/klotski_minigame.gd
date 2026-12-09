class_name KlotskiMinigame
extends MinigamePanel

## 4×5 浅解华容道（阶段 5 T4b，ADR-0007 决策 2 + G1-B Q3 拖动手势卫生）。
##
## 棋盘 4 列 × 5 行、每格 48 像素，占 192×240；主块为 2×2。按 `session.puzzle_seed`
## 从预设的可解浅解局面池确定性抽取（每局 3–5 步即通），主块左上格滑到底边中间
## `EXIT_CELL` 即通关；步数越接近标准步数分档越高，提前放弃只拿保底。
##
## 输入等价路径：
## - 单指/鼠标左键沿可移动轴拖动：越 `DRAG_THRESHOLD` 才视为拖动，松手吸附格网。
## - 选块后方向键：Tab 切换选中块，方向键按格移动，等价于拖动。
##
## 手势卫生（G1-B Q3 硬要求）：
## - 按下绑定单一指针 ID；松手只解析一次目标，非法位移原样回弹。
## - 前后台暂停或失焦时立即清理进行中手势，未被提交的位移直接放弃。
## - 主块到出口只触发一次 `finish()`，抬手不会命中下一屏的奖励确认。

const COLS := 4
const ROWS := 5
const CELL := 48.0
const DRAG_THRESHOLD := 6.0
const MOUSE_POINTER := -2
const BOARD_ORIGIN := Vector2.ZERO
const BOARD_SIZE := Vector2(COLS * CELL, ROWS * CELL)
const PANEL_SIZE := Vector2(480, 240)
const EXIT_CELL := Vector2i(1, 3)
const PANEL_INK := Color("232b36")
const BOARD_INK := Color("161b23")
const GRID_INK := Color("2f3945")
const MAIN_COLOR := Color("e0a45a")
const VERTICAL_COLOR := Color("5a8fe0")
const SINGLE_COLOR := Color("7f8b99")
const BLOCK_INK := Color("14111a")
const FOCUS_COLOR := Color("ffe8a3")
const EXIT_TINT := Color(1.0, 0.91, 0.55, 0.16)

## 预设浅解局面池：每项给出标准步数与全部块位，主块排第一。
const PRESETS: Array = [
	{"par": 3, "pieces": [
		{"x": 1, "y": 0, "w": 2, "h": 2, "kind": "main"},
		{"x": 0, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 3, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 1, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 2, "w": 1, "h": 1, "kind": "single"},
	]},
	{"par": 5, "pieces": [
		{"x": 1, "y": 0, "w": 2, "h": 2, "kind": "main"},
		{"x": 0, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 3, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 1, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 3, "w": 1, "h": 1, "kind": "single"},
	]},
	{"par": 5, "pieces": [
		{"x": 1, "y": 1, "w": 2, "h": 2, "kind": "main"},
		{"x": 0, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 3, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 1, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 4, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 4, "w": 1, "h": 1, "kind": "single"},
	]},
	{"par": 6, "pieces": [
		{"x": 1, "y": 0, "w": 2, "h": 2, "kind": "main"},
		{"x": 0, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 3, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 1, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 4, "w": 1, "h": 1, "kind": "single"},
	]},
	{"par": 7, "pieces": [
		{"x": 1, "y": 0, "w": 2, "h": 2, "kind": "main"},
		{"x": 0, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 3, "y": 0, "w": 1, "h": 2, "kind": "vertical"},
		{"x": 1, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 2, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 3, "w": 1, "h": 1, "kind": "single"},
		{"x": 1, "y": 4, "w": 1, "h": 1, "kind": "single"},
		{"x": 2, "y": 4, "w": 1, "h": 1, "kind": "single"},
	]},
]

var pieces: Array = []
var moves := 0
var par := 0
var preset_index := 0

var _selected_piece := 0
var _pointer_id := -1
var _press_pos := Vector2.ZERO
var _pointer_pos := Vector2.ZERO
var _dragging := false
var _press_piece := -1
var _axis := ""
var _drag_cells := 0
var _flash := ""
var _status: Label
var _hint: Label
var _flash_label: Label
var _give_up: Button


func _build() -> void:
	name = "KlotskiMinigame"
	size = PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build_board()
	_build_hud()
	grab_focus()
	queue_redraw()


## 同一种子重玩必须抽到同一预设、同一块位。
func _build_board() -> void:
	preset_index = posmod(session.puzzle_seed, PRESETS.size())
	var preset: Dictionary = PRESETS[preset_index]
	par = int(preset.get("par", 0))
	pieces = []
	for spec: Dictionary in preset["pieces"]:
		pieces.append({
			"x": int(spec["x"]), "y": int(spec["y"]),
			"w": int(spec["w"]), "h": int(spec["h"]),
			"kind": str(spec["kind"]),
		})
	_selected_piece = 0


func _build_hud() -> void:
	_status = Label.new()
	_status.name = "Status"
	_status.position = Vector2(200, 6)
	_status.size = Vector2(272, 40)
	UiFont.apply(_status)
	add_child(_status)
	_hint = Label.new()
	_hint.name = "Hint"
	_hint.position = Vector2(200, 48)
	_hint.size = Vector2(272, 96)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint.text = "把主块推到出口：沿空位拖动，松手吸附；也可选块后按方向键。"
	UiFont.apply(_hint)
	add_child(_hint)
	_flash_label = Label.new()
	_flash_label.name = "Flash"
	_flash_label.position = Vector2(200, 148)
	_flash_label.size = Vector2(272, 44)
	_flash_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	UiFont.apply(_flash_label)
	add_child(_flash_label)
	_give_up = Button.new()
	_give_up.name = "GiveUp"
	_give_up.position = Vector2(200, 196)
	_give_up.size = Vector2(120, 40)
	_give_up.text = "放弃本局"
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
	_status.text = "步数 %d / 标准 %d\n选中：%s" % [moves, par, _selection_text()]
	_flash_label.text = _flash


func _selection_text() -> String:
	if _selected_piece < 0 or _selected_piece >= pieces.size():
		return "无"
	return {
		"main": "主块", "vertical": "竖块", "single": "小方块",
	}.get(str(pieces[_selected_piece]["kind"]), "小方块")


# --- 棋盘状态 ---------------------------------------------------------------


func is_solved() -> bool:
	var main: Dictionary = pieces[0]
	return (
		int(main["x"]) == EXIT_CELL.x and int(main["y"]) == EXIT_CELL.y
		and int(main["w"]) == 2 and int(main["h"]) == 2
	)


## 通关按「标准步数 + 超出步数」扣分；提前放弃拿保底。
func get_score() -> int:
	if is_solved():
		return maxi(40, 100 - 10 * maxi(0, moves - par))
	return 0


func get_moves() -> int:
	return moves


func get_par() -> int:
	return par


func get_flash_text() -> String:
	return _flash


func get_selected_piece() -> int:
	return _selected_piece


func get_pointer_id() -> int:
	return _pointer_id


func is_dragging() -> bool:
	return _dragging


func get_main_cell() -> Vector2i:
	return Vector2i(int(pieces[0]["x"]), int(pieces[0]["y"]))


func get_pieces_snapshot() -> Array:
	return pieces.duplicate(true)


## 供确定性测试对照：同一种子必须得到同一签名。
func get_state_key() -> String:
	var parts := PackedStringArray()
	for piece: Dictionary in pieces:
		parts.append("%d,%d,%d,%d" % [
			int(piece["x"]), int(piece["y"]), int(piece["w"]), int(piece["h"]),
		])
	return "klotski|%d|%d|%s" % [session.puzzle_seed, preset_index, "/".join(parts)]


# --- 手势 -------------------------------------------------------------------


## 按下即绑定单一指针；重复按下在松开前被忽略。
func pointer_down(pos: Vector2, pointer_id: int) -> void:
	if _finished or _pointer_id != -1:
		return
	_pointer_id = pointer_id
	_press_pos = pos
	_pointer_pos = pos
	_dragging = false
	_axis = ""
	_drag_cells = 0
	_press_piece = _piece_at(pos)
	_flash = ""
	_update_hud()
	queue_redraw()


func pointer_move(pos: Vector2) -> void:
	if _finished or _pointer_id == -1:
		return
	_pointer_pos = pos
	var delta := pos - _press_pos
	if not _dragging and _press_piece >= 0 and delta.length() > DRAG_THRESHOLD:
		_dragging = true
		_axis = "x" if absf(delta.x) >= absf(delta.y) else "y"
		_selected_piece = _press_piece
	if _dragging:
		var cells := roundi(delta.x / CELL) if _axis == "x" else roundi(delta.y / CELL)
		_drag_cells = clampi(cells, -ROWS, ROWS)
	queue_redraw()


## 松手只解析一次目标：拖过则按格吸附（非法回弹），未拖过则选中该块。
##
## 末帧拖动可能与抬手合并进同一个事件，因此按最终 `pos - _press_pos` 复算一次格数，
## 避免沿用上一帧的 `_drag_cells` 漏算最后一格。
func pointer_up(pos: Vector2) -> void:
	if _finished or _pointer_id == -1:
		return
	_pointer_pos = pos
	var was_dragging := _dragging
	var piece := _press_piece
	var axis := _axis
	var cells := _drag_cells
	if was_dragging and not axis.is_empty():
		var delta := pos - _press_pos
		cells = roundi(delta.x / CELL) if axis == "x" else roundi(delta.y / CELL)
		cells = clampi(cells, -ROWS, ROWS)
	_pointer_id = -1
	_dragging = false
	_axis = ""
	_drag_cells = 0
	_press_piece = -1
	if was_dragging:
		if piece >= 0:
			_try_shift(piece, axis, cells)
	else:
		_selected_piece = piece
		_flash = ""
	_update_hud()
	queue_redraw()


## 暂停/失焦：清空指针绑定，未提交的位移直接放弃（块留在原格）。
func cancel_gesture(reason: String = "") -> void:
	var interrupted := _pointer_id != -1 or _dragging
	_pointer_id = -1
	_dragging = false
	_axis = ""
	_drag_cells = 0
	_press_piece = -1
	if interrupted:
		_flash = "手势已清理，请重新按住滑块" if reason.is_empty() else reason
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


## Tab 切换选中块；方向键把选中块按格移动一格（等价拖动）。
func handle_key(keycode: Key) -> bool:
	if _finished or _dragging:
		return false
	match keycode:
		KEY_TAB:
			if pieces.is_empty():
				return false
			_selected_piece = (_selected_piece + 1) % pieces.size()
			_update_hud()
			queue_redraw()
			return true
		KEY_LEFT:
			return _keyboard_shift(Vector2i(-1, 0))
		KEY_RIGHT:
			return _keyboard_shift(Vector2i(1, 0))
		KEY_UP:
			return _keyboard_shift(Vector2i(0, -1))
		KEY_DOWN:
			return _keyboard_shift(Vector2i(0, 1))
	return false


func _keyboard_shift(direction: Vector2i) -> bool:
	if _selected_piece < 0 or _selected_piece >= pieces.size():
		return false
	var axis := "x" if direction.x != 0 else "y"
	var cells := direction.x if direction.x != 0 else direction.y
	_try_shift(_selected_piece, axis, cells)
	_update_hud()
	queue_redraw()
	return true


## 逐格检查路径后提交位移；非法位移不改变棋局并提示回弹。
func _try_shift(index: int, axis: String, cells: int) -> bool:
	if index < 0 or index >= pieces.size() or axis.is_empty():
		return false
	# 没跨过一格：吸附回原格，不算非法位移。
	if cells == 0:
		_flash = ""
		return false
	var piece: Dictionary = pieces[index]
	var step := signi(cells)
	var target_x := int(piece["x"])
	var target_y := int(piece["y"])
	for offset in range(1, absi(cells) + 1):
		var next_x := target_x + (step * offset if axis == "x" else 0)
		var next_y := target_y + (step * offset if axis == "y" else 0)
		if not _can_place(index, next_x, next_y):
			_flash = "非法位移，已回弹"
			_update_hud()
			queue_redraw()
			return false
	piece["x"] = target_x + (step * absi(cells) if axis == "x" else 0)
	piece["y"] = target_y + (step * absi(cells) if axis == "y" else 0)
	moves += 1
	_flash = ""
	_update_hud()
	queue_redraw()
	if is_solved():
		finish(get_score())
	return true


func _can_place(index: int, x: int, y: int) -> bool:
	var piece: Dictionary = pieces[index]
	var width := int(piece["w"])
	var height := int(piece["h"])
	if x < 0 or y < 0 or x + width > COLS or y + height > ROWS:
		return false
	var target := Rect2i(x, y, width, height)
	for other in pieces.size():
		if other == index:
			continue
		if target.intersects(_rect_of(other)):
			return false
	return true


func _rect_of(index: int) -> Rect2i:
	var piece: Dictionary = pieces[index]
	return Rect2i(int(piece["x"]), int(piece["y"]), int(piece["w"]), int(piece["h"]))


func _piece_at(pos: Vector2) -> int:
	var local := pos - BOARD_ORIGIN
	var cell := Vector2i(floori(local.x / CELL), floori(local.y / CELL))
	for index in pieces.size():
		if _rect_of(index).has_point(cell):
			return index
	return -1


# --- 绘制 -------------------------------------------------------------------


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), PANEL_INK, true)
	draw_rect(Rect2(BOARD_ORIGIN, BOARD_SIZE), BOARD_INK, true)
	# 出口：主块左上格落在 (1,3) 时 2×2 区域覆盖底边中间。
	draw_rect(Rect2(EXIT_CELL.x * CELL, EXIT_CELL.y * CELL, CELL * 2, CELL * 2), EXIT_TINT, true)
	for column in range(1, COLS):
		draw_line(
			BOARD_ORIGIN + Vector2(column * CELL, 0),
			BOARD_ORIGIN + Vector2(column * CELL, BOARD_SIZE.y), GRID_INK, 1.0,
		)
	for row in range(1, ROWS):
		draw_line(
			BOARD_ORIGIN + Vector2(0, row * CELL),
			BOARD_ORIGIN + Vector2(BOARD_SIZE.x, row * CELL), GRID_INK, 1.0,
		)
	draw_rect(Rect2(EXIT_CELL.x * CELL, BOARD_SIZE.y - 4, CELL * 2, 4), FOCUS_COLOR, true)
	for index in pieces.size():
		if _dragging and index == _press_piece:
			continue
		_draw_piece(index)
	if _dragging and _press_piece >= 0:
		var offset := Vector2.ZERO
		if _axis == "x":
			offset.x = _drag_cells * CELL
		elif _axis == "y":
			offset.y = _drag_cells * CELL
		_draw_piece(_press_piece, offset)


func _draw_piece(index: int, offset: Vector2 = Vector2.ZERO) -> void:
	var piece: Dictionary = pieces[index]
	var rect := Rect2(
		BOARD_ORIGIN + Vector2(int(piece["x"]), int(piece["y"])) * CELL + offset,
		Vector2(int(piece["w"]), int(piece["h"])) * CELL,
	).grow(-2.0)
	var color: Color = SINGLE_COLOR
	match str(piece["kind"]):
		"main":
			color = MAIN_COLOR
		"vertical":
			color = VERTICAL_COLOR
	draw_rect(rect, color, true)
	var outline := FOCUS_COLOR if index == _selected_piece else BLOCK_INK
	draw_rect(rect, outline, false, 2.0)
