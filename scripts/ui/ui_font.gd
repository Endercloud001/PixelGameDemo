class_name UiFont
extends RefCounted

## 寒蝉点阵体按原生 16px 栅格绘制，许可见 assets/fonts/chill-bitmap-OFL.txt。
const FONT: FontFile = preload("res://assets/fonts/chill-bitmap-16px-ui.ttf")
const SIZE_NORMAL := 16
const EMPHASIS_COLOR := Color("#ffe8a3")
const SHADOW_COLOR := Color("#19141f")


static func apply(control: Control) -> void:
	control.add_theme_font_override("font", FONT)
	control.add_theme_font_size_override("font_size", SIZE_NORMAL)


static func apply_emphasis(label: Label, color: Color = EMPHASIS_COLOR) -> void:
	apply(label)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", SHADOW_COLOR)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	label.add_theme_constant_override("shadow_outline_size", 0)


static func apply_tree(root: Node) -> void:
	if root is Label or root is Button or root is LineEdit:
		apply(root)
	for child in root.get_children():
		apply_tree(child)
