extends Node2D
## 320×180 世界坐标。仅供对比剪影的静态战斗房。

var light := true


func set_light(value: bool) -> void:
	light = value
	queue_redraw()


func _draw() -> void:
	var wall := Color("#C5A58B") if light else Color("#242D42")
	var recess := Color("#B4917B") if light else Color("#1C2335")
	var mortar := Color("#CAA991") if light else Color("#303B50")
	var floor_color := Color("#957460") if light else Color("#3B4151")
	var trim := Color("#745A50") if light else Color("#292F40")
	paint(Rect2(0, 0, 320, 180), wall)
	for row in range(7):
		var y := 15 + row * 16
		paint(Rect2(0, y, 320, 1), mortar)
		for x in range(8 + (row % 2) * 16, 320, 32):
			paint(Rect2(x, y, 1, 5), mortar)
	for x in [17, 79, 172]:
		paint(Rect2(x, 57, 22, 59), recess)
		paint(Rect2(x + 2, 52, 18, 5), recess)
		paint(Rect2(x + 5, 49, 12, 3), recess)
		paint(Rect2(x - 2, 112, 26, 3), mortar)
	for x in [25, 184]:
		paint(Rect2(x - 2, 79, 8, 11), trim)
		paint(Rect2(x - 1, 80, 6, 7), Color("#805B42") if light else Color("#715240"))
		paint(Rect2(x, 81, 4, 5), Color("#FFE1A3"))
		paint(Rect2(x + 1, 81, 2, 4), Color("#FFF2C7"))
	paint(Rect2(0, 119, 320, 61), floor_color)
	paint(Rect2(0, 119, 320, 2), mortar)
	paint(Rect2(0, 121, 320, 2), trim)
	for x in range(12, 320, 25):
		paint(Rect2(x, 124, 1, 4), trim)
		paint(Rect2(x + 3, 130, 8, 1), trim)
	for x in [53, 141]:
		paint(Rect2(x, 118, 32, 2), trim)
		paint(Rect2(x + 3, 117, 26, 1), trim)
	for x in [1, 103, 204]:
		paint(Rect2(x, 115, 10, 4), recess)
		paint(Rect2(x + 2, 113, 6, 2), mortar)


func paint(rect: Rect2, hue: Color) -> void:
	draw_rect(rect, hue)
