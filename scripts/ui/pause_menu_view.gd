class_name PauseMenuView
extends Panel

signal resume_requested
signal settings_requested
signal return_to_title_requested

const CHOICES := {
	"Resume": "继续冒险", "Marks": "查看持有印记", "Keys": "键位提示",
	"Rules": "机制一览", "Settings": "设置", "Title": "返回主界面",
}
const RULES := """契约带来正面馈赠，也可能附带负面残响。

在商店花费古币净化残响。
在安定点强化持有的馈赠。

锁血保护可挡下一次致命伤，保留 1 点生命。

每层击败 Boss 后可以重选武器。"""

var _marks := ""
var _touch_button: Button
var _finger := -1


func _ready() -> void:
	name = "PauseMenu"
	hide()
	position = Vector2(16, 44)
	size = Vector2(608, 308)
	var choices := VBoxContainer.new()
	choices.name = "Choices"
	choices.position = Vector2(12, 12)
	choices.size = Vector2(172, 284)
	add_child(choices)
	for key: String in CHOICES:
		var button := Button.new()
		button.text = CHOICES[key]
		button.name = key
		button.size_flags_vertical = SIZE_EXPAND_FILL
		button.pressed.connect(_choose.bind(key))
		choices.add_child(button)
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.position = Vector2(202, 18)
	scroll.size = Vector2(392, 272)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var details := Label.new()
	details.name = "Details"
	details.size_flags_horizontal = SIZE_EXPAND_FILL
	details.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	scroll.add_child(details)
	UiFont.apply_tree(self)
	set_marks([], [])


func open() -> void:
	show()
	_choose("Marks")
	$Choices/Resume.grab_focus()


func close() -> void:
	hide()
	_finger = -1
	_touch_button = null


func set_marks(positive: Array, negative: Array) -> void:
	_marks = "馈赠（Gebo）\n%s\n\n残响（Echoes）\n%s" % [_list(positive), _list(negative)]


func _list(marks: Array) -> String:
	var lines := PackedStringArray()
	for mark in marks:
		lines.append(ContractView.describe_mark(mark))
	return "暂无" if lines.is_empty() else "\n".join(lines)


func key_help(android: bool) -> String:
	if android:
		return "触屏操作\n\n摇杆或方向键移动\n上箭头跳跃，剑形按键攻击\n右上角暂停"
	return "键鼠操作\n\nA / D 或左右方向键移动\n空格跳跃，J 或鼠标左键攻击\nESC 暂停或继续"


func _choose(key: String) -> void:
	match key:
		"Resume": resume_requested.emit()
		"Settings": settings_requested.emit()
		"Title": return_to_title_requested.emit()
		"Marks": _show_text(_marks)
		"Keys": _show_text(key_help(OS.get_name() == "Android"))
		"Rules": _show_text(RULES)


func _show_text(value: String) -> void:
	$Scroll/Details.text = value
	$Scroll.scroll_vertical = 0


func handle_touch(event: InputEvent, point: Vector2) -> void:
	if event is InputEventScreenDrag and event.index == _finger:
		if _touch_button == null:
			$Scroll.scroll_vertical -= roundi(event.relative.y)
		elif not _touch_button.get_global_rect().has_point(point):
			_touch_button = null
	if not event is InputEventScreenTouch:
		return
	if event.pressed and _finger < 0:
		_finger = event.index
		for button: Button in $Choices.get_children():
			if not button.disabled and button.get_global_rect().has_point(point):
				_touch_button = button
				break
	elif event.index == _finger:
		var target := _touch_button
		_touch_button = null
		_finger = -1
		if target != null and not event.canceled and target.get_global_rect().has_point(point):
			target.pressed.emit()
