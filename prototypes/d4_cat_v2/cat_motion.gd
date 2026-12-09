extends RefCounted
## 用通过验收的整张像素图生成动作帧，头脸直接沿用源像素。

enum Motion { IDLE, RUN, STOP, ATTACK }
enum Part { BODY, TAIL, SCARF, FAR_LEG, NEAR_LEG, SWORD_ARM }

const CUES := [
	[[0, 46], [1, 18], [0, 12], [2, 5], [1, 26], [0, 34]],
	[[3, 6], [4, 5], [5, 5], [6, 6], [7, 5], [8, 5]],
	[[9, 5], [10, 5], [11, 5]],
	[[12, 8], [13, 4], [14, 5], [15, 7], [11, 4]],
]
const ARM_PIVOT := Vector2(55, 52)
const ARM_LEFT_BY_ROW := [
	79, 76, 75, 74, 73, 72, 71, 71, 70, 69, 68, 67, 66, 61, 60, 58,
	57, 55, 53, 54, 55, 56, 58, 57, 56, 55, 56,
]
const TAIL_RIGHT_BY_ROW := [22, 23, 24, 33, 35, 35, 33, 32, 30, 29, 27]

var frames: Array[Texture2D] = []
var frame_offsets: Array[Vector2i] = [Vector2i.ZERO]
var _source: Image
var _parts: Array[Image] = []


func _init(art: Texture2D) -> void:
	_source = art.get_image()
	for i in Part.size():
		_parts.append(Image.create(96, 96, false, Image.FORMAT_RGBA8))
	for y in 96:
		for x in 96:
			var pixel := _source.get_pixel(x, y)
			if pixel.a > 0.0:
				_parts[_part(x, y)].set_pixel(x, y, pixel)
	frames.append(art)
	_add(Vector2i.ZERO, 2, -1)
	_add(Vector2i.ZERO, 2, -1, Vector2i.ZERO, Vector2i.ZERO, 0, true)
	# 步幅、抬脚高度。脚掌交换前后顺序，抬脚始终低于膝部。
	_add(Vector2i(1, 0), -2, 2, Vector2i(10, 2), Vector2i(-12, 0), -8)
	_add(Vector2i(2, 1), -1, 1, Vector2i(4, 0), Vector2i(-7, 6), 3)
	_add(Vector2i(1, -2), 2, -2, Vector2i(-5, 0), Vector2i(2, 8), 11)
	_add(Vector2i(2, 0), 3, -2, Vector2i(-10, 0), Vector2i(11, 4), 7)
	_add(Vector2i(1, 1), 1, 0, Vector2i(-5, 4), Vector2i(5, 0), -3)
	_add(Vector2i(0, -2), -2, 2, Vector2i(4, 8), Vector2i(-4, 0), -11)
	_add(Vector2i(4, 2), -4, -3, Vector2i(-8, 0), Vector2i(11, 0), 15)
	_add(Vector2i(2, 1), -3, -2, Vector2i(-3, 0), Vector2i(6, 0), 5)
	_add(Vector2i(1, 0), -1, 1)
	_add(Vector2i(-2, 1), 3, 2, Vector2i(-4, 0), Vector2i(3, 0), -36)
	_add(Vector2i(3, -1), -4, -2, Vector2i(-4, 0), Vector2i(9, 0), 19)
	_add(Vector2i(4, 2), -3, -2, Vector2i(-5, 0), Vector2i(10, 0), 57)
	_add(Vector2i(2, 1), 1, 0, Vector2i(-2, 0), Vector2i(6, 0), 31)


static func frame_at(motion: Motion, tick: int) -> int:
	var cues: Array = CUES[motion]
	var total := duration(motion)
	if tick >= total and motion >= Motion.STOP:
		return 0
	var remaining := posmod(tick, total)
	for cue: Array in cues:
		if remaining < cue[1]:
			return cue[0]
		remaining -= cue[1]
	return 0


static func duration(motion: Motion) -> int:
	var total := 0
	for cue: Array in CUES[motion]:
		total += int(cue[1])
	return total


func _part(x: int, y: int) -> Part:
	if y >= 64 and y < 64 + TAIL_RIGHT_BY_ROW.size() and x <= TAIL_RIGHT_BY_ROW[y - 64]:
		return Part.TAIL
	if y >= 70:
		return Part.FAR_LEG if x < 47 else Part.NEAR_LEG
	if y >= 45 and y <= 51 and x < 33:
		return Part.SCARF
	# 分割线逐行沿剑的左缘进入右臂接缝。
	if y >= 39 and y < 39 + ARM_LEFT_BY_ROW.size() and x >= ARM_LEFT_BY_ROW[y - 39]:
		return Part.SWORD_ARM
	return Part.BODY


func _add(body: Vector2i, tail: int, scarf: int, far := Vector2i.ZERO,
		near := Vector2i.ZERO, angle: int = 0, blink := false) -> void:
	var pose := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	_draw_trailing(pose, Part.TAIL, body, tail, 35, 18)
	_draw_trailing(pose, Part.SCARF, body, scarf, 33, 12)
	_draw_leg(pose, Part.FAR_LEG, body, far)
	_draw_leg(pose, Part.NEAR_LEG, body, near)
	pose.blend_rect(_parts[Part.BODY], Rect2i(0, 0, 96, 96), body)
	_draw_arm(pose, body, angle)
	if blink:
		_blink_eye(pose, Vector2i(41, 32), [Vector2i(3, 8), Vector2i(2, 8), Vector2i(1, 9),
			Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 7)])
		_blink_eye(pose, Vector2i(54, 32), [Vector2i(1, 5), Vector2i(0, 5), Vector2i(0, 5),
			Vector2i(0, 5), Vector2i(0, 5), Vector2i(0, 5)])
	frames.append(ImageTexture.create_from_image(pose))
	frame_offsets.append(body)


func _draw_trailing(pose: Image, part: Part, body: Vector2i, lift: int, anchor: int, span: int) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	for x in range(area.position.x, area.end.x):
		var pull := clampf(float(anchor - x) / span, 0.0, 1.0)
		var offset := body + Vector2i(0, roundi(lift * pull))
		var column := Rect2i(x, area.position.y, 1, area.size.y)
		pose.blend_rect(source, column, column.position + offset)


func _draw_leg(pose: Image, part: Part, body: Vector2i, stride: Vector2i) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	var height := area.size.y - 1
	for y in range(area.position.y, area.end.y - stride.y):
		var weight := float(y - area.position.y) / (height - stride.y)
		var source_y := area.position.y + roundi(height * weight)
		var swing := Vector2i(roundi(stride.x * minf(weight / 0.72, 1.0)), 0)
		var row := Rect2i(area.position.x, source_y, area.size.x, 1)
		pose.blend_rect(source, row, Vector2i(area.position.x, y) + body + swing)


func _draw_arm(pose: Image, body: Vector2i, angle: int) -> void:
	var source := _parts[Part.SWORD_ARM]
	var radians := deg_to_rad(angle)
	for y in range(25, 95):
		for x in range(39, 96):
			var destination := Vector2i(x, y)
			var relative := Vector2(destination - body) - ARM_PIVOT
			var sample := Vector2i((relative.rotated(-radians) + ARM_PIVOT).round())
			if Rect2i(0, 0, 96, 96).has_point(sample):
				var pixel := source.get_pixelv(sample)
				if pixel.a > 0.0:
					pose.set_pixelv(destination, pixel)


func _blink_eye(pose: Image, origin: Vector2i, rows: Array[Vector2i]) -> void:
	var shade := _source.get_pixel(50, 40)
	var lash := _source.get_pixel(46, 33)
	for y in rows.size():
		var bounds: Vector2i = rows[y]
		for x in range(bounds.x, bounds.y):
			var eyelid := y == 4 and x > bounds.x and x < bounds.y - 1
			pose.set_pixelv(origin + Vector2i(x, y), lash if eyelid else shade)
