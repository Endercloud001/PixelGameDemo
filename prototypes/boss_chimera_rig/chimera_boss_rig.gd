extends Node2D
## 奇美拉巨型 Boss 结构原型展示（基于通用 ModularRigController，640×360 @ zoom=1）。
## 按键：1-4 切姿态 | 5 二阶段 | F 受击闪白 | T 预警着色 | H 判定框 | C 猫娘对照

const META_PATH := "res://assets/sprites/enemies/chimera_boss_parts_meta.json"
const CATGIRL_PATH := "res://assets/sprites/player/catgirl_96_meta.json"

var _rig: ModularRigController
var _catgirl_sprite: Sprite2D
var _status_line1: Label
var _status_line2: Label
var _show_hitboxes := true
var _flash_timer := 0.0
var _telegraph_on := false


func _ready() -> void:
	_rig = ModularRigController.new()
	_rig.position = Vector2(440, 328)
	add_child(_rig)
	var err := _rig.load_from_meta(META_PATH)
	if not err.is_empty():
		push_error(err)

	_catgirl_sprite = Sprite2D.new()
	_catgirl_sprite.texture = SpriteMetadataLoader.load_character_sheet(CATGIRL_PATH)["sprite_frames"].get_frame_texture(&"idle", 0) as Texture2D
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

	_update_status()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_1:
			_rig.set_phase2(false)
			_rig.set_pose("idle")
		KEY_2:
			_rig.set_pose("windup")
		KEY_3:
			_rig.set_pose("claw_slam")
		KEY_4:
			_rig.set_pose("volley_roar")
		KEY_5:
			_rig.set_phase2(not _rig.is_phase2())
		KEY_F:
			_flash_timer = 0.14
			_rig.set_flash(1.0)
		KEY_T:
			_telegraph_on = not _telegraph_on
			_rig.set_telegraph(0.55 if _telegraph_on else 0.0)
		KEY_H:
			_show_hitboxes = not _show_hitboxes
		KEY_C:
			_catgirl_sprite.visible = not _catgirl_sprite.visible
	_update_status()
	queue_redraw()


func _process(delta: float) -> void:
	_rig.update_breathing(delta)
	if _flash_timer > 0.0:
		_flash_timer = maxf(0.0, _flash_timer - delta)
		_rig.set_flash(1.0 if _flash_timer > 0.0 else 0.0)
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 360), Color(0.086, 0.094, 0.133, 1.0), true)
	draw_rect(Rect2(0, 0, 640, 40), Color(0.063, 0.071, 0.102, 1.0), true)
	draw_line(Vector2(0, 40), Vector2(640, 40), Color(0.34, 0.51, 0.70, 1.0), 1.0)
	draw_rect(Rect2(0, 328, 640, 32), Color(0.204, 0.227, 0.282, 1.0), true)
	draw_line(Vector2(0, 328), Vector2(640, 328), Color(0.455, 0.502, 0.596, 1.0), 1.0)

	if not _show_hitboxes or _rig == null:
		return
	var base := _rig.position
	for hb: Rect2 in _rig.get_hurtboxes():
		draw_rect(Rect2(base + hb.position, hb.size), Color(0.28, 0.88, 0.48, 0.9), false, 1.0)
	var cb := _rig.get_contact_box()
	draw_rect(Rect2(base + cb.position, cb.size), Color(1.0, 0.66, 0.25, 0.95), false, 1.0)
	if _rig.get_pose() == "claw_slam":
		var ab := _rig.get_attack_box("attack_claw_box")
		draw_rect(Rect2(base + ab.position, ab.size), Color(0.96, 0.31, 0.36, 0.95), false, 1.0)


func _update_status() -> void:
	_status_line1.text = "Chimera Boss 结构原型 | 姿态: %s | 二阶段: %s | 预警: %s" % [
		_rig.get_pose().to_upper(),
		"开" if _rig.is_phase2() else "关",
		"开" if _telegraph_on else "关",
	]
	_status_line2.text = "[1-4]姿态 [5]二阶段 [F]闪白 [T]预警 [H]判定框 [C]猫娘对照"
