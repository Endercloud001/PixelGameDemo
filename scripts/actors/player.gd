class_name Player
extends CharacterBody2D

const DEFAULT_MAX_SPEED := 80.0
const DEFAULT_ACCELERATION := 800.0
const DEFAULT_DECELERATION := 1200.0

# 跳跃与空中控制参数（#5）。全部可调，默认值来自垂直切片参数表。
const DEFAULT_JUMP_SPEED := 300.0
const DEFAULT_RISE_GRAVITY := 900.0
const DEFAULT_FALL_GRAVITY := 1350.0
const DEFAULT_MAX_FALL_SPEED := 400.0
const DEFAULT_JUMP_CUT_FACTOR := 0.45
const DEFAULT_JUMP_CUT_WINDOW_TICKS := 10
const DEFAULT_MAX_JUMPS := 1
const DEFAULT_AIR_ACCELERATION := 600.0
const DEFAULT_AIR_DECELERATION := 400.0

@export var max_speed: float = DEFAULT_MAX_SPEED
@export var acceleration: float = DEFAULT_ACCELERATION
@export var deceleration: float = DEFAULT_DECELERATION
@export var jump_speed: float = DEFAULT_JUMP_SPEED
@export var rise_gravity: float = DEFAULT_RISE_GRAVITY
@export var fall_gravity: float = DEFAULT_FALL_GRAVITY
@export var max_fall_speed: float = DEFAULT_MAX_FALL_SPEED
@export var jump_cut_factor: float = DEFAULT_JUMP_CUT_FACTOR
@export var jump_cut_window_ticks: int = DEFAULT_JUMP_CUT_WINDOW_TICKS
@export var max_jumps: int = DEFAULT_MAX_JUMPS
@export var air_acceleration: float = DEFAULT_AIR_ACCELERATION
@export var air_deceleration: float = DEFAULT_AIR_DECELERATION

var facing: int = 1

var _input_source: InputSource
var _tick: int = 0
var _jumps_used: int = 0
var _jumping: bool = false
var _jump_cut_applied: bool = false
var _jump_elapsed_ticks: int = 0
var _was_on_floor: bool = false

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
	_update_vertical(actions, delta)
	move_and_slide()
	_update_grounded_state()

	if _jumping:
		_jump_elapsed_ticks += 1


func _update_facing(axis: float) -> void:
	if axis == 0.0:
		return
	facing = 1 if axis > 0.0 else -1
	_visual.scale.x = facing


func _update_horizontal(axis: float, delta: float) -> void:
	var accel := acceleration if is_on_floor() else air_acceleration
	var decel := deceleration if is_on_floor() else air_deceleration
	if axis != 0.0:
		velocity.x = move_toward(velocity.x, axis * max_speed, accel * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)


func _update_vertical(actions: ActionState, delta: float) -> void:
	var jumped_now := actions.jump_pressed and is_on_floor() and _jumps_used < max_jumps
	if jumped_now:
		_start_jump()
	else:
		_apply_gravity(delta)
	_apply_jump_cut(actions)


func _start_jump() -> void:
	_jumps_used += 1
	_jumping = true
	_jump_cut_applied = false
	_jump_elapsed_ticks = 0
	# 起跳 tick 记为 0，本 tick 不叠加重力，初速保持为配置值。
	velocity.y = -jump_speed


func _apply_gravity(delta: float) -> void:
	var gravity := rise_gravity if velocity.y < 0.0 else fall_gravity
	velocity.y += gravity * delta
	if velocity.y > max_fall_speed:
		velocity.y = max_fall_speed


func _apply_jump_cut(actions: ActionState) -> void:
	if not _jumping or _jump_cut_applied:
		return
	if actions.jump_held:
		return
	if _jump_elapsed_ticks > jump_cut_window_ticks:
		return
	if velocity.y >= 0.0:
		return
	velocity.y *= jump_cut_factor
	_jump_cut_applied = true


func _update_grounded_state() -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor:
		_jumps_used = 0
		_jumping = false
		_jump_elapsed_ticks = 0
		_jump_cut_applied = false
	_was_on_floor = on_floor
