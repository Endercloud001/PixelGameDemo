class_name EnemySpawnPoint
extends Marker2D

signal spawn_requested

@export_range(0, 600, 1, "or_greater") var respawn_delay_ticks: int = 60

var _remaining_ticks: int = 0


func _ready() -> void:
	cancel_respawn()


func cancel_respawn() -> void:
	_remaining_ticks = 0
	set_physics_process(false)


func schedule_respawn() -> void:
	_remaining_ticks = maxi(respawn_delay_ticks, 0)
	if _remaining_ticks == 0:
		cancel_respawn()
		spawn_requested.emit()
	else:
		set_physics_process(true)


func retry_respawn() -> void:
	_remaining_ticks = maxi(1, respawn_delay_ticks)
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var room := get_parent()
	if room.has_method(&"is_hit_stop_active") and room.call(&"is_hit_stop_active"):
		return
	_remaining_ticks -= 1
	if _remaining_ticks <= 0:
		cancel_respawn()
		spawn_requested.emit()
