class_name D5BowController
extends Node2D

## D5 抛弃式弓原型的核心（不合并到 main）。
##
## 只回答一个问题：在保持「移动 + 跳跃 + 攻击」两键、不加第二个动作键的前提下，
## 靠「自动瞄准 + 按住攻击键蓄力/节奏」能不能让弓成立？
##
## 三个变体共用同一套箭矢、锁定、计分与画面表达，只替换「锁谁」和「松手怎么结算」：
##   A：锁最近的可受击目标；按住蓄力，松手伤害与速度随蓄力线性提高。
##   B：只锁面朝前方 ±60° 扇区内最近目标；蓄力条有金色完美窗口，
##      在窗口内松手打出穿透箭；满蓄力后拖太久会过载并强制释放。
##   C：轻点连射；按住蓄力时移速降到 0.6，可用移动键转向改锁另一侧目标。
##
## 所有数值都是为了比较手感而设的【候选】值，不是平衡结论。

const MAX_ARROWS := 8
const LOCK_RANGE := 340.0
const SECTOR_DEGREES := 60.0
const TAP_THRESHOLD_TICKS := 8
const TARGET_GROUP := "d5_bow_target"

const COLOR_TEXT := Color(0.9, 0.94, 1.0)

## 每帧随鼠标/触屏状态变化，放在运行时初始化，避免 const 表达式限制。
var _variants: Array = [
	{
		"short": "1 A 自动",
		"title": "A 自动锁最近敌 · 蓄力提速提伤",
		"hint": "轻点快射低伤；按住蓄力，满档高速高伤",
		"color": Color(0.36, 0.86, 0.96),
		"arrow_color": Color(0.55, 0.95, 1.0),
		"tap_damage": 3,
		"full_damage": 9,
		"tap_speed": 300.0,
		"full_speed": 500.0,
		"charge_ticks": 52,
		"tap_cooldown_ticks": 8,
		"charge_cooldown_ticks": 14,
		"perfect_start": -1.0,
		"perfect_end": -1.0,
		"perfect_damage": 0,
		"perfect_speed": 0.0,
		"perfect_color": Color(1.0, 0.86, 0.35),
		"overcharge_grace_ticks": 0,
		"move_scale": 1.0,
	},
	{
		"short": "2 B 扇区",
		"title": "B 面朝扇区锁敌 · 完美蓄力穿透",
		"hint": "只锁面向扇区最近敌；松开落在金区打出穿透箭",
		"color": Color(1.0, 0.76, 0.32),
		"arrow_color": Color(1.0, 0.78, 0.38),
		"tap_damage": 2,
		"full_damage": 7,
		"tap_speed": 310.0,
		"full_speed": 470.0,
		"charge_ticks": 58,
		"tap_cooldown_ticks": 10,
		"charge_cooldown_ticks": 18,
		"perfect_start": 0.72,
		"perfect_end": 0.88,
		"perfect_damage": 9,
		"perfect_speed": 560.0,
		"perfect_color": Color(1.0, 0.9, 0.45),
		"overcharge_grace_ticks": 30,
		"move_scale": 1.0,
	},
	{
		"short": "3 C 连射",
		"title": "C 连射节奏 · 蓄力移动减速",
		"hint": "轻点连射(8箭封顶)；按住蓄力移速0.6x，转向改锁",
		"color": Color(0.55, 0.92, 0.55),
		"arrow_color": Color(0.62, 1.0, 0.62),
		"tap_damage": 2,
		"full_damage": 7,
		"tap_speed": 300.0,
		"full_speed": 440.0,
		"charge_ticks": 46,
		"tap_cooldown_ticks": 4,
		"charge_cooldown_ticks": 10,
		"perfect_start": -1.0,
		"perfect_end": -1.0,
		"perfect_damage": 0,
		"perfect_speed": 0.0,
		"perfect_color": Color(1.0, 0.86, 0.35),
		"overcharge_grace_ticks": 0,
		"move_scale": 0.6,
	},
]


## 单支箭只是数据，不建节点：同屏最多 8 支，逐帧移动后做一次靶标 AABB 检查。
class Arrow:
	var pos: Vector2
	var prev_pos: Vector2
	var vel: Vector2
	var damage: int
	var pierce_left: int
	var color: Color
	var life: float = 1.6
	var hit_ids: Array[int] = []


class DamagePopup:
	var pos: Vector2
	var text: String
	var color: Color
	var age: float = 0.0


@export var player_path: NodePath

var _player: Player
var _arrows: Array = []
var _popups: Array = []
var _lock_target: D5BowTarget = null
var _variant := 0
var _charging := false
var _charge := 0.0
var _held_ticks := 0
var _overcharge_ticks := 0
var _cooldown := 0
var _shots := 0
var _hits := 0
var _message := ""
var _message_ticks := 0
var _font: Font = UiFont.FONT_8


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player
	if _player != null:
		# 近战挥砍让位给原型控制器；鼠标左键留给顶栏切换，攻击统一用 J 或触屏按钮。
		_player.melee_enabled = false
		var source := _player.get_input_source()
		if source is DeviceInputSource:
			(source as DeviceInputSource).mouse_attack_enabled = false
	_show_message("1/2/3 切换变体 · J/触屏攻击键 蓄力", 150)


func _exit_tree() -> void:
	if _player != null and is_instance_valid(_player):
		_player.move_speed_scale = 1.0


func _physics_process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _cooldown > 0:
		_cooldown -= 1
	var actions := _player.get_last_actions()
	if actions == null:
		return
	_update_lock()
	_update_charge(actions)
	_update_arrows(delta)
	_update_popups(delta)
	if _message_ticks > 0:
		_message_ticks -= 1
	_apply_move_scale()
	queue_redraw()


## 提供给 HUD 的一帧快照；HUD 只读，不反向写控制器状态。
func get_hud_state() -> Dictionary:
	var def: Dictionary = _variants[_variant]
	var locked := _lock_target != null and is_instance_valid(_lock_target) \
		and _lock_target.is_targetable()
	var lock_name := ""
	var lock_health := 0
	var lock_max_health := 0
	var lock_distance := 0
	if locked:
		lock_name = str(_lock_target.get_display_name())
		lock_health = int(_lock_target.get_health())
		lock_max_health = int(_lock_target.get_max_health())
		lock_distance = int(_player.get_visual_anchor().distance_to(_lock_target.get_lock_point()))
	return {
		"variant_index": _variant,
		"variant_count": _variants.size(),
		"short": str(def["short"]),
		"title": str(def["title"]),
		"hint": str(def["hint"]),
		"color": def["color"],
		"charging": _charging,
		"charge": _charge,
		"charge_percent": int(roundf(_charge * 100.0)),
		"perfect_start": float(def["perfect_start"]),
		"perfect_end": float(def["perfect_end"]),
		"in_perfect": _in_perfect_window(),
		"overloaded": _variant == 1 and _overcharge_ticks > 0,
		"predict_damage": _preview_damage(),
		"arrow_count": _arrows.size(),
		"max_arrows": MAX_ARROWS,
		"locked": locked,
		"lock_name": lock_name,
		"lock_health": lock_health,
		"lock_max_health": lock_max_health,
		"lock_distance": lock_distance,
		"shots": _shots,
		"hits": _hits,
		"message": _message if _message_ticks > 0 else "",
		"fps": Engine.get_frames_per_second(),
	}


func get_variant_def(index: int) -> Dictionary:
	return _variants[clampi(index, 0, _variants.size() - 1)]


func get_variant_index() -> int:
	return _variant


func set_variant(index: int) -> void:
	var clamped := clampi(index, 0, _variants.size() - 1)
	if clamped == _variant:
		return
	_cancel_charge()
	_variant = clamped
	_lock_target = null
	# 变体切换是试玩比较动作，不继承上一个变体的射击冷却。
	_cooldown = 0
	_show_message("切换到 " + str(_variants[_variant]["short"]))


func reset_targets() -> void:
	_arrows.clear()
	_popups.clear()
	_cancel_charge()
	for target in get_tree().get_nodes_in_group(TARGET_GROUP):
		if target.has_method("reset_target"):
			target.reset_target()
	_show_message("靶标已重置")


# --- 锁定 -----------------------------------------------------------------

func _update_lock() -> void:
	var candidates: Array = []
	for node in get_tree().get_nodes_in_group(TARGET_GROUP):
		var target := node as D5BowTarget
		if target == null or not target.is_targetable():
			continue
		if _player.get_visual_anchor().distance_to(target.get_lock_point()) <= LOCK_RANGE:
			candidates.append(target)

	match _variant:
		0:
			# A：全向最近可受击目标。
			_lock_target = _nearest(candidates)
		1:
			# B：只认面朝前方 ±60° 扇区，避免自动瞄准替玩家转身。
			_lock_target = _nearest_in_sector(candidates)
		2:
			# C：按住时只认面朝一侧，转向才能换锁；轻点连射时全向自动锁。
			_lock_target = _nearest_on_facing_side(candidates) if _charging else _nearest(candidates)
		_:
			_lock_target = _nearest(candidates)


func _nearest(candidates: Array) -> D5BowTarget:
	var best: D5BowTarget = null
	var best_distance := INF
	var anchor := _player.get_visual_anchor()
	for target: D5BowTarget in candidates:
		var distance := anchor.distance_squared_to(target.get_lock_point())
		if distance < best_distance:
			best_distance = distance
			best = target
	return best


func _nearest_in_sector(candidates: Array) -> D5BowTarget:
	var best: D5BowTarget = null
	var best_distance := INF
	var anchor := _player.get_visual_anchor()
	var facing := float(_player.facing)
	var half_tan := tan(deg_to_rad(SECTOR_DEGREES))
	for target: D5BowTarget in candidates:
		var offset: Vector2 = target.get_lock_point() - anchor
		if offset.x * facing <= 0.0:
			continue
		if absf(offset.y) > absf(offset.x) * half_tan:
			continue
		var distance := offset.length_squared()
		if distance < best_distance:
			best_distance = distance
			best = target
	return best


func _nearest_on_facing_side(candidates: Array) -> D5BowTarget:
	var best: D5BowTarget = null
	var best_distance := INF
	var anchor := _player.get_visual_anchor()
	var facing := float(_player.facing)
	for target: D5BowTarget in candidates:
		var offset: Vector2 = target.get_lock_point() - anchor
		if offset.x * facing <= 0.0:
			continue
		var distance := offset.length_squared()
		if distance < best_distance:
			best_distance = distance
			best = target
	return best


# --- 蓄力与发射 -----------------------------------------------------------

func _update_charge(actions: ActionState) -> void:
	var held: bool = actions.attack_held
	var def: Dictionary = _variants[_variant]

	if actions.attack_pressed:
		_charge = 0.0
		_held_ticks = 0
		_overcharge_ticks = 0
		if _cooldown <= 0 and _arrows.size() < MAX_ARROWS:
			_charging = true
		else:
			_charging = false
			_show_message("箭矢已满 (8/8)" if _arrows.size() >= MAX_ARROWS else "冷却中")
	elif _charging and held:
		_held_ticks += 1
		_charge = minf(1.0, float(_held_ticks) / float(int(def["charge_ticks"])))
		if _variant == 1 and _charge >= 1.0:
			_overcharge_ticks += 1
			if _overcharge_ticks > int(def["overcharge_grace_ticks"]):
				_fire_charged(true)
				_cancel_charge()
				_show_message("过载：强制释放，威力下降")
	elif _charging and not held:
		if _held_ticks <= TAP_THRESHOLD_TICKS:
			_fire_tap()
		else:
			_fire_charged(_overcharge_ticks > 0 and _variant == 1)
		_cancel_charge()


func _fire_tap() -> void:
	var def: Dictionary = _variants[_variant]
	if _spawn_arrow(int(def["tap_damage"]), float(def["tap_speed"]),
			def["arrow_color"], 0):
		_cooldown = int(def["tap_cooldown_ticks"])
		_shots += 1


func _fire_charged(overloaded: bool) -> void:
	var def: Dictionary = _variants[_variant]
	var damage := _charged_damage()
	var speed := lerpf(float(def["tap_speed"]), float(def["full_speed"]), _charge)
	var pierce := 0
	var perfect := false
	var color: Color = def["arrow_color"]
	if _variant == 1 and _in_perfect_window():
		damage = int(def["perfect_damage"])
		speed = float(def["perfect_speed"])
		pierce = 2
		perfect = true
		color = def["perfect_color"]
	elif overloaded:
		damage = maxi(1, roundi(float(damage) * 0.8))
	if _spawn_arrow(damage, speed, color, pierce):
		_cooldown = int(def["charge_cooldown_ticks"])
		_shots += 1
		if perfect:
			_show_message("完美释放！穿透箭")


func _charged_damage() -> int:
	var def: Dictionary = _variants[_variant]
	return roundi(lerpf(float(def["tap_damage"]), float(def["full_damage"]), _charge))


func _preview_damage() -> int:
	var def: Dictionary = _variants[_variant]
	if not _charging:
		return int(def["tap_damage"])
	if _variant == 1 and _in_perfect_window():
		return int(def["perfect_damage"])
	if _variant == 1 and _overcharge_ticks > 0:
		return maxi(1, roundi(float(_charged_damage()) * 0.8))
	return _charged_damage()


func _in_perfect_window() -> bool:
	if _variant != 1 or not _charging:
		return false
	var def: Dictionary = _variants[_variant]
	return _charge >= float(def["perfect_start"]) and _charge <= float(def["perfect_end"])


func _cancel_charge() -> void:
	_charging = false
	_charge = 0.0
	_held_ticks = 0
	_overcharge_ticks = 0
	if _player != null and is_instance_valid(_player):
		_player.move_speed_scale = 1.0


func _apply_move_scale() -> void:
	var def: Dictionary = _variants[_variant]
	_player.move_speed_scale = float(def["move_scale"]) if _charging else 1.0


func _spawn_arrow(damage: int, speed: float, color: Color, pierce: int) -> bool:
	if _arrows.size() >= MAX_ARROWS:
		_show_message("箭矢已满 (8/8)")
		return false
	var origin := _bow_origin()
	var direction := Vector2(float(_player.facing), 0.0)
	if _lock_target != null and is_instance_valid(_lock_target) and _lock_target.is_targetable():
		var to_target: Vector2 = _lock_target.get_lock_point() - origin
		if to_target.length_squared() > 1.0:
			direction = to_target.normalized()
	var arrow := Arrow.new()
	arrow.pos = origin
	arrow.prev_pos = origin
	arrow.vel = direction * speed
	arrow.damage = damage
	arrow.pierce_left = pierce
	arrow.color = color
	_arrows.append(arrow)
	return true


func _bow_origin() -> Vector2:
	return _player.get_visual_anchor() + Vector2(float(_player.facing) * 9.0, -4.0)


# --- 箭矢与命中 -----------------------------------------------------------

func _update_arrows(delta: float) -> void:
	var index := _arrows.size() - 1
	while index >= 0:
		var arrow: Arrow = _arrows[index]
		arrow.prev_pos = arrow.pos
		arrow.pos += arrow.vel * delta
		arrow.life -= delta
		var remove := arrow.life <= 0.0 or _out_of_field(arrow.pos)
		if not remove:
			remove = _settle_hits(arrow)
		if remove:
			_arrows.remove_at(index)
		index -= 1


func _settle_hits(arrow: Arrow) -> bool:
	for node in get_tree().get_nodes_in_group(TARGET_GROUP):
		var target := node as D5BowTarget
		if target == null or not target.is_targetable():
			continue
		if arrow.hit_ids.has(target.get_instance_id()):
			continue
		if not target.get_hurt_box().has_point(arrow.pos):
			continue
		arrow.hit_ids.append(target.get_instance_id())
		if target.take_damage(arrow.damage):
			_hits += 1
			_add_popup(arrow.pos, str(arrow.damage), arrow.color)
		if arrow.pierce_left > 0:
			arrow.pierce_left -= 1
		else:
			return true
	return false


func _out_of_field(point: Vector2) -> bool:
	return point.x < 6.0 or point.x > 634.0 or point.y < 2.0 or point.y > 172.0


func _add_popup(point: Vector2, text: String, color: Color) -> void:
	var popup := DamagePopup.new()
	popup.pos = point
	popup.text = text
	popup.color = color
	_popups.append(popup)


func _update_popups(delta: float) -> void:
	var index := _popups.size() - 1
	while index >= 0:
		var popup: DamagePopup = _popups[index]
		popup.age += delta
		if popup.age >= 0.5:
			_popups.remove_at(index)
		index -= 1


func _show_message(text: String, ticks := 60) -> void:
	_message = text
	_message_ticks = ticks


# --- 世界内绘制 -----------------------------------------------------------

func _draw() -> void:
	if _player == null or not is_instance_valid(_player):
		return
	_draw_bow()
	_draw_lock_line()
	_draw_arrows()
	_draw_popups()


func _draw_bow() -> void:
	var origin := _bow_origin()
	var facing := float(_player.facing)
	var color: Color = _variants[_variant]["color"]
	var bow := PackedVector2Array([
		origin + Vector2(0.0, -6.0),
		origin + Vector2(facing * 4.0, 0.0),
		origin + Vector2(0.0, 6.0),
	])
	draw_polyline(bow, COLOR_TEXT, 1.0)
	draw_line(origin + Vector2(0.0, -6.0), origin + Vector2(0.0, 6.0), color, 1.0)
	if _charging:
		var radius := 10.0 + _charge * 6.0
		draw_arc(origin, radius, -PI * 0.5, PI * 0.5, 12, Color(color, 0.75), 1.0)
		if _variant == 1 and _in_perfect_window():
			draw_arc(origin, 17.0, 0.0, TAU, 16, Color(1.0, 0.92, 0.5, 0.95), 1.0)


func _draw_lock_line() -> void:
	var origin := _bow_origin()
	var color: Color = _variants[_variant]["color"]
	if _lock_target != null and is_instance_valid(_lock_target) and _lock_target.is_targetable():
		var point: Vector2 = _lock_target.get_lock_point()
		draw_dashed_line(origin, point, Color(color, 0.8), 1.0, 3.0)
		# 目标十字：四个方向的短线，比整圈更容易在像素画面上读出来。
		draw_line(point + Vector2(-15, 0), point + Vector2(-7, 0), color, 1.0)
		draw_line(point + Vector2(7, 0), point + Vector2(15, 0), color, 1.0)
		draw_line(point + Vector2(0, -15), point + Vector2(0, -7), color, 1.0)
		draw_line(point + Vector2(0, 7), point + Vector2(0, 15), color, 1.0)
	else:
		# 无锁敌时明确画出「沿水平朝向射出」，避免玩家以为没反应。
		var end := origin + Vector2(float(_player.facing) * 64.0, 0.0)
		draw_dashed_line(origin, end, Color(color, 0.35), 1.0, 3.0)


func _draw_arrows() -> void:
	for arrow: Arrow in _arrows:
		var tail: Vector2 = arrow.pos - arrow.vel.normalized() * 7.0
		draw_line(tail, arrow.pos, Color(arrow.color, 0.55), 2.0)
		draw_line(arrow.prev_pos, arrow.pos, arrow.color, 1.0)
		draw_circle(arrow.pos, 1.5, arrow.color)


func _draw_popups() -> void:
	for popup: DamagePopup in _popups:
		var alpha := clampf(1.0 - popup.age / 0.5, 0.0, 1.0)
		var offset := Vector2(-6.0, -popup.age * 26.0)
		draw_string(_font, popup.pos + offset + Vector2(1, 1), popup.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, UiFont.SIZE_SMALL, Color(0, 0, 0, alpha))
		draw_string(_font, popup.pos + offset, popup.text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, UiFont.SIZE_SMALL, Color(popup.color, alpha))
