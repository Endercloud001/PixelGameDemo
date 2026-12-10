extends RefCounted
## 用通过验收的整张像素图生成动作帧，头脸直接沿用源像素。

enum Motion { IDLE, RUN, STOP, ATTACK }
enum Part { TORSO, HEAD, TAIL, SCARF, FAR_LEG, NEAR_LEG, REAR_ARM, SWORD_ARM }

const CUES := [
	[[0, 46], [1, 18], [0, 12], [2, 5], [1, 26], [0, 34]],
	[[3, 5], [4, 4], [5, 5], [6, 5], [7, 4], [8, 5]],
	[[9, 5], [10, 5], [11, 5]],
	[[12, 10], [13, 4], [14, 6], [15, 8], [11, 4]],
]
const HIP := Vector2(46, 67)
const NECK := Vector2(46, 44)
const REAR_SHOULDER := Vector2(38, 48)
const SWORD_SHOULDER := Vector2(54, 50)
const REAR_ARM_RIGHT_BY_ROW := [36, 37, 39, 39, 38, 37, 37, 37, 36, 36, 35, 34, 34, 34, 34, 34, 33, 33, 33, 33]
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
	var rest := Vector2i.ZERO
	var rest_leg: Array[Vector2i] = [rest, rest]
	_add(rest, 0, rest, Vector2i(0, 0), rest_leg, rest_leg, Vector2i(2, -1))
	_add(rest, 0, rest, Vector2i(0, 0), rest_leg, rest_leg, Vector2i(2, -1), true)
	# 每半步依次落脚、收腿、蹬地。膝和靴各有位置，摆臂与提膝相反。
	_add(Vector2i(-1, 2), 17, Vector2i(0, 1), Vector2i(-31, 32),
		[Vector2i(11, -2), Vector2i(13, 0)], [Vector2i(-5, -1), Vector2i(-16, -5)], Vector2i(-1, -3))
	_add(Vector2i(1, 0), 10, Vector2i(0, 0), Vector2i(-10, 14),
		[Vector2i(5, 0), Vector2i(5, 0)], [Vector2i(-3, -3), Vector2i(-14, -8)], Vector2i(2, -1))
	_add(Vector2i(0, -3), 15, Vector2i(1, -1), Vector2i(21, -8),
		[Vector2i(-3, -1), Vector2i(-8, -1)], [Vector2i(6, -6), Vector2i(-3, -9)], Vector2i(3, 2))
	_add(Vector2i(1, 2), 20, Vector2i(1, 0), Vector2i(38, -24),
		[Vector2i(-4, -2), Vector2i(-10, -6)], [Vector2i(6, 0), Vector2i(10, 0)], Vector2i(1, -3))
	_add(Vector2i(2, 0), 11, Vector2i(0, -1), Vector2i(14, -6),
		[Vector2i(4, -4), Vector2i(-3, -9)], [Vector2i(4, 0), Vector2i(5, 0)], Vector2i(-2, -2))
	_add(Vector2i(0, -3), 16, Vector2i(-1, 0), Vector2i(-18, 20),
		[Vector2i(11, -6), Vector2i(6, -8)], [Vector2i(-3, -3), Vector2i(-8, -1)], Vector2i(-3, 1))
	_add(Vector2i(4, 2), 10, rest, Vector2i(16, 15),
		[Vector2i(-3, 0), Vector2i(-7, 0)], [Vector2i(8, 0), Vector2i(11, 0)], Vector2i(-4, -3))
	_add(Vector2i(2, 1), 4, rest, Vector2i(7, 5),
		[Vector2i(-1, 0), Vector2i(-3, 0)], [Vector2i(4, 0), Vector2i(6, 0)], Vector2i(-3, -2))
	_add(Vector2i(1, 0), 0, rest, Vector2i(1, 0), rest_leg, rest_leg, Vector2i(-1, 1))
	# 后脚压地蓄力，前脚落定后躯干越过支撑点，手臂和剑继续走完弧线。
	_add(Vector2i(-5, 2), -16, Vector2i(-1, 0), Vector2i(-20, -45),
		[Vector2i(-4, -2), Vector2i(-4, 0)], [Vector2i(-1, -3), Vector2i(1, -3)], Vector2i(4, 3))
	_add(Vector2i(1, -2), 6, Vector2i(1, 0), Vector2i(7, -26),
		[Vector2i(-3, -1), Vector2i(-4, 0)], [Vector2i(8, -4), Vector2i(11, -3)], Vector2i(1, 1))
	_add(Vector2i(8, 2), 26, Vector2i(1, 0), Vector2i(44, 51),
		[Vector2i(2, -1), Vector2i(-4, 0)], [Vector2i(13, -1), Vector2i(15, 0)], Vector2i(-5, -5))
	_add(Vector2i(5, 4), 14, Vector2i(0, 1), Vector2i(23, 84),
		[Vector2i(1, -2), Vector2i(-2, -1)], [Vector2i(10, -1), Vector2i(15, 0)], Vector2i(-4, -1))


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
	if y < 45 or (y <= 46 and x >= 56):
		return Part.HEAD
	if y < 45 + REAR_ARM_RIGHT_BY_ROW.size() and x <= REAR_ARM_RIGHT_BY_ROW[y - 45]:
		return Part.REAR_ARM
	return Part.TORSO


func _add(root: Vector2i, pitch: int, head_lag: Vector2i, arms: Vector2i,
		far: Array[Vector2i], near: Array[Vector2i], cloth: Vector2i, blink := false) -> void:
	var pose := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	var lean := deg_to_rad(pitch)
	var head_offset := _joint_offset(NECK, root, lean) + head_lag
	_draw_trailing(pose, Part.TAIL, root, cloth.x, 35, 18)
	_draw_trailing(pose, Part.SCARF, _joint_offset(REAR_SHOULDER, root, lean), cloth.y, 33, 12)
	_draw_leg(pose, Part.FAR_LEG, _joint_offset(Vector2(39, 70), root, lean), far[0], far[1])
	_draw_leg(pose, Part.NEAR_LEG, _joint_offset(Vector2(53, 70), root, lean), near[0], near[1])
	_draw_rotated(pose, Part.REAR_ARM, REAR_SHOULDER, _joint_offset(REAR_SHOULDER, root, lean), deg_to_rad(arms.x))
	var sword_offset := _joint_offset(SWORD_SHOULDER, root, lean)
	var sword_angle := deg_to_rad(arms.y)
	if not is_zero_approx(lean):
		var elbow := SWORD_SHOULDER + Vector2(3, 8).rotated(sword_angle) + Vector2(sword_offset)
		_draw_sleeve(pose, SWORD_SHOULDER + Vector2(sword_offset), elbow)
	_draw_rotated(pose, Part.TORSO, HIP, root, lean)
	_draw_rotated(pose, Part.SWORD_ARM, SWORD_SHOULDER, sword_offset, sword_angle)
	pose.blend_rect(_parts[Part.HEAD], Rect2i(0, 0, 96, 96), head_offset)
	if blink:
		_blink_eye(pose, Vector2i(41, 32), [Vector2i(3, 8), Vector2i(2, 8), Vector2i(1, 9),
			Vector2i(1, 8), Vector2i(2, 8), Vector2i(3, 7)])
		_blink_eye(pose, Vector2i(54, 32), [Vector2i(1, 5), Vector2i(0, 5), Vector2i(0, 5),
			Vector2i(0, 5), Vector2i(0, 5), Vector2i(0, 5)])
	frames.append(ImageTexture.create_from_image(pose))
	frame_offsets.append(head_offset)


func _joint_offset(joint: Vector2, root: Vector2i, lean: float) -> Vector2i:
	var lever := joint - HIP
	return root + Vector2i((lever.rotated(lean) - lever).round())


func _draw_sleeve(pose: Image, shoulder: Vector2, elbow: Vector2) -> void:
	var seam := _source.get_pixel(53, 57)
	var leather := _source.get_pixel(49, 56)
	var steps := ceili(shoulder.distance_to(elbow))
	for i in steps + 1:
		var point := Vector2i(shoulder.lerp(elbow, float(i) / steps).round())
		pose.fill_rect(Rect2i(point - Vector2i.ONE, Vector2i(3, 3)), seam)
	for i in steps + 1:
		var point := Vector2i(shoulder.lerp(elbow, float(i) / steps).round())
		pose.set_pixelv(point, leather)


func _draw_trailing(pose: Image, part: Part, body: Vector2i, lift: int, anchor: int, span: int) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	for x in range(area.position.x, area.end.x):
		var pull := clampf(float(anchor - x) / span, 0.0, 1.0)
		var offset := body + Vector2i(0, roundi(lift * pull))
		var column := Rect2i(x, area.position.y, 1, area.size.y)
		pose.blend_rect(source, column, column.position + offset)


func _draw_leg(pose: Image, part: Part, hip: Vector2i, knee: Vector2i, foot: Vector2i) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	var top := area.position.y
	var bend := top + 5
	var boot := area.end.y - 5
	var target_top := top + hip.y
	var target_bend := maxi(target_top + 3, bend + knee.y)
	var target_boot := maxi(target_bend + 1, boot + foot.y)
	for y in range(target_top, target_boot + 5):
		var source_y: int
		var shift: int
		if y < target_bend:
			var weight := inverse_lerp(target_top, target_bend, y)
			source_y = roundi(lerpf(top, bend, weight))
			shift = roundi(lerpf(hip.x, knee.x, weight))
		elif y < target_boot:
			var weight := inverse_lerp(target_bend, target_boot, y)
			source_y = roundi(lerpf(bend, boot, weight))
			shift = roundi(lerpf(knee.x, foot.x, weight))
		else:
			source_y = boot + y - target_boot
			shift = foot.x
		var row := Rect2i(area.position.x, source_y, area.size.x, 1)
		pose.blend_rect(source, row, Vector2i(area.position.x + shift, y))


func _draw_rotated(pose: Image, part: Part, pivot: Vector2, offset: Vector2i, angle: float) -> void:
	var source := _parts[part]
	if is_zero_approx(angle):
		pose.blend_rect(source, source.get_used_rect(), source.get_used_rect().position + offset)
		return
	for y in range(20, 92):
		for x in 96:
			var destination := Vector2i(x, y)
			var relative := Vector2(destination - offset) - pivot
			var sample := Vector2i((relative.rotated(-angle) + pivot).round())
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
