class_name EnemySpawnPoint
extends Marker2D

signal spawn_requested

const PARAMETER_DEFAULTS := {
	"spawn.respawn_delay_ticks": 60,
}

var parameters := FeelParameters.new(PARAMETER_DEFAULTS)

@export_range(0, 600, 1, "or_greater") var respawn_delay_ticks: int = 60:
	get: return parameters.read("spawn.respawn_delay_ticks")
	set(value): parameters.edit("spawn.respawn_delay_ticks", value)

var _elapsed_ticks: int = 0


func _ready() -> void:
	cancel_respawn()


func cancel_respawn() -> void:
	_elapsed_ticks = 0
	set_physics_process(false)


func schedule_respawn() -> void:
	_elapsed_ticks = 0
	if respawn_delay_ticks <= 0:
		cancel_respawn()
		spawn_requested.emit()
	else:
		set_physics_process(true)


func retry_respawn() -> void:
	_elapsed_ticks = 0
	set_physics_process(true)


func _physics_process(_delta: float) -> void:
	var room := get_parent()
	if room.has_method(&"is_hit_stop_active") and room.call(&"is_hit_stop_active"):
		return
	_elapsed_ticks += 1
	if _elapsed_ticks >= respawn_delay_ticks:
		cancel_respawn()
		spawn_requested.emit()


func bind_parameters(source: FeelParameters) -> void:
	parameters = parameters.bind_to(source)
