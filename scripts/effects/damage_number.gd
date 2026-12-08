extends Label

const LIFETIME := 16

var spawn_frame := 0
var age := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 战斗相机放大两倍，抵消节点缩放后仍按 16px 栅格绘制。
	scale = Vector2(0.5, 0.5)
	size = Vector2(32, 24)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiFont.apply_emphasis(self)


func reset() -> void:
	age = 0
	spawn_frame = Engine.get_physics_frames()
	show()
	queue_redraw()


func advance() -> bool:
	age += 1
	if age >= LIFETIME:
		return true
	if age % 3 == 0:
		position.y -= 1
	return false
