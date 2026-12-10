extends SceneTree

const Showcase := preload("res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn")
const Rebuild := preload("res://prototypes/d4_cat_v2/reference_reconstruction.gd")
const MotionBank := preload("res://prototypes/d4_cat_v2/cat_motion.gd")
const HEAD := Rect2i(24, 9, 42, 34)
const EYES := [Rect2i(41, 32, 9, 6), Rect2i(54, 32, 5, 6)]
const EXPECTED_POSES := 27


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	var scene := Showcase.instantiate()
	root.add_child(scene)
	scene.set_physics_process(false)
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
	check_motion(scene, image, failures)
	scene.free()
	for failure in failures:
		push_error(failure)
	print("NEKO verify %s | 96×96 | exact idle | %d poses | %d actions | head preserved | articulation" % [
		"PASS" if failures.is_empty() else "FAIL",
		EXPECTED_POSES,
		MotionBank.Motion.size(),
	])
	quit(0 if failures.is_empty() else 1)


func check_motion(scene: Node, approved: Image, failures: Array[String]) -> void:
	var bank: MotionBank = scene._motion
	if bank.frames.size() != EXPECTED_POSES or bank.frames[0] != scene.ART:
		failures.append("Unexpected pose count or idle no longer uses the original asset.")
	var distinct: Dictionary = {}
	for i in bank.frames.size():
		var actual := bank.frames[i].get_image()
		distinct[actual.get_data()] = true
		if actual.get_size() != Vector2i(96, 96):
			failures.append("Pose %d has an incorrect canvas." % i)
		var offset := bank.frame_offsets[i]
		var matches := true
		for y in range(HEAD.position.y, HEAD.end.y):
			for x in range(HEAD.position.x, HEAD.end.x):
				var original := approved.get_pixel(x, y)
				var point := Vector2i(x, y)
				if original.a == 0.0 or (i == 2 and (EYES[0].has_point(point) or EYES[1].has_point(point))):
					continue
				matches = matches and original == actual.get_pixelv(point + offset)
		if not matches:
			failures.append("Pose %d overwrites the approved head." % i)
	if distinct.size() != bank.frames.size():
		failures.append("Expected every authored pose to differ visually.")
	for action in MotionBank.Motion.values():
		var key := InputEventKey.new()
		key.keycode = scene.ACTION_KEYS[action]
		key.pressed = true
		scene._input(key)
		if not scene._buttons[action].button_pressed:
			failures.append("Keyboard did not select action %d." % action)
		var used: Dictionary = {}
		var torso_poses: Dictionary = {}
		var rear_arm_poses: Dictionary = {}
		for tick in MotionBank.duration(action):
			var index := MotionBank.frame_at(action, tick)
			if not used.has(index):
				var image := bank.frames[index].get_image()
				var offset := bank.frame_offsets[index]
				var torso := Rect2i(Vector2i(40, 51) + offset, Vector2i(10, 15))
				var rear_arm := Rect2i(Vector2i(26, 52) + offset, Vector2i(14, 12))
				torso_poses[image.get_region(torso).get_data()] = true
				rear_arm_poses[image.get_region(rear_arm).get_data()] = true
			used[index] = true
			for view: Sprite2D in scene._views:
				if view.texture != bank.frames[index]:
					failures.append("Preview views lost sync at action %d tick %d." % [action, tick])
					break
			scene._physics_process(1.0 / 60.0)
		if used.size() < 3:
			failures.append("Action %d does not play multiple unique poses." % action)
		if action in [MotionBank.Motion.RUN, MotionBank.Motion.ATTACK] and torso_poses.size() < 4:
			failures.append("Action %d lacks torso articulation after subtracting head translation." % action)
		if action in [MotionBank.Motion.RUN, MotionBank.Motion.ATTACK] and rear_arm_poses.size() < 4:
			failures.append("Action %d lacks rear arm articulation after subtracting head translation." % action)
		var expected_action: int = MotionBank.Motion.IDLE if action >= MotionBank.Motion.STOP else action
		if scene._action != expected_action or scene._tick != 0:
			failures.append("Action %d did not loop or return to idle." % action)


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
