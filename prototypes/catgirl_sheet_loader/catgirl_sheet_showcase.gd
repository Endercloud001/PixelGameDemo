extends Node2D
## 猫娘 96×96 无武器主体 + 四武器全帧解耦层运行验证场景（原型占位，640×360，zoom = 1）。
## 按键：1-8 切换动作 | W 切换四把武器 | V 开关武器层验证零长剑残留 | Space 暂停 | 左/右 单帧步进

const META_PATH := "res://assets/sprites/player/catgirl_96_meta.json"
const ACTION_KEYS: Array[String] = ["idle", "run", "stop", "attack", "jump", "land", "hurt", "knockback"]
const WEAPONS: Array[String] = ["longsword", "dual_blades", "bow", "staff"]

var _body_sprite: AnimatedSprite2D
var _weapon_sprite: AnimatedSprite2D
var _hud_line1: Label
var _hud_line2: Label
var _meta: Dictionary = {}
var _weapon_frames: Dictionary = {}
var _current_action_idx := 0
var _current_weapon_idx := 0
var _weapon_visible := true
var _paused := false


func _ready() -> void:
	var loaded := SpriteMetadataLoader.load_character_sheet(META_PATH)
	if not str(loaded["error"]).is_empty():
		push_error(loaded["error"])
		return

	_meta = loaded["meta"]
	for w_id: String in WEAPONS:
		_weapon_frames[w_id] = SpriteMetadataLoader.load_weapon_sprite_frames(_meta, w_id)

	var actor_root := Node2D.new()
	actor_root.position = Vector2(320, 328)
	add_child(actor_root)

	_body_sprite = AnimatedSprite2D.new()
	_body_sprite.sprite_frames = loaded["sprite_frames"]
	_body_sprite.centered = false
	_body_sprite.offset = loaded["pivot_offset"]
	_body_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	actor_root.add_child(_body_sprite)

	_weapon_sprite = AnimatedSprite2D.new()
	_weapon_sprite.sprite_frames = _weapon_frames[WEAPONS[0]]
	_weapon_sprite.centered = false
	_weapon_sprite.offset = loaded["pivot_offset"]
	_weapon_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	actor_root.add_child(_weapon_sprite)

	_hud_line1 = Label.new()
	_hud_line1.position = Vector2(10, 4)
	add_child(_hud_line1)

	_hud_line2 = Label.new()
	_hud_line2.position = Vector2(10, 21)
	add_child(_hud_line2)

	_play_action(0)


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if event.keycode >= KEY_1 and event.keycode <= KEY_8:
		_paused = false
		_play_action(event.keycode - KEY_1)
	elif event.keycode == KEY_W:
		_current_weapon_idx = (_current_weapon_idx + 1) % WEAPONS.size()
		_apply_weapon()
		_update_hud()
	elif event.keycode == KEY_V:
		_weapon_visible = not _weapon_visible
		_weapon_sprite.visible = _weapon_visible
		_update_hud()
	elif event.keycode == KEY_SPACE:
		_paused = not _paused
		if _paused:
			_body_sprite.pause()
			_weapon_sprite.pause()
		else:
			_body_sprite.play()
			_weapon_sprite.play()
		_update_hud()
	elif event.keycode in [KEY_LEFT, KEY_RIGHT] and _paused:
		var anim := ACTION_KEYS[_current_action_idx]
		var total := _body_sprite.sprite_frames.get_frame_count(anim)
		if total > 0:
			var step := 1 if event.keycode == KEY_RIGHT else -1
			var next_f := posmod(_body_sprite.frame + step, total)
			_body_sprite.frame = next_f
			_weapon_sprite.frame = next_f
			_update_hud()


func _process(_delta: float) -> void:
	if _body_sprite != null and _weapon_sprite != null:
		_weapon_sprite.frame = _body_sprite.frame
		_weapon_sprite.frame_progress = _body_sprite.frame_progress


func _play_action(idx: int) -> void:
	_current_action_idx = clampi(idx, 0, ACTION_KEYS.size() - 1)
	var anim := ACTION_KEYS[_current_action_idx]
	_body_sprite.play(anim)
	_weapon_sprite.play(anim)
	_weapon_sprite.frame = _body_sprite.frame
	_update_hud()


func _apply_weapon() -> void:
	var w_id: String = WEAPONS[_current_weapon_idx]
	var cur_anim := ACTION_KEYS[_current_action_idx]
	var cur_frame := _body_sprite.frame
	var cur_prog := _body_sprite.frame_progress
	_weapon_sprite.sprite_frames = _weapon_frames[w_id]
	if _paused:
		_weapon_sprite.animation = cur_anim
	else:
		_weapon_sprite.play(cur_anim)
	_weapon_sprite.frame = cur_frame
	_weapon_sprite.frame_progress = cur_prog


func _update_hud() -> void:
	var anim := ACTION_KEYS[_current_action_idx]
	var w_id: String = WEAPONS[_current_weapon_idx]
	_hud_line1.text = "Catgirl 无武器主体原型 | 动作:%s | 武器:%s(%s) | %s" % [
		anim.to_upper(), w_id, "开" if _weapon_visible else "关", "暂停" if _paused else "播放"
	]
	_hud_line2.text = "[1-8]动作 [W]切4武器 [V]开关武器层 [Space]暂停 [左右]步进"


func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 360), Color(0.086, 0.094, 0.133, 1.0), true)
	draw_rect(Rect2(0, 0, 640, 40), Color(0.063, 0.071, 0.102, 1.0), true)
	draw_line(Vector2(0, 40), Vector2(640, 40), Color(0.34, 0.51, 0.70, 1.0), 1.0)
	draw_rect(Rect2(0, 328, 640, 32), Color(0.204, 0.227, 0.282, 1.0), true)
	draw_line(Vector2(0, 328), Vector2(640, 328), Color(0.455, 0.502, 0.596, 1.0), 1.0)
