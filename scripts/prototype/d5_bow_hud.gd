class_name D5BowHud
extends Node2D

## D5 抛弃式弓原型的屏幕 HUD（不合并到 main）。
##
## 只做两件事：
##   1. 让玩家随时看见当前变体、蓄力/完美窗口、同屏箭数、预计伤害与锁敌对象；
##   2. 提供顶部三个可点的变体按钮（桌面端同时也响应 1/2/3）。
##
## 320×180 下 HUD 只占顶部 40 px，底部锁敌信息单独一条，
## 给中间留出可观察弹道与锁定线的区域。

const PANEL_RECT := Rect2(0, 0, 320, 44)
const TABS: Array[Rect2] = [
	Rect2(4, 2, 70, 13),
	Rect2(78, 2, 70, 13),
	Rect2(152, 2, 70, 13),
]
const CHARGE_BAR := Rect2(210, 33, 102, 8)
const LOCK_PILL := Rect2(66, 94, 188, 12)

const COLOR_PANEL := Color(0.03, 0.04, 0.065, 0.74)
const COLOR_TEXT := Color(0.91, 0.94, 0.99)
const COLOR_DIM := Color(0.63, 0.69, 0.8)
const COLOR_WARN := Color(1.0, 0.5, 0.38)
const COLOR_GOLD := Color(1.0, 0.85, 0.33)

@export var controller_path: NodePath

var _controller: Node
var _font: Font = UiFont.FONT_8
var _font_10: Font = UiFont.FONT_10


func _ready() -> void:
	_controller = get_node_or_null(controller_path)


func _process(_delta: float) -> void:
	queue_redraw()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_1:
				_switch_variant(0)
			KEY_2:
				_switch_variant(1)
			KEY_3:
				_switch_variant(2)
			KEY_R:
				if _controller != null and _controller.has_method("reset_targets"):
					_controller.reset_targets()
		return
	if event is InputEventScreenTouch and event.pressed and not event.canceled:
		_handle_tap(event.position)
	elif event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_tap(event.position)


func _handle_tap(viewport_point: Vector2) -> void:
	var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * viewport_point
	for index in TABS.size():
		if TABS[index].has_point(point):
			_switch_variant(index)
			get_viewport().set_input_as_handled()
			return


func _switch_variant(index: int) -> void:
	if _controller != null and _controller.has_method("set_variant"):
		_controller.set_variant(index)


func _draw() -> void:
	draw_rect(PANEL_RECT, COLOR_PANEL)
	draw_line(Vector2(0, PANEL_RECT.size.y), Vector2(320, PANEL_RECT.size.y),
		Color(0.4, 0.46, 0.58, 0.45), 1.0)
	if _controller == null or not _controller.has_method("get_hud_state"):
		_text(Vector2(8, 24), "D5 弓原型：控制器未连接", UiFont.SIZE_NORMAL, COLOR_WARN)
		return
	var state: Dictionary = _controller.get_hud_state()
	var index := int(state["variant_index"])
	var count := int(state["variant_count"])
	for tab_index in TABS.size():
		_draw_tab(tab_index, tab_index < count, tab_index == index,
			_controller.get_variant_def(tab_index))
	var color: Color = state["color"]
	_text(Vector2(6, 29), str(state["title"]), UiFont.SIZE_NORMAL, COLOR_TEXT)
	_text(Vector2(168, 29), _stats_text(state), UiFont.SIZE_SMALL,
		COLOR_WARN if int(state["arrow_count"]) >= int(state["max_arrows"]) else COLOR_DIM)
	_text(Vector2(6, 41), str(state["hint"]), UiFont.SIZE_SMALL, COLOR_DIM)
	_draw_charge_bar(state, color)
	_draw_lock_pill(state, color)
	_draw_bottom_hint()


func _draw_tab(index: int, valid: bool, active: bool, def: Dictionary) -> void:
	var rect: Rect2 = TABS[index]
	var color: Color = def["color"]
	if active:
		draw_rect(rect, color)
		draw_string(_font, Vector2(rect.position.x, rect.position.y + 10.0),
			str(def["short"]), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x,
			UiFont.SIZE_SMALL, Color(0.03, 0.04, 0.06))
	else:
		draw_rect(rect, Color(0.09, 0.11, 0.16, 0.95))
		draw_rect(rect, Color(color, 0.55), false, 1.0)
		draw_string(_font, Vector2(rect.position.x, rect.position.y + 10.0),
			str(def["short"]), HORIZONTAL_ALIGNMENT_CENTER, rect.size.x,
			UiFont.SIZE_SMALL, COLOR_DIM if valid else Color(0.3, 0.33, 0.4))
	draw_rect(rect, Color(0.02, 0.02, 0.03, 0.9), false, 1.0)


func _draw_charge_bar(state: Dictionary, color: Color) -> void:
	var bar := CHARGE_BAR
	var charge := clampf(float(state["charge"]), 0.0, 1.0)
	var charging := bool(state["charging"])
	var perfect_start := float(state["perfect_start"])
	var perfect_end := float(state["perfect_end"])
	draw_rect(bar.grow(1.0), Color(0.46, 0.52, 0.64, 0.9))
	draw_rect(bar, Color(0.05, 0.06, 0.1, 0.98))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * charge, bar.size.y)),
		Color(color, 0.9))
	if perfect_start >= 0.0:
		# 完美区与过载区画在填充之上，任何蓄力进度下都可见。
		var zone := Rect2(bar.position.x + bar.size.x * perfect_start, bar.position.y,
			bar.size.x * (perfect_end - perfect_start), bar.size.y)
		draw_rect(zone, Color(1.0, 0.84, 0.28, 0.55))
		draw_line(Vector2(zone.position.x, bar.position.y),
			Vector2(zone.position.x, bar.end.y), Color(1, 1, 1, 0.9), 1.0)
		draw_line(Vector2(zone.end.x - 1.0, bar.position.y),
			Vector2(zone.end.x - 1.0, bar.end.y), Color(1, 1, 1, 0.9), 1.0)
		var over := Rect2(bar.position.x + bar.size.x * perfect_end, bar.position.y,
			bar.size.x * (1.0 - perfect_end), bar.size.y)
		draw_rect(over, Color(0.85, 0.18, 0.12, 0.38))
	draw_rect(bar, Color(color, 1.0), false, 1.0)
	# 满蓄力刻度，帮助判断「到顶了」。
	draw_line(Vector2(bar.end.x - 1.0, bar.position.y),
		Vector2(bar.end.x - 1.0, bar.end.y), Color(1, 1, 1, 0.7), 1.0)

	var label := "按住蓄力"
	var label_color := COLOR_TEXT
	if bool(state["in_perfect"]):
		label = "完美窗口!"
		label_color = Color(0.1, 0.08, 0.02)
	elif bool(state["overloaded"]):
		label = "过载!"
		label_color = COLOR_WARN
	elif charging:
		label = "蓄力 %d%%" % int(state["charge_percent"])
	elif int(state["arrow_count"]) >= int(state["max_arrows"]):
		label = "箭矢已满"
		label_color = COLOR_WARN
	_text(Vector2(bar.position.x, bar.position.y + 7.0), label, UiFont.SIZE_SMALL,
		label_color, bar.size.x, HORIZONTAL_ALIGNMENT_CENTER, true)


func _draw_lock_pill(state: Dictionary, color: Color) -> void:
	var message := str(state["message"])
	var text := ""
	var text_color := COLOR_TEXT
	if not message.is_empty():
		text = message
		text_color = COLOR_GOLD
	elif bool(state["locked"]):
		text = "锁定 %s  HP %d/%d  距 %d" % [
			str(state["lock_name"]), int(state["lock_health"]),
			int(state["lock_max_health"]), int(state["lock_distance"]),
		]
		text_color = color
	else:
		text = "锁定 无 · 沿水平朝向射出"
		text_color = COLOR_DIM
	draw_rect(LOCK_PILL.grow(1.0), Color(0.02, 0.03, 0.05, 0.78))
	draw_rect(LOCK_PILL, Color(color, 0.28), false, 1.0)
	_text(Vector2(LOCK_PILL.position.x, LOCK_PILL.position.y + 9.0), text,
		UiFont.SIZE_SMALL, text_color, LOCK_PILL.size.x, HORIZONTAL_ALIGNMENT_CENTER)


func _draw_bottom_hint() -> void:
	var hint := "D5 弓原型 · 1/2/3 或点顶栏切换 · J 攻击 · 空格 跳"
	var pos := Vector2(6, 176)
	_text(pos + Vector2(1, 1), hint, UiFont.SIZE_SMALL, Color(0, 0, 0, 0.7))
	_text(pos, hint, UiFont.SIZE_SMALL, COLOR_DIM)
	_text(Vector2(286, 176), "%d FPS" % Engine.get_frames_per_second(),
		UiFont.SIZE_SMALL, COLOR_DIM)


func _stats_text(state: Dictionary) -> String:
	return "箭%d/%d  伤%d  中%d" % [
		int(state["arrow_count"]), int(state["max_arrows"]),
		int(state["predict_damage"]), int(state["hits"]),
	]


func _text(pos: Vector2, text: String, size: int, color: Color,
		width := -1.0, align := HORIZONTAL_ALIGNMENT_LEFT, shadow := false) -> void:
	var font := _font_10 if size == UiFont.SIZE_NORMAL else _font
	if shadow:
		draw_string(font, pos + Vector2(1, 1), text, align, width, size,
			Color(0.0, 0.0, 0.0, color.a * 0.8))
	draw_string(font, pos, text, align, width, size, color)
