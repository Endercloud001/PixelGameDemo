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

## P0 导出烟测阈值：正常演示从出生点 x=32 走到 x≈396 才发生首次命中，
## 64 px 只用来排除「原地不动也算过」，不改变演示路径。
const MIN_HORIZONTAL_MOVE := 64.0

## 导出包里必须能加载的运行时资源。路径均来自当前主场景的实际依赖链。
const REQUIRED_RUNTIME_RESOURCES := [
	"res://scenes/run/run.tscn",
	"res://scenes/ui/route_view.tscn",
	"res://scenes/ui/contract_view.tscn",
	"res://data/contracts/vertical_slice_2.json",
	"res://data/economy/economy_rules.json",
	"res://data/economy/shop_rules.json",
	"res://data/economy/shop_items.json",
	"res://data/economy/events.json",
	"res://scenes/ui/shop_view.tscn",
	"res://scenes/ui/rest_view.tscn",
	"res://scenes/ui/event_view.tscn",
	"res://scenes/combat/enemy_projectile.tscn",
	"res://scripts/ui/shop_view.gd",
	"res://scripts/ui/rest_view.gd",
	"res://scripts/ui/event_view.gd",
	"res://scripts/combat/enemy_projectile.gd",
	"res://scripts/data/data_validator.gd",
	"res://scripts/data/economy_rules.gd",
	"res://scripts/run/run_controller.gd",
	"res://scripts/run/run_state.gd",
	"res://scripts/run/route_generator.gd",
	"res://scripts/build/contract_draft.gd",
	"res://scripts/build/run_build.gd",
	"res://scripts/ui/route_view.gd",
	"res://scripts/ui/contract_view.gd",
	"res://scripts/ui/ui_font.gd",
	"res://assets/fonts/fusion-pixel-10px-ui.ttf",
	"res://assets/fonts/fusion-pixel-8px-ui.ttf",
	"res://scenes/rooms/room_01.tscn",
	"res://scenes/actors/player.tscn",
	"res://scenes/actors/enemy.tscn",
	"res://scenes/ui/health_hud.tscn",
	"res://scenes/demo/attack_hit_demo.tscn",
	"res://scripts/actors/player.gd",
	"res://scripts/actors/enemy.gd",
	"res://scripts/actors/enemy_visual.gdshader",
	"res://scripts/rooms/room.gd",
	"res://scripts/combat/room_combat.gd",
	"res://scripts/combat/longsword_slash.gd",
	"res://scripts/combat/hitbox_resolver.gd",
	"res://scripts/combat/hitbox_offsets.gd",
	"res://scripts/camera/follow_camera.gd",
	"res://scripts/debug/hitbox_overlay.gd",
	"res://scripts/ui/health_hud.gd",
	"res://scripts/movement/coyote_timer.gd",
	"res://scripts/input/action_state.gd",
	"res://scripts/input/device_input_source.gd",
	"res://scripts/input/input_buffer.gd",
	"res://scripts/input/input_source.gd",
	"res://scripts/input/scripted_input_source.gd",
	"res://BUILD_INFO.txt",
]

## 明确不应进入玩家产物的开发、测试与证据路径。
const EXCLUDED_RUNTIME_PATHS := [
	"res://project.godot",
	"res://tests",
	"res://tests/test_smoke.gd",
	"res://reports",
	"res://reports/demo_shots",
	"res://addons",
	"res://addons/gdUnit4/plugin.cfg",
	"res://docs",
	"res://scripts/run_tests.ps1",
	"res://scripts/export_windows.ps1",
	"res://.claude",
]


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
var _start_player_x := 0.0
var _start_enemy_health := 0
var _last_enemy_health := 0
var _max_horizontal_delta := 0.0
var _move_ticks := 0
var _pack_checked := false
var _pack_ok := true
var _missing_resources: Array[String] = []
var _leaked_paths: Array[String] = []


func _ready() -> void:
	_room = ROOM_SCENE.instantiate() as BattleRoom
	add_child(_room)
	_player = _room.get_node("Player") as Player
	_enemy = _room.get_enemy()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_combat.enemy_hit.connect(_on_enemy_hit)

	_source = DemoInputSource.new()
	_player.set_input_source(_source)

	_start_player_x = _player.position.x
	_start_enemy_health = _enemy.get_health()
	_last_enemy_health = _start_enemy_health

	print("DEMO start player_x=%.1f enemy_x=%.1f enemy_health=%d" % [
		_player.position.x, _enemy.position.x, _enemy.get_health()
	])
	var res_root := ProjectSettings.globalize_path("res://")
	if res_root.is_empty():
		res_root = "<embedded-pck>"
	print("SMOKE runtime exported=%s root=%s executable=%s" % [
		str(OS.has_feature("template")),
		res_root,
		OS.get_executable_path(),
	])
	_run_pack_checks()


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
	_last_enemy_health = _enemy.get_health()

	var frozen_ticks := _room.get_hit_stop_remaining_ticks()
	if lethal:
		_death_start_tick = _tick
		_schedule_capture(_tick, "death_start")
		_schedule_capture(_tick + frozen_ticks + 9, "death_mid")
		_schedule_capture(_tick + frozen_ticks + 17, "death_end")
	else:
		_schedule_capture(_tick, "flash_on")
		_schedule_capture(_tick + frozen_ticks + 4, "flash_last")
		_schedule_capture(_tick + frozen_ticks + 5, "flash_off")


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
	_track_movement()
	_track_jump()

	if _death_start_tick >= 0:
		_log_death_tick()
		if _room.get_enemy() != _enemy:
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


## 每个 tick 记录玩家相对出生点的最大横向位移与实际移动输入 tick 数：
## 只认「输入驱动 + 位置真的变了」，不把纯击退或原地挥砍算作移动。
func _track_movement() -> void:
	_max_horizontal_delta = maxf(
		_max_horizontal_delta, absf(_player.position.x - _start_player_x)
	)
	if absf(_source.state.move_axis) > 0.0:
		_move_ticks += 1


## 导出版本里核对内嵌 PCK：主场景依赖齐全，tests/、reports/ 等开发路径不打包。
## 源码运行（编辑器/headless --path）没有「包」可核对，显式跳过并打印 skip。
func _run_pack_checks() -> void:
	if not OS.has_feature("template"):
		print("SMOKE assert pack=skip reason=source_run")
		return

	_pack_checked = true
	_missing_resources.clear()
	_leaked_paths.clear()
	for path in REQUIRED_RUNTIME_RESOURCES:
		if not _runtime_path_exists(str(path)):
			_missing_resources.append(str(path))
	for path in EXCLUDED_RUNTIME_PATHS:
		if _runtime_path_exists(str(path)):
			_leaked_paths.append(str(path))

	var main_scene_ok := str(
		ProjectSettings.get_setting("application/run/main_scene", "")
	) == "res://scenes/run/run.tscn"
	_pack_ok = _missing_resources.is_empty() and _leaked_paths.is_empty() and main_scene_ok
	print("SMOKE assert pack=%s required=%d excluded=%d missing=%s leaked=%s main_scene_ok=%s" % [
		"pass" if _pack_ok else "fail",
		REQUIRED_RUNTIME_RESOURCES.size(),
		EXCLUDED_RUNTIME_PATHS.size(),
		str(_missing_resources),
		str(_leaked_paths),
		str(main_scene_ok),
	])
	_pack_ok = _verify_build_overlay() and _pack_ok


func _verify_build_overlay() -> bool:
	if not FileAccess.file_exists(HitboxOverlay.BUILD_INFO_PATH):
		return false
	var info := FileAccess.get_file_as_string(HitboxOverlay.BUILD_INFO_PATH)
	print("SMOKE build_info_sha256=%s" % info.sha256_text())
	var overlay := _room.get_node("HitboxOverlay") as HitboxOverlay
	var label := overlay.get_node("BuildDetails/BuildLabel") as Label
	var hidden_at_start := not label.visible
	overlay.toggle()
	var build_sha := info.get_slice("\n", 0).trim_prefix("BUILD_SHA=").left(12)
	var visible_build := label.visible and not build_sha.is_empty() and label.text.begins_with("SHA " + build_sha)
	overlay.toggle()
	var passed := hidden_at_start and visible_build and not label.visible
	print("SMOKE assert build_overlay=%s" % ("pass" if passed else "fail"))
	return passed


func _runtime_path_exists(path: String) -> bool:
	if FileAccess.file_exists(path):
		return true
	if ResourceLoader.exists(path):
		return true
	# PCK 里目录没有真实文件系统节点，用 DirAccess.open 判断是否至少打包了内容。
	return DirAccess.open(path) != null


func _decide_action() -> ActionState:
	var action := ActionState.new()
	var jump_active := _tick >= JUMP_TICK and _tick < JUMP_TICK + JUMP_HOLD_TICKS
	action.jump_held = jump_active
	action.jump_pressed = _tick == JUMP_TICK

	if _room.get_enemy() != _enemy or _enemy.is_dying():
		return action

	var distance := absf(_enemy.position.x - _player.position.x)
	if distance > APPROACH_DISTANCE:
		action.move_axis = 1.0 if _enemy.position.x > _player.position.x else -1.0
	elif not _player.is_slashing() and not _player.is_in_hitstun():
		action.attack_pressed = true
	return action


func _log_death_tick() -> void:
	if _room.get_enemy() != _enemy:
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
		str(_room.get_enemy() != _enemy),
		_room.get_node("Enemies").get_child_count(),
		_player.get_health(),
	])
	print("DEMO PASS" if _events.size() == 3 else "DEMO FAIL")

	var moved := _max_horizontal_delta >= MIN_HORIZONTAL_MOVE and _move_ticks > 0
	var melee_hit := _events.size() >= 1 and _last_enemy_health < _start_enemy_health
	var pack_ok := _pack_ok if _pack_checked else true
	var passed := moved and melee_hit and _events.size() == 3 and pack_ok

	print("SMOKE assert move=%s delta_x=%.2f start_x=%.1f end_x=%.1f move_ticks=%d min_delta=%.1f" % [
		"pass" if moved else "fail",
		_max_horizontal_delta,
		_start_player_x,
		_player.position.x,
		_move_ticks,
		MIN_HORIZONTAL_MOVE,
	])
	print("SMOKE assert melee=%s hits=%d enemy_health=%d->%d" % [
		"pass" if melee_hit else "fail",
		_events.size(),
		_start_enemy_health,
		_last_enemy_health,
	])
	print("SMOKE PASS" if passed else "SMOKE FAIL")
	get_tree().quit(0 if passed else 1)


func _fail(reason: String) -> void:
	if _finished:
		return
	_finished = true
	print("DEMO FAIL reason=%s" % reason)
	print("SMOKE FAIL reason=%s" % reason)
	get_tree().quit(1)
