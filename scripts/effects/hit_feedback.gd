extends Node2D

const HitBurst := preload("res://scripts/effects/hit_burst.gd")
const DamageNumber := preload("res://scripts/effects/damage_number.gd")

@onready var _room := get_parent()


func show_hit(damage: int, world_point: Vector2) -> void:
	var burst := HitBurst.new()
	burst.position = to_local(world_point)
	add_child(burst)

	var number := DamageNumber.new()
	number.text = str(damage)
	number.position = to_local(world_point) + Vector2(-8, -24)
	add_child(number)


func _physics_process(_delta: float) -> void:
	if _room.has_method("is_hit_stop_active") and _room.call("is_hit_stop_active"):
		return
	var frame := Engine.get_physics_frames()
	for index in get_child_count():
		var effect := get_child(index)
		if effect.spawn_frame < frame:
			effect.advance()
