class_name HitFeedback
extends Node2D

const HitBurst := preload("res://scripts/effects/hit_burst.gd")
const DamageNumber := preload("res://scripts/effects/damage_number.gd")
const BURST_LIMIT := 16
const NUMBER_LIMIT := 12

@onready var _room := get_parent()

var _bursts: ObjectPool
var _numbers: ObjectPool


func _ready() -> void:
	_bursts = _make_pool(HitBurst, BURST_LIMIT)
	_numbers = _make_pool(DamageNumber, NUMBER_LIMIT)
	set_physics_process(false)


func _make_pool(effect_script: GDScript, capacity: int) -> ObjectPool:
	var pool := ObjectPool.new(_create_effect.bind(effect_script), _activate, _hide_effect,
			capacity, capacity, ObjectPool.Overflow.RECYCLE_OLDEST, false, _discard_effect)
	pool.prewarm()
	return pool


func _create_effect(effect_script: GDScript) -> CanvasItem:
	var effect: CanvasItem = effect_script.new()
	add_child(effect)
	return effect


func _activate(effect) -> void:
	move_child(effect, -1)
	effect.reset()


func _hide_effect(effect: CanvasItem) -> void:
	effect.hide()


func _discard_effect(effect: CanvasItem) -> void:
	effect.free()


func configure_pools(parameters: FeelParameters) -> void:
	_bursts.reconfigure(parameters.read("pool.hit_burst.initial_capacity"),
			parameters.read("pool.hit_burst.allow_growth") == 1)
	_numbers.reconfigure(parameters.read("pool.damage_number.initial_capacity"),
			parameters.read("pool.damage_number.allow_growth") == 1)
	set_physics_process(_bursts.active_count() > 0 or _numbers.active_count() > 0)


func pool_stats() -> Dictionary:
	return {"hit_burst": _bursts.stats(), "damage_number": _numbers.stats()}


func clear_active() -> void:
	_bursts.clear_active()
	_numbers.clear_active()
	set_physics_process(false)


func show_hit(damage: int, world_point: Vector2) -> void:
	var burst := _bursts.acquire() as HitBurst
	if burst != null:
		burst.position = to_local(world_point)

	var number := _numbers.acquire() as DamageNumber
	if number != null:
		number.text = str(damage)
		number.position = to_local(world_point).round() + Vector2(-8, -24)
	if burst != null or number != null:
		set_physics_process(true)


func _physics_process(_delta: float) -> void:
	if _room.has_method("is_hit_stop_active") and _room.call("is_hit_stop_active"):
		return
	var frame := Engine.get_physics_frames()
	for index in get_child_count():
		var effect := get_child(index)
		if effect.visible and effect.spawn_frame < frame and effect.advance():
			if effect is HitBurst:
				_bursts.release(effect)
			else:
				_numbers.release(effect)
	if _bursts.active_count() == 0 and _numbers.active_count() == 0:
		set_physics_process(false)
