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
const DEFAULT_COYOTE_WINDOW_TICKS := CoyoteTimer.DEFAULT_WINDOW_TICKS
const DEFAULT_JUMP_BUFFER_TICKS := InputBuffer.DEFAULT_JUMP_WINDOW_TICKS

# 长剑挥砍参数（#9）。默认值来自垂直切片参数表。
const DEFAULT_ATTACK_ANTICIPATION_TICKS := LongswordSlash.DEFAULT_ANTICIPATION_TICKS
const DEFAULT_ATTACK_ACTIVE_TICKS := LongswordSlash.DEFAULT_ACTIVE_TICKS
const DEFAULT_ATTACK_RECOVERY_TICKS := LongswordSlash.DEFAULT_RECOVERY_TICKS
const DEFAULT_ATTACK_MOVE_SPEED := 32.0
const DEFAULT_ATTACK_DAMAGE := LongswordSlash.DEFAULT_DAMAGE
const DEFAULT_ATTACK_BOX := LongswordSlash.DEFAULT_ATTACK_BOX

# 偏袒判定框（#10）。所有实际框都由 HitboxResolver 从基准框算出，参数按每边整数像素配置。
const BODY_BASE_BOX := Rect2(-8.0, -14.0, 16.0, 28.0)
const DEFAULT_HURTBOX_INSET_PIXELS := 1
const DEFAULT_ATTACKBOX_OUTSET_PIXELS := 2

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
@export var coyote_window_ticks: int = DEFAULT_COYOTE_WINDOW_TICKS
@export var jump_buffer_ticks: int = DEFAULT_JUMP_BUFFER_TICKS
@export var attack_anticipation_ticks: int = DEFAULT_ATTACK_ANTICIPATION_TICKS
@export var attack_active_ticks: int = DEFAULT_ATTACK_ACTIVE_TICKS
@export var attack_recovery_ticks: int = DEFAULT_ATTACK_RECOVERY_TICKS
@export var attack_move_speed: float = DEFAULT_ATTACK_MOVE_SPEED
@export var attack_damage: int = DEFAULT_ATTACK_DAMAGE
@export var attack_box: Rect2 = DEFAULT_ATTACK_BOX
@export var hurtbox_inset_pixels: int = DEFAULT_HURTBOX_INSET_PIXELS
@export var attackbox_outset_pixels: int = DEFAULT_ATTACKBOX_OUTSET_PIXELS

var facing: int = 1

var _input_source: InputSource
var _coyote: CoyoteTimer
var _input_buffer: InputBuffer
var _slash: LongswordSlash
var _queued_slash: bool = false
var _tick: int = 0
var _jumps_used: int = 0
var _jumping: bool = false
var _jump_cut_applied: bool = false
var _jump_elapsed_ticks: int = 0
var _jump_started_this_tick: bool = false
var _was_on_floor: bool = false

@onready var _visual: Node2D = $Visual
@onready var _slash_visual: ColorRect = $Visual/Slash


func _ready() -> void:
	if _input_source == null:
		_input_source = DeviceInputSource.new()
	_coyote = CoyoteTimer.new(coyote_window_ticks)
	_input_buffer = InputBuffer.new({
		InputBuffer.JUMP: jump_buffer_ticks,
		InputBuffer.ATTACK: InputBuffer.DEFAULT_ATTACK_WINDOW_TICKS,
	})
	_slash = LongswordSlash.new(
		attack_anticipation_ticks,
		attack_active_ticks,
		attack_recovery_ticks,
		attack_damage,
		attack_box
	)
	_queued_slash = false
	_update_visual_anchor()
	_update_slash_visual()


func set_input_source(source: InputSource) -> void:
	_input_source = source


func get_input_source() -> InputSource:
	return _input_source


func get_slash_phase() -> int:
	return _slash.phase()


func get_slash_phase_frame() -> int:
	return _slash.phase_frame()


func is_slashing() -> bool:
	return not _slash.is_idle()


## 有效帧内为真；有效帧外没有攻击框。
func has_attack_box() -> bool:
	return _slash.has_attack_box()


## 渲染与判定共用的整像素视觉锚点。物理位置保持原样，不在这里量化。
func get_visual_anchor() -> Vector2:
	return global_position.round()


## 未偏移、朝右的玩家身体基准框（16×28）。
func get_body_base_box() -> Rect2:
	return BODY_BASE_BOX


## 实际受击框（世界整数像素）：16×28 基准框每边收缩 hurtbox_inset_pixels。
func get_hurt_box() -> Rect2:
	return _resolve_hit_box(BODY_BASE_BOX, facing, -hurtbox_inset_pixels)


## 未偏移、朝右的攻击基准框（32×24），供对照与测试保留。
func get_attack_base_box() -> Rect2:
	return _slash.base_attack_box()


## 实际攻击框（世界整数像素）：32×24 基准框每边扩张 attackbox_outset_pixels。
## 只在有效帧存在，其余时刻返回空矩形。
func get_attack_box() -> Rect2:
	if not _slash.has_attack_box():
		return Rect2()
	return _resolve_hit_box(_slash.base_attack_box(), _slash.facing(), attackbox_outset_pixels)


func _resolve_hit_box(base_box: Rect2, direction: int, per_side_offset: int) -> Rect2:
	return HitboxResolver.resolve(
		base_box,
		get_visual_anchor(),
		direction,
		HitboxOffsets.uniform(per_side_offset)
	)


func get_attack_damage() -> int:
	return _slash.damage


## 登记本次挥砍已结算的目标；同一目标重复登记返回 false。
func register_attack_target(target: Variant) -> bool:
	return _slash.register_resolved_target(target)


func is_attack_target_resolved(target: Variant) -> bool:
	return _slash.is_target_resolved(target)


func _physics_process(delta: float) -> void:
	var tick := _tick
	var actions := _input_source.poll(tick)
	_tick += 1

	# 预存只认「新按下」：采样到按下沿就记下这个 tick，按住不重复记。
	_input_buffer.advance(tick)
	if actions.jump_pressed:
		_input_buffer.record(InputBuffer.JUMP, tick)
	if actions.attack_pressed:
		_input_buffer.record(InputBuffer.ATTACK, tick)

	_update_slash(tick)
	_update_facing(actions.move_axis)
	_update_horizontal(actions.move_axis, delta)
	_update_vertical(actions, delta, tick)
	move_and_slide()
	_update_grounded_state(tick)
	_update_visual_anchor()
	_update_slash_visual()

	if _jumping:
		_jump_elapsed_ticks += 1


## 挥砍推进与攻击输入的消费点。攻击动作只从 InputBuffer.ATTACK 消费。
##
## 待机时消费一次按下立即出剑；后摇任一帧把未消费的按下取到手中，最多预约一剑，
## 后摇结束后的首帧开始下一剑。预存窗口（6 tick）短于后摇（8 帧），因此
## 早后摇的按下不能等到后摇结束才取，否则会被窗口丢掉。
func _update_slash(tick: int) -> void:
	if not _slash.is_idle():
		_slash.advance()

	if _slash.is_idle():
		if _queued_slash:
			_queued_slash = false
			_start_slash()
		elif _input_buffer.consume(InputBuffer.ATTACK, tick):
			_start_slash()
		return

	if _slash.is_recovering():
		if _input_buffer.consume(InputBuffer.ATTACK, tick):
			_queued_slash = true


func _start_slash() -> void:
	_slash.start(facing)


## 占位色块与命中框共用一个整像素视觉锚点：只吸附渲染，不量化物理位置或镜头。
func _update_visual_anchor() -> void:
	_visual.position = get_visual_anchor() - global_position


func _update_slash_visual() -> void:
	_slash_visual.visible = _slash.has_attack_box()


func _update_facing(axis: float) -> void:
	if axis == 0.0:
		return
	var new_facing := 1 if axis > 0.0 else -1
	# 挥砍中只有前摇前 2 帧能改朝向，其余阶段方向键不生效。
	if not _slash.is_idle() and not _slash.turn(new_facing):
		return
	facing = new_facing
	_visual.scale.x = facing


func _update_horizontal(axis: float, delta: float) -> void:
	var speed_cap := max_speed if _slash.is_idle() else attack_move_speed
	var accel := acceleration if is_on_floor() else air_acceleration
	var decel := deceleration if is_on_floor() else air_deceleration
	# 挥砍期间把已有速度也直接压到上限：进攻首帧不能保留地面最高速度。
	if not _slash.is_idle():
		velocity.x = clampf(velocity.x, -speed_cap, speed_cap)
	if axis != 0.0:
		velocity.x = move_toward(velocity.x, axis * speed_cap, accel * delta)
	else:
		velocity.x = move_toward(velocity.x, 0.0, decel * delta)


func _update_vertical(actions: ActionState, delta: float, tick: int) -> void:
	if not _try_jump(tick):
		_apply_gravity(delta)
	_apply_jump_cut(actions)


## 单一起跳路径：预存里有未消费的按下，且当前着地或土狼可用时起跳。
## 消费失败（窗口外或已消费）不会起跳，按下继续留在预存里等落地重试。
func _try_jump(tick: int) -> bool:
	if not can_jump_on(tick):
		return false
	if not _input_buffer.consume(InputBuffer.JUMP, tick):
		return false
	_start_jump(tick)
	return true


## 本帧「是否允许起跳」的唯一判断：着地，或仍处在离地宽限窗口内。
##
## 与「本帧是否有按下」解耦：按下是否存在由输入预存回答，本判断只负责
## 当前位置/跳跃次数是否允许起跳。
func can_jump_on(tick: int) -> bool:
	if _jumps_used >= max_jumps:
		return false
	return is_on_floor() or _coyote.can_jump(tick)


func _start_jump(tick: int) -> void:
	# 借土狼宽限起跳才消费这次机会；正常着地起跳时窗口不存在，不会消费。
	if _coyote.can_jump(tick):
		_coyote.consume()
	_jumps_used += 1
	_jumping = true
	_jump_cut_applied = false
	_jump_elapsed_ticks = 0
	_jump_started_this_tick = true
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


func _update_grounded_state(tick: int) -> void:
	var on_floor := is_on_floor()
	if on_floor and not _was_on_floor:
		# 先复位土狼与跳跃次数，再处理落地当帧的预存起跳。
		_coyote.notify_grounded()
		_jumps_used = 0
		_jumping = false
		_jump_elapsed_ticks = 0
		_jump_cut_applied = false
		# 本 tick 采样时角色还在空中，起跳判断看不到真实着地；
		# move_and_slide 之后确认落地，再试一次未消费的按下。
		_try_jump(tick)
	elif _was_on_floor and not on_floor:
		# 着地 → 离地：只有真正走出边缘才开启宽限。
		# 起跳离地（含落地当帧起跳）不打开宽限，避免变成二段跳。
		if not _jumping and not _jump_started_this_tick:
			_coyote.notify_left_ground(tick)
	_was_on_floor = on_floor
	_jump_started_this_tick = false
