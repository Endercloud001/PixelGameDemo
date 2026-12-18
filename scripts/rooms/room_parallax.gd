class_name RoomParallax
extends Node2D

## 整数视差远景宿主：按摄像机水平位移的整数倍像素更新远景与近景节点位置。

var camera: Camera2D
var far_layer: Node2D
var near_layer: Node2D
var base_camera_x := 320.0
var far_factor := 0.25
var near_factor := 0.5


func _ready() -> void:
	sync()


func _process(_delta: float) -> void:
	sync()


func _physics_process(_delta: float) -> void:
	sync()


func sync() -> void:
	var cam_x := base_camera_x
	if is_instance_valid(camera):
		cam_x = camera.global_position.x
	var local_cam_x := cam_x / maxf(0.001, scale.x)
	var delta := local_cam_x - base_camera_x
	if is_instance_valid(far_layer):
		far_layer.position.x = roundf(delta * (1.0 - far_factor))
	if is_instance_valid(near_layer):
		near_layer.position.x = roundf(delta * (1.0 - near_factor))
