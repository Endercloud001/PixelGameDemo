class_name FollowCamera
extends Camera2D

## 水平死区总宽（中心左右各一半）。玩家在死区内时画面不动，离开后才跟随。
const DEFAULT_DEADZONE_WIDTH := 24.0
## 房间 640×180、逻辑视口 320×180 时，摄像机中心可取的边界：左端 160、右端 480。
const DEFAULT_MIN_X := 160.0
const DEFAULT_MAX_X := 480.0
## 垂直位置固定，跳跃与下落时画面不上下晃。
const DEFAULT_FIXED_Y := 90.0

@export var deadzone_width: float = DEFAULT_DEADZONE_WIDTH
@export var min_x: float = DEFAULT_MIN_X
@export var max_x: float = DEFAULT_MAX_X
@export var fixed_y: float = DEFAULT_FIXED_Y
@export var target_path: NodePath

var _target: Node2D


func _ready() -> void:
	_target = get_node_or_null(target_path) as Node2D
	global_position = Vector2(_clamp_center_x(min_x), fixed_y)


func reset_for_room() -> void:
	global_position = Vector2(_clamp_center_x(min_x), fixed_y)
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

	global_position = Vector2(_clamp_center_x(camera_x), fixed_y)


## 摄像机中心强制为整数像素，并夹取在房间可见范围内。
func _clamp_center_x(value: float) -> float:
	return float(clampi(roundi(value), roundi(min_x), roundi(max_x)))
