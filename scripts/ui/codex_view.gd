class_name CodexView
extends Control

signal closed

const ROWS := 6
const TABS := {"contracts": "契约", "enemies": "怪物", "events": "事件"}
const INK := Color("#392d31")
const RED := Color("#843e2d")
const LEAF := Color("#f4e5c4")

var _catalog := CodexCatalog.new()
var _payload := {}
var _chapter := "contracts"
var _ids := []
var _page := 0
var _row := 0
var _ticks := 0
var _finger := -1
var _target: Button


func _ready() -> void:
	name = "CodexView"
	size = Vector2(640, 360)
	hide()
	for i in TABS.size():
		var id: String = TABS.keys()[i]
		_button(id, Rect2(16 + i * 78, 8, 74, 36), TABS[id], _switch.bind(id))
	_button("Back", Rect2(526, 8, 98, 36), "合上书本", close)
	_label("Progress", Rect2(271, 9, 240, 34), LEAF)
	for i in ROWS:
		_button("Row%d" % i, Rect2(24, 62 + 39 * i, 192, 36), "", _select.bind(i))
	_button("Prev", Rect2(24, 300, 56, 36), "上页", _turn.bind(-1))
	_button("Next", Rect2(160, 300, 56, 36), "下页", _turn.bind(1))
	_label("Page", Rect2(80, 307, 80, 26)).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label("Title", Rect2(256, 62, 352, 24), RED)
	_label("Mechanism", Rect2(256, 96, 352, 104))
	_label("Archive", Rect2(256, 206, 352, 80), RED)
	_label("Note", Rect2(256, 286, 352, 54))
	var shadow := Control.new()
	shadow.name = "Silhouette"
	shadow.position = Vector2(388, 146)
	shadow.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(shadow)
	shadow.draw.connect(func():
		for rect in [Rect2(16, 0, 56, 8), Rect2(8, 8, 72, 16), Rect2(0, 24, 88, 40),
				Rect2(8, 64, 72, 16), Rect2(16, 80, 16, 8), Rect2(56, 80, 16, 8)]:
			shadow.draw_rect(rect, INK)
	)
	UiFont.apply_tree(self)
	var black := ColorRect.new()
	black.name = "Black"
	black.size = size
	black.color = Color.BLACK
	add_child(black)


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#182233"))
	draw_rect(Rect2(8, 48, 624, 308), Color("#864832"))
	draw_rect(Rect2(14, 54, 612, 296), Color("#bd9362"))
	draw_rect(Rect2(14, 52, 214, 292), Color("#ead4ac"))
	draw_rect(Rect2(238, 52, 388, 292), LEAF)
	draw_rect(Rect2(229, 52, 5, 292), Color("#603c31"))
	draw_rect(Rect2(17, 66 + 39 * _row, 5, 28), RED)
	for y in [88, 198, 278]:
		draw_rect(Rect2(256, y, 352, 1), Color("#c6a981"))
	for y in [72, 162, 252, 324]:
		draw_rect(Rect2(224, y, 18, 3), Color("#efbc71"))


func _label(id: String, rect: Rect2, ink: Color = INK) -> Label:
	var label := Label.new()
	label.name = id
	label.position = rect.position
	label.size = rect.size
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", ink)
	label.add_theme_constant_override("line_spacing", 1)
	label.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(label)
	return label


func _button(id: String, rect: Rect2, text: String, action: Callable) -> void:
	var button := Button.new()
	button.name = id
	button.text = text
	button.position = rect.position
	button.size = rect.size
	button.pressed.connect(action)
	add_child(button)


func open(meta: SaveStore.ReadResult) -> void:
	if _catalog.ids("contracts").is_empty():
		var error := _catalog.load_book()
		if not error.is_empty():
			push_error(error)
			return
	_payload = meta.envelope.payload if meta.status == SaveStore.Status.OK else {}
	_ticks = 12
	$Black.show()
	$Black.color = Color.BLACK
	show()
	_switch("contracts")


func _physics_process(_delta: float) -> void:
	if visible and _ticks > 0:
		_ticks -= 1
		$Black.color.a = minf(1.0, _ticks / 8.0)
		if _ticks == 0:
			$Black.hide()
			$Row0.grab_focus()


func close() -> void:
	_target = null
	_finger = -1
	hide()
	closed.emit()


func _switch(chapter: String) -> void:
	_chapter = chapter
	_ids = _catalog.ids(chapter)
	var counts := _catalog.progress(chapter, _payload)
	$Progress.text = "%s  已遇见 %d / %d" % [TABS[chapter], counts.encountered_count, counts.total_count]
	_page = 0
	_turn(0)


func _turn(step: int) -> void:
	var pages := ceili(float(_ids.size()) / ROWS)
	_page = posmod(_page + step, pages)
	$Page.text = "%d / %d" % [_page + 1, pages]
	for i in ROWS:
		var button := get_node("Row%d" % i) as Button
		var index := _page * ROWS + i
		button.visible = index < _ids.size()
		if button.visible:
			var card := _catalog.card(_chapter, _ids[index], _payload)
			button.text = ("· " if card.seen else "") + card.title
	_select(0)


func _select(row: int) -> void:
	_row = row
	queue_redraw()
	var card := _catalog.card(_chapter, _ids[_page * ROWS + row], _payload)
	$Title.text = card.title
	if _chapter == "events" and card.has("mechanism"):
		$Title.text += "   收入上限 每层%d / 每局%d" % [
			RunState.EVENT_FLOOR_INCOME_CAP, RunState.EVENT_RUN_INCOME_CAP
		]
	$Silhouette.visible = not card.has("mechanism")
	$Mechanism.text = card.get("mechanism", "")
	$Archive.text = ""
	$Note.text = ""
	if card.has("archive"):
		$Archive.text = "旧世档案  " + card.archive
		$Note.text = card.author + "  " + card.note
	elif card.has("mechanism"):
		$Archive.text = "购买科技树节点 22 解锁完整档案"


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()
		return
	if _ticks > 0:
		get_viewport().set_input_as_handled()
		return
	if not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	get_viewport().set_input_as_handled()
	var point: Vector2 = get_canvas_transform().affine_inverse() * event.position
	if event is InputEventScreenTouch and event.pressed and _finger < 0:
		for child in get_children():
			if child is Button and child.visible and child.get_global_rect().has_point(point):
				_target = child
				_finger = event.index
				break
	elif event.index == _finger and _target != null:
		if not _target.get_global_rect().has_point(point) or event is InputEventScreenTouch:
			var button := _target
			_target = null
			_finger = -1
			if event is InputEventScreenTouch and not event.canceled and button.get_global_rect().has_point(point):
				button.pressed.emit()
