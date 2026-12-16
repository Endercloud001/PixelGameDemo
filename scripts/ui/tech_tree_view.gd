class_name TechTreeView
extends SaveMenuView

signal back_requested

const COLUMNS := [[1, 7, 9, 10, 11, 12, 13], [2, 8, 3, 4, 5, 6, 14],
		[17, 16, 15, 18, 19, 20, 21], [22, 23, 24, 25]]
const SHORT_NAMES := ["", "通用 I", "通用 II", "长剑", "双刃", "弓", "法杖", "事件 I", "事件 II",
	"扫雷", "华容道", "21 点", "翻牌", "莉娜", "诺希斯", "露米", "事件 III", "通用 III",
	"武器 II", "稀有契约", "安定点", "商店", "图鉴", "皮肤", "音乐", "背景"]
const DETAILS := {
	18: "四系武器各增加 4 条专属契约",
	19: "四系武器各增加 2 条稀有契约",
	20: "安定点可免费缔结契约",
	21: "商店契约栏增加到 4 个",
	22: "可查阅完整图鉴，含未遇见的条目",
	23: "每位角色增加一套临时配色，招募后可用",
	24: "主旋律与三首变奏。正式音乐尚未收录（阶段 7 实装）",
	25: "增加林海、殿堂、实验室与古城四幅动态背景",
}
const LOCKED := Color("353247")
const AVAILABLE := Color("355779")
const OWNED := Color("266253")
const ACTIVE := Color("efc77f")
const INACTIVE := Color("615775")

var _store: SettlementCoordinator
var _catalog := TechTree.new().catalog()
var _buttons := {}
var _owned: Array = []
var _balance := 0
var _selected := 1
var _readable := false


func _ready() -> void:
	var main := _panel(self, "Main", Rect2(0, 0, 640, 360), Color("191928"))
	_label(main, "Tier1", Rect2(16, 4, 210, 28), "一档  /  初始开放")
	_label(main, "Tier2", Rect2(284, 4, 156, 28))
	_label(main, "Tier3", Rect2(466, 4, 156, 28))
	var links := _panel(main, "Links", Rect2(0, 0, 640, 260), Color.TRANSPARENT)
	links.draw.connect(_draw_links.bind(links))
	var nodes := _panel(main, "Nodes", Rect2(0, 0, 640, 260), Color.TRANSPARENT)
	for column in COLUMNS.size():
		for row in COLUMNS[column].size():
			var id: int = COLUMNS[column][row]
			var x: int = [16, 136, 294, 474][column]
			var y: int = 35 + row * 32 if column < 3 else 47 + row * 54
			var rect := Rect2(x, y, 104 if column < 2 else 144, 28 if column < 3 else 40)
			_buttons[id] = _button(nodes, "Node%d" % id, rect, "%02d %s" % [id, SHORT_NAMES[id]], select_node.bind(id))
	_panel(main, "Bar", Rect2(0, 263, 640, 97), Color("272538"))
	_label(main, "Name", Rect2(16, 266, 338, 26))
	_label(main, "Balance", Rect2(350, 266, 126, 26))
	_label(main, "Description", Rect2(16, 295, 480, 26))
	_label(main, "Conditions", Rect2(16, 324, 480, 26))
	_button(main, "Purchase", Rect2(498, 270, 126, 38), "", purchase_selected)
	_button(main, "BackButton", Rect2(498, 314, 126, 38), "返回", back_requested.emit, SECONDARY_FILL)
	UiFont.apply_tree(self)
	UiFont.apply_emphasis($Main/Name)


func show_tree(store: SettlementCoordinator) -> void:
	_store = store
	show()
	_refresh()
	_buttons[_selected].grab_focus()
	arm_input_grace()


func _refresh() -> void:
	var result := _store.read_meta()
	_readable = result.status in [SaveStore.Status.OK, SaveStore.Status.EMPTY]
	var payload: Dictionary = result.envelope.get("payload", {})
	_owned = payload.get("unlocked_nodes", [])
	_balance = payload.get("meta_currency", 0)
	$Main/Balance.text = "余额 %d M" % _balance if _readable else "余额 --"
	$Main/Tier2.text = "二档  /  一档 %d/5" % TechTree.tier_count(1, _owned)
	$Main/Tier3.text = "三档  /  二档 %d/3" % TechTree.tier_count(2, _owned)
	$Main/Links.queue_redraw()
	select_node(_selected)


func select_node(id: int) -> void:
	_selected = id
	var item: Dictionary = _catalog[id - 1]
	for key in _buttons:
		var fill := LOCKED
		if key in _owned:
			fill = OWNED
		elif TechTree.meets_prerequisites(key, _owned):
			fill = AVAILABLE
		_buttons[key].get_node("Fill").color = Color("92582f") if key == id else fill
	$Main/Name.text = "%02d  %s    %d M" % [id, item.name, item.cost]
	$Main/Description.text = _description(id)
	var condition: String = ["", "初始开放", $Main/Tier2.text, $Main/Tier3.text][item.tier]
	if not item.any_of.is_empty():
		condition += "   需要 " + ("3-6 任一" if id == 18 else str(item.any_of[0]))
	$Main/Conditions.text = condition if _readable else "局外存档暂不可用"
	var state := _purchase_state()
	$Main/Purchase/Fill/Label.text = state
	$Main/Purchase/Fill.color = PRIMARY_FILL if state == "可购" else LOCKED


func _description(id: int) -> String:
	if id in [1, 2, 17]:
		return "增加 12 条通用印记"
	if id in [3, 4, 5, 6]:
		return "增加 6 条%s专属印记" % SHORT_NAMES[id]
	if id in [7, 8, 16]:
		return "增加 %d 个事件" % (6 if id == 16 else 4)
	if id in [9, 10, 11, 12]:
		return "在三层冒险中可遇到%s小游戏" % SHORT_NAMES[id]
	if id in [13, 14, 15]:
		return "招募%s，开局可选" % SHORT_NAMES[id]
	return DETAILS[id]


func _purchase_state() -> String:
	if not _readable:
		return "暂不可用"
	if _selected in _owned:
		return "已购"
	if not TechTree.meets_prerequisites(_selected, _owned):
		return "前置未满足"
	return "余额不足" if _balance < _catalog[_selected - 1].cost else "可购"


func purchase_selected() -> Error:
	if _purchase_state() != "可购":
		return ERR_UNAVAILABLE
	var error := _store.purchase_node(_selected)
	_refresh()
	if error != OK:
		$Main/Conditions.text = "购买失败，请重试"
	return error


func _draw_links(canvas: Control) -> void:
	# Gate rails feed each tier. Series edges join the relevant rows directly.
	for tier in [2, 3]:
		var column: Array = COLUMNS[tier]
		var x := 278 if tier == 2 else 456
		var color := ACTIVE if TechTree.tier_count(tier - 1, _owned) >= (5 if tier == 2 else 3) else INACTIVE
		canvas.draw_line(Vector2(x, 18), Vector2(x, _center(column.back()).y), color, 2)
		for id in column:
			canvas.draw_line(Vector2(x, _center(id).y), _center(id), color, 2)
	for id in TechTree.SERIES:
		# Draw fulfilled paths last so the shared segment for 3-6 stays lit.
		for fulfilled in [false, true]:
			for source in TechTree.SERIES[id]:
				if (source in _owned) != fulfilled:
					continue
				var a := _center(source)
				var b := _center(id)
				var color := ACTIVE if fulfilled else INACTIVE
				if id == 18:
					canvas.draw_polyline(PackedVector2Array([a, Vector2(260, a.y), Vector2(260, b.y), b]), color, 2)
				else:
					canvas.draw_line(a, b, color, 2)


func _center(id: int) -> Vector2:
	return _buttons[id].get_rect().get_center()
