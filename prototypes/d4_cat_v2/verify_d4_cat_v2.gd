extends SceneTree

const Showcase := preload("res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn")
const Rebuild := preload("res://prototypes/d4_cat_v2/reference_reconstruction.gd")


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	var scene := Showcase.instantiate()
	root.add_child(scene)
	var image: Image = scene.ART.get_image()
	var reference := Image.load_from_file(ProjectSettings.globalize_path(Rebuild.REFERENCE))
	var source_png := Image.load_from_file(ProjectSettings.globalize_path(Rebuild.OUTPUT))
	var approved_bounds := Rect2i(15, 9, 66, 77)
	var failures: Array[String] = []
	if image.get_size() != Vector2i(96, 96) or image.get_used_rect() != approved_bounds:
		failures.append("Unexpected canvas or silhouette bounds.")
	if reference == null or source_png == null or source_png.get_data() != Rebuild.reconstruct(reference).get_data():
		failures.append("The checked-in sprite differs from the reference grid reconstruction.")
	elif not same_visible_pixels(source_png, image):
		failures.append("The imported sprite differs from the visible pixels of the PNG.")
	for pair in [["FullView", 3], ["MediumView", 2], ["NativeView", 1]]:
		var sprite := scene.get_node(pair[0]) as Sprite2D
		var factor: int = pair[1]
		if sprite.texture != scene.ART or sprite.scale != Vector2(factor, factor):
			failures.append("Incorrect sprite scale or shared texture for " + str(pair[0]))
		if sprite.texture_filter != CanvasItem.TEXTURE_FILTER_NEAREST or sprite.position != sprite.position.round():
			failures.append("Non-pixel-aligned viewing transforms.")
	scene.background_button.button_pressed = true
	if scene.backdrop.color != scene.PARCHMENT:
		failures.append("Light backdrop toggle failed.")
	scene.background_button.button_pressed = false
	if scene.backdrop.color != scene.CHARCOAL:
		failures.append("Charcoal backdrop toggle failed.")
	scene.free()
	for failure in failures:
		push_error(failure)
	print("NEKO verify %s | RGBA8 96×96 | artwork 66×77 | 1×, 2×, 3× nearest | reference grid match" % [
		"PASS" if failures.is_empty() else "FAIL",
	])
	quit(0 if failures.is_empty() else 1)


func same_visible_pixels(expected: Image, actual: Image) -> bool:
	if expected.get_size() != actual.get_size():
		return false
	for y in expected.get_height():
		for x in expected.get_width():
			var pixel := expected.get_pixel(x, y)
			var rendered := actual.get_pixel(x, y)
			if pixel.a != rendered.a or (pixel.a > 0.0 and pixel != rendered):
				return false
	return true
