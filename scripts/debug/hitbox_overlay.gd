class_name HitboxOverlay
extends Node2D

## 命中框叠加显示，同时在屏幕角落显示构建标识。
##
## F2（独立调试动作 toggle_hitbox_overlay）切换，默认关闭。
## 关闭时整个节点不跑 _physics_process，因此不会逐帧重绘。
## 打开后每物理 tick 取一次玩家已解算的实际矩形（同一批矩形），只负责画图：
##   - 受击框：向内收 1 px，青色 1 px 轮廓
##   - 攻击框：向外扩 2 px，橙色 1 px 轮廓（只在有效帧存在）
## 两种矩形都来自 Player 的整像素视觉锚点，因此与占位色块对齐。

const TOGGLE_ACTION := "toggle_hitbox_overlay"
const BUILD_INFO_PATH := "res://BUILD_INFO.txt"
const HURTBOX_COLOR := Color(0.2, 0.9, 1.0, 1.0)
const ATTACKBOX_COLOR := Color(1.0, 0.45, 0.1, 1.0)

@export var player_path: NodePath

var _player: Player
var _enabled := false
var _hurt_box := Rect2()
var _attack_box := Rect2()
@onready var _build_label := get_node_or_null("BuildDetails/BuildLabel") as Label


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	set_physics_process(_enabled)
	if _build_label != null:
		UiFont.apply_emphasis(_build_label)


func is_enabled() -> bool:
	return _enabled


func set_enabled(value: bool) -> void:
	if _enabled == value:
		return
	_enabled = value
	set_physics_process(_enabled)
	if _build_label != null:
		if _enabled and _build_label.text.is_empty():
			_build_label.text = _read_build_label()
		_build_label.visible = _enabled
	if _enabled:
		_refresh_boxes()
	else:
		_hurt_box = Rect2()
		_attack_box = Rect2()
	# 关闭时只重绘一次以擦掉旧轮廓，之后不再逐帧重绘。
	queue_redraw()


func toggle() -> void:
	set_enabled(not _enabled)


## 最近一次画图使用的受击框（世界坐标），供集成测试核对「同一批实际矩形」。
func get_drawn_hurt_box() -> Rect2:
	return _hurt_box


## 最近一次画图使用的攻击框（世界坐标）；非有效帧为空矩形。
func get_drawn_attack_box() -> Rect2:
	return _attack_box


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(TOGGLE_ACTION):
		toggle()
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	refresh()


func refresh() -> void:
	if not _enabled:
		return
	_refresh_boxes()
	queue_redraw()


func _refresh_boxes() -> void:
	if _player == null:
		return
	_hurt_box = _player.get_hurt_box()
	_attack_box = _player.get_attack_box()


func _read_build_label() -> String:
	var fields := {}
	if FileAccess.file_exists(BUILD_INFO_PATH):
		for line in FileAccess.get_file_as_string(BUILD_INFO_PATH).split("\n", false):
			var pair := line.split("=", true, 1)
			if pair.size() == 2 and not pair[1].strip_edges().is_empty():
				fields[pair[0]] = pair[1].strip_edges()
	var sha: String = fields.get("BUILD_SHA", "unknown")
	var display_sha := sha.left(12)
	if sha.ends_with("-dirty"):
		display_sha += "-dirty"
	return "SHA %s\nGodot %s\n%s  %s" % [
		display_sha,
		fields.get("GODOT_VERSION", "unknown"),
		fields.get("PLATFORM", "unknown"),
		fields.get("BUILD_TIME", "unknown"),
	]


func _draw() -> void:
	if not _enabled:
		return
	_draw_outline(_hurt_box, HURTBOX_COLOR)
	_draw_outline(_attack_box, ATTACKBOX_COLOR)


## 画刚好 1 世界像素（2 逻辑像素）的轮廓。四条填充边比 draw_rect 的线宽更确定：
## 不会因为线宽居中而落到半像素、在整数缩放下发虚。
func _draw_outline(world_rect: Rect2, color: Color) -> void:
	if world_rect.size.x < 1.0 or world_rect.size.y < 1.0:
		return
	var left := world_rect.position.x
	var top := world_rect.position.y
	var width := world_rect.size.x
	var height := world_rect.size.y
	draw_rect(Rect2(left, top, width, 1.0), color)
	draw_rect(Rect2(left, top + height - 1.0, width, 1.0), color)
	draw_rect(Rect2(left, top, 1.0, height), color)
	draw_rect(Rect2(left + width - 1.0, top, 1.0, height), color)
