class_name SettlementView
extends Control

const RETURN_TICKS := 72
const BLACKOUT_TICKS := 24
const SCROLL_SPEED := 30.0

var _clip := Control.new()
var _roll := Label.new()
var _blackout := ColorRect.new()
var _anchor := Label.new()
var _stone := ColorRect.new()
var _portrait := Sprite2D.new()
var _elapsed := 0
var _duration := 0


func _ready() -> void:
	name = "Settlement"
	mouse_filter = MOUSE_FILTER_IGNORE
	_clip.name = "Clip"
	_clip.position = Vector2(40, 12)
	_clip.size = Vector2(560, 252)
	_clip.clip_contents = true
	_clip.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_clip)
	_roll.name = "Roll"
	_roll.size.x = _clip.size.x
	_roll.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_roll.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_roll.mouse_filter = MOUSE_FILTER_IGNORE
	_roll.add_theme_constant_override("line_spacing", 8)
	UiFont.apply_emphasis(_roll)
	_clip.add_child(_roll)
	_blackout.name = "Blackout"
	_blackout.size = Vector2(640, 360)
	_blackout.color = Color.BLACK
	add_child(_blackout)
	_anchor.name = "Anchor"
	_anchor.text = "归返锚石 · 返回表世界"
	_anchor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_anchor.position = Vector2(0, 210)
	_anchor.size.x = 640
	UiFont.apply_emphasis(_anchor)
	_blackout.add_child(_anchor)
	_portrait.texture_filter = TEXTURE_FILTER_NEAREST
	_blackout.add_child(_portrait)
	_stone.size = Vector2(24, 24)
	_stone.pivot_offset = _stone.size / 2
	_stone.rotation = PI / 4
	_stone.color = Color("#9de5ff")
	_blackout.add_child(_stone)
	hide()


func begin(victory: bool, report: String, portrait: Texture2D, state: RunState) -> void:
	_elapsed = 0
	_duration = BLACKOUT_TICKS if victory else RETURN_TICKS
	_blackout.show()
	_portrait.texture = portrait
	_portrait.self_modulate = CharacterSkinCatalog.ALTERNATES[state.character_id] if state.skin_id == "alternate" else Color.WHITE
	_anchor.visible = not victory
	_stone.visible = not victory
	_clip.hide()
	_roll.position.y = 72
	update_report(report)
	_animate_return(0.0)
	show()


func update_report(report: String) -> void:
	_roll.text = report
	_roll.size.y = 0


func _physics_process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	if _elapsed < _duration:
		_elapsed += 1
		_animate_return(float(_elapsed) / _duration)
		if _elapsed == _duration:
			_blackout.hide()
			_clip.show()
		return
	var bottom := minf(0.0, _clip.size.y - _roll.get_minimum_size().y - 8)
	_roll.position.y = move_toward(_roll.position.y, bottom, delta * SCROLL_SPEED)


func _animate_return(progress: float) -> void:
	if not _stone.visible:
		return
	var glow := sin(PI * progress)
	var lift := 148 * pow(progress, 3)
	_portrait.position = Vector2(320, 152 - lift)
	_portrait.modulate.a = 1.0 - progress * progress
	_stone.position = Vector2(308, 80 - lift)
	_stone.scale = Vector2.ONE * (0.6 + glow)
	_stone.modulate.a = glow
	_blackout.color = Color.BLACK.lerp(Color("#254762"), glow)
