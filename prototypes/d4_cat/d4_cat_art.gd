class_name D4CatArt
extends RefCounted

## D4 六层部件猫：程序化像素美术。
##
## 全部部件由 `Image` API 逐像素绘制；可见像素只落在整数坐标，
## 斜线/斜刃一律走 Bresenham 整数扫描，不依赖代码旋转（见构想 §4 的两个工程坑）。
## 部件本身**不带描边**：六个部件渲染进同一张 SubViewport 后，由
## `d4_outline.gdshader` 在最终图层统一加 1px 外描边（候选 X 是反例，故意逐部件烘焙描边）。

const CANVAS := 48
const FEET_Y := 45

## 候选 A/B 14 色（含 ink，供描边与瞳孔共用）；候选 C 12 色高对比。
const PALETTE_WARM := {
	"ink": Color8(29, 21, 34),
	"fur": Color8(250, 233, 208),
	"fur_dark": Color8(219, 184, 152),
	"hair": Color8(234, 158, 180),
	"hair_dark": Color8(178, 104, 130),
	"ear_in": Color8(247, 184, 198),
	"cloth": Color8(128, 210, 178),
	"cloth_dark": Color8(72, 150, 126),
	"scarf": Color8(244, 108, 94),
	"scarf_dark": Color8(188, 64, 61),
	"boot": Color8(108, 76, 62),
	"shine": Color8(255, 255, 255),
	"steel": Color8(210, 219, 236),
	"steel_dark": Color8(138, 148, 176),
}

const PALETTE_CONTRAST := {
	"ink": Color8(16, 10, 20),
	"fur": Color8(255, 245, 224),
	"fur_dark": Color8(226, 176, 124),
	"hair": Color8(255, 122, 166),
	"hair_dark": Color8(190, 36, 88),
	"ear_in": Color8(255, 198, 212),
	"cloth": Color8(58, 214, 196),
	"cloth_dark": Color8(16, 138, 132),
	"scarf": Color8(255, 212, 56),
	"scarf_dark": Color8(212, 132, 12),
	"boot": Color8(38, 30, 60),
	"shine": Color8(255, 255, 255),
}

## 部件画布尺寸与在 48×48 角色画布中的锚点偏移。
## 头身比按「下巴到头顶（不含耳）」计：A/B 约 2.25，C 约 2.0（更萌的大头）。
const PLAN_A := {
	"ear_height": 6,
	"eye_size": 3,
	"head": Vector2i(26, 25),
	"head_offset": Vector2i(11, 0),
	"torso": Vector2i(16, 16),
	"torso_offset": Vector2i(16, 23),
	"legs": Vector2i(16, 10),
	"legs_offset": Vector2i(16, 36),
	"tail": Vector2i(18, 20),
	"tail_offset": Vector2i(28, 22),
	"scarf": Vector2i(20, 12),
	"scarf_offset": Vector2i(7, 18),
	"back_hand": Vector2i(8, 10),
	"back_hand_offset": Vector2i(10, 25),
	"front_hand": Vector2i(12, 11),
	"front_hand_offset": Vector2i(25, 19),
	"weapon": Vector2i(20, 29),
	"weapon_offset": Vector2i(28, 2),
	"slash": Vector2i(26, 26),
	"slash_offset": Vector2i(20, 4),
}

const PLAN_C := {
	"ear_height": 7,
	"eye_size": 4,
	"head": Vector2i(30, 29),
	"head_offset": Vector2i(9, 0),
	"torso": Vector2i(18, 15),
	"torso_offset": Vector2i(15, 25),
	"legs": Vector2i(18, 9),
	"legs_offset": Vector2i(15, 37),
	"tail": Vector2i(18, 20),
	"tail_offset": Vector2i(29, 22),
	"scarf": Vector2i(20, 12),
	"scarf_offset": Vector2i(7, 20),
	"back_hand": Vector2i(8, 10),
	"back_hand_offset": Vector2i(11, 26),
	"front_hand": Vector2i(12, 11),
	"front_hand_offset": Vector2i(25, 21),
	"weapon": Vector2i(20, 30),
	"weapon_offset": Vector2i(28, 2),
	"slash": Vector2i(26, 26),
	"slash_offset": Vector2i(20, 6),
}


# ---------------------------------------------------------------- 基础绘制工具

static func blank(size: Vector2i) -> Image:
	var img := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.0, 0.0, 0.0, 0.0))
	return img


static func px(img: Image, x: int, y: int, color: Color) -> void:
	if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
		return
	img.set_pixel(x, y, color)


static func fill_rect(img: Image, rect: Rect2i, color: Color) -> void:
	for y in range(rect.position.y, rect.position.y + rect.size.y):
		for x in range(rect.position.x, rect.position.x + rect.size.x):
			px(img, x, y, color)


static func fill_ellipse(img: Image, center: Vector2, radii: Vector2, color: Color) -> void:
	for y in img.get_height():
		var dy := (float(y) + 0.5 - center.y) / maxf(radii.y, 0.001)
		if absf(dy) > 1.0:
			continue
		var span := radii.x * sqrt(maxf(0.0, 1.0 - dy * dy))
		var x0 := int(floor(center.x - span + 0.5))
		var x1 := int(ceil(center.x + span - 0.5))
		for x in range(x0, x1 + 1):
			px(img, x, y, color)


static func fill_triangle(img: Image, a: Vector2, b: Vector2, c: Vector2, color: Color) -> void:
	var points := [a, b, c]
	var top := int(floor(minf(a.y, minf(b.y, c.y))))
	var bottom := int(ceil(maxf(a.y, maxf(b.y, c.y))))
	for y in range(top, bottom + 1):
		var scan := float(y) + 0.5
		var hits: Array[float] = []
		for i in 3:
			var p0: Vector2 = points[i]
			var p1: Vector2 = points[(i + 1) % 3]
			if (p0.y <= scan and p1.y > scan) or (p1.y <= scan and p0.y > scan):
				var t := (scan - p0.y) / (p1.y - p0.y)
				hits.append(p0.x + (p1.x - p0.x) * t)
		if hits.size() < 2:
			continue
		hits.sort()
		for x in range(int(round(hits[0])), int(round(hits[hits.size() - 1])) + 1):
			px(img, x, y, color)


## Bresenham 整数直线；thickness 用整数偏移加粗，不产生半像素。
static func draw_line(img: Image, from: Vector2i, to: Vector2i, color: Color, thickness: int = 1) -> void:
	var x0 := from.x
	var y0 := from.y
	var x1 := to.x
	var y1 := to.y
	var dx := absi(x1 - x0)
	var dy := absi(y1 - y0)
	var sx := 1 if x0 < x1 else -1
	var sy := 1 if y0 < y1 else -1
	var err := dx - dy
	while true:
		for t in thickness:
			px(img, x0, y0 + t, color)
		if x0 == x1 and y0 == y1:
			break
		var e2 := err * 2
		if e2 > -dy:
			err -= dy
			x0 += sx
		if e2 < dx:
			err += dx
			y0 += sy


static func quad_point(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return p0 * u * u + p1 * 2.0 * u * t + p2 * t * t


## 沿二次贝塞尔铺圆头粗线（尾巴、围巾下摆），坐标全部取整。
static func stroke_curve(
	img: Image, p0: Vector2, p1: Vector2, p2: Vector2, color: Color, steps: int = 26, brush: int = 2
) -> void:
	for i in steps + 1:
		var p := quad_point(p0, p1, p2, float(i) / float(steps))
		var ip := Vector2i(int(round(p.x)), int(round(p.y)))
		fill_rect(img, Rect2i(ip, Vector2i(brush, brush)), color)


## 每列最下方的不透明像素压暗，给圆润部件一点体积感（不引入新色相）。
static func bottom_shade(img: Image, color: Color, rows: int = 1) -> void:
	for x in img.get_width():
		var painted := 0
		for y in range(img.get_height() - 1, -1, -1):
			if img.get_pixel(x, y).a > 0.5:
				img.set_pixel(x, y, color)
				painted += 1
				if painted >= rows:
					break


static func dome_geometry(plan: Dictionary) -> Dictionary:
	var size: Vector2i = plan["head"]
	var ear_height: int = plan["ear_height"]
	var top := float(ear_height) - 1.0
	var bottom := float(size.y) - 1.0
	return {
		"cx": floorf(float(size.x) * 0.5),
		"cy": (top + bottom) * 0.5,
		"rx": float(size.x) * 0.5 - 3.0,
		"ry": (bottom - top) * 0.5,
		"top": top,
		"bottom": bottom,
	}


# ---------------------------------------------------------------- 头（头 + 耳）

static func build_head(pal: Dictionary, plan: Dictionary) -> Image:
	var img := blank(plan["head"])
	var g := dome_geometry(plan)
	var cx: float = g["cx"]
	var cy: float = g["cy"]
	var rx: float = g["rx"]
	var ry: float = g["ry"]
	var top: float = g["top"]
	var ear_span := rx * 0.66
	var ear_base := top + 3.0
	var ear_apex := 0.0
	# 1) 猫耳：先画在头后面，底边沉进头颅，避免拼接缝。
	for side in [-1.0, 1.0]:
		var anchor: float = cx + ear_span * side
		fill_triangle(
			img,
			Vector2(anchor - 3.6, ear_base),
			Vector2(anchor + 3.6, ear_base),
			Vector2(anchor + 1.4 * side, ear_apex),
			pal["hair"]
		)
	# 2) 耳内粉色。
	for side in [-1.0, 1.0]:
		var anchor: float = cx + ear_span * side
		fill_triangle(
			img,
			Vector2(anchor - 1.6, ear_base - 1.0),
			Vector2(anchor + 1.6, ear_base - 1.0),
			Vector2(anchor + 0.8 * side, ear_apex + 2.5),
			pal["ear_in"]
		)
	# 3) 头颅。
	fill_ellipse(img, Vector2(cx, cy), Vector2(rx, ry), pal["fur"])
	# 4) 头发：额头以上整块覆盖，刘海下沿做 3px 锯齿；刘海压到眼睛上方 4px。
	var eye_line := int(round(cy + ry * 0.22))
	var base_fringe := eye_line - 6
	for x in img.get_width():
		var wave := 2 - int((x / 3) % 3)
		var edge := base_fringe + wave
		for y in range(0, mini(edge + 1, img.get_height())):
			if img.get_pixel(x, y).a > 0.5:
				img.set_pixel(x, y, pal["hair"])
		# 刘海下沿 1px 暗线，给头发厚度。
		if edge + 1 < img.get_height() and img.get_pixel(x, edge + 1).a > 0.5:
			img.set_pixel(x, edge + 1, pal["hair_dark"])
	# 5) 两侧鬓发：只压最外侧 1px，别把脸吃光。
	for y in range(base_fringe, int(cy + ry * 0.15)):
		for x in img.get_width():
			var c := img.get_pixel(x, y)
			if c.a <= 0.5:
				continue
			if x <= int(cx - rx) + 1 or x >= int(cx + rx) - 1:
				img.set_pixel(x, y, pal["hair"])
	# 6) 头顶高光。
	var hl_y := int(top) + 2
	for x in range(int(cx - rx * 0.42), int(cx - rx * 0.02)):
		if hl_y >= 0 and img.get_pixel(x, hl_y).a > 0.5:
			img.set_pixel(x, hl_y, pal["hair_dark"].lightened(0.22))
	# 7) 腮红。
	var blush_y := eye_line + 4
	fill_rect(img, Rect2i(int(cx - rx * 0.74), blush_y, 2, 1), pal["ear_in"])
	fill_rect(img, Rect2i(int(cx + rx * 0.74) - 2, blush_y, 2, 1), pal["ear_in"])
	# 8) 右脸 1px 暗边（光源在左上），让下半张脸有体积而不是一块平的奶油色。
	for y in range(eye_line + 2, int(g["bottom"])):
		var target := -1
		for x in range(img.get_width() - 1, -1, -1):
			if img.get_pixel(x, y).a > 0.5:
				target = x
				break
		if target > 0 and img.get_pixel(target, y).is_equal_approx(pal["fur"]):
			img.set_pixel(target, y, pal["fur_dark"])
	# 9) 下巴一圈暗部。
	bottom_shade(img, pal["fur_dark"], 1)
	return img


# ---------------------------------------------------------------- 躯干（身 + 裙）

static func build_torso(pal: Dictionary, plan: Dictionary) -> Image:
	var size: Vector2i = plan["torso"]
	var img := blank(size)
	var cx := size.x / 2
	var shoulder_w := int(size.x * 0.56)
	var skirt_bottom := size.y - 1
	# 脖子。
	fill_rect(img, Rect2i(cx - 2, 0, 4, 3), pal["fur"])
	# 裙摆：上窄下宽的梯形，先铺整块。
	fill_triangle(
		img,
		Vector2(float(cx) - shoulder_w * 0.5, 6.0),
		Vector2(float(cx) + shoulder_w * 0.5, 6.0),
		Vector2(float(size.x) - 0.5, float(skirt_bottom) + 0.5),
		pal["cloth"]
	)
	fill_triangle(
		img,
		Vector2(float(cx) - shoulder_w * 0.5, 6.0),
		Vector2(float(size.x) - 0.5, float(skirt_bottom) + 0.5),
		Vector2(0.5, float(skirt_bottom) + 0.5),
		pal["cloth"]
	)
	# 上身（肩）。
	fill_rect(img, Rect2i(cx - shoulder_w / 2, 4, shoulder_w, 4), pal["cloth"])
	# 裙摆右侧暗部 + 1px 下摆。
	for y in range(9, skirt_bottom):
		for x in range(size.x - 3, size.x):
			if img.get_pixel(x, y).a > 0.5:
				img.set_pixel(x, y, pal["cloth_dark"])
	bottom_shade(img, pal["cloth_dark"], 1)
	# 腰部 1px 暗带，把上身与裙摆分开。
	for x in size.x:
		if img.get_pixel(x, 8).a > 0.5:
			img.set_pixel(x, 8, pal["cloth_dark"])
	# 围巾领口。
	fill_rect(img, Rect2i(cx - 4, 2, 8, 3), pal["scarf"])
	fill_rect(img, Rect2i(cx - 4, 4, 8, 1), pal["scarf_dark"])
	# 领结。
	fill_rect(img, Rect2i(cx + 1, 2, 2, 2), pal["scarf_dark"])
	px(img, cx + 1, 2, pal["scarf"])
	return img


# ---------------------------------------------------------------- 腿（4 帧序列）

static func build_legs(pal: Dictionary, plan: Dictionary, frame: int) -> Image:
	var size: Vector2i = plan["legs"]
	var img := blank(size)
	var cx := size.x / 2
	var foot_y := size.y - 1
	# (左腿 dx, 右腿 dx, 左抬升, 右抬升)
	var poses := [
		[0, 0, 0, 0],
		[2, -2, 0, 1],
		[1, -1, 1, 0],
		[-2, 2, 1, 0],
	]
	var pose: Array = poses[frame % poses.size()]
	for side in 2:
		var base_x := cx - 5 if side == 0 else cx + 2
		var dx: int = pose[side * 2]
		var lift: int = pose[side * 2 + 1]
		var leg_x := base_x + dx
		var boot_top := foot_y - 3 - lift
		fill_rect(img, Rect2i(leg_x, 0, 3, maxi(1, boot_top - 1)), pal["fur"])
		fill_rect(img, Rect2i(leg_x + 2, 0, 1, maxi(1, boot_top - 1)), pal["fur_dark"])
		# 靴子比腿宽 1px，靴口 1px 亮色。
		fill_rect(img, Rect2i(leg_x - 1, boot_top, 4, 4 - lift), pal["boot"])
		fill_rect(img, Rect2i(leg_x - 1, boot_top, 4, 1), pal["boot"].lightened(0.16))
		# 鞋底 1px 暗色，落地更有重量。
		if lift == 0:
			fill_rect(img, Rect2i(leg_x - 1, foot_y, 4, 1), pal["boot"].darkened(0.35))
	return img


# ---------------------------------------------------------------- 尾巴

static func build_tail(pal: Dictionary, plan: Dictionary) -> Image:
	var size: Vector2i = plan["tail"]
	var img := blank(size)
	var root := Vector2(0.0, float(size.y) - 2.0)
	var ctrl := Vector2(float(size.x) - 1.0, float(size.y) - 1.0)
	var tip := Vector2(float(size.x) * 0.66, 1.0)
	stroke_curve(img, root, ctrl, tip, pal["fur"], 30, 3)
	stroke_curve(img, root + Vector2(0.0, 1.0), ctrl + Vector2(0.0, 1.0), tip + Vector2(0.0, 1.0), pal["fur_dark"], 30, 1)
	# 尾巴尖粉色，作为剪影锚点。
	fill_ellipse(img, tip + Vector2(0.5, 1.5), Vector2(2.0, 1.8), pal["ear_in"])
	return img


# ---------------------------------------------------------------- 围巾下摆

static func build_scarf_hem(pal: Dictionary, plan: Dictionary) -> Image:
	var size: Vector2i = plan["scarf"]
	var img := blank(size)
	var root := Vector2(float(size.x) - 1.0, 5.0)
	var ctrl := Vector2(float(size.x) * 0.42, 1.0)
	var tail := Vector2(1.0, float(size.y) - 3.0)
	stroke_curve(img, root, ctrl, tail, pal["scarf"], 24, 3)
	stroke_curve(img, root + Vector2(0.0, 1.0), ctrl + Vector2(0.0, 1.0), tail + Vector2(0.0, 1.0), pal["scarf_dark"], 24, 1)
	# 断尾：两个尖角。
	fill_triangle(
		img, Vector2(1.0, float(size.y) - 5.0), Vector2(6.0, float(size.y) - 1.5), Vector2(1.0, float(size.y) - 1.0), pal["scarf"]
	)
	return img


# ---------------------------------------------------------------- 手

static func build_back_hand(pal: Dictionary, plan: Dictionary) -> Image:
	var size: Vector2i = plan["back_hand"]
	var img := blank(size)
	# 副手在躯干后面，只露袖缘与一只被压暗的爪子。
	fill_rect(img, Rect2i(3, 0, 3, 7), pal["cloth_dark"])
	fill_rect(img, Rect2i(5, 0, 1, 7), pal["cloth"])
	fill_ellipse(img, Vector2(4.0, 7.6), Vector2(2.3, 2.0), pal["fur_dark"])
	return img


static func build_front_hand(pal: Dictionary, plan: Dictionary) -> Image:
	var size: Vector2i = plan["front_hand"]
	var img := blank(size)
	var hand_x := float(size.x) - 3.0
	var hand_y := float(size.y) - 2.5
	# 短袖：从画面内的肩点斜到手，不横穿胸口。
	draw_line(img, Vector2i(3, 3), Vector2i(int(hand_x) - 1, int(hand_y) - 2), pal["cloth"], 3)
	draw_line(img, Vector2i(4, 5), Vector2i(int(hand_x), int(hand_y)), pal["cloth_dark"], 1)
	fill_ellipse(img, Vector2(hand_x, hand_y), Vector2(2.6, 2.4), pal["fur"])
	px(img, int(hand_x) - 1, int(hand_y) - 1, pal["fur_dark"])
	return img


# ---------------------------------------------------------------- 武器（预绘角度贴图）

## 0 上扬 / 1 平挥 / 2 下劈。全部整数像素，绝不代码旋转。
static func build_weapon(pal: Dictionary, plan: Dictionary, angle: int) -> Image:
	var size: Vector2i = plan["weapon"]
	var img := blank(size)
	var pivot := Vector2i(5, size.y - 3)
	var tips := [
		Vector2i(size.x - 1, 1),
		Vector2i(size.x - 1, size.y - 5),
		Vector2i(size.x - 2, size.y - 2),
	]
	var tip: Vector2i = tips[angle % tips.size()]
	var steel: Color = pal.get("steel", pal["fur"])
	var steel_dark: Color = pal.get("steel_dark", pal["ink"])
	var blade_from := pivot + Vector2i(2, -3)
	# 2px 刃身 + 1px 暗侧；斜向由 Bresenham 决定，像素全在整数格上。
	draw_line(img, blade_from, tip, steel, 2)
	draw_line(img, blade_from, tip, steel_dark, 1)
	# 护手：垂直于刃向的 4px。
	var direction := (Vector2(tip) - Vector2(blade_from)).normalized()
	var normal := Vector2i(int(round(-direction.y * 2.0)), int(round(direction.x * 2.0)))
	draw_line(
		img, pivot + Vector2i(1, -2) - normal, pivot + Vector2i(1, -2) + normal, pal["scarf_dark"], 2
	)
	# 握把与配重。
	fill_rect(img, Rect2i(pivot.x - 1, pivot.y, 3, 3), pal["boot"])
	px(img, pivot.x, pivot.y + 3, pal["scarf"])
	px(img, tip.x, tip.y, pal["shine"])
	return img


# ---------------------------------------------------------------- 刀光

static func build_slash(pal: Dictionary, plan: Dictionary, frame: int) -> Image:
	var size: Vector2i = plan["slash"]
	var img := blank(size)
	# 以握把为圆心、只扫角色正前方 60°→5° 的扇形：三帧半径由小到大，
	# 像一道从剑尖甩出去的光弧，不压住头脸。
	var center := Vector2(float(size.x) * 0.5, float(size.y) * 0.92)
	var radii := [8.0, 10.5, 12.0]
	var radius: float = radii[frame % radii.size()]
	var thickness: int = [1, 2, 2][frame % 3]
	var start := -1.05
	var end := -0.09
	var trail: Color = pal["scarf"] if frame < 2 else pal["scarf_dark"]
	for step in 40:
		var t := start + (end - start) * (float(step) / 39.0)
		var p := center + Vector2(cos(t), sin(t)) * radius
		var ip := Vector2i(int(round(p.x)), int(round(p.y)))
		draw_line(img, ip, ip + Vector2i(1, 0), pal["shine"], thickness)
		if step % 2 == 0:
			draw_line(img, ip + Vector2i(0, 2), ip + Vector2i(1, 3), trail, 1)
	return img


# ---------------------------------------------------------------- 3×3 表情

const EYE_PATTERNS_3 := {
	"open": ["ddd", "dwd", "ddd"],
	"blink": ["...", "ddd", "..."],
	"happy": [".d.", "d.d", "..."],
	"hurt": ["d.d", ".d.", "d.d"],
	"sparkle": ["wdd", "ddd", "ddw"],
}

const EYE_PATTERNS_4 := {
	"open": [".dd.", "wddd", "dddd", ".dd."],
	"blink": ["....", "dddd", "....", "...."],
	"happy": ["....", ".dd.", "d..d", "...."],
	"hurt": ["d..d", ".dd.", "d..d", "...."],
	"sparkle": ["wddw", "dddd", "dddd", ".dd."],
}


static func pattern_table(eye_size: int) -> Dictionary:
	return EYE_PATTERNS_4 if eye_size >= 4 else EYE_PATTERNS_3


static func build_eye(pal: Dictionary, expression: String, eye_size: int = 3) -> Image:
	var table := pattern_table(eye_size)
	var img := blank(Vector2i(eye_size, eye_size))
	var rows: Array = table.get(expression, table["open"])
	for y in eye_size:
		var row: String = rows[y]
		for x in eye_size:
			var ch := row[x]
			if ch == "d":
				px(img, x, y, pal["ink"])
			elif ch == "w":
				px(img, x, y, pal["shine"])
	return img


static func build_mouth(pal: Dictionary) -> Image:
	var img := blank(Vector2i(3, 1))
	px(img, 1, 0, pal["ink"])
	return img


# ---------------------------------------------------------------- 组装

## 生成一个候选角色的全部部件。`style` 支持 `baked_outline`（候选 X 用）。
static func build_character(pal: Dictionary, plan: Dictionary, style: Dictionary) -> Dictionary:
	var baked: bool = bool(style.get("baked_outline", false))
	var parts := {
		"head": build_head(pal, plan),
		"torso": build_torso(pal, plan),
		"legs": [],
		"tail": build_tail(pal, plan),
		"scarf": build_scarf_hem(pal, plan),
		"back_hand": build_back_hand(pal, plan),
		"front_hand": build_front_hand(pal, plan),
		"weapons": [],
		"slashes": [],
		"eyes": {},
		"mouth": build_mouth(pal),
		"chain_fur": build_chain_link(pal, pal["fur"]),
		"chain_tip": build_chain_link(pal, pal["ear_in"]),
		"chain_scarf": build_chain_link(pal, pal["scarf"]),
	}
	for frame in 4:
		parts["legs"].append(build_legs(pal, plan, frame))
	for angle in 3:
		parts["weapons"].append(build_weapon(pal, plan, angle))
	for frame in 3:
		parts["slashes"].append(build_slash(pal, plan, frame))
	for expression in pattern_table(int(plan.get("eye_size", 3))):
		parts["eyes"][expression] = build_eye(pal, expression, int(plan.get("eye_size", 3)))
	if baked:
		# 候选 X：每个部件各自烘焙 1px 描边（错误做法，用于反证工程约束）。
		for key in ["head", "torso", "tail", "scarf", "back_hand", "front_hand"]:
			parts[key] = bake_outline(parts[key], pal["ink"])["image"]
		var legs_baked := []
		for frame_img in parts["legs"]:
			legs_baked.append(bake_outline(frame_img, pal["ink"])["image"])
		parts["legs"] = legs_baked
		var weapons_baked := []
		for weapon_img in parts["weapons"]:
			weapons_baked.append(bake_outline(weapon_img, pal["ink"])["image"])
		parts["weapons"] = weapons_baked
		var slashes_baked := []
		for slash_img in parts["slashes"]:
			slashes_baked.append(bake_outline(slash_img, pal["ink"])["image"])
		parts["slashes"] = slashes_baked
	parts["plan"] = plan.duplicate(true)
	parts["palette"] = pal.duplicate(true)
	parts["baked_outline"] = baked
	return parts


## 把 1px 描边烘焙进部件自身（四周先扩 `padding` px，避免裁掉）。
static func bake_outline(img: Image, color: Color, padding: int = 2) -> Dictionary:
	var out := blank(Vector2i(img.get_width() + padding * 2, img.get_height() + padding * 2))
	out.blend_rect(img, Rect2i(Vector2i.ZERO, img.get_size()), Vector2i(padding, padding))
	var src := out.duplicate()
	for y in out.get_height():
		for x in out.get_width():
			if src.get_pixel(x, y).a > 0.5:
				continue
			var touching := false
			for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + offset.x
				var ny: int = y + offset.y
				if nx < 0 or ny < 0 or nx >= src.get_width() or ny >= src.get_height():
					continue
				if src.get_pixel(nx, ny).a > 0.5:
					touching = true
					break
			if touching:
				out.set_pixel(x, y, color)
	return {"image": out, "padding": padding}


## 统一外描边（CPU 版，只在预览与无头校验里用；运行期用 d4_outline.gdshader）。
static func outline_image(img: Image, color: Color) -> Image:
	var out := img.duplicate()
	for y in img.get_height():
		for x in img.get_width():
			if img.get_pixel(x, y).a > 0.5:
				continue
			var touching := false
			for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: int = x + offset.x
				var ny: int = y + offset.y
				if nx < 0 or ny < 0 or nx >= img.get_width() or ny >= img.get_height():
					continue
				if img.get_pixel(nx, ny).a > 0.5:
					touching = true
					break
			if touching:
				out.set_pixel(x, y, color)
	return out


static func part_anchor(parts: Dictionary, key: String) -> Vector2i:
	var plan: Dictionary = parts["plan"]
	var anchor: Vector2i = plan.get(key + "_offset", Vector2i.ZERO)
	if bool(parts.get("baked_outline", false)):
		anchor += Vector2i(-2, -2)
	return anchor


## 把六层按整数偏移叠成一张 48×48（预览与无头校验用）。
static func compose(parts: Dictionary, offsets: Dictionary) -> Image:
	var canvas := blank(Vector2i(CANVAS, CANVAS))
	var order := ["tail", "scarf", "back_hand", "legs", "torso", "head", "front_hand"]
	for key in order:
		var source: Image
		if key == "legs":
			source = parts["legs"][int(offsets.get("legs_frame", 0)) % 4]
		else:
			source = parts[key]
		var at: Vector2i = part_anchor(parts, key) + Vector2i(offsets.get(key, Vector2i.ZERO))
		canvas.blend_rect(source, Rect2i(Vector2i.ZERO, source.get_size()), at)
	# 武器挂在前手层。
	var weapon: Image = parts["weapons"][int(offsets.get("weapon_angle", 0)) % 3]
	var weapon_at: Vector2i = part_anchor(parts, "weapon") + Vector2i(offsets.get("weapon", Vector2i.ZERO))
	canvas.blend_rect(weapon, Rect2i(Vector2i.ZERO, weapon.get_size()), weapon_at)
	# 刀光。
	if int(offsets.get("slash", -1)) >= 0:
		var slash: Image = parts["slashes"][int(offsets["slash"]) % 3]
		canvas.blend_rect(
			slash, Rect2i(Vector2i.ZERO, slash.get_size()), part_anchor(parts, "slash")
		)
	# 眼睛与嘴跟随头部偏移。
	var expression: String = offsets.get("expression", "open")
	var head_shift: Vector2i = Vector2i(offsets.get("head", Vector2i.ZERO))
	var eye_size := eye_size_for(parts["plan"])
	var eye_patch: Image = parts["eyes"][expression]
	for anchor in eye_anchors_for(parts["plan"]):
		canvas.blend_rect(eye_patch, Rect2i(Vector2i.ZERO, Vector2i(eye_size, eye_size)), anchor + head_shift)
	if expression == "happy" or expression == "hurt":
		canvas.blend_rect(parts["mouth"], Rect2i(Vector2i.ZERO, Vector2i(3, 1)), mouth_anchor_for(parts["plan"]) + head_shift)
	return canvas


static func eye_size_for(plan: Dictionary) -> int:
	return int(plan.get("eye_size", 3))


static func eye_anchors_for(plan: Dictionary) -> Array:
	var g := dome_geometry(plan)
	var cx: float = g["cx"]
	var rx: float = g["rx"]
	var ry: float = g["ry"]
	var cy: float = g["cy"]
	var head_offset: Vector2i = plan["head_offset"]
	var eye_size := eye_size_for(plan)
	var eye_y := int(round(cy + ry * 0.22))
	var gap := maxi(4, int(round(rx * 0.34)))
	var start_x := int(round(cx - (eye_size * 2 + gap) * 0.5))
	return [
		head_offset + Vector2i(start_x, eye_y),
		head_offset + Vector2i(start_x + eye_size + gap, eye_y),
	]


static func mouth_anchor_for(plan: Dictionary) -> Vector2i:
	var g := dome_geometry(plan)
	var head_offset: Vector2i = plan["head_offset"]
	var eye_line := int(round(float(g["cy"]) + float(g["ry"]) * 0.22))
	return head_offset + Vector2i(int(round(float(g["cx"]))) - 1, eye_line + 5)


## 纹理字节数（RGBA8 未压缩），即「原型新增的像素纹理总量」。
static func texture_bytes(parts: Dictionary) -> int:
	var total := 0
	for key in ["head", "torso", "tail", "scarf", "back_hand", "front_hand", "mouth", "chain_fur", "chain_tip", "chain_scarf"]:
		total += _image_bytes(parts[key])
	for group in ["legs", "weapons", "slashes"]:
		for img in parts[group]:
			total += _image_bytes(img)
	for expression in parts["eyes"]:
		total += _image_bytes(parts["eyes"][expression])
	return total


static func _image_bytes(img: Image) -> int:
	return img.get_width() * img.get_height() * 4


## 整数行映射缩放（挤压/拉伸用）：底边锚定，只整行丢弃或复制，
## 每个源像素仍落在一整行上，因此不会产生 mixel。
static func scale_rows(img: Image, factor: float) -> Image:
	var source_height := img.get_height()
	var target_height := maxi(2, int(round(float(source_height) * factor)))
	var out := blank(Vector2i(img.get_width(), target_height))
	for y in target_height:
		var from_bottom := float(target_height - 1 - y)
		var src_y := int(round(float(source_height - 1) - from_bottom * float(source_height - 1) / float(target_height - 1)))
		for x in img.get_width():
			out.set_pixel(x, y, img.get_pixel(x, clampi(src_y, 0, source_height - 1)))
	return out


## 3px 见方的链节，给候选 B 的 Verlet 尾巴/围巾用。
static func build_chain_link(pal: Dictionary, color: Color) -> Image:
	var img := blank(Vector2i(3, 3))
	fill_rect(img, Rect2i(0, 0, 3, 3), color)
	px(img, 0, 0, color.lightened(0.18))
	px(img, 2, 2, color.darkened(0.22))
	return img
