class_name CombatSimulation
extends Node2D

var hit_stop_table := HitStopTable.new()
var _hit_stop_remaining_ticks: int = 0
var _combat_tick_frozen: bool = false


func _physics_process(_delta: float) -> void:
	_combat_tick_frozen = _hit_stop_remaining_ticks > 0
	if _combat_tick_frozen:
		_hit_stop_remaining_ticks -= 1


## 本物理 tick 的推进门。命中已经开始的结算仍会在当帧完成。
func is_combat_tick_frozen() -> bool:
	return _combat_tick_frozen


## 表现层从命中登记到最后一个冻结 tick 都保持暂停。
func is_hit_stop_active() -> bool:
	return _combat_tick_frozen or _hit_stop_remaining_ticks > 0


## 当前 tick 之后还需冻结的物理 tick 数。
func get_hit_stop_remaining_ticks() -> int:
	return _hit_stop_remaining_ticks


## 从下一个物理 tick 生效；已登记的冻结时长只增不减。
func request_hit_stop(level: int) -> void:
	_hit_stop_remaining_ticks = maxi(_hit_stop_remaining_ticks, hit_stop_table.ticks_for(level))


## 清空未执行的冻结 tick，当前物理 tick 仍按开头锁定的状态走完。
func cancel_hit_stop() -> void:
	_hit_stop_remaining_ticks = 0
