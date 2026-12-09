class_name MinigameUi
extends RefCounted

## 点击类小游戏共用的小部件工厂（T4a：4x4 记忆翻牌、21 点、5x5 扫雷）。
##
## 只负责按 `640x360` 逻辑视口的像素风规格创建 Label、可点击色块与宽按钮，
## 规则、计分与输入锁留在各面板里，保证自动测试能直接驱动与玩家点击同一套入口。
##
## 点击类面板在 600x240 的 `MinigameView/Board/PanelHost` 内使用 600x224，坐标从宿主左上角算起：
## 左侧 0-222 是棋盘格，右侧 236-600 是规则/计分/按钮侧栏。

const PANEL_SIZE := Vector2(600, 224)
const BOARD_ORIGIN := Vector2(0, 1)
const SIDEBAR_LEFT := 236.0
const SIDEBAR_WIDTH := 364.0

const TEXT_COLOR := Color(0.92, 0.96, 1.0)
const MUTED_COLOR := Color(0.62, 0.68, 0.76)
const HIGHLIGHT_COLOR := Color(1.0, 0.95, 0.55)
const ACTIVE_COLOR := Color(0.34, 0.46, 0.28)
const DANGER_COLOR := Color(0.52, 0.22, 0.22)
const BUTTON_IDLE_COLOR := Color(0.19, 0.25, 0.30)
const BUTTON_FOCUS_COLOR := Color(0.34, 0.46, 0.28)
const BUTTON_DISABLED_COLOR := Color(0.14, 0.17, 0.21)
const CARD_BACK_COLOR := Color(0.22, 0.29, 0.35)
const CARD_FACE_COLOR := Color(0.43, 0.56, 0.46)
const CARD_MATCH_COLOR := Color(0.27, 0.37, 0.31)
const SIDE_COLOR := Color(0.14, 0.18, 0.23)


## 创建一行说明文字；`wrap` 为真时按矩形宽度自动换行。
##
## 先入树再定尺寸：`Label` 在入树时会按最小尺寸重算矩形，先设 `size` 会被自动换行前的
## 文本宽度覆盖，导致换行失效、文字溢出面板。
static func label(
	parent: Control, node_name: String, text: String, rect: Rect2,
	alignment := HORIZONTAL_ALIGNMENT_LEFT, wrap := false,
) -> Label:
	var item := Label.new()
	item.name = node_name
	item.text = text
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.horizontal_alignment = alignment
	item.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	if wrap:
		item.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	item.add_theme_color_override("font_color", TEXT_COLOR)
	UiFont.apply(item)
	parent.add_child(item)
	item.position = rect.position
	item.size = rect.size
	return item


## 创建可点击色块；`gui_input` 由调用方连接。
static func block(parent: Control, node_name: String, rect: Rect2, color: Color) -> ColorRect:
	var item := ColorRect.new()
	item.name = node_name
	item.position = rect.position
	item.size = rect.size
	item.color = color
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(item)
	return item


## 在色块正中放一个单行文字（棋盘格的牌面/数字/旗标）。
static func block_label(
	host: Control, node_name: String, alignment := HORIZONTAL_ALIGNMENT_CENTER,
) -> Label:
	var item := Label.new()
	item.name = node_name
	item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	item.horizontal_alignment = alignment
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.add_theme_color_override("font_color", TEXT_COLOR)
	UiFont.apply(item)
	host.add_child(item)
	item.position = Vector2.ZERO
	item.size = host.size
	return item


## 像素风宽按钮：色块 + 居中文字。
##
## 项目关闭了触屏的鼠标模拟（`pointing/emulate_mouse_from_touch=false`），`Button` 需要额外的
## 触屏桥接才能两端一致；这里与 `EventView` 的选择项一样用色块 + `gui_input` 只认「按下」，
## 鼠标与触屏走同一条入口，也就天然满足「抬手不再触发下一步」。
static func wide_button(parent: Control, node_name: String, text: String, rect: Rect2) -> ColorRect:
	var item := block(parent, node_name, rect, BUTTON_IDLE_COLOR)
	block_label(item, "Label")
	set_wide_button_text(item, text)
	return item


static func set_wide_button_text(button: ColorRect, text: String) -> void:
	(button.get_node("Label") as Label).text = text


## 焦点/禁用只改配色：像素风没有圆角与阴影，状态差异靠色块亮度表达。
static func set_wide_button_style(button: ColorRect, focused: bool, disabled := false) -> void:
	var label := button.get_node("Label") as Label
	if disabled:
		button.color = BUTTON_DISABLED_COLOR
		label.add_theme_color_override("font_color", MUTED_COLOR)
		return
	button.color = BUTTON_FOCUS_COLOR if focused else BUTTON_IDLE_COLOR
	label.add_theme_color_override("font_color", HIGHLIGHT_COLOR if focused else TEXT_COLOR)


## 只认按下（不认抬起）：结束一局后的抬手不会顺带触发下一格或下一屏确认。
static func is_press(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.pressed and event.button_index == MOUSE_BUTTON_LEFT and not event.double_click
	return event is InputEventScreenTouch and event.pressed and not event.double_tap


## 桌面右键标旗；触屏没有右键，改用面板里的「标旗模式」开关。
static func is_secondary_press(event: InputEvent) -> bool:
	return (
		event is InputEventMouseButton and event.pressed
		and event.button_index == MOUSE_BUTTON_RIGHT and not event.double_click
	)


static func is_activate_key(event: InputEvent) -> bool:
	if not event is InputEventKey or not event.pressed or event.echo:
		return false
	var key := (event as InputEventKey).keycode
	return key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or event.is_action_pressed("ui_accept")


static func is_flag_key(event: InputEvent) -> bool:
	return (
		event is InputEventKey and event.pressed and not event.echo
		and (event as InputEventKey).keycode == KEY_F
	)


## 方向键在 rows x columns 网格里移动焦点；非方向键原样返回，交给调用方判激活。
static func grid_move(index: int, keycode: int, columns: int, rows: int) -> int:
	if index < 0 or index >= columns * rows:
		return 0
	var column := index % columns
	var row := index / columns
	match keycode:
		KEY_LEFT:
			column = maxi(0, column - 1)
		KEY_RIGHT:
			column = mini(columns - 1, column + 1)
		KEY_UP:
			row = maxi(0, row - 1)
		KEY_DOWN:
			row = mini(rows - 1, row + 1)
		_:
			return index
	return row * columns + column
