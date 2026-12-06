class_name ObjectPool
extends RefCounted

## 工厂交给池的对象由调用方管理生命周期。复位与停用回调只处理单个对象。
enum Overflow { REJECT, RECYCLE_OLDEST }

var _factory: Callable
var _reset: Callable
var _disable: Callable
var _initial: int
var _limit: int
var _overflow: Overflow
var _idle: Array[Object] = []
var _active: Array[Object] = []
var _peak := 0
var _rejected := 0


func _init(factory: Callable, reset: Callable, disable: Callable, initial: int,
		limit: int, overflow: Overflow) -> void:
	_factory = factory
	_reset = reset
	_disable = disable
	_limit = maxi(0, limit)
	_initial = clampi(initial, 0, _limit)
	_overflow = overflow


func prewarm() -> void:
	_fill_to(_initial)


func _fill_to(target: int) -> void:
	while _active.size() + _idle.size() < target:
		var item: Object = _factory.call()
		if item == null:
			break
		_disable.call(item)
		_idle.append(item)


func acquire() -> Object:
	if _idle.is_empty() and _active.size() < _limit:
		_fill_to(mini(_limit, maxi(1, _active.size() * 2)))
	if _idle.is_empty() and _overflow == Overflow.RECYCLE_OLDEST and not _active.is_empty():
		release(_active.front())
	if _idle.is_empty():
		_rejected += 1
		return null
	var item: Object = _idle.pop_back()
	_active.append(item)
	_peak = maxi(_peak, _active.size())
	_reset.call(item)
	return item


func release(item: Object) -> void:
	var index := _active.find(item)
	if index < 0:
		return
	_active.remove_at(index)
	_disable.call(item)
	_idle.append(item)


func clear_active() -> void:
	while not _active.is_empty():
		release(_active.back())


func active_count() -> int:
	return _active.size()


func stats() -> Dictionary:
	return {"active": _active.size(), "capacity": _active.size() + _idle.size(),
		"limit": _limit, "peak": _peak, "rejected": _rejected}
