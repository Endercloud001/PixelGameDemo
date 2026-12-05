class_name Player
extends CharacterBody2D

const DEFAULT_MAX_SPEED := 80.0
const DEFAULT_ACCELERATION := 800.0
const DEFAULT_DECELERATION := 1200.0
const DEFAULT_GRAVITY := 1350.0

@export var max_speed: float = DEFAULT_MAX_SPEED
@export var acceleration: float = DEFAULT_ACCELERATION
@export var deceleration: float = DEFAULT_DECELERATION
@export var gravity: float = DEFAULT_GRAVITY

var facing: int = 1

var _input_source: InputSource
var _tick: int = 0

@onready var _visual: Node2D = $Visual


func _ready() -> void:
	if _input_source == null:
		_input_source = DeviceInputSource.new()


func set_input_source(source: InputSource) -> void:
	_input_source = source


func get_input_source() -> InputSource:
	return _input_source


func _physics_process(delta: float) -> void:
	var actions := _input_source.poll(_tick)
	_tick += 1
	_update_facing(actions.move_axis)
	_update_horizontal(actions.move_axis, delta)
	velocity.y += gravity * delta
	move_and_slide()


func _update_facing(axis: float) -> void:
	if axis == 0.0:
		return
	facing = 1 if axis > 0.0 else -1
	_visual.scale.x = facing


func _update_horizontal(axis: float, delta: float) -> void:
	# 空中控制与可变跳跃属于后续票，这里地面之外的横向速度保持不变。
	if not is_on_floor():
		return
	if axis != 0.0:
		velocity.x = move_toward(velocity.x, axis * max_speed, acceleration * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, deceleration * delta)
