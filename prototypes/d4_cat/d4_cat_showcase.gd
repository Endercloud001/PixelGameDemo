extends Node2D

## D4 六层部件猫 · 抛弃式原型展示入口。
##
## 一句话问题：在 640×360 逻辑视口（世界 320×180、角色 48×48、占屏高约 27%）
## 与 1px 统一外描边下，待机 / 奔跑 / 急停 / 攻击是否看得清、是否达到可爱温馨像素风？
##
## 场景全部由代码搭建：世界层用 Camera2D(zoom=2) 复刻主线战斗房间的等效 2× 缩放，
## 每个候选角色各自渲染进一张 56×56 的 SubViewport（48×48 画布 + 4px 描边余量），
## 再由带 1px 外描边着色器的 Sprite2D 放到世界里。
## HUD 走 CanvasLayer + 640×360 屏幕坐标；鼠标与触屏都用同一套矩形命中测试，
## 因为项目关闭了 `emulate_mouse_from_touch`。

const VIEW_SIZE := Vector2i(56, 56)
const CANVAS_MARGIN := Vector2i(4, 4)
const WORLD_SIZE := Vector2(320.0, 180.0)
const GROUND_WORLD_Y := 140.0
const CANDIDATE_WORLD_X := [40.0, 120.0, 200.0, 280.0]
const CANDIDATE_CENTER_WORLD_Y := 119.0
const SCREEN_SIZE := Vector2(640.0, 360.0)

const STATE_ORDER := ["idle", "run", "stop", "attack"]
const STATE_DURATION := {"idle": 2.2, "run": 2.0, "stop": 0.7, "attack": 1.1}

const COLOR_PANEL := Color(0.055, 0.043, 0.075, 0.86)
const COLOR_TEXT := Color(0.94, 0.91, 0.86)
const COLOR_DIM := Color(0.66, 0.63, 0.63)
const COLOR_ACCENT := Color(1.0, 0.906, 0.639)
const COLOR_BUTTON := Color(0.16, 0.13, 0.2, 0.92)
const COLOR_BUTTON_ON := Color(0.36, 0.72, 0.6, 0.98)
const COLOR_BUTTON_OFF := Color(0.24, 0.2, 0.28, 0.92)

const CAPTURE_DIR := "res://reports/d4-cat-20261210/"


class Candidate:
	var id: String
	var rig: D4CatRig
	var viewport: SubViewport
	var sprite: Sprite2D
	var material: ShaderMaterial
	var label: Label
	var parts: Dictionary
	var texture_bytes := 0


var candidates: Array = []
var state := "idle"
var auto_cycle := false
var dark_background := false
var outline_enabled := true
var show_metrics := true

var _tick_accumulator := 0.0
var _auto_timer := 0.0
var _fps := 60.0
var _metrics_timer := 0.0
var _frame_counter := 0
var frozen := false
var _buttons: Array = []
var _hud: CanvasLayer
var _hud_root: Control
var _backdrop: Node2D
var _status_label: Label
var _metrics_label: Label
var _info_label: Label
var _capture_mode := false
var _built := false
## 记录哪些中文文案因为单字库缺字而回退成 ASCII（无头校验会断言这个列表为空）。
var font_fallbacks: Array[String] = []


func _ready() -> void:
	build()


## 幂等构建入口：`_ready` 会调一次，无头校验脚本也会显式调一次。
## （`-s` 主循环脚本里拿不到常规的 `_ready` 时机，所以显式调用是必要的。）
func build() -> void:
	if _built:
		return
	_built = true
	_capture_mode = OS.get_cmdline_user_args().has("capture")
	_build_world()
	_build_hud()
	_refresh_buttons()
	_update_texts()
	if _capture_mode:
		_run_capture()


# ---------------------------------------------------------------- 世界

func _build_world() -> void:
	var camera := Camera2D.new()
	camera.name = "Camera"
	camera.position = WORLD_SIZE * 0.5
	camera.zoom = Vector2(2.0, 2.0)
	camera.anchor_mode = Camera2D.ANCHOR_MODE_DRAG_CENTER
	add_child(camera)

	_backdrop = Node2D.new()
	_backdrop.name = "Backdrop"
	add_child(_backdrop)
	_backdrop.draw.connect(_draw_backdrop)

	var specs := [
		{
			"id": "A",
			"label_cn": "A 纯偏移表",
			"label_en": "A offset table",
			"palette": D4CatArt.PALETTE_WARM,
			"plan": D4CatArt.PLAN_A,
			"style": {},
		},
		{
			"id": "B",
			"label_cn": "B Verlet 软尾+挤压",
			"label_en": "B verlet + squash",
			"palette": D4CatArt.PALETTE_WARM,
			"plan": D4CatArt.PLAN_A,
			"style": {"verlet": true, "squash": true},
		},
		{
			"id": "C",
			"label_cn": "C 2.0 头身·12 色",
			"label_en": "C chibi 2.0 / contrast",
			"palette": D4CatArt.PALETTE_CONTRAST,
			"plan": D4CatArt.PLAN_C,
			"style": {},
		},
		{
			"id": "X",
			"label_cn": "X 反例 描边+旋转",
			"label_en": "X failure control",
			"palette": D4CatArt.PALETTE_WARM,
			"plan": D4CatArt.PLAN_A,
			"style": {"baked_outline": true, "code_rotate_weapon": true},
		},
	]
	var shader: Shader = preload("res://prototypes/d4_cat/d4_outline.gdshader")
	for index in specs.size():
		var spec: Dictionary = specs[index]
		var candidate := Candidate.new()
		candidate.id = spec["id"]
		candidate.parts = D4CatArt.build_character(spec["palette"], spec["plan"], spec["style"])
		candidate.texture_bytes = D4CatArt.texture_bytes(candidate.parts)

		var node := Node2D.new()
		node.name = "Candidate" + candidate.id
		node.position = Vector2(CANDIDATE_WORLD_X[index], CANDIDATE_CENTER_WORLD_Y)
		add_child(node)

		var viewport := SubViewport.new()
		viewport.name = "Canvas"
		viewport.size = VIEW_SIZE
		viewport.transparent_bg = true
		viewport.disable_3d = true
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		# 独立 World2D：避免主世界的 Camera2D 与场景被重复渲染进这张画布。
		viewport.world_2d = World2D.new()
		node.add_child(viewport)
		candidate.viewport = viewport

		var rig := D4CatRig.new()
		rig.position = Vector2(CANVAS_MARGIN)
		viewport.add_child(rig)
		rig.setup(candidate.parts, candidate.id, spec["style"])
		candidate.rig = rig

		var sprite := Sprite2D.new()
		sprite.name = "View"
		sprite.texture = viewport.get_texture()
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.centered = true
		sprite.position = Vector2.ZERO
		node.add_child(sprite)
		candidate.sprite = sprite

		var material := ShaderMaterial.new()
		material.shader = shader
		material.set_shader_parameter("outline_enabled", true)
		material.set_shader_parameter("outline_color", spec["palette"]["ink"])
		material.set_shader_parameter("outline_alpha", 1.0)
		sprite.material = material
		candidate.material = material

		candidates.append(candidate)
	_backdrop.queue_redraw()


func _draw_backdrop() -> void:
	var palette := _backdrop_palette()
	_backdrop.draw_rect(Rect2(Vector2.ZERO, WORLD_SIZE), palette["sky"])
	# 远景：三层阶梯色块，模拟战斗房间的纵深。
	var layers := [
		{"color": palette["far"], "base": 96.0, "step": 14.0, "block": 24.0},
		{"color": palette["mid"], "base": 112.0, "step": 10.0, "block": 16.0},
		{"color": palette["near"], "base": 124.0, "step": 6.0, "block": 12.0},
	]
	for layer_index in layers.size():
		var layer: Dictionary = layers[layer_index]
		var base: float = layer["base"]
		var block: float = layer["block"]
		var step: float = layer["step"]
		var x := 0.0
		var column := 0
		while x < WORLD_SIZE.x:
			var height: float = base - step * float((column * 7 + layer_index * 3) % 4)
			_backdrop.draw_rect(
				Rect2(Vector2(x, height), Vector2(block, GROUND_WORLD_Y - height)), layer["color"]
			)
			x += block
			column += 1
	# 地面与草边。
	_backdrop.draw_rect(
		Rect2(Vector2(0.0, GROUND_WORLD_Y), Vector2(WORLD_SIZE.x, WORLD_SIZE.y - GROUND_WORLD_Y)),
		palette["ground"]
	)
	_backdrop.draw_rect(Rect2(Vector2(0.0, GROUND_WORLD_Y), Vector2(WORLD_SIZE.x, 1.0)), palette["edge"])
	var grass := 0
	while grass * 8.0 < WORLD_SIZE.x:
		if (grass % 3) != 1:
			_backdrop.draw_rect(
				Rect2(Vector2(float(grass) * 8.0 + 3.0, GROUND_WORLD_Y - 2.0), Vector2(1.0, 2.0)),
				palette["edge"]
			)
		grass += 1
	# 角色脚下的软阴影，三档透明叠出圆润感。
	for x in CANDIDATE_WORLD_X:
		for ring in 3:
			var half := 15.0 - float(ring) * 4.0
			_backdrop.draw_rect(
				Rect2(
					Vector2(x - half, GROUND_WORLD_Y - 1.0 + float(ring)),
					Vector2(half * 2.0, 1.0)
				),
				Color(0.0, 0.0, 0.0, 0.06)
			)


func _backdrop_palette() -> Dictionary:
	if dark_background:
		return {
			"sky": Color8(36, 29, 51),
			"far": Color8(46, 38, 66),
			"mid": Color8(56, 46, 79),
			"near": Color8(66, 55, 92),
			"ground": Color8(70, 57, 92),
			"edge": Color8(96, 79, 122),
		}
	return {
		"sky": Color8(196, 229, 238),
		"far": Color8(206, 233, 223),
		"mid": Color8(178, 216, 196),
		"near": Color8(150, 196, 168),
		"ground": Color8(141, 187, 118),
		"edge": Color8(111, 156, 94),
	}


# ---------------------------------------------------------------- HUD

func _t(chinese: String, ascii: String) -> String:
	for index in chinese.length():
		var code := chinese.unicode_at(index)
		if code < 128:
			continue
		if not UiFont.FONT.has_char(code):
			if not font_fallbacks.has(chinese):
				font_fallbacks.append(chinese)
			return ascii
	return chinese


func _make_label(text: String, at: Vector2i, color: Color, width: int = 0) -> Label:
	var label := Label.new()
	label.text = text
	label.position = Vector2(at)
	label.add_theme_font_override("font", UiFont.FONT)
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0.04, 0.03, 0.06, 0.9))
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	if width > 0:
		label.size = Vector2(float(width), 16.0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud_root.add_child(label)
	return label


func _add_panel(rect: Rect2i, color: Color) -> ColorRect:
	var panel := ColorRect.new()
	panel.position = Vector2(rect.position)
	panel.size = Vector2(rect.size)
	panel.color = color
	_hud_root.add_child(panel)
	return panel


func _add_button(id: String, rect: Rect2i, text: String) -> void:
	var background := _add_panel(rect, COLOR_BUTTON)
	var label := _make_label(text, rect.position + Vector2i(0, (rect.size.y - 16) / 2), COLOR_TEXT, rect.size.x)
	_buttons.append({"id": id, "rect": rect, "background": background, "label": label})


func _build_hud() -> void:
	_hud = CanvasLayer.new()
	_hud.name = "Hud"
	add_child(_hud)
	_hud_root = Control.new()
	_hud_root.name = "Root"
	_hud_root.size = SCREEN_SIZE
	_hud.add_child(_hud_root)

	_add_panel(Rect2i(0, 0, 640, 108), COLOR_PANEL)
	_add_panel(Rect2i(0, 294, 640, 66), COLOR_PANEL)
	_add_panel(Rect2i(0, 107, 640, 1), Color(0.35, 0.55, 0.5, 0.5))

	_make_label(
		_t(
			"D4 六层部件猫 · 抛弃式原型 · 640×360 / 世界 320×180 / 48×48 @2×",
			"D4 six-layer cat / throwaway prototype / 640x360, world 320x180, 48x48 at 2x"
		),
		Vector2i(8, 5),
		COLOR_ACCENT
	)
	# 动作态按钮（键盘 1–5 同效）。
	var state_labels := [
		["待机", "Idle"],
		["奔跑", "Run"],
		["急停", "Stop"],
		["攻击", "Attack"],
		["循环", "Auto"],
	]
	var state_ids := ["idle", "run", "stop", "attack", "auto"]
	for index in 5:
		_add_button(
			state_ids[index],
			Rect2i(8 + index * 116, 24, 108, 30),
			_t(state_labels[index][0], state_labels[index][1])
		)
	# 开关按钮。
	_add_button("background", Rect2i(8, 58, 132, 26), _t("背景 亮", "BG light"))
	_add_button("outline", Rect2i(148, 58, 132, 26), _t("描边 开", "Outline on"))
	_add_button("reset", Rect2i(288, 58, 88, 26), _t("重置", "Reset"))
	_add_button("metrics", Rect2i(384, 58, 132, 26), _t("数值 显示", "Metrics on"))

	_info_label = _make_label(
		_t(
			"角色 48×48 = 屏高 26.7% · 世界等效 2× 整数缩放 · 统一 1px 外描边",
			"48x48 char = 26.7% screen height / 2x integer zoom / unified 1px outline"
		),
		Vector2i(8, 88),
		COLOR_DIM
	)

	for index in candidates.size():
		var candidate: Candidate = candidates[index]
		var spec_label := ""
		if candidate.id == "A":
			spec_label = _t("A 纯偏移表", "A offset table")
		elif candidate.id == "B":
			spec_label = _t("B Verlet 软尾+挤压", "B verlet + squash")
		elif candidate.id == "C":
			spec_label = _t("C 2.0 头身 12 色", "C chibi 2.0 / 12 colors")
		else:
			spec_label = _t("X 反例：描边+旋转", "X failure control")
		var column_center: float = CANDIDATE_WORLD_X[index] * 2.0
		candidate.label = _make_label(spec_label, Vector2i(int(column_center) - 80, 164), COLOR_TEXT, 160)

	_status_label = _make_label("", Vector2i(8, 298), COLOR_TEXT)
	_metrics_label = _make_label("", Vector2i(8, 320), COLOR_DIM)
	_make_label(
		_t(
			"1-5 或点击按钮切换动作 · B 背景 · O 描边 · M 数值 · R 重置 · F 循环",
			"1-5 or buttons: state / B bg / O outline / M metrics / R reset / F auto"
		),
		Vector2i(8, 342),
		COLOR_DIM
	)


func _refresh_buttons() -> void:
	for entry in _buttons:
		var id: String = entry["id"]
		var background: ColorRect = entry["background"]
		var on := false
		match id:
			"idle", "run", "stop", "attack":
				on = state == id and not auto_cycle
			"auto":
				on = auto_cycle
			"background":
				on = dark_background
			"outline":
				on = outline_enabled
			"metrics":
				on = show_metrics
		background.color = COLOR_BUTTON_ON if on else COLOR_BUTTON
		var label: Label = entry["label"]
		label.add_theme_color_override("font_color", Color(0.05, 0.09, 0.08) if on else COLOR_TEXT)
		if id == "background":
			label.text = _t("背景 暗", "BG dark") if dark_background else _t("背景 亮", "BG light")
		elif id == "outline":
			label.text = _t("描边 开", "Outline on") if outline_enabled else _t("描边 关", "Outline off")
		elif id == "metrics":
			label.text = _t("数值 显示", "Metrics on") if show_metrics else _t("数值 隐藏", "Metrics off")
	for candidate in candidates:
		var show_outline: bool = outline_enabled and candidate.id != "X"
		candidate.material.set_shader_parameter("outline_enabled", show_outline)


func _update_texts() -> void:
	var state_cn := {"idle": "待机", "run": "奔跑", "stop": "急停", "attack": "攻击"}
	var text := _t(
		"当前动作 %s · 候选 A/B/C 同屏 · X 为条件失败对照" % state_cn[state],
		"state %s / A B C side by side / X is the failure control" % state
	)
	_status_label.text = text
	var bytes_per_candidate: int = candidates[0].texture_bytes if candidates.size() > 0 else 0
	var keyframes: int = candidates[0].rig.keyframe_total() if candidates.size() > 0 else 0
	var metrics := "FPS %d · TEXTURE %s · KEYFRAMES %d/%d · TICK %d" % [
		int(round(_fps)),
		_format_bytes(bytes_per_candidate),
		keyframes,
		18,
		candidates[0].rig.tick if candidates.size() > 0 else 0,
	]
	_metrics_label.text = "" if not show_metrics else metrics


func _format_bytes(value: int) -> String:
	if value >= 1024:
		return "%.1fKB" % (float(value) / 1024.0)
	return "%dB" % value


# ---------------------------------------------------------------- 循环

func _process(delta: float) -> void:
	_frame_counter += 1
	_metrics_timer += delta
	if _metrics_timer >= 0.5:
		_fps = float(_frame_counter) / _metrics_timer
		_frame_counter = 0
		_metrics_timer = 0.0
		_update_texts()
	if frozen:
		return
	_tick_accumulator += delta * 60.0
	var steps := 0
	while _tick_accumulator >= 1.0 and steps < 4:
		_tick_accumulator -= 1.0
		steps += 1
	if steps > 0:
		for candidate in candidates:
			candidate.rig.advance(steps)
	if auto_cycle:
		_auto_timer += delta
		if _auto_timer >= float(STATE_DURATION[state]):
			_auto_timer = 0.0
			var index := STATE_ORDER.find(state)
			_set_state(STATE_ORDER[(index + 1) % STATE_ORDER.size()])


func _set_state(next_state: String) -> void:
	state = next_state
	_auto_timer = 0.0
	for candidate in candidates:
		candidate.rig.set_state(next_state)
	_refresh_buttons()
	_update_texts()


func _set_auto(enabled: bool) -> void:
	auto_cycle = enabled
	_auto_timer = 0.0
	_refresh_buttons()


func _toggle_background() -> void:
	dark_background = not dark_background
	_backdrop.queue_redraw()
	_refresh_buttons()


func _toggle_outline() -> void:
	outline_enabled = not outline_enabled
	_refresh_buttons()


func _toggle_metrics() -> void:
	show_metrics = not show_metrics
	_refresh_buttons()
	_update_texts()


func _reset() -> void:
	_set_auto(false)
	_set_state("idle")
	for candidate in candidates:
		candidate.rig.tick = 0


# ---------------------------------------------------------------- 输入

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1, KEY_KP_1:
				_set_auto(false)
				_set_state("idle")
			KEY_2, KEY_KP_2:
				_set_auto(false)
				_set_state("run")
			KEY_3, KEY_KP_3:
				_set_auto(false)
				_set_state("stop")
			KEY_4, KEY_KP_4:
				_set_auto(false)
				_set_state("attack")
			KEY_5, KEY_KP_5, KEY_F:
				_set_auto(not auto_cycle)
			KEY_B:
				_toggle_background()
			KEY_O:
				_toggle_outline()
			KEY_M:
				_toggle_metrics()
			KEY_R:
				_reset()
		return
	var pressed_position := Vector2(-1.0, -1.0)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		pressed_position = event.position
	elif event is InputEventScreenTouch and event.pressed:
		pressed_position = event.position
	if pressed_position.x < 0.0:
		return
	for entry in _buttons:
		if Rect2(entry["rect"]).has_point(pressed_position):
			_activate(entry["id"])
			return


func _activate(id: String) -> void:
	match id:
		"idle", "run", "stop", "attack":
			_set_auto(false)
			_set_state(id)
		"auto":
			_set_auto(not auto_cycle)
		"background":
			_toggle_background()
		"outline":
			_toggle_outline()
		"metrics":
			_toggle_metrics()
		"reset":
			_reset()


# ---------------------------------------------------------------- 取证截图

## 只在带 `capture` 用户参数时执行：把每一帧钉在确定 tick 上并截图落到 reports/
## （已被 .gitignore 忽略）。钉 tick 而不是等帧，截图才是可复现的。
func _run_capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURE_DIR))
	await _wait_frames(60)
	frozen = true
	await _force_pose("idle", 30)
	await _capture("01_idle_light")
	dark_background = true
	_backdrop.queue_redraw()
	_refresh_buttons()
	await _capture("02_idle_dark")
	_toggle_outline()
	await _capture("03_idle_dark_no_outline")
	_toggle_outline()
	_toggle_background()
	await _force_pose("run", 12)
	await _capture("04_run")
	await _force_pose("attack", 9)
	await _capture("05_attack")
	await _force_pose("stop", 1)
	await _capture("06_stop")
	print("CAPTURE_DONE dir=", CAPTURE_DIR)
	get_tree().quit(0)


func _force_pose(state_name: String, at_tick: int) -> void:
	state = state_name
	_auto_timer = 0.0
	for candidate in candidates:
		candidate.rig.set_state(state_name)
		candidate.rig.step_deterministic(at_tick)
	_refresh_buttons()
	_update_texts()
	await _wait_frames(3)


func _wait_frames(count: int) -> void:
	for _i in count:
		await get_tree().process_frame


func _capture(name: String) -> void:
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var path: String = CAPTURE_DIR + name + ".png"
	var error := image.save_png(path)
	print("CAPTURE ", path, " err=", error, " size=", image.get_size())
	# 角色带 (y 168–300) 再放大 2×，方便肉眼核对描边与五官。
	var crop := image.get_region(Rect2i(0, 168, 640, 132))
	crop.resize(1280, 264, Image.INTERPOLATE_NEAREST)
	crop.save_png(CAPTURE_DIR + name + "_zoom.png")
	await get_tree().process_frame
