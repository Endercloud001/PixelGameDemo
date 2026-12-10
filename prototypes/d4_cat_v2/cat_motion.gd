extends RefCounted
## 用通过验收的整张像素图生成动作帧，头脸直接沿用源像素。
## 改进版 v3：8 组动作 / 27 个独立姿态（待机、侧身屈膝奔跑、后仰急停、刀光挥剑、
## 起跳/二段跳/下落、落地缓冲、受击缩肩、击退滞空与恢复控制）。

enum Motion { IDLE, RUN, STOP, ATTACK, JUMP, LAND, HURT, KNOCKBACK }
enum Part { TORSO, HEAD, TAIL, SCARF, FAR_LEG, NEAR_LEG, REAR_ARM, SWORD_ARM }

const CUES := [
	# 0: IDLE（呼吸起伏 + 温和波浪 + 约 2.45s 自然眨眼）
	[[0, 34], [1, 28], [0, 18], [2, 5], [0, 14], [1, 26], [0, 22]],
	# 1: RUN（6 帧侧身屈膝循环，共 28 ticks ~0.47s）
	[[3, 4], [4, 5], [5, 5], [6, 4], [7, 5], [8, 5]],
	# 2: STOP（重刹后仰 -> 重心回撤 -> 收势）
	[[9, 7], [10, 5], [11, 4]],
	# 3: ATTACK（下蹲蓄力 -> 爆发刀光 -> 残影跟随 -> 回拉 -> 回防）
	[[12, 8], [13, 3], [14, 6], [15, 7], [11, 4]],
	# 4: JUMP（起跳预备 -> 蹬地伸展 -> 二段跳气环 -> 下落找地 -> 触地压低 -> 弹起回正）
	[[16, 3], [17, 7], [18, 6], [19, 8], [20, 5], [21, 4]],
	# 5: LAND（触地前找地 -> 屈膝压低缓冲 -> 弹性回正，可随时衔接待机或奔跑）
	[[19, 4], [20, 6], [21, 5]],
	# 6: HURT（命中缩肩/围巾滞后 -> 惯性后甩 -> 明确恢复控制姿态）
	[[22, 5], [23, 6], [24, 5]],
	# 7: KNOCKBACK（命中缩肩 -> 击退浮空 -> 落地后滑刹停 -> 明确恢复控制姿态）
	[[22, 4], [25, 9], [26, 6], [24, 5]],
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
const SUB_OFFSETS: Array[Vector2] = [
	Vector2(-0.25, -0.25),
	Vector2(0.25, -0.25),
	Vector2(-0.25, 0.25),
	Vector2(0.25, 0.25),
]
const FAR_LEG_TINT := Color(0.76, 0.73, 0.80, 1.0)

var frames: Array[Texture2D] = []
var frame_offsets: Array[Vector2i] = [Vector2i.ZERO]
var _source: Image
var _parts: Array[Image] = []
var _run_boot: Image


func _init(art: Texture2D) -> void:
	_source = art.get_image()
	for i in Part.size():
		_parts.append(Image.create(96, 96, false, Image.FORMAT_RGBA8))
	for y in 96:
		for x in 96:
			var pixel := _source.get_pixel(x, y)
			if pixel.a > 0.0:
				_parts[_part(x, y)].set_pixel(x, y, pixel)
	_run_boot = Image.create(96, 96, false, Image.FORMAT_RGBA8)
	_run_boot.blend_rect(_parts[Part.NEAR_LEG], Rect2i(50, 79, 10, 6), Vector2i(50, 79))

	# Frame 0：严格保留原样立绘
	frames.append(art)
	var rest := Vector2i.ZERO
	var rest_leg: Array[Vector2i] = [rest, rest]

	# --- IDLE (1..2) ---
	_add(Vector2i(0, 1), 2, rest, Vector2i(4, 5),
		[Vector2i(0, 1), rest], [Vector2i(1, 1), rest],
		Vector3(2.0, 0.0, 0.8), Vector3(-1.0, -1.0, 0.6))
	_add(rest, 0, rest, Vector2i(-2, -2),
		rest_leg, rest_leg,
		Vector3(-1.0, 0.0, 2.2), Vector3(1.0, 0.0, 2.0), true)

	# --- RUN (3..8)：侧身窄骨盆 + 屈膝折叠两段骨骼腿 + 远腿压暗 ---
	_add_articulated(Vector2i(0, 1), 15, rest, Vector2i(-30, 22),
		Vector2i(46, 69), Vector2i(51, 75), Vector2i(52, 81), 0.0,
		Vector2i(47, 69), Vector2i(42, 74), Vector2i(35, 74), 32.0,
		Vector3(-1.0, -2.0, 0.4), Vector3(-2.0, -3.0, 0.5))
	_add_articulated(Vector2i(1, 3), 13, Vector2i(0, 1), Vector2i(-8, 30),
		Vector2i(46, 71), Vector2i(48, 76), Vector2i(46, 81), 0.0,
		Vector2i(47, 71), Vector2i(49, 75), Vector2i(43, 76), 22.0,
		Vector3(2.0, -2.0, 1.4), Vector3(-1.0, -3.0, 1.5))
	_add_articulated(Vector2i(1, -2), 16, Vector2i(1, -1), Vector2i(22, 38),
		Vector2i(46, 66), Vector2i(42, 72), Vector2i(37, 79), 24.0,
		Vector2i(47, 66), Vector2i(54, 71), Vector2i(51, 76), 10.0,
		Vector3(3.0, -2.0, 2.5), Vector3(1.0, -2.0, 2.6))
	_add_articulated(Vector2i(0, 1), 15, rest, Vector2i(34, 32),
		Vector2i(46, 69), Vector2i(42, 74), Vector2i(35, 74), 32.0,
		Vector2i(47, 69), Vector2i(51, 75), Vector2i(52, 81), 0.0,
		Vector3(1.0, -2.0, 3.6), Vector3(-2.0, -3.0, 3.6))
	_add_articulated(Vector2i(1, 3), 13, Vector2i(0, 1), Vector2i(10, 24),
		Vector2i(46, 71), Vector2i(49, 75), Vector2i(43, 76), 22.0,
		Vector2i(47, 71), Vector2i(48, 76), Vector2i(46, 81), 0.0,
		Vector3(-2.0, -2.0, 4.6), Vector3(-1.0, -3.0, 4.7))
	_add_articulated(Vector2i(1, -2), 16, Vector2i(1, -1), Vector2i(-18, 18),
		Vector2i(46, 66), Vector2i(54, 71), Vector2i(51, 76), 10.0,
		Vector2i(47, 66), Vector2i(42, 72), Vector2i(37, 79), 24.0,
		Vector3(-3.0, -2.0, 5.7), Vector3(1.0, -2.0, 5.7))

	# --- STOP (9..11) ---
	_add(Vector2i(-3, 3), -12, Vector2i(-1, 0), Vector2i(34, 24),
		[Vector2i(-4, 2), Vector2i(-7, 0)], [Vector2i(6, 1), Vector2i(10, 0)],
		Vector3(-5.0, 4.0, 0.0), Vector3(-7.0, 4.0, 0.0), false, [],
		[Vector4i(71, 84, 3, 2), Vector4i(76, 81, 2, 2), Vector4i(80, 84, 2, 1)])
	_add(Vector2i(-1, 1), -4, rest, Vector2i(14, 10),
		[Vector2i(-2, 1), Vector2i(-3, 0)], [Vector2i(4, 0), Vector2i(6, 0)],
		Vector3(-2.0, 2.0, 0.0), Vector3(-3.0, 2.0, 0.0), false, [],
		[Vector4i(75, 84, 2, 1), Vector4i(79, 82, 1, 1)])
	_add(rest, 1, rest, Vector2i(4, 4),
		rest_leg, rest_leg,
		Vector3(1.0, -1.0, 0.0), Vector3(1.0, -1.0, 0.0))

	# --- ATTACK (12..15) ---
	_add(Vector2i(-6, 3), -16, Vector2i(-1, 1), Vector2i(-24, -52),
		[Vector2i(-4, 1), Vector2i(-5, 0)], [Vector2i(0, -1), Vector2i(2, -2)],
		Vector3(4.0, -1.0, 0.0), Vector3(3.0, 2.0, 0.0))
	_add(Vector2i(6, 1), 19, Vector2i(1, 0), Vector2i(42, 64),
		[Vector2i(-1, 0), Vector2i(-5, 0)], [Vector2i(10, 0), Vector2i(13, 0)],
		Vector3(-4.0, -4.0, 0.0), Vector3(-4.0, -5.0, 0.0), false,
		[62.0, 54.0, 31.0, 18.0, -68.0, 32.0, 1.0])
	_add(Vector2i(5, 3), 15, Vector2i(0, 1), Vector2i(28, 82),
		[Vector2i(-1, 1), Vector2i(-4, 0)], [Vector2i(9, 1), Vector2i(13, 0)],
		Vector3(-3.0, -3.0, 0.0), Vector3(-3.0, -4.0, 0.0), false,
		[60.0, 56.0, 30.0, 25.0, -8.0, 52.0, 0.55])
	_add(Vector2i(2, 2), 6, rest, Vector2i(10, 36),
		[Vector2i(-1, 0), Vector2i(-2, 0)], [Vector2i(5, 0), Vector2i(7, 0)],
		Vector3(-1.0, -1.0, 0.0), Vector3(-1.0, -2.0, 0.0))

	# --- JUMP & LAND (16..21) ---
	# 16: 起跳下蹲蓄力（双靴锁定地面）
	_add_articulated(Vector2i(0, 3), 10, Vector2i(0, 1), Vector2i(18, 28),
		Vector2i(44, 71), Vector2i(47, 76), Vector2i(43, 81), 0.0,
		Vector2i(48, 71), Vector2i(53, 76), Vector2i(50, 81), 0.0,
		Vector3(3.0, -1.0, 0.0), Vector3(2.0, -1.0, 0.0))
	# 17: 蹬地伸展起跳（后腿蹬伸，前膝高抬，围巾/尾巴向下拖曳）
	_add_articulated(Vector2i(1, -5), 10, Vector2i(0, -1), Vector2i(-26, 36),
		Vector2i(45, 63), Vector2i(43, 71), Vector2i(41, 79), 26.0,
		Vector2i(48, 63), Vector2i(54, 68), Vector2i(50, 73), 12.0,
		Vector3(7.0, -2.0, 0.0), Vector3(7.0, -2.0, 0.0))
	# 18: 二段跳空中爆发（双腿收紧团身 + 足底青白气环）
	_add_articulated(Vector2i(2, -6), 14, Vector2i(1, -1), Vector2i(28, 22),
		Vector2i(46, 62), Vector2i(51, 67), Vector2i(46, 72), 18.0,
		Vector2i(48, 62), Vector2i(54, 66), Vector2i(49, 71), 16.0,
		Vector3(8.0, -3.0, 0.0), Vector3(8.0, -3.0, 0.0), Vector4i(48, 79, 13, 4))
	# 19: 下落找地（双脚向下探地，围巾/尾巴向上飘扬）
	_add_articulated(Vector2i(0, -3), 4, rest, Vector2i(-34, -14),
		Vector2i(45, 65), Vector2i(44, 72), Vector2i(43, 79), 12.0,
		Vector2i(48, 65), Vector2i(50, 72), Vector2i(50, 80), 8.0,
		Vector3(-7.0, -2.0, 0.0), Vector3(-7.0, -2.0, 0.0))
	# 20: 触地屈膝压低缓冲（双靴压实地面 + 两侧扬尘 + 围巾尾巴滞后下坠）
	_add(Vector2i(0, 4), 11, Vector2i(0, 1), Vector2i(22, 34),
		[Vector2i(-3, 2), Vector2i(-3, 0)], [Vector2i(4, 2), Vector2i(4, 0)],
		Vector3(-4.0, -1.0, 0.0), Vector3(-5.0, -1.0, 0.0), false, [],
		[Vector4i(25, 84, 3, 2), Vector4i(21, 83, 2, 1), Vector4i(66, 84, 3, 2), Vector4i(70, 83, 2, 1)])
	# 21: 落地弹起回正（可立即回待机或衔接奔跑）
	_add(Vector2i(0, 1), 3, rest, Vector2i(6, 10),
		[Vector2i(-1, 1), Vector2i(-1, 0)], [Vector2i(1, 1), Vector2i(1, 0)],
		Vector3(2.0, 0.0, 0.0), Vector3(1.0, 0.0, 0.0), false, [],
		[Vector4i(24, 84, 2, 1), Vector4i(68, 84, 2, 1)])

	# --- HURT & KNOCKBACK (22..26) ---
	# 22: 命中瞬间缩肩（重心远离右侧来击方向，围巾尾巴滞后偏前，肩胸受击火花）
	_add(Vector2i(-3, 2), -14, Vector2i(1, 1), Vector2i(-18, -32),
		[Vector2i(-3, 1), Vector2i(-4, 0)], [Vector2i(2, 1), Vector2i(3, 0)],
		Vector3(-2.0, 5.0, 0.0), Vector3(-1.0, 6.0, 0.0), false, [], [], Vector2i(59, 51))
	# 23: 受击惯性后甩（围巾与尾巴晚一拍向后甩出，后脚微滑）
	_add(Vector2i(-4, 2), -10, Vector2i(0, 1), Vector2i(14, -12),
		[Vector2i(-4, 1), Vector2i(-6, 0)], [Vector2i(1, 1), Vector2i(2, 0)],
		Vector3(3.0, -4.0, 0.0), Vector3(2.0, -5.0, 0.0), false, [],
		[Vector4i(35, 84, 2, 1), Vector4i(31, 83, 1, 1)])
	# 24: 明确恢复控制姿态（沉肩回防、剑身放平、双脚站稳）
	_add(Vector2i(-1, 1), 3, rest, Vector2i(4, 8),
		[Vector2i(-1, 1), Vector2i(-1, 0)], [Vector2i(1, 1), Vector2i(1, 0)],
		Vector3(1.0, -1.0, 0.0), Vector3(0.0, -1.0, 0.0))
	# 25: 击退浮空后仰（失控离地、双腿向右悬垂、围巾尾巴滞后拉向来击侧）
	_add_articulated(Vector2i(-6, -3), -22, Vector2i(1, 0), Vector2i(-44, -46),
		Vector2i(40, 65), Vector2i(45, 70), Vector2i(47, 76), -18.0,
		Vector2i(43, 65), Vector2i(50, 69), Vector2i(53, 74), -24.0,
		Vector3(4.0, 6.0, 0.0), Vector3(3.0, 7.0, 0.0))
	# 26: 击退落地后滑刹停（双脚触地刹住 + 滑行尘土，随后切入 F24 恢复控制）
	_add(Vector2i(-5, 3), -14, Vector2i(0, 1), Vector2i(26, 18),
		[Vector2i(-5, 2), Vector2i(-7, 0)], [Vector2i(4, 1), Vector2i(7, 0)],
		Vector3(-3.0, 3.0, 0.0), Vector3(-4.0, 4.0, 0.0), false, [],
		[Vector4i(65, 84, 3, 2), Vector4i(70, 82, 2, 1), Vector4i(36, 84, 2, 1)])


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
	if y >= 39 and y < 39 + ARM_LEFT_BY_ROW.size() and x >= ARM_LEFT_BY_ROW[y - 39]:
		return Part.SWORD_ARM
	if y < 45 or (y <= 46 and x >= 56):
		return Part.HEAD
	if y < 45 + REAR_ARM_RIGHT_BY_ROW.size() and x <= REAR_ARM_RIGHT_BY_ROW[y - 45]:
		return Part.REAR_ARM
	return Part.TORSO


func _add_articulated(root: Vector2i, pitch: int, head_lag: Vector2i, arms: Vector2i,
		far_hip: Vector2i, far_knee: Vector2i, far_ankle: Vector2i, far_boot_deg: float,
		near_hip: Vector2i, near_knee: Vector2i, near_ankle: Vector2i, near_boot_deg: float,
		tail_cfg: Vector3, scarf_cfg: Vector3, air_ring := Vector4i.ZERO) -> void:
	var pose := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	var lean := deg_to_rad(pitch)
	var head_offset := _joint_offset(NECK, root, lean) + head_lag
	if air_ring.z > 0:
		_draw_air_ring(pose, air_ring.x, air_ring.y, air_ring.z, air_ring.w)
	_draw_trailing(pose, Part.TAIL, root, tail_cfg.x, tail_cfg.y, tail_cfg.z, 35, 18)
	_draw_trailing(pose, Part.SCARF, _joint_offset(REAR_SHOULDER, root, lean), scarf_cfg.x, scarf_cfg.y, scarf_cfg.z, 33, 12)
	_draw_run_leg(pose, far_hip, far_knee, far_ankle, far_boot_deg, true)
	_draw_run_leg(pose, near_hip, near_knee, near_ankle, near_boot_deg, false)
	_draw_rotated(pose, Part.REAR_ARM, REAR_SHOULDER, _joint_offset(REAR_SHOULDER, root, lean), deg_to_rad(arms.x))
	var sword_offset := _joint_offset(SWORD_SHOULDER, root, lean)
	var sword_angle := deg_to_rad(arms.y)
	if not is_zero_approx(lean):
		var elbow := SWORD_SHOULDER + Vector2(3, 8).rotated(sword_angle) + Vector2(sword_offset)
		_draw_sleeve(pose, SWORD_SHOULDER + Vector2(sword_offset), elbow)
	_draw_rotated(pose, Part.TORSO, HIP, root, lean)
	_draw_rotated(pose, Part.SWORD_ARM, SWORD_SHOULDER, sword_offset, sword_angle)
	pose.blend_rect(_parts[Part.HEAD], Rect2i(0, 0, 96, 96), head_offset)
	frames.append(ImageTexture.create_from_image(pose))
	frame_offsets.append(head_offset)


func _add(root: Vector2i, pitch: int, head_lag: Vector2i, arms: Vector2i,
		far: Array[Vector2i], near: Array[Vector2i],
		tail_cfg: Vector3, scarf_cfg: Vector3,
		blink := false, slash_cfg: Array[float] = [], dust_puffs: Array[Vector4i] = [],
		hit_spark := Vector2i.ZERO) -> void:
	var pose := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	var lean := deg_to_rad(pitch)
	var head_offset := _joint_offset(NECK, root, lean) + head_lag
	_draw_trailing(pose, Part.TAIL, root, tail_cfg.x, tail_cfg.y, tail_cfg.z, 35, 18)
	_draw_trailing(pose, Part.SCARF, _joint_offset(REAR_SHOULDER, root, lean), scarf_cfg.x, scarf_cfg.y, scarf_cfg.z, 33, 12)
	_draw_leg(pose, Part.FAR_LEG, _joint_offset(Vector2(39, 70), root, lean), far[0], far[1])
	_draw_leg(pose, Part.NEAR_LEG, _joint_offset(Vector2(53, 70), root, lean), near[0], near[1])
	_draw_rotated(pose, Part.REAR_ARM, REAR_SHOULDER, _joint_offset(REAR_SHOULDER, root, lean), deg_to_rad(arms.x))
	var sword_offset := _joint_offset(SWORD_SHOULDER, root, lean)
	var sword_angle := deg_to_rad(arms.y)
	if not is_zero_approx(lean):
		var elbow := SWORD_SHOULDER + Vector2(3, 8).rotated(sword_angle) + Vector2(sword_offset)
		_draw_sleeve(pose, SWORD_SHOULDER + Vector2(sword_offset), elbow)
	_draw_rotated(pose, Part.TORSO, HIP, root, lean)
	if slash_cfg.size() == 7:
		_draw_slash_arc(
			pose,
			Vector2(slash_cfg[0], slash_cfg[1]),
			slash_cfg[2],
			slash_cfg[3],
			slash_cfg[4],
			slash_cfg[5],
			slash_cfg[6]
		)
	_draw_rotated(pose, Part.SWORD_ARM, SWORD_SHOULDER, sword_offset, sword_angle)
	if not dust_puffs.is_empty():
		_draw_dust(pose, dust_puffs)
	if hit_spark != Vector2i.ZERO:
		_draw_hit_spark(pose, hit_spark.x, hit_spark.y)
	# 头脸永远最后绘制，确保 100% 沿用过审源像素。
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


func _draw_run_leg(pose: Image, hip_pt: Vector2i, knee_pt: Vector2i, ankle_pt: Vector2i,
		boot_deg: float, is_far: bool) -> void:
	var src := _parts[Part.NEAR_LEG]
	var tint := FAR_LEG_TINT if is_far else Color.WHITE
	var src_cx := 54
	var thigh_steps := maxi(1, ceili(Vector2(hip_pt).distance_to(Vector2(knee_pt))))
	for i in thigh_steps + 1:
		var t := float(i) / float(thigh_steps)
		var px := roundi(lerpf(hip_pt.x, knee_pt.x, t))
		var py := roundi(lerpf(hip_pt.y, knee_pt.y, t))
		var sy := roundi(70.0 + t * 5.0)
		_blend_tinted_rect(pose, src, Rect2i(49, sy, 10, 1), Vector2i(px - (src_cx - 49), py), tint)
	var shin_steps := maxi(1, ceili(Vector2(knee_pt).distance_to(Vector2(ankle_pt))))
	for i in shin_steps + 1:
		var t := float(i) / float(shin_steps)
		var px := roundi(lerpf(knee_pt.x, ankle_pt.x, t))
		var py := roundi(lerpf(knee_pt.y, ankle_pt.y, t))
		var sy := roundi(75.0 + t * 4.0)
		_blend_tinted_rect(pose, src, Rect2i(50, sy, 9, 1), Vector2i(px - (src_cx - 50), py), tint)
	var boot_pivot := Vector2(54.5, 80.0)
	var boot_off := Vector2i(roundi(ankle_pt.x - boot_pivot.x), roundi(ankle_pt.y - boot_pivot.y))
	if is_zero_approx(boot_deg):
		_blend_tinted_rect(pose, _run_boot, Rect2i(50, 79, 10, 6), Vector2i(50, 79) + boot_off, tint)
	else:
		var ang := deg_to_rad(boot_deg)
		var c := cos(-ang)
		var s := sin(-ang)
		var bounds := Rect2i(0, 0, 96, 96)
		var y0 := maxi(55, ankle_pt.y - 8)
		var y1 := mini(94, ankle_pt.y + 10)
		var x0 := maxi(16, ankle_pt.x - 10)
		var x1 := mini(82, ankle_pt.x + 12)
		for y in range(y0, y1):
			for x in range(x0, x1):
				var rx0 := float(x - boot_off.x) - boot_pivot.x
				var ry0 := float(y - boot_off.y) - boot_pivot.y
				var hits: Array[Color] = []
				for sub: Vector2 in SUB_OFFSETS:
					var rx := rx0 + sub.x
					var ry := ry0 + sub.y
					var sample := Vector2i(roundi(rx * c - ry * s + boot_pivot.x), roundi(rx * s + ry * c + boot_pivot.y))
					if bounds.has_point(sample):
						var px := _run_boot.get_pixelv(sample)
						if px.a > 0.0:
							hits.append(px)
				if hits.size() >= 2:
					var best := _majority_color(hits)
					pose.set_pixel(x, y, Color(best.r * tint.r, best.g * tint.g, best.b * tint.b, best.a))


func _blend_tinted_rect(dst: Image, src: Image, rect: Rect2i, dst_pos: Vector2i, tint: Color) -> void:
	if tint == Color.WHITE:
		dst.blend_rect(src, rect, dst_pos)
		return
	for iy in rect.size.y:
		var sy := rect.position.y + iy
		var dy := dst_pos.y + iy
		if sy < 0 or sy >= 96 or dy < 0 or dy >= 96:
			continue
		for ix in rect.size.x:
			var sx := rect.position.x + ix
			var dx := dst_pos.x + ix
			if sx < 0 or sx >= 96 or dx < 0 or dx >= 96:
				continue
			var px := src.get_pixel(sx, sy)
			if px.a > 0.0:
				var tinted := Color(px.r * tint.r, px.g * tint.g, px.b * tint.b, px.a)
				_blend_pixel(dst, dx, dy, tinted)


func _draw_sleeve(pose: Image, shoulder: Vector2, elbow: Vector2) -> void:
	var seam := _source.get_pixel(53, 57)
	var leather := _source.get_pixel(49, 56)
	var steps := maxi(1, ceili(shoulder.distance_to(elbow)))
	for i in steps + 1:
		var point := Vector2i(shoulder.lerp(elbow, float(i) / steps).round())
		pose.fill_rect(Rect2i(point - Vector2i.ONE, Vector2i(3, 3)), seam)
	for i in steps + 1:
		var point := Vector2i(shoulder.lerp(elbow, float(i) / steps).round())
		if Rect2i(0, 0, 96, 96).has_point(point):
			pose.set_pixelv(point, leather)


func _draw_trailing(pose: Image, part: Part, body: Vector2i, lift: float, whip_x: float,
		wave_phase: float, anchor: int, span: int) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	var has_prev := false
	var prev_x := 0
	for x in range(area.position.x, area.end.x):
		var pull := clampf(float(anchor - x) / float(span), 0.0, 1.0)
		var wave := sin(pull * PI * 1.4 + wave_phase) * 1.2 * pull if not is_zero_approx(wave_phase) else 0.0
		var ox := body.x + roundi(whip_x * pull * pull)
		var oy := body.y + roundi(lift * pull + wave)
		var column := Rect2i(x, area.position.y, 1, area.size.y)
		var dest_x := x + ox
		pose.blend_rect(source, column, Vector2i(dest_x, area.position.y + oy))
		if has_prev and absi(dest_x - prev_x) > 1:
			var mid_x := (dest_x + prev_x) / 2
			pose.blend_rect(source, column, Vector2i(mid_x, area.position.y + oy))
		prev_x = dest_x
		has_prev = true


func _draw_leg(pose: Image, part: Part, hip: Vector2i, knee: Vector2i, foot: Vector2i) -> void:
	var source := _parts[part]
	var area := source.get_used_rect()
	var top := area.position.y
	var bend := top + 5
	var boot := area.end.y - 5
	var target_top := top + hip.y - 1
	var target_bend := maxi(target_top + 4, bend + knee.y)
	var target_boot := maxi(target_bend + 2, boot + foot.y)
	var has_prev := false
	var prev_shift := 0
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
			source_y = mini(area.end.y - 1, boot + y - target_boot)
			shift = foot.x
		var row := Rect2i(area.position.x, source_y, area.size.x, 1)
		if has_prev and absi(shift - prev_shift) > 1 and y < target_boot:
			var step := 1 if shift > prev_shift else -1
			var bx := prev_shift + step
			while bx != shift:
				pose.blend_rect(source, row, Vector2i(area.position.x + bx, y))
				bx += step
		pose.blend_rect(source, row, Vector2i(area.position.x + shift, y))
		prev_shift = shift
		has_prev = true


func _draw_rotated(pose: Image, part: Part, pivot: Vector2, offset: Vector2i, angle: float) -> void:
	var source := _parts[part]
	if is_zero_approx(angle):
		var used := source.get_used_rect()
		pose.blend_rect(source, used, used.position + offset)
		return
	var c := cos(-angle)
	var s := sin(-angle)
	var bounds := Rect2i(0, 0, 96, 96)
	for y in range(12, 94):
		for x in 96:
			var rx0 := float(x - offset.x) - pivot.x
			var ry0 := float(y - offset.y) - pivot.y
			var hits: Array[Color] = []
			for sub: Vector2 in SUB_OFFSETS:
				var rx := rx0 + sub.x
				var ry := ry0 + sub.y
				var sample := Vector2i(roundi(rx * c - ry * s + pivot.x), roundi(rx * s + ry * c + pivot.y))
				if bounds.has_point(sample):
					var px := source.get_pixelv(sample)
					if px.a > 0.0:
						hits.append(px)
			if hits.size() >= 2:
				pose.set_pixel(x, y, _majority_color(hits))


func _majority_color(hits: Array[Color]) -> Color:
	var best := hits[0]
	var best_count := 1
	for i in hits.size():
		var count := 0
		for j in hits.size():
			if hits[j] == hits[i]:
				count += 1
		if count > best_count:
			best_count = count
			best = hits[i]
	return best


func _draw_slash_arc(pose: Image, center: Vector2, r_outer: float, r_inner: float,
		start_deg: float, end_deg: float, intensity: float) -> void:
	var c_core := Color(248.0 / 255.0, 245.0 / 255.0, 238.0 / 255.0, (245.0 / 255.0) * intensity)
	var c_mid := Color(165.0 / 255.0, 214.0 / 255.0, 224.0 / 255.0, (215.0 / 255.0) * intensity)
	var c_edge := Color(92.0 / 255.0, 148.0 / 255.0, 168.0 / 255.0, (165.0 / 255.0) * intensity)
	var a0 := deg_to_rad(start_deg)
	var a1 := deg_to_rad(end_deg)
	var span := maxf(0.0001, a1 - a0)
	for y in range(12, 92):
		for x in range(44, 96):
			var dx := float(x) - center.x
			var dy := float(y) - center.y
			var dist := sqrt(dx * dx + dy * dy)
			if dist < r_inner or dist > r_outer:
				continue
			var ang := atan2(dy, dx)
			if ang < a0 or ang > a1:
				continue
			var t := (ang - a0) / span
			var taper := sin(minf(1.0, t / 0.78) * PI * 0.5) * (1.0 - maxf(0.0, (t - 0.85) / 0.15) * 0.65)
			var local_inner := r_outer - (r_outer - r_inner) * taper
			if dist < local_inner:
				continue
			var radial := (dist - local_inner) / maxf(0.5, r_outer - local_inner)
			var col := c_edge
			if radial > 0.68 and t > 0.35:
				col = c_core
			elif radial > 0.32 and t > 0.15:
				col = c_mid
			_blend_pixel(pose, x, y, col)


func _draw_air_ring(pose: Image, cx: int, cy: int, rx: int, ry: int) -> void:
	var c_core := Color(244.0 / 255.0, 248.0 / 255.0, 250.0 / 255.0, 235.0 / 255.0)
	var c_mid := Color(148.0 / 255.0, 210.0 / 255.0, 226.0 / 255.0, 200.0 / 255.0)
	var c_edge := Color(82.0 / 255.0, 146.0 / 255.0, 172.0 / 255.0, 150.0 / 255.0)
	for y in range(maxi(0, cy - ry - 2), mini(96, cy + ry + 3)):
		for x in range(maxi(0, cx - rx - 2), mini(96, cx + rx + 3)):
			var nx := float(x - cx) / float(rx)
			var ny := float(y - cy) / float(ry)
			var d := sqrt(nx * nx + ny * ny)
			if d >= 0.62 and d <= 1.08:
				var col := c_edge
				if d >= 0.78 and d <= 0.96 and y <= cy + 1:
					col = c_core
				elif d >= 0.70 and d <= 1.02:
					col = c_mid
				_blend_pixel(pose, x, y, col)


func _draw_hit_spark(pose: Image, cx: int, cy: int) -> void:
	var c_core := Color(1.0, 246.0 / 255.0, 228.0 / 255.0, 248.0 / 255.0)
	var c_warm := Color(248.0 / 255.0, 168.0 / 255.0, 96.0 / 255.0, 225.0 / 255.0)
	var c_red := Color(218.0 / 255.0, 82.0 / 255.0, 74.0 / 255.0, 195.0 / 255.0)
	for dx in range(-6, 7):
		var adx := absi(dx)
		var col := c_core if adx <= 1 else (c_warm if adx <= 3 else c_red)
		_blend_pixel(pose, cx + dx, cy, col)
	for dy in range(-5, 6):
		var ady := absi(dy)
		var col := c_core if ady <= 1 else (c_warm if ady <= 3 else c_red)
		_blend_pixel(pose, cx, cy + dy, col)
	for offset: Vector2i in [
		Vector2i(-2, -2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(2, 2),
		Vector2i(3, -3), Vector2i(4, 2), Vector2i(-3, 3),
	]:
		var col := c_warm if absi(offset.x) <= 2 else c_red
		_blend_pixel(pose, cx + offset.x, cy + offset.y, col)


func _draw_dust(pose: Image, puffs: Array[Vector4i]) -> void:
	var c_hi := Color(228.0 / 255.0, 212.0 / 255.0, 194.0 / 255.0, 220.0 / 255.0)
	var c_lo := Color(166.0 / 255.0, 144.0 / 255.0, 128.0 / 255.0, 170.0 / 255.0)
	for puff: Vector4i in puffs:
		var cx := puff.x
		var cy := puff.y
		var rw := maxi(1, puff.z)
		var rh := maxi(1, puff.w)
		for dy in range(-rh, rh + 1):
			for dx in range(-rw, rw + 1):
				var norm := float(dx * dx) / float(rw * rw) + float(dy * dy) / float(rh * rh)
				if norm <= 1.0:
					var col := c_hi if (dy < 0 or (dy == 0 and dx <= 0)) else c_lo
					_blend_pixel(pose, cx + dx, cy + dy, col)


func _blend_pixel(pose: Image, x: int, y: int, over: Color) -> void:
	if x < 0 or x >= 96 or y < 0 or y >= 96 or over.a <= 0.0:
		return
	var dst := pose.get_pixel(x, y)
	pose.set_pixel(x, y, dst.blend(over))


func _blink_eye(pose: Image, origin: Vector2i, rows: Array[Vector2i]) -> void:
	var shade := _source.get_pixel(50, 40)
	var lash := _source.get_pixel(46, 33)
	for y in rows.size():
		var bounds: Vector2i = rows[y]
		for x in range(bounds.x, bounds.y):
			var eyelid := y == 4 and x > bounds.x and x < bounds.y - 1
			pose.set_pixelv(origin + Vector2i(x, y), lash if eyelid else shade)
