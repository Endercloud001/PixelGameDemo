extends SceneTree
## godot --headless --path . --script res://prototypes/d4_cat_v2/verify_d4_cat_v2.gd

const SHOWCASE := preload("res://prototypes/d4_cat_v2/d4_cat_v2_showcase.tscn")
const Rig := preload("res://prototypes/d4_cat_v2/cat_rig.gd")
const Art := preload("res://prototypes/d4_cat_v2/cat_art.gd")
const POSE_TICKS := 360
const EXPECTED_BANK_SIZES := [2, 1, 5, 3, 3, 3]

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_verify")


func _verify() -> void:
	var showcase := SHOWCASE.instantiate()
	root.add_child(showcase)
	showcase.set_physics_process(false)
	var camera: Camera2D = showcase.room_viewport.get_camera_2d()
	expect(camera != null and camera.zoom == Vector2(2, 2), "2x Camera2D")
	expect(showcase.room_viewport.size == Vector2i(640, 360), "640x360 combat room")
	expect(showcase.inspection.scale == Vector2(3, 3), "3x detail")
	expect(showcase.inspection.texture == showcase.warm.get_texture(), "detail reuses warm viewport")
	expect(showcase.inspection.region_enabled and showcase.inspection.region_rect == showcase.HEAD_DETAIL,
		"detail isolates head and shoulders")
	expect(showcase._warm_actor.scale == Vector2(0.5, 0.5) and showcase._silver_actor.scale == Vector2(0.5, 0.5),
		"96 source pixels map to 48 world units")
	var composed_bytes := 0
	for rig: Rig in [showcase.warm, showcase.silver]:
		check_rig(rig)
		composed_bytes += rig.texture_bytes
	expect(composed_bytes == 2 * 17 * 96 * 96 * 4, "total RGBA8 bytes for both palettes")
	check_motion(showcase.warm, showcase.silver)
	check_controls(showcase)
	showcase.free()
	for failure in failures:
		push_error(failure)
	print("D4 verify %s | layers=6+6 | frames=17/18 | rgba8_bytes=%d | motions=4 x %d ticks x 2 replays | controls=7" % [
		"PASS" if failures.is_empty() else "FAIL", composed_bytes, POSE_TICKS,
	])
	quit(0 if failures.is_empty() else 1)


func check_rig(rig: Rig) -> void:
	expect(rig.size == Vector2i(96, 96) and rig.transparent_bg, "transparent 96x96 rig")
	expect(rig.get_child_count() == Art.LAYERS.size(), "exactly six ordered part nodes")
	expect(rig.canvas_item_default_texture_filter == Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST,
		"part view uses nearest filter")
	var part_texture_bytes := 0
	var texture_count := 0
	for i in rig.get_child_count():
		var part := rig.get_child(i) as Sprite2D
		expect(part != null and part.name == Art.LAYERS[i], "part names and order")
		expect(rig._textures[i].size() == EXPECTED_BANK_SIZES[i], "bank frame count for layer %d" % i)
		for texture: ImageTexture in rig._textures[i]:
			expect(texture.get_size() == Vector2(96, 96), "part image dimensions")
			part_texture_bytes += texture.get_width() * texture.get_height() * 4
			texture_count += 1
	expect(rig.frame_count == texture_count and texture_count <= 18, "art frame budget")
	expect(rig.texture_bytes == part_texture_bytes, "per-palette RGBA8 bytes")


func check_motion(warm: Rig, silver: Rig) -> void:
	for state in Rig.Motion.values():
		var reference: Array = []
		var legs: Dictionary = {}
		var expressions: Dictionary = {}
		var swords: Dictionary = {}
		var torso_frames: Dictionary = {}
		warm.set_motion(state, 28)
		silver.set_motion(state, 28)
		var grid_aligned := true
		var palette_sync := true
		for i in POSE_TICKS:
			var signature := warm.pose_signature()
			reference.append(signature)
			palette_sync = palette_sync and signature == silver.pose_signature()
			var frames: PackedInt32Array = signature[1]
			legs[frames[2]] = true
			torso_frames[frames[3]] = true
			expressions[frames[4]] = true
			swords[frames[5]] = true
			for part: Sprite2D in warm.get_children() + silver.get_children():
				grid_aligned = grid_aligned and part.rotation == 0.0 and part.scale == Vector2.ONE
				grid_aligned = grid_aligned and part.position == part.position.round()
			warm.step()
			silver.step()
		warm.set_motion(state, 28)
		var replay_equal := true
		for i in POSE_TICKS:
			replay_equal = replay_equal and warm.pose_signature() == reference[i]
			warm.step()
		expect(palette_sync and replay_equal and grid_aligned, "replay, palette sync and integer transforms, state %d" % state)
		match state:
			Rig.Motion.IDLE:
				expect(expressions.has_all([0, 1]), "idle includes a blink")
			Rig.Motion.RUN:
				expect(legs.has_all([1, 2, 3, 4]) and legs.size() == 4, "four run strides")
			Rig.Motion.STOP:
				expect(torso_frames.has_all([0, 1, 2]), "stop compresses and extends the torso")
			Rig.Motion.ATTACK:
				expect(swords.has_all([0, 1, 2]) and expressions.has(2), "drawn sword angles and focused eyes")


func check_controls(showcase: Node) -> void:
	for i in range(4):
		var key := InputEventKey.new()
		key.keycode = showcase.KEY_COMMANDS[i]
		key.pressed = true
		showcase._input(key)
		expect(showcase.warm.motion == i and showcase.buttons[i].button_pressed, "keyboard command %d" % i)
	for i in range(4, 7):
		var touch := InputEventScreenTouch.new()
		touch.pressed = true
		touch.position = showcase.buttons[i].get_global_rect().get_center()
		showcase._input(touch)
	expect(showcase.auto_cycle and not showcase.light and not showcase.outlined, "touch cycle/background/outline")
	expect(not showcase.inspection.material.get_shader_parameter("outlined"), "detail outline shader toggle")
	showcase._switch_motion(Rig.Motion.IDLE)
	for i in showcase.AUTO_DURATIONS[0]:
		showcase._physics_process(1.0 / 60.0)
	expect(showcase.warm.motion == Rig.Motion.RUN, "automatic cycle advances from idle to run")


func expect(condition: bool, description: String) -> void:
	if not condition:
		failures.append(description)
