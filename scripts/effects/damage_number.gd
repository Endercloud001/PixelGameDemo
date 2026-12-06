extends Label

const LIFETIME := 16

var spawn_frame := 0
var age := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = Vector2(16, 12)
	horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_theme_font_size_override("font_size", 9)
	add_theme_constant_override("outline_size", 2)
	add_theme_color_override("font_outline_color", Color("#342a26"))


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
