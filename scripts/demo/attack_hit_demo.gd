extends Node

## #12 完整演示：从默认房间与默认出生点出发，用脚本输入（非设备输入）驱动
## 移动 → 跳跃 → 三次独立挥砍，让敌人受击闪白、击退硬直、最终灰度淡出退场。
##
## 运行方式：
##   godot --path . res://scenes/demo/attack_hit_demo.tscn --fixed-fps 60
## 加上 --headless 时只输出确定性数值证据（命中事件、shader 参数、死亡进度），
## 不加 --headless 时还会把关键帧截图写到 reports/demo_shots/。
##
## 控制器每 tick 产出一个 ActionState，经 InputSource 接缝交给玩家；
## 决策只看外部可观察状态（双方位置、挥砍阶段、生命、是否死亡），因此可重放。

const ROOM_SCENE := preload("res://scenes/rooms/room_01.tscn")
const SHOT_DIR := "res://reports/demo_shots"
const MAX_TICKS := 2000
const APPROACH_DISTANCE := 45.0
const JUMP_TICK := 10
const JUMP_HOLD_TICKS := 18


## 演示专用的脚本输入源：本 tick 的状态由控制器在玩家之前写入。
class DemoInputSource extends InputSource:
	var state: ActionState = ActionState.new()

	func poll(_tick: int) -> ActionState:
		return state


var _room: BattleRoom
var _player: Player
var _enemy: Enemy
var _combat: RoomCombat
var _source: DemoInputSource
var _tick := 0
var _death_start_tick := -1
var _events: Array[Dictionary] = []
var _capture_at: Dictionary = {}
var _pending_captures: Array[String] = []
var _captured_ticks: Dictionary = {}
var _shots_written := 0
var _capture_busy := false
var _finished := false
var _left_ground := false
var _jump_peak := 0.0
var _jump_reported := false


func _ready() -> void:
	_room = ROOM_SCENE.instantiate() as BattleRoom
	add_child(_room)
	_player = _room.get_node("Player") as Player
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_combat.enemy_hit.connect(_on_enemy_hit)

	_source = DemoInputSource.new()
	_player.set_input_source(_source)

	print("DEMO start player_x=%.1f enemy_x=%.1f enemy_health=%d" % [
		_player.position.x, _enemy.position.x, _enemy.get_health()
	])


func _on_enemy_hit(damage: int, direction: int, lethal: bool) -> void:
	var event := {
		"tick": _tick,
		"damage": damage,
		"direction": direction,
		"lethal": lethal,
	}
	_events.append(event)
	print("DEMO hit tick=%d damage=%d direction=%d lethal=%s enemy_health=%d flash=%.1f hitstun=%d player_x=%.1f enemy_x=%.1f" % [
		_tick, damage, direction, str(lethal), _enemy.get_health(),
		_enemy.get_visual_flash(), _enemy.get_hitstun_ticks(),
		_player.position.x, _enemy.position.x
	])

	if lethal:
		_death_start_tick = _tick
		_schedule_capture(_tick, "death_start")
		_schedule_capture(_tick + 9, "death_mid")
		_schedule_capture(_tick + 17, "death_end")
	else:
		_schedule_capture(_tick, "flash_on")
		_schedule_capture(_tick + 4, "flash_last")
		_schedule_capture(_tick + 5, "flash_off")


func _schedule_capture(tick: int, shot_name: String) -> void:
	_capture_at[tick] = shot_name


func _physics_process(_delta: float) -> void:
	if _finished:
		return
	_tick += 1

	if _tick > MAX_TICKS:
		_fail("timed out at tick=%d" % _tick)
		return

	_source.state = _decide_action()
	_track_jump()

	if _death_start_tick >= 0:
		_log_death_tick()
		if _enemy == null or not is_instance_valid(_enemy):
			_finish()


## 演示只记录跳跃峰值，用来证明「移动 + 跳跃」真的发生过。
func _track_jump() -> void:
	if _tick < JUMP_TICK:
		return
	if not _player.is_on_floor():
		_left_ground = true
		_jump_peak = maxf(_jump_peak, 150.0 - _player.position.y)
	elif _left_ground and not _jump_reported:
		_jump_reported = true
		print("DEMO jump peak_height=%.2f landed_tick=%d player_x=%.1f" % [
			_jump_peak, _tick, _player.position.x
		])


func _decide_action() -> ActionState:
	var action := ActionState.new()
	var jump_active := _tick >= JUMP_TICK and _tick < JUMP_TICK + JUMP_HOLD_TICKS
	action.jump_held = jump_active
	action.jump_pressed = _tick == JUMP_TICK

	if _enemy == null or not is_instance_valid(_enemy) or _enemy.is_dying():
		return action

	var distance := absf(_enemy.position.x - _player.position.x)
	if distance > APPROACH_DISTANCE:
		action.move_axis = 1.0 if _enemy.position.x > _player.position.x else -1.0
	elif not _player.is_slashing() and not _player.is_in_hitstun():
		action.attack_pressed = true
	return action


func _log_death_tick() -> void:
	if _enemy == null or not is_instance_valid(_enemy):
		return
	var elapsed := _enemy.get_death_fade_elapsed_ticks()
	if elapsed <= 0 or elapsed > Enemy.DEFAULT_DEATH_FADE_TICKS:
		return
	print("DEMO fade tick=%d elapsed=%d alpha=%.4f grayscale=%.4f" % [
		_tick, elapsed, _enemy.get_visual_alpha(), _enemy.get_visual_grayscale()
	])


func _process(_delta: float) -> void:
	# 截图在 _process 里取：命中信号在本 tick 的 RoomCombat 物理里才发出，
	# 只有等物理阶段结束后才能知道「这一帧要截图」。
	for tick in _capture_at.keys():
		if tick <= _tick and not _captured_ticks.has(tick):
			_captured_ticks[tick] = true
			_pending_captures.append(_capture_at[tick])
	if _pending_captures.is_empty() or _capture_busy:
		return
	if DisplayServer.get_name() == "headless":
		_pending_captures.clear()
		return
	_capture_busy = true
	var shot_name: String = _pending_captures.pop_front()
	await RenderingServer.frame_post_draw
	_save_shot(shot_name)
	_capture_busy = false


func _save_shot(shot_name: String) -> void:
	var image := get_viewport().get_texture().get_image()
	if image == null:
		return
	var dir := ProjectSettings.globalize_path(SHOT_DIR)
	DirAccess.make_dir_recursive_absolute(dir)
	_shots_written += 1
	var path := "%s/%02d_%s.png" % [dir, _shots_written, shot_name]
	var error := image.save_png(path)
	if error == OK:
		print("DEMO shot path=%s" % path)
	else:
		print("DEMO shot_failed path=%s error=%d" % [path, error])


func _finish() -> void:
	if _finished:
		return
	_finished = true
	var healths: Array[String] = []
	for event in _events:
		healths.append(str(event["lethal"]))
	print("DEMO summary ticks=%d hits=%d lethal_flags=%s death_start_tick=%d shots=%d" % [
		_tick, _events.size(), str(healths), _death_start_tick, _shots_written
	])
	print("DEMO enemy_removed=%s enemies_remaining=%d player_health=%d" % [
		str(_enemy == null or not is_instance_valid(_enemy)),
		_room.get_node("Enemies").get_child_count(),
		_player.get_health(),
	])
	print("DEMO PASS" if _events.size() == 3 else "DEMO FAIL")
	get_tree().quit(0 if _events.size() == 3 else 1)


func _fail(reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("DEMO FAIL reason=%s" % reason)
	get_tree().quit(1)
