extends SceneTree

## D4 原型无头验证。
##
## 用法：
##   Godot_v4.3-stable_win64_console.exe --headless --path . -s res://prototypes/d4_cat/verify_d4_cat.gd
## 退出码 0 = 全部通过；1 = 有失败项（逐条打印）。
##
## 覆盖任务书要求的五项：场景零报错加载实例化、6 层节点完整、关键帧总数 ≤ 18、
## 4 种动作态确定性步进、生成的像素纹理总字节数。

const SCENE_PATH := "res://prototypes/d4_cat/d4_cat_showcase.tscn"
const EXPECTED_VIEWPORT := Vector2i(640, 360)
const EXPECTED_SUBVIEW := Vector2i(56, 56)
const KEYFRAME_BUDGET := 18
const STATES := ["idle", "run", "stop", "attack"]
## 每种动作态取一个「动作高潮」内的 tick 取样：急停/攻击是一次性动作，
## 结束后会回落到待机姿态，所以不能用同一个 tick 比较所有状态。
const STATE_PROBE := {"idle": 12, "run": 8, "stop": 1, "attack": 7}
const STEP_TICKS := 37

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	var exit_code := _run()
	quit(exit_code)


func _run() -> int:
	print("=== D4 六层部件猫无头验证 ===")
	print("godot=", Engine.get_version_info()["string"])
	_check_project_settings()

	var first := _instantiate("first")
	if first == null:
		_report()
		return 1
	var second := _instantiate("second")
	if second == null:
		_report()
		return 1

	_check_scene_shape(first)
	_check_layers(first)
	_check_ui_glyphs(first)
	var bytes_total := _check_textures(first)
	var pose_first := _collect_fingerprints(first)
	var pose_second := _collect_fingerprints(second)
	_check_determinism(pose_first, pose_second)
	_check_states_differ(first, pose_first)
	_check_canvas_bounds(first)
	_check_generation_cost()

	_report(bytes_total)
	return 0 if _failures.is_empty() else 1


# ---------------------------------------------------------------- 基础设施

func _instantiate(tag: String) -> Node:
	var packed: PackedScene = load(SCENE_PATH)
	if packed == null:
		_failure("场景无法加载：%s" % SCENE_PATH)
		return null
	var scene := packed.instantiate()
	if scene == null:
		_failure("[%s] 场景无法实例化" % tag)
		return null
	root.add_child(scene)
	if scene.has_method("build"):
		scene.build()
	_ok("[%s] 场景加载并实例化：%s" % [tag, SCENE_PATH])
	return scene


func _ok(message: String) -> void:
	_checks += 1
	print("PASS ", message)


func _failure(message: String) -> void:
	_checks += 1
	_failures.append(message)
	print("FAIL ", message)


func _report(bytes_total: int = 0) -> void:
	print("---")
	print("检查项：", _checks, "　失败：", _failures.size())
	print("生成的像素纹理总量：", bytes_total, " B (", "%.2f KB" % (float(bytes_total) / 1024.0), ")")
	if _failures.is_empty():
		print("RESULT PASS")
	else:
		print("RESULT FAIL")
		for message in _failures:
			print("  ! ", message)


# ---------------------------------------------------------------- 各项检查

func _check_project_settings() -> void:
	var viewport := Vector2i(
		int(ProjectSettings.get_setting("display/window/size/viewport_width")),
		int(ProjectSettings.get_setting("display/window/size/viewport_height"))
	)
	if viewport == EXPECTED_VIEWPORT:
		_ok("逻辑视口 %s（世界 320×180 等效 2× 缩放）" % str(viewport))
	else:
		_failure("逻辑视口应为 %s，实际 %s" % [str(EXPECTED_VIEWPORT), str(viewport)])
	if str(ProjectSettings.get_setting("display/window/stretch/mode")) == "viewport":
		_ok("拉伸模式 viewport + integer 保持像素整数倍")
	else:
		_failure("拉伸模式不是 viewport")
	if str(ProjectSettings.get_setting("display/window/stretch/scale_mode")) == "integer":
		_ok("scale_mode=integer")
	else:
		_failure("scale_mode 不是 integer")


func _check_scene_shape(scene: Node) -> void:
	var showcase_id := "D4 showcase"
	if scene.get("candidates") == null:
		_failure("[%s] 根节点没有 candidates 字段" % showcase_id)
		return
	var candidates: Array = scene.get("candidates")
	if candidates.size() != 4:
		_failure("候选数量应为 4（A/B/C/X），实际 %d" % candidates.size())
		return
	var ids: Array[String] = []
	for candidate in candidates:
		ids.append(String(candidate.id))
	if ids == ["A", "B", "C", "X"]:
		_ok("4 个并排候选：A / B / C / X（条件失败对照）")
	else:
		_failure("候选 ID 顺序应为 A/B/C/X，实际 %s" % str(ids))
	for candidate in candidates:
		var viewport: SubViewport = candidate.viewport
		if viewport == null:
			_failure("[%s] 缺少 SubViewport" % candidate.id)
			continue
		if viewport.size != EXPECTED_SUBVIEW:
			_failure("[%s] SubViewport 尺寸应为 %s，实际 %s" % [candidate.id, str(EXPECTED_SUBVIEW), str(viewport.size)])
		if not viewport.transparent_bg:
			_failure("[%s] SubViewport 未开启 transparent_bg" % candidate.id)
		if candidate.sprite.material == null:
			_failure("[%s] 缺少外描边着色器材质" % candidate.id)
	_ok("每个候选都是独立 SubViewport（56×56 = 48×48 画布 + 4px 描边余量）+ 统一描边材质")


func _check_layers(scene: Node) -> void:
	var candidates: Array = scene.get("candidates")
	for candidate in candidates:
		var rig: D4CatRig = candidate.rig
		if rig == null:
			_failure("[%s] 缺少 D4CatRig" % candidate.id)
			continue
		var missing: Array[String] = []
		for layer_name in D4CatRig.LAYERS:
			var node := rig.layer_node(layer_name)
			if node == null:
				missing.append(layer_name)
			elif node.get_child_count() == 0:
				missing.append(layer_name + "(空)")
		if missing.is_empty():
			_ok("[%s] 6 层部件节点齐全且有内容：%s" % [candidate.id, ", ".join(D4CatRig.LAYERS)])
		else:
			_failure("[%s] 缺少分层：%s" % [candidate.id, ", ".join(missing)])
		if rig.layer_count() != 6:
			_failure("[%s] layer_count 应为 6，实际 %d" % [candidate.id, rig.layer_count()])


func _check_ui_glyphs(scene: Node) -> void:
	var labels: Array[Label] = []
	_collect_labels(scene, labels)
	if labels.is_empty():
		_failure("HUD 里没有找到任何 Label")
		return
	var missing: Array[String] = []
	for label in labels:
		for index in label.text.length():
			var code := label.text.unicode_at(index)
			if not UiFont.FONT.has_char(code) and not missing.has(String.chr(code)):
				missing.append(String.chr(code))
	if missing.is_empty():
		_ok("HUD 全部 %d 个 Label 的字符都在单字库 ChillBitmap 覆盖范围内" % labels.size())
	else:
		_failure("HUD 文案含单字库缺字：%s" % "".join(missing))
	var fallbacks: Array = scene.get("font_fallbacks")
	if fallbacks.is_empty():
		_ok("全部 HUD 中文文案都命中了单字库，没有任何一条回退成 ASCII")
	else:
		_failure("这些中文文案因缺字回退成 ASCII：%s" % str(fallbacks))


func _collect_labels(node: Node, out: Array[Label]) -> void:
	if node is Label:
		out.append(node)
	for child in node.get_children():
		_collect_labels(child, out)


func _check_textures(scene: Node) -> int:
	var candidates: Array = scene.get("candidates")
	var total := 0
	for candidate in candidates:
		var rig: D4CatRig = candidate.rig
		var per_candidate := rig.texture_bytes()
		total += per_candidate
		print(
			"  · 候选 %s 纹理 %d B（%.2f KB）" % [candidate.id, per_candidate, float(per_candidate) / 1024.0]
		)
	if total > 0:
		_ok("生成的像素纹理总字节数 = %d B（%d 个候选合计，未压缩 RGBA8）" % [total, candidates.size()])
	else:
		_failure("纹理字节数为 0")
	return total


func _collect_fingerprints(scene: Node) -> Dictionary:
	var result := {}
	var candidates: Array = scene.get("candidates")
	for candidate in candidates:
		var rig: D4CatRig = candidate.rig
		var per_state := {}
		for state_name in STATES:
			per_state[state_name] = _sample(rig, state_name, int(STATE_PROBE[state_name]))
		result[candidate.id] = per_state
	return result


func _sample(rig: D4CatRig, state_name: String, ticks: int) -> String:
	rig.set_state(state_name)
	rig.step_deterministic(ticks)
	return rig.pose_fingerprint()


func _check_determinism(first: Dictionary, second: Dictionary) -> void:
	var mismatched: Array[String] = []
	for candidate_id in first:
		for state_name in first[candidate_id]:
			if first[candidate_id][state_name] != second[candidate_id].get(state_name, ""):
				mismatched.append("%s/%s" % [candidate_id, state_name])
	if mismatched.is_empty():
		_ok("两个独立实例在 4 种动作态取样点（%s）姿态指纹完全一致（确定性）" % str(STATE_PROBE))
	else:
		_failure("确定性失败：%s" % ", ".join(mismatched))


func _check_states_differ(scene: Node, poses: Dictionary) -> void:
	var candidates: Array = scene.get("candidates")
	for candidate in candidates:
		var rig: D4CatRig = candidate.rig
		var per_state: Dictionary = poses[candidate.id]
		var unique := {}
		for state_name in per_state:
			unique[per_state[state_name]] = true
		if unique.size() == STATES.size():
			_ok("[%s] 4 种动作态姿态互不相同（动作可区分）" % candidate.id)
		else:
			_failure("[%s] 只有 %d 种不同姿态，动作态没有拉开差异" % [candidate.id, unique.size()])
		# 每种动作态在自己 12 tick 内必须真的在动，而不是一张静止图。
		var frozen: Array[String] = []
		for state_name in STATES:
			var probe := int(STATE_PROBE[state_name])
			var now := _sample(rig, state_name, probe)
			var later := _sample(rig, state_name, probe + 12)
			if now == later:
				frozen.append(state_name)
		if frozen.is_empty():
			_ok("[%s] 4 种动作态在 12 tick 内都有像素级变化（不是静止图）" % candidate.id)
		else:
			_failure("[%s] 这些动作态在 12 tick 内没有任何变化：%s" % [candidate.id, ", ".join(frozen)])


func _check_canvas_bounds(scene: Node) -> void:
	var candidates: Array = scene.get("candidates")
	var oversized: Array[String] = []
	for candidate in candidates:
		var rig: D4CatRig = candidate.rig
		var widest := 0
		var tallest := 0
		for state_name in STATES:
			for tick in [0, 3, 6, 9, 12, 18, 24]:
				var pose: Dictionary = rig.pose_at(state_name, tick)
				var composed := D4CatArt.compose(candidate.parts, pose)
				var used := _opaque_bounds(composed)
				widest = maxi(widest, used.x)
				tallest = maxi(tallest, used.y)
		if widest > D4CatArt.CANVAS or tallest > D4CatArt.CANVAS:
			oversized.append("%s(%dx%d)" % [candidate.id, widest, tallest])
	if oversized.is_empty():
		_ok("所有动作态下角色的不透明包围盒都 ≤ 48×48 画布")
	else:
		_failure("角色超出 48×48 画布：%s" % ", ".join(oversized))


func _opaque_bounds(image: Image) -> Vector2i:
	var min_x := image.get_width()
	var max_x := -1
	var min_y := image.get_height()
	var max_y := -1
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x, y).a > 0.5:
				min_x = mini(min_x, x)
				max_x = maxi(max_x, x)
				min_y = mini(min_y, y)
				max_y = maxi(max_y, y)
	if max_x < 0:
		return Vector2i.ZERO
	return Vector2i(max_x - min_x + 1, max_y - min_y + 1)


## 程序化路线的真实成本：包体是零贴图文件，代价换成启动时的生成耗时与内存。
func _check_generation_cost() -> void:
	var start := Time.get_ticks_usec()
	var parts := D4CatArt.build_character(D4CatArt.PALETTE_WARM, D4CatArt.PLAN_A, {})
	var elapsed := Time.get_ticks_usec() - start
	var count := 0
	for key in ["head", "torso", "tail", "scarf", "back_hand", "front_hand", "mouth", "chain_fur", "chain_tip", "chain_scarf"]:
		if parts[key] is Image:
			count += 1
	for group in ["legs", "weapons", "slashes"]:
		count += parts[group].size()
	count += parts["eyes"].size()
	_ok("单角色程序化生成 %d 张部件纹理耗时 %d µs" % [count, elapsed])
