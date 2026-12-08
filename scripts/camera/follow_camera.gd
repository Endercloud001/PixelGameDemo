class_name FollowCamera
extends Camera2D

## 水平死区总宽（中心左右各一半）。玩家在死区内时画面不动，离开后才跟随。
const DEFAULT_DEADZONE_WIDTH := 24.0
## 房间 640×180、640×360 视口以 2× 缩放覆盖 320×180 世界单位时，摄像机中心可取的边界：左端 160、右端 480。
const DEFAULT_MIN_X := 160.0
const DEFAULT_MAX_X := 480.0
## 垂直位置固定，跳跃与下落时画面不上下晃。
const DEFAULT_FIXED_Y := 90.0

const PARAMETER_DEFAULTS := {
	"camera.deadzone_width": DEFAULT_DEADZONE_WIDTH,
	"camera.pixel_snap": 1,
	"camera.clamp_to_bounds": 1,
	"camera.min_x": DEFAULT_MIN_X,
	"camera.max_x": DEFAULT_MAX_X,
	"camera.fixed_y": DEFAULT_FIXED_Y,
}

var parameters := FeelParameters.new(PARAMETER_DEFAULTS)
## 绑定房间共享表后，导出属性只读；调参统一走面板的 edit/restore 提交。
var _parameters_bound := false
var _scene_bounds_applied := false

@export var deadzone_width: float = DEFAULT_DEADZONE_WIDTH:
	get: return parameters.read("camera.deadzone_width")
	set(value): _edit_parameter("camera.deadzone_width", value)
@export var min_x: float = DEFAULT_MIN_X:
	get: return parameters.read("camera.min_x") if _scene_bounds_applied else min_x
	set(value):
		if _scene_bounds_applied:
			_edit_parameter("camera.min_x", value)
		else:
			min_x = value
@export var max_x: float = DEFAULT_MAX_X:
	get: return parameters.read("camera.max_x") if _scene_bounds_applied else max_x
	set(value):
		if _scene_bounds_applied:
			_edit_parameter("camera.max_x", value)
		else:
			max_x = value
@export var fixed_y: float = DEFAULT_FIXED_Y:
	get: return parameters.read("camera.fixed_y")
	set(value): _edit_parameter("camera.fixed_y", value)
@export var target_path: NodePath

var _target: Node2D


func _ready() -> void:
	_apply_scene_bounds()
	_target = get_node_or_null(target_path) as Node2D
	global_position = Vector2(_clamp_center_x(min_x), _center_y())


func reset_for_room() -> void:
	global_position = Vector2(_clamp_center_x(min_x), _center_y())
	reset_smoothing()
	force_update_scroll()


func _physics_process(_delta: float) -> void:
	var simulation := get_parent() as CombatSimulation
	if simulation != null and simulation.is_combat_tick_frozen():
		return

	if _target == null:
		return

	var half := deadzone_width * 0.5
	var camera_x := global_position.x
	var target_x := _target.global_position.x

	# 只有玩家离开死区才移动；移动后玩家恰好回到死区边缘。
	if target_x - camera_x > half:
		camera_x = target_x - half
	elif target_x - camera_x < -half:
		camera_x = target_x + half

	global_position = Vector2(_clamp_center_x(camera_x), _center_y())


## 摄像机中心强制为整数像素，并夹取在房间可见范围内。
func _clamp_center_x(value: float) -> float:
	var snap := bool(parameters.read("camera.pixel_snap"))
	if not parameters.read("camera.clamp_to_bounds"):
		return roundf(value) if snap else value
	if snap and ceilf(min_x) <= floorf(max_x):
		return clampf(roundf(value), ceilf(min_x), floorf(max_x))
	return clampf(value, min_x, max_x)


func _center_y() -> float:
	return roundf(fixed_y) if parameters.read("camera.pixel_snap") else fixed_y


## Godot 逐个写入导出属性，首次使用前再成对校验。
func _apply_scene_bounds() -> void:
	if _scene_bounds_applied:
		return
	var values := parameters.snapshot()
	values["camera.min_x"] = min_x
	values["camera.max_x"] = max_x
	_scene_bounds_applied = true
	if not parameters.restore(values):
		push_warning("场景水平边界无效，使用默认边界。")


func bind_parameters(source: FeelParameters) -> void:
	_apply_scene_bounds()
	parameters = parameters.bind_to(source)
	_parameters_bound = true


## 独立场景的导出 setter 仍写自己的表；绑定房间共享表后忽略直接写入，
## 运行中的调参只能经面板的 edit/restore 原子提交。
func _edit_parameter(key: String, value: Variant) -> void:
	if not _parameters_bound:
		parameters.edit(key, value)
