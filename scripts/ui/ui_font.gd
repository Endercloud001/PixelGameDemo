class_name UiFont
extends RefCounted

## 界面统一使用缝合像素字体（SIL OFL 1.1，见 assets/fonts/OFL.txt）。
##
## 项目以 viewport 模式在 320×180 逻辑分辨率渲染再整数放大，所以像素字体必须按
## 原生字号使用：10 号字体用 10，8 号字体用 8，才能保持笔画锐利。

const FONT_10: FontFile = preload("res://assets/fonts/fusion-pixel-10px-ui.ttf")
const FONT_8: FontFile = preload("res://assets/fonts/fusion-pixel-8px-ui.ttf")
const SIZE_NORMAL := 10
const SIZE_SMALL := 8


static func apply(label: Label, size: int = SIZE_NORMAL) -> void:
	label.add_theme_font_override("font", FONT_8 if size == SIZE_SMALL else FONT_10)
	label.add_theme_font_size_override("font_size", size)


## 给场景里现成的所有 Label 套用同一字号。
static func apply_tree(root: Node, size: int = SIZE_NORMAL) -> void:
	for child in root.get_children():
		if child is Label:
			apply(child, size)
		apply_tree(child, size)
