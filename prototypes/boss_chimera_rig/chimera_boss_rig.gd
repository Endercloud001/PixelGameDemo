extends Node2D
## 奇美拉巨型 Boss 部件化垂直切片原型（Godot 4.3，640×360 视口，zoom = Vector2(1, 1)）。
## 按键：1=IDLE 2=WINDUP 3=CLAW_SLAM 4=VOLLEY_ROAR 5=PHASE2_BREATH | H=切换多判定框 | C=切换猫娘比例对照

const ATLAS_PATH := "res://assets/sprites/enemies/chimera_boss_parts.png"
const META_PATH := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
const CATGIRL_PATH := "res://assets/sprites/player/catgirl_anchor_96.png"

const POSE_ORDER := ["idle", "windup", "claw_slam", "volley_roar"]

var _meta: Dictionary = {}
var _atlas_tex: Texture2D
var _boss_root: Node2D
var _catgirl_sprite: Sprite2D
var _status_line1: Label
var _status_line2: Label
var _current_pose := "idle"
var _phase2 := false
var _show_hitboxes := true
var _time := 0.0


func _ready() -> void:
	_atlas_tex = load(ATLAS_PATH) as Texture2D
	var f := FileAccess.open(META_PATH, FileAccess.READ)
	if f != null:
		var parsed: Variant = JSON.parse_string(f.get_as_text())
		if parsed is Dictionary:
			_meta = parsed

	_boss_root = Node2D.new()
	_boss_root.position = Vector2(440, 328) # 脚底中点锚定在地板顶面 y=328
	add_child(_boss_root)

	_catgirl_sprite = Sprite2D.new()
	_catgirl_sprite.texture = load(CATGIRL_PATH) as Texture2D
	_catgirl_sprite.centered = false
	_catgirl_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_catgirl_sprite.position = Vector2(150 - 48, 328 - 86)
	add_child(_catgirl_sprite)

	_status_line1 = Label.new()
	_status_line1.position = Vector2(10, 4)
	add_child(_status_line1)
	_status_line2 = Label.new()
	_status_line2.position = Vector2(10, 21)
	add_child(_status_line2)

	_rebuild_pose(_current_pose)
	_update_status()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_1:
			_phase2 = false
			_set_pose("idle")
		KEY_2:
			_set_pose("windup")
		KEY_3:
			_set_pose("claw_slam")
		KEY_4:
			_set_pose("volley_roar")
		KEY_5:
			_phase2 = not _phase2
			_rebuild_pose(_current_pose)
			_update_status()
		KEY_H:
			_show_hitboxes = not _show_hitboxes
			queue_redraw()
		KEY_C:
			_catgirl_sprite.visible = not _catgirl_sprite.visible


func _process(delta: float) -> void:
	_time += delta
	# 严格整数像素呼吸起伏（零小数偏移、零大部件旋转）
	var breath_y := roundi(sin(_time * (5.0 if _phase2 else 2.6)) * (2.0 if _phase2 else 1.5))
	_boss_root.position = Vector2(440, 328 + breath_y)
	queue_redraw()


func _set_pose(pose_name: String) -> void:
	_current_pose = pose_name
	_rebuild_pose(pose_name)
	_update_status()


func _rebuild_pose(pose_name: String) -> void:
	for child in _boss_root.get_children():
		child.queue_free()
	if _atlas_tex == null or _meta.is_empty():
		return
	var parts_dict: Dictionary = _meta.get("parts", {})
	var poses_dict: Dictionary = _meta.get("poses", {})
	var items: Array = poses_dict.get(pose_name, [])
	for item: Dictionary in items:
		var pname: String = item.get("part", "")
		var rect_arr: Array = parts_dict.get(pname, [])
		var off_arr: Array = item.get("offset", [0, 0])
		if rect_arr.size() != 4:
			continue
		var sp := Sprite2D.new()
		sp.texture = _atlas_tex
		sp.region_enabled = true
		sp.region_rect = Rect2(rect_arr[0], rect_arr[1], rect_arr[2], rect_arr[3])
		sp.centered = false
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sp.position = Vector2(int(off_arr[0]), int(off_arr[1]))
		if _phase2 and pname in ["head_idle", "head_roar", "claw_smear"]:
			sp.modulate = Color(1.18, 0.92, 1.15, 1.0)
		_boss_root.add_child(sp)


func _draw() -> void:
	# 背景、HUD 40px 带与 32px 地板线
	draw_rect(Rect2(0, 0, 640, 360), Color(0.086, 0.094, 0.133, 1.0), true)
	draw_rect(Rect2(0, 0, 640, 40), Color(0.063, 0.071, 0.102, 1.0), true)
	draw_line(Vector2(0, 40), Vector2(640, 40), Color(0.34, 0.51, 0.70, 1.0), 1.0)
	draw_rect(Rect2(0, 328, 640, 32), Color(0.204, 0.227, 0.282, 1.0), true)
	draw_line(Vector2(0, 328), Vector2(640, 328), Color(0.455, 0.502, 0.596, 1.0), 1.0)

	if not _show_hitboxes or _meta.is_empty():
		return
	var hb: Dictionary = _meta.get("hitboxes", {})
	var base := _boss_root.position
	_draw_box(hb.get("hurtbox_body", []), base, Color(0.28, 0.88, 0.48, 0.9))
	_draw_box(hb.get("hurtbox_head", []), base, Color(0.43, 0.94, 0.92, 0.9))
	_draw_box(hb.get("contact_box", []), base, Color(1.0, 0.66, 0.25, 0.95))
	if _current_pose == "claw_slam":
		_draw_box(hb.get("attack_claw_box", []), base, Color(0.96, 0.31, 0.36, 0.95))


func _draw_box(arr: Array, origin: Vector2, col: Color) -> void:
	if arr.size() != 4:
		return
	draw_rect(Rect2(origin.x + arr[0], origin.y + arr[1], arr[2], arr[3]), col, false, 1.0)


func _update_status() -> void:
	_status_line1.text = "Chimera Boss 结构原型 | 姿态: %s | 二阶段: %s" % [
		_current_pose.to_upper(),
		"开" if _phase2 else "关",
	]
	_status_line2.text = "[1-4]姿态  [5]二阶段  [H]判定框  [C]猫娘对照"
