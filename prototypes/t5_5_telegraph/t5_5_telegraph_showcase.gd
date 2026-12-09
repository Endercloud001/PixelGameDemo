extends Node2D

## T5-5 二层冲锋预警可读性 A/B/X 对照展示场景的控制器（抛弃式原型，`merged_into_mainline=false`）。
##
## 三组方案跑同一份 `t5_5_encounter.gd`：同一种子、同一混战布置、同一套 windup /
## 锁向 / 冲锋速度 / 冲锋时长 / 伤害判定点，只有预警表现层不同（A 地面带 / B 本体蓄力动作 /
## X 弱本体闪动）。切换方案只换表现节点并复位同一轮混战，不改任何战斗数值。
##
## 桌面键位：1/2/3 切 A/B/X、R 重放、T 开关模拟触屏遮盖、Space 暂停（暂停时 Space 单步）、
## Enter 继续；同一批操作在顶部 HUD 上都有可点按钮（触屏可用）。

const Encounter := preload("res://prototypes/t5_5_telegraph/t5_5_encounter.gd")

const VARIANT_A := 0
const VARIANT_B := 1
const VARIANT_X := 2
## 方案标题按需求原文措辞，HUD 与文档共用。
const VARIANT_NAMES: Array[String] = ["A", "B", "X"]
const VARIANT_TITLES: Array[String] = ["地面方向标记", "角色蓄力动作", "失败对照"]

## B 的本体蓄力形变幅度：沿冲锋轴拉伸、垂直压缩、向反方向后撤（单位：像素/比例）。
const BODY_STRETCH := 0.35
const BODY_SQUASH := 0.15
const BODY_PULLBACK := 3.0

## 关掉后 `_physics_process` 不自动推进，供无头验证脚本逐 tick 手动 step。
@export var auto_advance := true

@onready var _elite_view: Node2D = $EliteView
@onready var _elite_body: ColorRect = $EliteView/Body
## 三个预警表现节点各自带脚本，用 Variant 持有以免把原型脚本类型暴露到场景控制器的静态类型里。
@onready var _variant_a: Variant = $VariantA
@onready var _variant_b: Variant = $EliteView/VariantB
@onready var _variant_x: Variant = $EliteView/VariantX
@onready var _actors: Node2D = $Actors
@onready var _hud: Node2D = $HudLayer/Hud
@onready var _touch_layer: CanvasLayer = $TouchLayer

var variant_index := VARIANT_A
var touch_overlay := true
var paused := false

var _encounter: Encounter = Encounter.new()


func _ready() -> void:
	_encounter.reset()
	_sync_all()


func _physics_process(_delta: float) -> void:
	if not auto_advance or paused:
		return
	step_once()


# —— 外部入口（HUD、触屏按钮与验证脚本共用）——

func set_variant(index: int) -> void:
	variant_index = clampi(index, VARIANT_A, VARIANT_X)
	_encounter.reset()
	paused = false
	_sync_all()


func replay() -> void:
	_encounter.reset()
	paused = false
	_sync_all()


func toggle_touch_overlay() -> void:
	touch_overlay = not touch_overlay
	_sync_all()


func press_space() -> void:
	if paused:
		single_step()
	else:
		paused = true
		_sync_all()


func resume() -> void:
	paused = false
	_sync_all()


func single_step() -> void:
	paused = true
	step_once()


## 推进一个战斗 tick 并同步表现；三组方案调用的是同一个函数。
func step_once() -> void:
	_encounter.step()
	if _encounter.tick >= Encounter.LOOP_TICKS:
		_encounter.reset()
	_sync_all()


# —— 读取接口 ——

func get_encounter() -> Encounter:
	return _encounter


func get_variant_name() -> String:
	return VARIANT_NAMES[variant_index]


func get_variant_title() -> String:
	return VARIANT_TITLES[variant_index]


func get_visual_state() -> Dictionary:
	return {
		"variant": get_variant_name(),
		"tick": _encounter.tick,
		"elite_state": _encounter.get_elite_state(),
		"warning": _encounter.is_warning_window(),
		"a_visible": _variant_a.visible,
		"a_progress": _variant_a.progress,
		"a_dir": _variant_a.band_dir,
		"a_band_rect": _variant_a.band_rect,
		"b_visible": _variant_b.visible,
		"b_progress": _variant_b.progress,
		"b_pulse": _variant_b.pulse,
		"b_dir": _variant_b.hint_dir,
		"x_visible": _variant_x.visible,
		"x_alpha": _variant_x.blink_alpha,
		"body_scale": _elite_body.scale,
		"body_position": _elite_body.position,
		"touch_overlay": touch_overlay,
		"elite_anchor": _encounter.elite_anchor(),
	}


func get_hud_state() -> Dictionary:
	var timeline := _encounter.get_timeline()
	var locked := _encounter.charge_start_tick >= 0
	return {
		"variant": get_variant_name(),
		"variant_title": get_variant_title(),
		"tick": _encounter.tick,
		"windup_start_tick": timeline["windup_start_tick"],
		"charge_start_tick": timeline["charge_start_tick"],
		"first_hit_tick": timeline["first_hit_tick"],
		"windup_to_hit": timeline["windup_to_hit"],
		"charge_dir": timeline["charge_dir"] if locked else _encounter.get_elite_telegraph_dir(),
		"charge_dir_locked": locked,
		"windup_ticks": Encounter.WINDUP_TICKS,
		"bullet_count": _encounter.get_bullet_positions().size(),
		"touch_overlay": touch_overlay,
		"paused": paused,
		"warning": _encounter.is_warning_window(),
		"charging": _encounter.get_elite_state() == Encounter.STATE_CHARGE,
	}


# —— 表现同步：三条分支只动视觉节点，不动模拟 ——

func _sync_all() -> void:
	var anchor := _encounter.elite_anchor()
	_elite_view.position = anchor

	var warning := _encounter.is_warning_window()
	var progress := _encounter.windup_progress()
	var direction := _encounter.get_elite_telegraph_dir()
	var pulse := _encounter.telegraph_pulse()

	_variant_a.visible = warning and variant_index == VARIANT_A
	_variant_b.visible = warning and variant_index == VARIANT_B
	_variant_x.visible = warning and variant_index == VARIANT_X

	_variant_a.set_state(anchor.x, direction, progress, pulse)
	_variant_b.set_state(progress, direction, pulse)
	_variant_x.set_state(progress, pulse)

	_sync_elite_body(warning, progress, direction)
	_apply_overlay_visibility()

	if is_instance_valid(_actors):
		_actors.queue_redraw()
	if is_instance_valid(_hud):
		_hud.queue_redraw()


## 方案 B 在本体做后撤挤压拉伸；A / X 保持基线本体不变（验证脚本会断言 scale 为 1）。
func _sync_elite_body(warning: bool, progress: float, direction: int) -> void:
	_elite_body.pivot_offset = Vector2(13.0, 13.0)
	if variant_index == VARIANT_B and warning:
		_elite_body.scale = Vector2(
			1.0 + BODY_STRETCH * progress,
			1.0 - BODY_SQUASH * progress
		)
		_elite_body.position = Vector2(-13.0 - float(direction) * BODY_PULLBACK * progress, -13.0)
	else:
		_elite_body.scale = Vector2.ONE
		_elite_body.position = Vector2(-13.0, -13.0)


func _apply_overlay_visibility() -> void:
	if is_instance_valid(_touch_layer):
		_touch_layer.visible = touch_overlay
