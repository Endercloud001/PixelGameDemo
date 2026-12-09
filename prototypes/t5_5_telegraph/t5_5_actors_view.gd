extends Node2D

## 固定混战里的其它角色与敌弹（抛弃式原型）。
##
## 占位外观与配色取自 `scripts/actors/enemy.gd` 的 `_apply_kind_visual()` 与
## `scripts/combat/enemy_projectile.gd`，只影响画面，不参与任何判定；
## 位置全部来自 `t5_5_encounter.gd`，三组方案共用同一份。

const EncountersScript := preload("res://prototypes/t5_5_telegraph/t5_5_encounter.gd")

const COLOR_PLAYER := Color(0.302, 0.851, 0.749, 1.0)
const COLOR_PLAYER_FACE := Color(0.078, 0.204, 0.2, 1.0)
const COLOR_CHASER := Color(0.72, 0.2, 0.55, 1.0)
const COLOR_CHASER_EYE := Color(0.078, 0.063, 0.11, 1.0)
const COLOR_PLANT := Color(0.28, 0.68, 0.32, 1.0)
const COLOR_BULLET := Color(0.98, 0.55, 0.28, 1.0)
const COLOR_MUZZLE := Color(1.0, 0.86, 0.4, 1.0)

@export var controller_path: NodePath

var _controller: Variant


func _ready() -> void:
	_controller = get_node_or_null(controller_path)


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if _controller == null or not _controller.has_method("get_encounter"):
		return
	var encounter: EncountersScript = _controller.get_encounter()
	_draw_player(encounter)
	_draw_chaser(encounter)
	_draw_plant(encounter)
	_draw_bullets(encounter)


func _draw_player(encounter: EncountersScript) -> void:
	var anchor := encounter.player_anchor()
	draw_rect(Rect2(anchor + Vector2(-8.0, -14.0), Vector2(16.0, 28.0)), COLOR_PLAYER)
	draw_rect(Rect2(anchor + Vector2(2.0, -4.0), Vector2(5.0, 6.0)), COLOR_PLAYER_FACE)


func _draw_chaser(encounter: EncountersScript) -> void:
	var anchor := encounter.chaser_anchor()
	draw_rect(Rect2(anchor + Vector2(-10.0, -10.0), Vector2(20.0, 20.0)), COLOR_CHASER)
	draw_rect(Rect2(anchor + Vector2(-6.0, -5.0), Vector2(3.0, 4.0)), COLOR_CHASER_EYE)
	draw_rect(Rect2(anchor + Vector2(3.0, -5.0), Vector2(3.0, 4.0)), COLOR_CHASER_EYE)


func _draw_plant(encounter: EncountersScript) -> void:
	var anchor := encounter.plant_anchor()
	draw_rect(Rect2(anchor + Vector2(-9.0, -12.0), Vector2(18.0, 24.0)), COLOR_PLANT)
	draw_rect(Rect2(anchor + Vector2(-6.0, -7.0), Vector2(3.0, 3.0)), COLOR_CHASER_EYE)
	draw_rect(Rect2(anchor + Vector2(3.0, -7.0), Vector2(3.0, 3.0)), COLOR_CHASER_EYE)
	# 开火前 4 tick 的枪口闪光，让「敌弹已经在飞」这件事在混战里可辨认。
	if encounter.plant_fired_tick >= 0 and encounter.tick - encounter.plant_fired_tick < 4:
		var muzzle_x := anchor.x + float(encounter.plant_facing) * 12.0
		draw_rect(Rect2(Vector2(muzzle_x - 2.0, anchor.y - 5.0), Vector2(4.0, 6.0)), COLOR_MUZZLE)


func _draw_bullets(encounter: EncountersScript) -> void:
	for bullet_position: Vector2 in encounter.get_bullet_positions():
		var box := Rect2(bullet_position.round() - EncountersScript.PLANT_PROJECTILE_SIZE * 0.5,
			EncountersScript.PLANT_PROJECTILE_SIZE)
		draw_rect(box, COLOR_BULLET)
