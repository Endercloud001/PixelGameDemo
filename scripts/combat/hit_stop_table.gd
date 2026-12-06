class_name HitStopTable
extends RefCounted

enum Level { LIGHT, MEDIUM, HEAVY }

const DEFAULT_LIGHT_TICKS := 3
const DEFAULT_MEDIUM_TICKS := 6
const DEFAULT_HEAVY_TICKS := 10

var light_ticks: int = DEFAULT_LIGHT_TICKS
var medium_ticks: int = DEFAULT_MEDIUM_TICKS
var heavy_ticks: int = DEFAULT_HEAVY_TICKS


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
