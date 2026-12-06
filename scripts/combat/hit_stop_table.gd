class_name HitStopTable
extends RefCounted

enum Level { LIGHT, MEDIUM, HEAVY }

const DEFAULT_LIGHT_TICKS := 3
const DEFAULT_MEDIUM_TICKS := 6
const DEFAULT_HEAVY_TICKS := 10

const PARAMETER_DEFAULTS := {
	"stop.light_ticks": DEFAULT_LIGHT_TICKS,
	"stop.medium_ticks": DEFAULT_MEDIUM_TICKS,
	"stop.heavy_ticks": DEFAULT_HEAVY_TICKS,
}

var parameters := FeelParameters.new(PARAMETER_DEFAULTS)

var light_ticks: int = DEFAULT_LIGHT_TICKS:
	get: return parameters.read("stop.light_ticks")
	set(value): parameters.edit("stop.light_ticks", maxi(value, 0))
var medium_ticks: int = DEFAULT_MEDIUM_TICKS:
	get: return parameters.read("stop.medium_ticks")
	set(value): parameters.edit("stop.medium_ticks", maxi(value, 0))
var heavy_ticks: int = DEFAULT_HEAVY_TICKS:
	get: return parameters.read("stop.heavy_ticks")
	set(value): parameters.edit("stop.heavy_ticks", maxi(value, 0))


func ticks_for(level: int) -> int:
	match level:
		Level.LIGHT:
			return maxi(light_ticks, 0)
		Level.MEDIUM:
			return maxi(medium_ticks, 0)
		Level.HEAVY:
			return maxi(heavy_ticks, 0)
		_:
			return 0


func bind_parameters(source: FeelParameters) -> void:
	parameters = parameters.bind_to(source)
