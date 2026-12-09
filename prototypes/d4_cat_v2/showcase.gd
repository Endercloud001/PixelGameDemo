extends Node2D

const ART := preload("res://prototypes/d4_cat_v2/neko_96.png")
const CHARCOAL := Color("#2B2B2D")
const PARCHMENT := Color("#D4BAA3")
const CAPTURE_DIR := "res://reports/d4-cat-v2-reference"

@onready var backdrop: ColorRect = $Backdrop
@onready var background_button: Button = $BackgroundButton


func _ready() -> void:
	background_button.toggled.connect(set_light_background)
	if "--capture" in OS.get_cmdline_user_args():
		_capture()


func set_light_background(enabled: bool) -> void:
	backdrop.color = PARCHMENT if enabled else CHARCOAL
	background_button.text = "恢复炭灰底" if enabled else "查看浅底"
	var scale_ink := Color("#493A3C") if enabled else Color("#CCB8AB")
	for label: Label in [$LargeLabel, $MediumLabel, $NativeLabel]:
		label.add_theme_color_override("font_color", scale_ink)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch and event.pressed:
		if background_button.get_global_rect().has_point(event.position):
			background_button.button_pressed = not background_button.button_pressed
			get_viewport().set_input_as_handled()


func _capture() -> void:
	var directory := ProjectSettings.globalize_path(CAPTURE_DIR)
	var result := DirAccess.make_dir_recursive_absolute(directory)
	if result != OK:
		push_error("Screenshot folder: " + error_string(result))
		get_tree().quit(1)
		return
	for light in [false, true]:
		background_button.button_pressed = light
		await RenderingServer.frame_post_draw
		var name := "02-light.png" if light else "01-charcoal.png"
		result = get_viewport().get_texture().get_image().save_png(directory.path_join(name))
		if result != OK:
			push_error("Screenshot " + name + ": " + error_string(result))
			get_tree().quit(1)
			return
		print("NEKO screenshot ", directory.path_join(name))
	get_tree().quit()
