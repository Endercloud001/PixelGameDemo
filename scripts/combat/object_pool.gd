class_name ObjectPool
extends RefCounted

## 工厂交给池的对象由调用方管理生命周期。复位与停用回调只处理单个对象。
enum Overflow { REJECT, RECYCLE_OLDEST }

var _factory: Callable
var _reset: Callable
var _disable: Callable
var _discard: Callable
var _initial: int
var _target_capacity: int
var _limit: int
var _overflow: Overflow
var _allow_growth: bool
var _idle: Array[Object] = []
var _active: Array[Object] = []
var _peak := 0
var _rejected := 0


func _init(factory: Callable, reset: Callable, disable: Callable, initial: int,
		limit: int, overflow: Overflow, allow_growth := true, discard := Callable()) -> void:
	_factory = factory
	_reset = reset
	_disable = disable
	_discard = discard
	_limit = maxi(0, limit)
	_initial = clampi(initial, 0, _limit)
	_target_capacity = _initial
	_overflow = overflow
	_allow_growth = allow_growth


func prewarm() -> void:
	while _active.size() + _idle.size() < _target_capacity:
		var item: Object = _factory.call()
		if item == null:
			break
		_disable.call(item)
		_idle.append(item)


## 可回收池先淘汰最旧的超额借出项。拒绝池的借出项超额时，等归还再淘汰。
func reconfigure(initial: int, allow_growth: bool) -> void:
	initial = clampi(initial, 0, _limit)
	if _initial == initial and _allow_growth == allow_growth:
		return
	_initial = initial
	_target_capacity = initial
	_allow_growth = allow_growth
	while not _idle.is_empty() and _active.size() + _idle.size() > _target_capacity:
		_discard_item(_idle.pop_front())
	if _overflow == Overflow.RECYCLE_OLDEST:
		while _active.size() > _target_capacity:
			release(_active.front())
	prewarm()


func acquire() -> Object:
	if _idle.is_empty() and _allow_growth and _active.size() < _limit:
		_target_capacity = mini(_limit, maxi(_target_capacity, maxi(1, _active.size() * 2)))
		prewarm()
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
	if _active.size() + _idle.size() < _target_capacity:
		_idle.append(item)
	else:
		_discard_item(item)


func _discard_item(item: Object) -> void:
	if _discard.is_valid():
		_discard.call(item)


func clear_active() -> void:
	while not _active.is_empty():
		release(_active.back())


func active_count() -> int:
	return _active.size()


## 当前借出对象的副本，供房间做只读遍历或测试观察。
func active_items() -> Array[Object]:
	return _active.duplicate()


func stats() -> Dictionary:
	return {"active": _active.size(), "capacity": _active.size() + _idle.size(),
		"limit": _limit, "peak": _peak, "rejected": _rejected}
