class_name FeelParameters
extends RefCounted

## 进入房间时从场景导出值建立字段；之后房间及池内所有实例共用此表。
signal changed(previous: Dictionary)

var _values: Dictionary = {}


func _init(defaults: Dictionary = {}) -> void:
	for key in defaults:
		register(key, defaults[key])


## 用独立场景的初始值补齐房间字段；已绑定的敌人池共享同一个对象。
func bind_to(room_parameters: FeelParameters) -> FeelParameters:
	for key in _values:
		room_parameters.register(key, _values[key])
	return room_parameters


func register(key: String, value: Variant) -> void:
	if value is Rect2:
		register(key + ".x", value.position.x)
		register(key + ".y", value.position.y)
		register(key + ".width", value.size.x)
		register(key + ".height", value.size.y)
	elif not _values.has(key):
		_values[key] = value


func read(key: String) -> Variant:
	return _values[key]


func rect(key: String) -> Rect2:
	return Rect2(read(key + ".x"), read(key + ".y"), read(key + ".width"), read(key + ".height"))


func snapshot() -> Dictionary:
	return _values.duplicate()


func edit(key: String, value: Variant) -> bool:
	var candidate := snapshot()
	if value is Rect2:
		candidate[key + ".x"] = value.position.x
		candidate[key + ".y"] = value.position.y
		candidate[key + ".width"] = value.size.x
		candidate[key + ".height"] = value.size.y
	else:
		candidate[key] = value
	return restore(candidate)


## 先校验整个快照（含跨字段边界），成功后一次替换并通知观察者。
func restore(candidate: Dictionary) -> bool:
	if candidate.size() != _values.size():
		return false
	var normalized := {}
	for key: String in _values:
		var value: Variant = candidate.get(key)
		if not (value is int or value is float) or not is_finite(float(value)):
			return false
		if absf(float(value)) > 1000000.0 or value < minimum(key):
			return false
		if key in ["player.jump_cut_factor", "camera.pixel_snap", "camera.clamp_to_bounds"] and value > 1.0:
			return false
		if _values[key] is int:
			if value != floorf(float(value)):
				return false
			normalized[key] = int(value)
		else:
			normalized[key] = float(value)
	for pair in [["camera.min_x", "camera.max_x"], ["enemy.field_min_x", "enemy.field_max_x"]]:
		if normalized.has(pair[0]) and normalized[pair[0]] > normalized[pair[1]]:
			return false
	var previous := _values
	_values = normalized
	changed.emit(previous)
	return true


## 活动倒计时保留已经过的 tick，归零后只有新的玩法事件能重新启动。
func retime_remaining(key: String, remaining: int, previous: Dictionary) -> int:
	if remaining <= 0:
		return 0
	var elapsed := int(previous[key]) - remaining
	return maxi(0, int(read(key)) - elapsed)


func minimum(key: String) -> float:
	if key.ends_with(".x") or key.ends_with(".y") or key.ends_with("_x") or key == "camera.fixed_y":
		return -1000000.0
	if key.ends_with(".width") or key.ends_with(".height") or key.ends_with(".max_health"):
		return 1.0
	if key in ["player.attack_anticipation_ticks", "player.attack_active_ticks",
			"player.attack_recovery_ticks", "player.invulnerability_blink_interval_ticks",
			"enemy.death_fade_ticks"]:
		return 1.0
	return 0.0
