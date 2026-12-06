extends Node2D

const LIFETIME := 3
const GOLD := Color("#ffda56")
const DIRECTIONS := [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]

var spawn_frame := 0
var age := 0


func reset() -> void:
	age = 0
	spawn_frame = Engine.get_physics_frames()
	show()
	queue_redraw()


func advance() -> bool:
	age += 1
	if age >= LIFETIME:
		return true
	queue_redraw()
	return false


func _draw() -> void:
	var distance := 7 + 3 * age
	for i in DIRECTIONS.size():
		var corner: Vector2 = DIRECTIONS[i] * distance
		draw_rect(Rect2(corner, Vector2(2, 2)), Color.WHITE if i % 2 == 0 else GOLD)
