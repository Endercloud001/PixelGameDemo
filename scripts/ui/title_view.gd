class_name TitleView
extends SaveMenuView

signal start_requested
signal reset_confirmed

const FUTURE_TEXT := "存档来自较新版本，请升级游戏"
const IO_TEXT := "读取存档失败，请重试"
const CORRUPT_TEXT := "局外存档损坏，暂不可用"

var _main: ColorRect
var _confirmation: ColorRect
var _balance: Label
var _notice: Label
var _start: ColorRect
var _reset: ColorRect


func _ready() -> void:
	_main = _panel(self, "Main", Rect2(0, 0, 320, 180), Color(0.07, 0.06, 0.09))
	_center(_label(_main, "Title", Rect2(0, 28, 320, 18), "Qliphoth"))
	_balance = _center(_label(_main, "Balance", Rect2(0, 52, 320, 16)))
	_start = _button(_main, "StartButton", Rect2(94, 77, 132, 25), "开始游戏", start_requested.emit)
	_notice = _center(_label(_main, "Notice", Rect2(0, 107, 320, 17)))
	_reset = _button(_main, "ResetButton", Rect2(94, 131, 132, 23),
		"重置局外存档", _show_reset, SECONDARY_FILL)

	_confirmation = _panel(self, "ResetConfirmation", Rect2(0, 0, 320, 180), _main.color)
	_center(_label(_confirmation, "Prompt", Rect2(0, 61, 320, 18), "确认重置局外存档？"))
	_center(_label(_confirmation, "Detail", Rect2(0, 82, 320, 16), "累计 M 将清空"))
	_button(_confirmation, "CancelButton", Rect2(63, 109, 88, 23),
		"取消", _cancel_reset, SECONDARY_FILL)
	_button(_confirmation, "ConfirmButton", Rect2(169, 109, 88, 23),
		"确认重置", reset_confirmed.emit)
	_confirmation.hide()
	UiFont.apply_tree(self)


func show_title(meta: SaveStore.ReadResult, error_text: String = "") -> void:
	var balance := "--"
	var notice := ""
	match meta.status:
		SaveStore.Status.OK:
			balance = str(meta.envelope["payload"]["meta_currency"])
		SaveStore.Status.EMPTY:
			balance = "0"
		SaveStore.Status.CORRUPT:
			notice = CORRUPT_TEXT
		SaveStore.Status.FUTURE_VERSION:
			notice = FUTURE_TEXT
		SaveStore.Status.IO_ERROR:
			notice = IO_TEXT
	_balance.text = "累计 M：%s" % balance
	_notice.text = (notice + "  " + error_text).strip_edges()
	_reset.visible = meta.status == SaveStore.Status.CORRUPT
	_confirmation.hide()
	_main.show()
	show()
	_start.grab_focus()
	arm_input_grace()


func _show_reset() -> void:
	_main.hide()
	_confirmation.show()
	(_confirmation.get_node("CancelButton") as Control).grab_focus()
	arm_input_grace()


func _cancel_reset() -> void:
	_confirmation.hide()
	_main.show()
	_reset.grab_focus()
	arm_input_grace()


static func _center(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
