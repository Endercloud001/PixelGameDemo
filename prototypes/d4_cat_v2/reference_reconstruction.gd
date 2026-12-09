extends SceneTree
## 从参考图可见的原始像素网格重建静态 PNG。

const REFERENCE := "res://docs/images/neko_reference.jpg"
const OUTPUT := "res://prototypes/d4_cat_v2/neko_96.png"
const CELL_SIZE := 16
const SOURCE_CELLS := Rect2i(32, 26, 66, 77)
const DESTINATION := Vector2i(15, 9)
const SIZE := Vector2i(96, 96)
# 和炭灰背景接近、仍属于剑缘、头发、衣摆或靴口的暗格。
const DARK_DETAILS := [
	Vector2i(88, 62), Vector2i(72, 64), Vector2i(71, 67), Vector2i(73, 83), Vector2i(67, 91),
]


func _initialize() -> void:
	var source := Image.load_from_file(ProjectSettings.globalize_path(REFERENCE))
	if source == null or source.get_size() != Vector2i(2048, 2048):
		push_error("Expected the 2048×2048 neko reference.")
		quit(1)
		return
	var reconstruction := reconstruct(source)
	var status := reconstruction.save_png(OUTPUT)
	print("NEKO reconstruction %s: %s" % [reconstruction.get_used_rect(), error_string(status)])
	quit(0 if status == OK else 1)


static func reconstruct(source: Image) -> Image:
	var reconstruction := Image.create(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
	for y in SOURCE_CELLS.size.y:
		for x in SOURCE_CELLS.size.x:
			var local := Vector2i(x, y)
			var cell := SOURCE_CELLS.position + local
			var rgb := sample_cell(source, cell * CELL_SIZE)
			var lightest := maxi(rgb.x, maxi(rgb.y, rgb.z))
			var darkest := mini(rgb.x, mini(rgb.y, rgb.z))
			if lightest - darkest >= 11 or lightest >= 57 or lightest <= 32 or cell in DARK_DETAILS:
				var dest := DESTINATION + local
				reconstruction.set_pixel(dest.x, dest.y, Color8(rgb.x, rgb.y, rgb.z))
	return reconstruction


static func sample_cell(image: Image, top_left: Vector2i) -> Vector3i:
	var red := PackedInt32Array()
	var green := PackedInt32Array()
	var blue := PackedInt32Array()
	# 取格心 6×6 的中值颜色，避开 JPEG 格边渗色。
	for y in range(5, 11):
		for x in range(5, 11):
			var value := image.get_pixel(top_left.x + x, top_left.y + y)
			red.append(value.r8)
			green.append(value.g8)
			blue.append(value.b8)
	red.sort()
	green.sort()
	blue.sort()
	return Vector3i(
		roundi((red[17] + red[18]) * 0.5),
		roundi((green[17] + green[18]) * 0.5),
		roundi((blue[17] + blue[18]) * 0.5)
	)
