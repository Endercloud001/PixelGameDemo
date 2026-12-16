class_name UiThemeCatalog
extends RefCounted

const IDS := ["theme_a", "theme_b", "theme_c"]
const NAMES := ["羊皮星图手记", "清透暖木绘本", "极简暗夜金线"]
const DEFAULT := "theme_c"
# 底色、卡片、装帧、正文、卡片文字
const COLORS := {
	"theme_a": ["182944", "f1dfb9", "ce965e", "fff0ca", "362419"],
	"theme_b": ["fff3d8", "f5d6a4", "815238", "472f24", "472f24"],
	"theme_c": ["141d30f5", "243249", "e5c98d", "fff5dc", "ffffff"],
}


static func get_theme(theme_id: String) -> Theme:
	var palette: Array = COLORS.get(theme_id, COLORS[DEFAULT])
	var result := Theme.new()
	result.default_font = UiFont.FONT
	result.default_font_size = UiFont.SIZE_NORMAL
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color(palette[0])
	panel.border_color = Color(palette[2])
	panel.set_border_width_all(1)
	result.set_stylebox("panel", "Panel", panel)
	result.set_color("font_color", "Label", Color(palette[3]))
	for state in ["normal", "hover", "pressed", "focus", "hover_pressed"]:
		var card := panel.duplicate() as StyleBoxFlat
		card.bg_color = Color(palette[1])
		if state == "focus":
			card.draw_center = false
			card.border_color = Color(palette[4])
		elif state != "normal":
			card.bg_color = card.bg_color.lerp(Color(palette[2]), 0.35)
		result.set_stylebox(state, "Button", card)
		var key := "font_color" if state == "normal" else "font_%s_color" % state
		result.set_color(key, "Button", Color(palette[4]))
	return result


static func apply_theme(root: Node, theme_id: String) -> void:
	if root is Control:
		root.theme = get_theme(theme_id)
	else:
		for child in root.get_children():
			apply_theme(child, theme_id)
