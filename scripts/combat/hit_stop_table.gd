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
## 绑定房间共享表后，导出属性只读；调参统一走面板的 edit/restore 提交。
var _parameters_bound := false

var light_ticks: int = DEFAULT_LIGHT_TICKS:
	get: return parameters.read("stop.light_ticks")
	set(value): _edit_parameter("stop.light_ticks", maxi(value, 0))
var medium_ticks: int = DEFAULT_MEDIUM_TICKS:
	get: return parameters.read("stop.medium_ticks")
	set(value): _edit_parameter("stop.medium_ticks", maxi(value, 0))
var heavy_ticks: int = DEFAULT_HEAVY_TICKS:
	get: return parameters.read("stop.heavy_ticks")
	set(value): _edit_parameter("stop.heavy_ticks", maxi(value, 0))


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
	_parameters_bound = true


## 独立实例的导出属性仍可调；绑定房间共享表后忽略直接写入，
## 运行中的调参只能经面板的 edit/restore 原子提交。
func _edit_parameter(key: String, value: Variant) -> void:
	if not _parameters_bound:
		parameters.edit(key, value)
