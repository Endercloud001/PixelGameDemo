extends Node2D

## T5-5 展示场景的屏幕 HUD 与操作条（640×360 屏幕坐标，不受相机 zoom 影响）。
##
## 顶部四行实时读数 + 一排可点按钮；桌面键位与触屏点按走同一入口，
## 因此双端试玩时不需要再记一套手势。
## 必需读数：当前方案（A/B/X）、当前 tick、windup_start_tick、charge_start_tick、
## first_hit_tick（含预警→命中的精确 tick 差）与触屏遮盖状态。

const PANEL := Rect2(0.0, 0.0, 640.0, 124.0)
const FONT_SIZE := 16
const LINE_X := 10.0
const LINE_Y: Array[float] = [21.0, 43.0, 65.0, 87.0]
const BUTTON_Y := 92.0
const BUTTON_H := 28.0

const COLOR_PANEL := Color(0.03, 0.04, 0.065, 0.8)
const COLOR_LINE := Color(0.36, 0.42, 0.54, 0.6)
const COLOR_TEXT := Color(0.9, 0.94, 0.99, 1.0)
const COLOR_DIM := Color(0.62, 0.68, 0.79, 1.0)
const COLOR_ACCENT := Color(1.0, 0.85, 0.33, 1.0)
const COLOR_WARN := Color(1.0, 0.52, 0.36, 1.0)
const COLOR_OK := Color(0.44, 0.9, 0.72, 1.0)
const COLOR_BUTTON := Color(0.09, 0.11, 0.16, 0.96)
const COLOR_BUTTON_EDGE := Color(0.42, 0.48, 0.6, 0.9)

@export var controller_path: NodePath

var _controller: Variant
var _font: Font = UiFont.FONT
var _buttons: Array[Dictionary] = []


func _ready() -> void:
	_controller = get_node_or_null(controller_path)
	var y := BUTTON_Y
	_buttons = [
		{"id": "A", "rect": Rect2(8.0, y, 56.0, BUTTON_H), "label": "A", "hint": "方案 A 地面方向标记"},
		{"id": "B", "rect": Rect2(68.0, y, 56.0, BUTTON_H), "label": "B", "hint": "方案 B 角色蓄力动作"},
		{"id": "X", "rect": Rect2(128.0, y, 56.0, BUTTON_H), "label": "X", "hint": "对照 X 弱本体闪动"},
		{"id": "R", "rect": Rect2(192.0, y, 72.0, BUTTON_H), "label": "重放", "hint": "重放固定混战"},
		{"id": "T", "rect": Rect2(272.0, y, 96.0, BUTTON_H), "label": "触屏遮盖", "hint": "开关模拟触屏控件"},
		{"id": "SPACE", "rect": Rect2(376.0, y, 104.0, BUTTON_H), "label": "暂停/继续", "hint": "Space 暂停，暂停时 Space 单步"},
		{"id": "STEP", "rect": Rect2(488.0, y, 72.0, BUTTON_H), "label": "单步", "hint": "单步一个 tick"},
	]


func _process(_delta: float) -> void:
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1:
				_call("set_variant", [0])
			KEY_2:
				_call("set_variant", [1])
			KEY_3:
				_call("set_variant", [2])
			KEY_R:
				_call("replay", [])
			KEY_T:
				_call("toggle_touch_overlay", [])
			KEY_SPACE:
				_call("press_space", [])
			KEY_ENTER, KEY_KP_ENTER:
				_call("resume", [])
			KEY_N, KEY_PERIOD:
				_call("single_step", [])
		return

	var screen_point := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		screen_point = event.position
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		screen_point = event.position
	else:
		return
	var local: Vector2 = get_global_transform_with_canvas().affine_inverse() * screen_point
	for button: Dictionary in _buttons:
		if (button["rect"] as Rect2).has_point(local):
			get_viewport().set_input_as_handled()
			_press(str(button["id"]))
			return


func _call(method: String, args: Array) -> void:
	if _controller != null and _controller.has_method(method):
		_controller.callv(method, args)


func _press(id: String) -> void:
	match id:
		"A":
			_call("set_variant", [0])
		"B":
			_call("set_variant", [1])
		"X":
			_call("set_variant", [2])
		"R":
			_call("replay", [])
		"T":
			_call("toggle_touch_overlay", [])
		"SPACE":
			_call("press_space", [])
		"STEP":
			_call("single_step", [])


func _draw() -> void:
	draw_rect(PANEL, COLOR_PANEL)
	draw_line(Vector2(0.0, PANEL.size.y), Vector2(PANEL.size.x, PANEL.size.y), COLOR_LINE, 1.0)
	if _controller == null or not _controller.has_method("get_hud_state"):
		_text(Vector2(LINE_X, LINE_Y[0]), "T5-5 控制器未连接", COLOR_WARN)
		return
	var state: Dictionary = _controller.get_hud_state()
	_draw_lines(state)
	_draw_buttons(state)


func _draw_lines(state: Dictionary) -> void:
	var variant := str(state["variant"])
	var variant_title := str(state["variant_title"])
	_text(Vector2(LINE_X, LINE_Y[0]),
		"T5-5 二层冲锋预警对照 · 方案 %s %s · tick %04d" % [
			variant, variant_title, int(state["tick"])],
		COLOR_TEXT)
	_text(Vector2(LINE_X, LINE_Y[1]),
		"windup_start_tick %s  ->  charge_start_tick %s  ->  first_hit_tick %s" % [
			_tick_text(int(state["windup_start_tick"])),
			_tick_text(int(state["charge_start_tick"])),
			_tick_text(int(state["first_hit_tick"]))],
		COLOR_ACCENT)
	var hit_text := "尚未命中"
	if int(state["first_hit_tick"]) >= 0:
		hit_text = "预警->命中 %d tick（%.2f s）" % [
			int(state["windup_to_hit"]), float(state["windup_to_hit"]) / 60.0]
	var dir_text := "charge_dir 未锁（预测 %d）" % int(state["charge_dir"])
	if bool(state["charge_dir_locked"]):
		var side := "向左" if int(state["charge_dir"]) < 0 else "向右"
		dir_text = "charge_dir %d %s" % [int(state["charge_dir"]), side]
	_text(Vector2(LINE_X, LINE_Y[2]),
		"%s · %s · 预警窗口 %d tick · 敌弹 %d 在飞" % [
			hit_text, dir_text, int(state["windup_ticks"]), int(state["bullet_count"])],
		COLOR_DIM)
	var overlay_text := "开" if bool(state["touch_overlay"]) else "关"
	var run_text := "已暂停 · Space 单步 · Enter 继续" if bool(state["paused"]) else "运行中"
	_text(Vector2(LINE_X, LINE_Y[3]),
		"触屏遮盖 %s（T 切换） · %s · 1/2/3 切方案 · R 重放" % [overlay_text, run_text],
		COLOR_OK if bool(state["touch_overlay"]) else COLOR_DIM)
	_text(Vector2(PANEL.size.x - 108.0, LINE_Y[0]),
		"冲锋中" if bool(state["charging"]) else
			("预警中" if bool(state["warning"]) else "待机"),
		COLOR_WARN if bool(state["warning"]) else COLOR_DIM)


func _draw_buttons(state: Dictionary) -> void:
	var variant := str(state["variant"])
	for button: Dictionary in _buttons:
		var rect: Rect2 = button["rect"]
		var id := str(button["id"])
		var active := id == variant
		var toggled := (id == "T" and bool(state["touch_overlay"])) \
			or (id == "SPACE" and bool(state["paused"]))
		if active or toggled:
			draw_rect(rect, Color(COLOR_ACCENT, 0.92) if active else Color(0.2, 0.3, 0.42, 0.95))
			draw_rect(rect, Color(0.05, 0.05, 0.08, 0.98), false, 1.0)
			_text_centered(rect, str(button["label"]),
				Color(0.05, 0.05, 0.08) if active else COLOR_TEXT)
		else:
			draw_rect(rect, COLOR_BUTTON)
			draw_rect(rect, COLOR_BUTTON_EDGE, false, 1.0)
			_text_centered(rect, str(button["label"]), COLOR_DIM)


## 事件 tick 的定宽显示；未发生的事件显示 ---，避免出现 -01 这种读数。
func _tick_text(value: int) -> String:
	return "---" if value < 0 else "%03d" % value


func _text_centered(rect: Rect2, text: String, color: Color) -> void:
	var baseline := Vector2(rect.position.x, rect.position.y + rect.size.y * 0.5 + 6.0)
	_text(baseline, text, color, rect.size.x, HORIZONTAL_ALIGNMENT_CENTER)


func _text(pos: Vector2, text: String, color: Color, width := -1.0,
		align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	draw_string(_font, pos + Vector2(1.0, 1.0), text, align, width, FONT_SIZE,
		Color(0.0, 0.0, 0.0, color.a * 0.85))
	draw_string(_font, pos, text, align, width, FONT_SIZE, color)
