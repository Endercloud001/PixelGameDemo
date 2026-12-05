extends GdUnitTestSuite

const MAIN_SCENE := "res://scenes/rooms/room_01.tscn"


func _setting(key: String) -> Variant:
	return ProjectSettings.get_setting(key)


func test_main_scene_is_the_room() -> void:
	assert_str(str(_setting("application/run/main_scene"))).is_equal(MAIN_SCENE)


func test_viewport_is_320_by_180() -> void:
	assert_int(int(_setting("display/window/size/viewport_width"))).is_equal(320)
	assert_int(int(_setting("display/window/size/viewport_height"))).is_equal(180)


func test_window_defaults_to_three_times_scale() -> void:
	assert_int(int(_setting("display/window/size/window_width_override"))).is_equal(960)
	assert_int(int(_setting("display/window/size/window_height_override"))).is_equal(540)


func test_stretch_keeps_pixels_crisp() -> void:
	assert_str(str(_setting("display/window/stretch/mode"))).is_equal("viewport")
	assert_str(str(_setting("display/window/stretch/aspect"))).is_equal("keep")
	assert_str(str(_setting("display/window/stretch/scale_mode"))).is_equal("integer")
	assert_int(int(_setting("rendering/textures/canvas_textures/default_texture_filter"))).is_equal(0)


func test_rendering_backend_is_compatibility() -> void:
	assert_str(str(_setting("rendering/renderer/rendering_method"))).is_equal("gl_compatibility")
	assert_str(str(_setting("rendering/renderer/rendering_method.mobile"))).is_equal("gl_compatibility")


func test_physics_tick_is_60_hz() -> void:
	assert_int(int(_setting("physics/common/physics_ticks_per_second"))).is_equal(60)


func test_vsync_is_enabled() -> void:
	assert_int(int(_setting("display/window/vsync/vsync_mode"))).is_equal(1)
