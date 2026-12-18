class_name ModularRigController
extends Node2D
## 通用巨型敌人 / Boss 部件化驱动组件（资产无关，与最终美术形象解耦）。
##
## 职责：
## - 读取任意 `*_parts_meta.json` 与部件图集 PNG，按整数像素偏移拼装节点；
## - 统一挂载 `res://scripts/actors/enemy_visual.gdshader`，对外暴露受击闪白、
##   前摇预警、死亡灰度与透明度控制，不引入任何运行时大部件旋转；
## - 提供与画布外框解耦的接触框、受击框数组与攻击框查询接口。

const ENEMY_SHADER_PATH := "res://scripts/actors/enemy_visual.gdshader"
const NATIVE_WORLD_SCALE := 2.0

var _meta: Dictionary = {}
var _atlas_tex: Texture2D
var _shader_mat: ShaderMaterial
var _parts_root: Node2D
var _current_pose := "idle"
var _phase2 := false
var _facing_left := true
var _breath_time := 0.0
var _breath_enabled := true


func _ready() -> void:
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _parts_root == null:
		_parts_root = Node2D.new()
		_parts_root.name = "PartsRoot"
		add_child(_parts_root)
	if _shader_mat == null:
		var shader := load(ENEMY_SHADER_PATH) as Shader
		if shader != null:
			_shader_mat = ShaderMaterial.new()
			_shader_mat.shader = shader


## 从元数据 JSON 加载部件图集与配置，成功返回空串，失败返回错误原因。
func load_from_meta(meta_path: String) -> String:
	_ensure_nodes()
	var file := FileAccess.open(meta_path, FileAccess.READ)
	if file == null:
		return "无法打开部件元数据: %s" % meta_path
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		return "部件元数据 JSON 无效: %s" % meta_path
	var validation_error := ArtMetadata.validate_rig(parsed)
	if not validation_error.is_empty():
		return "部件元数据无效 (%s): %s" % [meta_path, validation_error]
	_meta = parsed
	var atlas_rel: String = _meta.get("atlas_path", "")
	if atlas_rel.is_empty():
		return "部件元数据缺少 atlas_path"
	var tex_path := atlas_rel if atlas_rel.begins_with("res://") else "res://" + atlas_rel
	_atlas_tex = load(tex_path) as Texture2D
	if _atlas_tex == null:
		return "无法加载部件图集: %s" % tex_path
	set_pose("idle")
	return ""


func set_pose(pose_name: String) -> void:
	_ensure_nodes()
	_current_pose = pose_name if _meta.get("poses", {}).has(pose_name) else "idle"
	_rebuild_parts()


func get_pose() -> String:
	return _current_pose


func set_phase2(enabled: bool) -> void:
	_phase2 = enabled
	_rebuild_parts()


func is_phase2() -> bool:
	return _phase2


func set_facing_left(facing_left: bool) -> void:
	_facing_left = facing_left
	if _parts_root != null:
		_parts_root.scale.x = 1.0 if _facing_left else -1.0


func set_breathing_enabled(enabled: bool) -> void:
	_breath_enabled = enabled
	if not enabled and _parts_root != null:
		_parts_root.position.y = 0.0


## 每帧驱动严格整数像素呼吸起伏（零小数偏移、零大部件旋转）。
func update_breathing(delta: float) -> void:
	if not _breath_enabled or _parts_root == null:
		return
	_breath_time += delta
	var freq := 5.0 if _phase2 else 2.6
	var amp := 2.0 if _phase2 else 1.5
	_parts_root.position.y = float(roundi(sin(_breath_time * freq) * amp))


func get_breath_offset_y() -> int:
	return int(_parts_root.position.y) if _parts_root != null else 0


## 对接 enemy_visual.gdshader 的 4 个标准参数。
func set_flash(value: float) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("flash", clampf(value, 0.0, 1.0))


func set_telegraph(value: float) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("telegraph", clampf(value, 0.0, 1.0))


func set_grayscale(value: float) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("grayscale", clampf(value, 0.0, 1.0))


func set_alpha(value: float) -> void:
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("alpha", clampf(value, 0.0, 1.0))


## 查询解耦判定框（相对本节点脚底锚点的局部 Rect2，已随朝向镜像与呼吸偏移同步）。
func get_contact_box() -> Rect2:
	return _resolve_box("contact_box")


func get_hurtboxes() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	var hb: Dictionary = _meta.get("hitboxes", {})
	for key: String in hb:
		if key.begins_with("hurtbox"):
			boxes.append(_resolve_box(key))
	return boxes


func get_attack_box(key: String = "attack_claw_box") -> Rect2:
	return _resolve_box(key)


## 战斗基准框以脚底为原点，使用朝右定义，独立于显示朝向与呼吸位移。
func get_combat_contact_box() -> Rect2:
	return _resolve_box("contact_box", false)


func get_combat_hurtboxes() -> Array[Rect2]:
	var boxes: Array[Rect2] = []
	var hitboxes: Dictionary = _meta.get("hitboxes", {})
	for key: String in hitboxes:
		if key.begins_with("hurtbox"):
			boxes.append(_resolve_box(key, false))
	return boxes


func get_combat_attack_box() -> Rect2:
	return _resolve_box("attack_claw_box", false)


func _resolve_box(key: String, preview := true) -> Rect2:
	var hb: Dictionary = _meta.get("hitboxes", {})
	var arr: Array = hb.get(key, [])
	if arr.size() != 4:
		return Rect2()
	var rx := float(arr[0])
	var ry := float(arr[1])
	if preview:
		ry += float(get_breath_offset_y())
	var rw := float(arr[2])
	var rh := float(arr[3])
	if not preview or not _facing_left:
		rx = -(rx + rw)
	return Rect2(rx, ry, rw, rh)


func _rebuild_parts() -> void:
	if _parts_root == null:
		return
	for child in _parts_root.get_children():
		_parts_root.remove_child(child)
		child.queue_free()
	if _atlas_tex == null or _meta.is_empty():
		return
	var parts_dict: Dictionary = _meta.get("parts", {})
	var poses_dict: Dictionary = _meta.get("poses", {})
	var items: Array = poses_dict.get(_current_pose, [])
	for item: Variant in items:
		if not (item is Dictionary):
			continue
		var pname: String = item.get("part", "")
		var rect_arr: Array = parts_dict.get(pname, [])
		var off_arr: Array = item.get("offset", [0, 0])
		if rect_arr.size() != 4:
			continue
		var sp := Sprite2D.new()
		sp.name = pname
		sp.texture = _atlas_tex
		sp.region_enabled = true
		sp.region_rect = Rect2(rect_arr[0], rect_arr[1], rect_arr[2], rect_arr[3])
		sp.centered = false
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sp.position = Vector2(int(off_arr[0]), int(off_arr[1]))
		if _shader_mat != null:
			sp.material = _shader_mat
		if _phase2 and pname in ["head_idle", "head_roar", "claw_smear"]:
			sp.modulate = Color(1.18, 0.92, 1.15, 1.0)
		_parts_root.add_child(sp)
