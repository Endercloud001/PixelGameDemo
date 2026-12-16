class_name TitleView
extends SaveMenuView

signal start_requested
signal reset_confirmed
signal tech_tree_requested
signal settings_requested
signal background_selected(bg_id: String)
signal bgm_selected(track_id: String)

const SCENES := ["表世界营地", "远古林海", "巴洛克殿堂", "森林实验室", "暮色古城"]
const TRACKS := ["默认主旋律", "变奏一", "变奏二", "变奏三"]

const FUTURE_TEXT := "存档来自较新版本，请升级游戏"
const IO_TEXT := "读取存档失败，请重试"
const CORRUPT_TEXT := "局外存档损坏，暂不可用"

var coordinator: SettlementCoordinator
var _landscape: TitleLandscape
var _track := "default"
var _background_button: ColorRect
var _bgm_button: ColorRect
var _playback: Button
var _main: ColorRect
var _confirmation: ColorRect
var _balance: Label
var _notice: Label
var _start: ColorRect
var _reset: ColorRect


func _ready() -> void:
	_main = _panel(self, "Main", Rect2(0, 0, 640, 360), Color(0.07, 0.06, 0.09))
	_landscape = TitleLandscape.new()
	_landscape.name = "Landscape"
	_main.add_child(_landscape)
	var ink := Color("151629ee")
	_panel(_main, "Menu", Rect2(24, 44, 206, 242), ink)
	_center(_label(_main, "Title", Rect2(24, 54, 206, 30), "Qliphoth"))
	_balance = _center(_label(_main, "Balance", Rect2(24, 84, 206, 28)))
	_start = _button(_main, "StartButton", Rect2(38, 118, 178, 44), "开始游戏", start_requested.emit)
	_button(_main, "TechTreeButton", Rect2(38, 170, 178, 44), "科技树", tech_tree_requested.emit, SECONDARY_FILL)
	_button(_main, "SettingsButton", Rect2(38, 222, 178, 44), "设置", settings_requested.emit, SECONDARY_FILL)
	_notice = _center(_label(_main, "Notice", Rect2(12, 302, 400, 36)))
	_reset = _button(_main, "ResetButton", Rect2(420, 300, 192, 40),
		"重置局外存档", _show_reset, SECONDARY_FILL)
	_background_button = _button(_main, "BackgroundButton", Rect2(428, 300, 184, 40), "", _next_background, ink)
	_bgm_button = _button(_main, "BgmButton", Rect2(428, 20, 184, 38), "", _next_track, ink)
	# Pixel note, independent of font symbol coverage.
	_panel(_bgm_button, "Stem", Rect2(21, 10, 3, 16), Color.WHITE)
	_panel(_bgm_button, "Flag", Rect2(23, 11, 6, 4), Color.WHITE)
	_panel(_bgm_button, "Head", Rect2(14, 22, 9, 6), Color.WHITE)
	_playback = Button.new()
	_playback.name = "Playback"
	_playback.position = Vector2(428, 58)
	_playback.size = Vector2(184, 30)
	_playback.text = "曲目待收录"
	_playback.disabled = true
	_main.add_child(_playback)
	_show_collections([], MetaSaveStore.DEFAULT_PREFS)

	_confirmation = _panel(self, "ResetConfirmation", Rect2(0, 0, 640, 360), _main.color)
	_center(_label(_confirmation, "Prompt", Rect2(0, 122, 640, 36), "确认重置局外存档？"))
	_center(_label(_confirmation, "Detail", Rect2(0, 164, 640, 32), "累计 M 将清空"))
	_button(_confirmation, "CancelButton", Rect2(126, 218, 176, 46),
		"取消", _cancel_reset, SECONDARY_FILL)
	_button(_confirmation, "ConfirmButton", Rect2(338, 218, 176, 46),
		"确认重置", reset_confirmed.emit)
	_confirmation.hide()
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Main/Title)
	UiFont.apply_emphasis(_notice)
	UiFont.apply_emphasis($ResetConfirmation/Prompt)


func show_title(meta: SaveStore.ReadResult, error_text: String = "") -> void:
	var balance := "--"
	var notice := ""
	_show_collections([], MetaSaveStore.DEFAULT_PREFS)
	match meta.status:
		SaveStore.Status.OK:
			var payload: Dictionary = meta.envelope.payload
			balance = str(payload.meta_currency)
			_show_collections(payload.unlocked_nodes, payload.collection_prefs)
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


func _show_collections(owned: Array, prefs: Dictionary) -> void:
	_background_button.visible = 25 in owned
	_bgm_button.visible = 24 in owned
	_playback.visible = _bgm_button.visible
	_set_background(prefs.selected_background)
	_set_track(prefs.selected_bgm)


func _set_background(id: String) -> void:
	_landscape.background = id
	$Main/BackgroundButton/Fill/Label.text = SCENES[MetaSaveStore.BACKGROUNDS.find(id)] + "  >"


func _set_track(id: String) -> void:
	_track = id
	$Main/BgmButton/Fill/Label.text = TRACKS[MetaSaveStore.BGM_TRACKS.find(id)] + "  >"


func _next_background() -> void:
	var ids := MetaSaveStore.BACKGROUNDS
	select_background(ids[(ids.find(_landscape.background) + 1) % ids.size()])


func _next_track() -> void:
	var ids := MetaSaveStore.BGM_TRACKS
	select_bgm(ids[(ids.find(_track) + 1) % ids.size()])


func select_background(id: String) -> bool:
	if not _background_button.visible or id not in MetaSaveStore.BACKGROUNDS:
		return false
	if not _save_preference({"selected_background": id}):
		return false
	_set_background(id)
	background_selected.emit(id)
	return true


func select_bgm(id: String) -> bool:
	if not _bgm_button.visible or id not in MetaSaveStore.BGM_TRACKS:
		return false
	if not _save_preference({"selected_bgm": id}):
		return false
	_set_track(id)
	bgm_selected.emit(id)
	return true


func _save_preference(patch: Dictionary) -> bool:
	if coordinator == null or coordinator.update_collection_prefs(patch) != OK:
		_notice.text = "保存失败，请重试"
		return false
	_notice.text = ""
	return true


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
