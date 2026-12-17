extends "res://prototype/stage7-readability/probe.gd"
# G2 补测专用。继承同一战斗帧，始终使用 C，绝不调用上一轮取证入口。
const DEST := "res://reports/stage7-g2-touch/"
const STATES := ["idle", "stick", "attack", "both"]
const MODES := ["base", "arrows", "core"]
var state := 0
var mode := 0
var thumbs := false
var stencil := false

func _ready() -> void:
	super._ready()
	if not batch:
		batch = true
		_capture()

func _capture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DEST))
	var count := 0
	for s in STATES.size():
		state = s
		controls._stick_center = controls.layout.joystick_center
		controls._move_touch = 0 if s & 1 else -1
		controls._stick_offset = Vector2(0.8, 0) if s & 1 else Vector2.ZERO
		controls._attack_touch = 1 if s & 2 else -1
		controls._visual.queue_redraw()
		for i in 7:
			stencil = i == 6
			mode = i / 2
			thumbs = i % 2 == 1
			var suffix: String = "marks" if stencil else MODES[mode] + ("_thumb" if thumbs else "")
			var name := "%s_%s.png" % [STATES[s], suffix]
			_refresh()
			await RenderingServer.frame_post_draw
			var frame := get_viewport().get_texture().get_image()
			if frame.get_size() != Vector2i(640, 360) or frame.save_png(DEST + name) != OK:
				get_tree().quit(2)
				return
			count += 1
	var file := FileAccess.open(DEST + "bullets.json", FileAccess.WRITE)
	file.store_string(JSON.stringify(bullets))
	file.close()
	print("C touch probe: ", count, " native 640x360 frames")
	get_tree().quit()

func _ui() -> void:
	super._ui()
	var layout := controls.layout
	var stick := layout.joystick_center
	var attack := layout.attack_button.get_center()
	if stencil:
		# 逐像素复刻项目 _draw_controls 的图标形状，红摇杆、绿攻击、蓝跳跃。
		overlay.draw_rect(Rect2(0, 0, 640, 360), Color.BLACK)
		var knob := (stick + controls._stick_offset * layout.joystick_radius * 0.65).round()
		overlay.draw_circle(knob, roundf(layout.joystick_radius * 0.28), Color.RED)
		overlay.draw_line(attack + Vector2(-14, 14), attack + Vector2(14, -14), Color.GREEN, 6)
		overlay.draw_line(attack + Vector2(-16, -2), attack + Vector2(2, 16), Color.GREEN, 4)
		var jump := layout.jump_button.get_center()
		overlay.draw_polyline(PackedVector2Array([jump + Vector2(-14, 2), jump + Vector2(0, -12), jump + Vector2(14, 2)]), Color.BLUE, 4)
		overlay.draw_line(jump + Vector2(0, -12), jump + Vector2(0, 16), Color.BLUE, 4)
		return
	if mode == 1:
		# 两处均标记从左向右，箭头及底板避开预警测量行。
		for x in [186, 414]:
			overlay.draw_rect(Rect2(x - 14, 243, 28, 21), Color("240d2c"))
			for offset in [-7, 2]:
				var p := Vector2(x + offset, 253)
				overlay.draw_polyline(PackedVector2Array([p + Vector2(-2, -6), p + Vector2(5, 0), p + Vector2(-2, 6)]), Color("fff464"), 3)
	elif mode == 2:
		overlay.draw_rect(Rect2(12, 267, 616, 3), Color("fff464"))
	if thumbs:
		# 固定双拇指压力遮罩，与按下逻辑正交，静止也测悬指。
		overlay.draw_circle((stick + controls._stick_offset * layout.joystick_radius).round(), 44, Color("090913"))
		overlay.draw_circle(attack, 44, Color("090913"))
