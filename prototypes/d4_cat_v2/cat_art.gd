extends RefCounted
## 部件共用 96×96 原生像素画布。坐标以世界像素编排，半格可画到源画布的单像素。

const SIZE := Vector2i(96, 96)
const PIXELS_PER_WORLD_UNIT := 2
const LAYERS := ["TailAndScarf", "RearHand", "Legs", "Torso", "Head", "SwordHand"]
const OUTLINE := Color("#2A1B24")
const WARM := {
	"H": "#8A4B2A", "h": "#C8783E", "g": "#E8A85A",
	"E": "#D49182", "e": "#F2C6B6",
	"S": "#E5B38F", "s": "#FCE0C2", "b": "#E68872",
	"p": "#4A2A1A", "w": "#FFFDF8",
	"T": "#29526B", "t": "#3E7E9C", "j": "#67AFCB",
	"L": "#6B3E2A", "l": "#9C623E",
	"M": "#8E9BA8", "m": "#D4DEE8", "f": "#F5FAFF", "a": "#D9A441",
}
const SILVER := {
	"H": "#505775", "h": "#879DB1", "g": "#C9DCE2",
	"E": "#A2789A", "e": "#E9C1D9",
	"T": "#3C4D73", "t": "#627DA6", "j": "#A7B8E3",
	"L": "#514052", "l": "#80637A",
}


static func build(silver: bool) -> Dictionary:
	var palette := WARM.duplicate()
	if silver:
		palette.merge(SILVER, true)
	var art := Raster.new(palette)
	var layers := [
		[art.trailing(false), art.trailing(true)],
		[art.rear_hand()],
		[art.legs(Vector2i(0, 0), Vector2i(0, 0)),
			art.legs(Vector2i(-3, -2), Vector2i(3, 0)),
			art.legs(Vector2i(-2, -3), Vector2i(1, 0)),
			art.legs(Vector2i(4, 0), Vector2i(-4, -2)),
			art.legs(Vector2i(1, 0), Vector2i(-3, -3))],
		[art.torso(), art.reshape_torso(1), art.reshape_torso(-1)],
		[art.head(0), art.head(1), art.head(2)],
		[art.sword_hand(0), art.sword_hand(1), art.sword_hand(2)],
	]
	var textures: Array = []
	var byte_count := 0
	var frame_count := 0
	for layer: Array in layers:
		var bank: Array[ImageTexture] = []
		for image: Image in layer:
			byte_count += image.get_data_size()
			frame_count += 1
			bank.append(ImageTexture.create_from_image(image))
		textures.append(bank)
	return {"textures": textures, "bytes": byte_count, "frames": frame_count}


class Raster:
	var palette: Dictionary
	var canvas: Image

	func _init(colors: Dictionary) -> void:
		palette = colors

	func fresh() -> void:
		canvas = Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)

	func box(key: String, x: float, y: float, width: float, height: float) -> void:
		var bounds := Rect2(Vector2(x, y), Vector2(width, height))
		canvas.fill_rect(Rect2i(bounds.position * PIXELS_PER_WORLD_UNIT,
			bounds.size * PIXELS_PER_WORLD_UNIT), Color(palette[key]))

	func shape(key: String, coordinates: Array, offset := Vector2i.ZERO) -> void:
		var points := PackedVector2Array()
		for i in range(0, coordinates.size(), 2):
			points.append((Vector2(coordinates[i], coordinates[i + 1]) + Vector2(offset))
				* PIXELS_PER_WORLD_UNIT)
		var bounds := Rect2(points[0], Vector2.ZERO)
		for point: Vector2 in points:
			bounds = bounds.expand(point)
		var crop := Rect2i(bounds).intersection(Rect2i(Vector2i.ZERO, SIZE))
		var color := Color(palette[key])
		for y in range(crop.position.y, crop.end.y):
			for x in range(crop.position.x, crop.end.x):
				if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), points):
					canvas.set_pixel(x, y, color)

	func trailing(raised: bool) -> Image:
		fresh()
		if raised:
			shape("H", [22,31, 18,37, 13,40, 8,39, 5,36, 3,31, 4,29, 7,29, 9,34, 12,36, 16,36, 20,31])
			shape("h", [19,35, 15,39, 9,38, 6,35, 4,31, 5,29, 7,30, 9,35, 13,37])
			shape("T", [22,23, 18,26, 12,24, 8,25, 5,24, 9,21, 14,22, 20,21])
			shape("t", [18,23, 13,24, 9,23, 6,24, 8,22, 11,21])
			box("j", 8, 22, 3, 1)
		else:
			shape("H", [21,33, 19,36, 15,39, 10,40, 6,39, 4,37, 3,35, 4,34, 6,34, 8,37, 11,38, 15,37, 18,34])
			shape("h", [17,37, 14,39, 9,39, 6,38, 4,36, 4,34, 6,34, 8,37, 11,38])
			box("g", 4, 34, 2, 1)
			box("g", 6, 35, 0.5, 1)
			box("h", 11, 38.5, 2, 0.5)
			shape("T", [22,23, 17,26, 13,27, 10,26, 8,24, 5,25, 6,23, 10,22, 13,24, 18,22])
			shape("t", [15,25, 13,26, 11,25, 9,24, 6,24, 8,22, 10,22, 12,24])
			box("j", 8, 22, 3, 1)
		return canvas

	func rear_hand() -> Image:
		fresh()
		shape("S", [18,24, 22,26, 19,29, 18,33, 15,34, 14,32, 15,28])
		shape("s", [17,26, 19,27, 18,29, 16,30, 15,29])
		shape("M", [15,29, 18,30, 17,32, 14,32])
		box("m", 15, 29, 1, 2)
		box("s", 14, 32, 2, 1)
		return canvas

	func legs(back: Vector2i, front: Vector2i) -> Image:
		fresh()
		shape("S", [20,32, 25,34, 23,38, 20,39, 18,37], back)
		shape("s", [20,34, 24,35, 23,37, 20,38, 19,37], back)
		shape("L", [19,37, 22,38, 21,40, 20,41, 20,44, 16,44, 16,42, 17,40], back)
		shape("l", [18,38, 21,39, 19,40, 17,40], back)
		box("l", 16 + back.x, 43 + back.y, 4, 1)
		shape("S", [25,32, 29,32, 32,36, 32,39, 28,39, 26,37], front)
		shape("s", [27,34, 30,35, 31,38, 29,38, 27,36], front)
		shape("L", [28,37, 32,37, 32,40, 31,41, 33,42, 33,44, 28,44], front)
		shape("l", [29,38, 32,38, 32,39, 29,39], front)
		shape("l", [30,42, 32,42, 33,43, 33,44, 30,44], front)
		box("a", 30.5 + front.x, 38 + front.y, 1, 0.5)
		box("H", 29 + front.x, 40 + front.y, 2, 0.5)
		return canvas

	func torso() -> Image:
		fresh()
		shape("M", [20,22, 29,22, 32,25, 30,30, 30,32, 33,35, 28,36, 24,36, 18,35, 19,32, 20,28, 18,26])
		shape("w", [20,24, 29,23, 31,26, 28,30, 28,32, 29,35, 27,36, 23,36, 23,32, 22,29, 19,27])
		shape("T", [19,31, 23,31, 24,33, 22,35, 18,35, 17,34])
		shape("t", [20,32, 23,32, 23,34, 21,35, 18,34])
		box("j", 20, 34, 2, 1)
		shape("T", [28,30, 30,31, 33,34, 32,35, 29,35])
		box("t", 30, 33, 2, 1)
		shape("L", [20,24, 23,24, 25,27, 27,26, 28,23, 30,25, 29,30, 25,31, 20,30])
		shape("l", [21,24, 23,25, 24,28, 22,29, 20,28])
		box("l", 28, 25, 1, 4)
		box("w", 25, 25, 2, 2)
		box("M", 25, 28, 2, 1)
		box("L", 19, 30, 11, 2)
		box("l", 19, 30, 10, 1)
		box("a", 25, 30, 2, 2)
		box("L", 26, 30, 1, 1)
		shape("L", [18,30, 22,30, 22,33, 21,34, 18,34, 17,33])
		box("l", 18, 31, 3, 1)
		box("a", 19, 31, 1, 1)
		shape("M", [18,22, 22,22, 23,24, 21,26, 18,26, 17,24])
		shape("m", [18,23, 21,22, 22,23, 21,24, 18,25])
		box("f", 19, 23, 1, 1)
		box("f", 19.5, 22.5, 0.5, 0.5)
		box("T", 17.5, 24.5, 2, 0.5)
		shape("M", [28,22, 30,22, 31,23, 32,26, 29,26, 29,24])
		box("m", 30, 23, 1, 2)
		shape("T", [22,22, 28,21, 31,22, 29,24, 27,25, 24,24])
		shape("t", [22,22, 30,22, 28,24, 25,24])
		box("j", 24, 22, 4, 1)
		return canvas

	func reshape_torso(delta: int) -> Image:
		var original := torso()
		fresh()
		# 挤压点固定在腰线，只改变上半身行数。
		var shift := delta * PIXELS_PER_WORLD_UNIT
		for y in range(40 + shift, 74):
			var from_y := y - shift if y < 58 else y
			canvas.blit_rect(original, Rect2i(0, from_y, SIZE.x, 1), Vector2i(0, y))
		return canvas

	func head(expression: int) -> Image:
		fresh()
		shape("H", [13,4, 15,5, 20,9, 26,8, 29,9, 34,5, 35,5, 35,12, 34,15, 36,16, 34,17, 35,20, 33,23, 30,25, 28,23, 22,24, 19,25, 17,23, 14,24, 12,22, 11,19, 9,18, 12,16, 12,13])
		shape("h", [13,4, 19,8, 21,10, 17,14, 13,12])
		shape("E", [14,6, 18,9, 17,13, 14,12])
		shape("e", [14,9, 15.5,9, 15.5,9.5, 17,10, 16.5,11, 16.5,12.5, 15.5,13, 14,12])
		shape("s", [14.5,10, 16,10, 16,11, 15.5,11, 15.5,12.5, 14.5,12])
		box("g", 13.5, 5, 0.5, 2)
		shape("h", [27,10, 34,5, 35,5, 34,12, 32,14])
		shape("E", [31,10, 34,7, 34,12, 32,13])
		shape("e", [31.5,10.5, 34,9, 34,10.5, 33.5,10.5, 33.5,11.5, 32,12])
		box("s", 32.5, 10, 1, 0.5)
		shape("h", [15,14, 18,11, 21,9, 25,9, 26,10, 29,9, 33,12, 34,15, 36,16, 32,17, 31,20, 33,21, 31,24, 30,24, 28,20, 22,23, 20,24, 17,22, 16,20, 15,22, 13,21, 13,18, 10,18])
		shape("H", [11,18, 13.5,17, 15,16, 14,18.5, 12.5,19.5, 12.5,21.5, 11.5,21])
		shape("g", [12,19, 13,18, 14,18, 13,20, 13,21.5, 12.5,20.5])
		shape("h", [14,20, 15,19.5, 16,22, 17.5,22.5, 18,24, 16,23.5, 15,22.5])
		shape("g", [16.5,20, 17,19.5, 17.5,21.5, 18.5,22.5, 18,23.5, 17,22.5])
		shape("S", [18,17, 21,13, 28,13, 32,15, 33,17, 32,21, 29,23, 23,23, 20,22, 18,20])
		shape("s", [19,17, 23,14, 29,14, 32,17, 32,20, 29,22, 23,23, 20,21, 19,20])
		box("b", 20, 20, 2, 1)
		box("b", 30, 20, 2, 1)
		box("S", 20, 20.5, 2, 0.5)
		box("S", 29.5, 20.5, 2, 0.5)
		eye(21, 16, expression, false)
		eye(28, 16, expression, true)
		shape("H", [15,14, 19,11, 23,11, 25,10, 30,11, 34,14, 33,19, 32,19, 32,15, 30,17, 29,15, 26,17, 25,14, 23,15, 21,16, 19,19, 17,21, 17,18, 14,19])
		shape("h", [14,15, 19,11, 23,10, 27,10, 32,12, 34,14, 33,17, 32,14, 30,15, 29,13, 27,16, 26,16, 25,13, 24,13, 20,16, 18,18, 18,16, 15,18, 13,18])
		shape("g", [16,14, 19,12, 20,12, 20,11, 24,11, 23,12, 21,12, 21,13, 19,13, 18,15])
		shape("g", [25,11, 28,11, 30,12, 32,12, 32,14, 30,14, 28,12, 26,13])
		shape("g", [21,13, 22.5,12, 24,12, 23.5,13.5, 23,13, 22,14, 21.5,13.5])
		shape("g", [24.5,11.5, 25.5,12, 26.5,12.5, 27,14, 26,13.5, 25.5,14, 25,13])
		shape("g", [30.5,14, 31.5,13, 32.5,14, 33,15, 32.5,16, 32,14.5, 31.5,15])
		shape("h", [25.5,13.5, 26.5,13.5, 27.5,14.5, 27,16, 26.5,17, 26,17.5, 25.5,16])
		box("H", 24.5, 14.5, 0.5, 1)
		box("H", 29.5, 12.5, 0.5, 1.5)
		box("h", 22.5, 10, 1, 0.5)
		box("g", 20.5, 10, 1.5, 0.5)
		shape("H", [16,18, 17,17, 16.5,18.5, 16.5,21.5, 15.5,22, 15.5,20])
		box("g", 14, 18, 1, 2)
		box("g", 18, 21, 1, 1)
		# 收拢耳侧与后脑的留白，保留两组完整的 8×8 源像素表情格。
		var wide_head := canvas
		fresh()
		canvas.blit_rect(wide_head, Rect2i(0, 0, 24, SIZE.y), Vector2i.ZERO)
		canvas.blit_rect(wide_head, Rect2i(26, 0, 6, SIZE.y), Vector2i(24, 0))
		canvas.blit_rect(wide_head, Rect2i(34, 0, 36, SIZE.y), Vector2i(30, 0))
		canvas.blit_rect(wide_head, Rect2i(72, 0, 24, SIZE.y), Vector2i(66, 0))
		return canvas

	func eye(x: int, y: int, expression: int, far_eye: bool) -> void:
		# 4×4 世界像素表情格内，单根睫毛和反光落到 1 个源像素。
		if expression == 1:
			box("p", x, y + 2, 4, 1)
			box("p", x, y + 1, 1, 1)
			return
		if expression == 2:
			box("p", x, y + 1, 4, 3)
			box("p", x + (0 if far_eye else 3), y, 1, 1)
			box("w", x + 1, y + 2, 1, 1)
			box("h", x + 2, y + 3, 1, 1)
			return
		var rows := [
			".pppppp.", "pppppppp", "mmwwppp.", ".mwwppp.",
			".mwpppp.", ".swpph..", "..wphg..", "..whg...",
		]
		if far_eye:
			rows = [
				"..ppppp.", ".ppppppp", ".ppppmw.", "..pppmw.",
				"..pppmw.", "..ph.mw.", "..hg.sw.", "...h..w.",
			]
		for row in rows.size():
			for column in rows[row].length():
				var key: String = rows[row][column]
				if key != ".":
					box(key, x + column * 0.5, y + row * 0.5, 0.5, 0.5)

	func sword_hand(angle: int) -> Image:
		fresh()
		match angle:
			0:
				shape("M", [34,30, 42,21, 45,20, 45,22, 37,32])
				shape("m", [35,30, 43,21, 45,20, 44,22, 36,31])
				shape("f", [36,29, 43,21, 45,20, 44,22, 36,30])
				shape("m", [36.5,30, 43.5,22.5, 44,22.5, 43,24, 37,30.5])
				shape("a", [33,29, 34,28, 39,33, 38,34])
				shape("L", [35,31, 36,32, 33,36, 31,35])
				arm(Vector2i.ZERO)
			1:
				shape("M", [31,29, 31,15, 33,12, 35,15, 35,29])
				shape("m", [32,28, 32,15, 33,12, 34,15, 34,28])
				box("f", 32, 16, 1, 11)
				box("L", 32, 27, 2, 7)
				box("a", 30, 28, 6, 2)
				arm(Vector2i(-1, -2))
			2:
				shape("j", [36,15, 41,16, 45,20, 47,24, 47,29, 45,34, 41,37, 44,33, 46,28, 46,24, 44,21, 40,17])
				shape("f", [42,18, 45,20, 47,24, 47,27, 46,28, 46,24, 44,21])
				shape("M", [35,28, 45,28, 47,29, 45,31, 35,32])
				shape("m", [35,28, 45,28, 47,29, 44,30, 35,31])
				box("f", 38, 28, 7, 1)
				box("L", 32, 29, 5, 2)
				box("a", 36, 27, 1, 6)
				arm(Vector2i(1, -3))
		return canvas

	func arm(offset: Vector2i) -> void:
		shape("S", [29,25, 31,25, 33,29, 35,31, 35,34, 32,35, 31,32, 29,30, 28,27], offset)
		shape("L", [30,27, 33,28, 34,31, 32,33, 30,31], offset)
		shape("l", [31,28, 33,29, 33,31, 32,31], offset)
		shape("M", [30,29, 32,30, 33,32, 31,32, 30,31], offset)
		shape("s", [32,32, 34,31, 35,32, 34,34, 32,34], offset)
