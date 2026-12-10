extends Node2D
## 猫娘 96×96 离线烘焙图集 + 四武器解耦层运行验证场景（原型占位，640×360，zoom = 1）。
## 按键：1-8 切换动作 | W 切换四把武器叠层 | Space 暂停 | 左/右 单帧步进

const META_PATH := "res://assets/sprites/player/catgirl_96_meta.json"
const ACTION_KEYS := ["idle", "run", "stop", "attack", "jump", "land", "hurt", "knockback"]
const WEAPONS := ["longsword", "dual_blades", "bow", "staff"]

var _body_sprite: AnimatedSprite2D
var _weapon_overlay: Sprite2D
var _hud_line1: Label
var _hud_line2: Label
var _meta: Dictionary = {}
var _weapon_frames: Dictionary = {}
var _current_action_idx := 0
var _current_weapon_idx := 0
var _paused := false


func _ready() -> void:
	var loaded := SpriteMetadataLoader.load_character_sheet(META_PATH)
	if not str(loaded["error"]).is_empty():
		push_error(loaded["error"])
		return

	_meta = loaded["meta"]
	for w_id: String in WEAPONS:
		_weapon_frames[w_id] = SpriteMetadataLoader.load_weapon_overlay_frames(_meta, w_id)

	var actor_root := Node2D.new()
	actor_root.position = Vector2(320, 328) # 脚底锚定地板顶面 y=328
	add_child(actor_root)

	_body_sprite = AnimatedSprite2D.new()
	_body_sprite.sprite_frames = loaded["sprite_frames"]
	_body_sprite.centered = false
	_body_sprite.offset = loaded["pivot_offset"]
	_body_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	actor_root.add_child(_body_sprite)

	_weapon_overlay = Sprite2D.new()
	_weapon_overlay.centered = false
	_weapon_overlay.offset = loaded["pivot_offset"]
	_weapon_overlay.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_weapon_overlay.visible = false
	actor_root.add_child(_weapon_overlay)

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
		_sync_weapon_overlay()
		_update_hud()
	elif event.keycode == KEY_SPACE:
		_paused = not _paused
		if _paused:
			_body_sprite.pause()
		else:
			_body_sprite.play()
		_update_hud()
	elif event.keycode in [KEY_LEFT, KEY_RIGHT] and _paused:
		var anim := ACTION_KEYS[_current_action_idx]
		var total := _body_sprite.sprite_frames.get_frame_count(anim)
		if total > 0:
			var step := 1 if event.keycode == KEY_RIGHT else -1
			_body_sprite.frame = posmod(_body_sprite.frame + step, total)
			_sync_weapon_overlay()
			_update_hud()


func _process(_delta: float) -> void:
	_sync_weapon_overlay()


func _play_action(idx: int) -> void:
	_current_action_idx = clampi(idx, 0, ACTION_KEYS.size() - 1)
	var anim := ACTION_KEYS[_current_action_idx]
	_body_sprite.play(anim)
	_sync_weapon_overlay()
	_update_hud()


func _sync_weapon_overlay() -> void:
	if _body_sprite == null or _weapon_overlay == null:
		return
	var anim := ACTION_KEYS[_current_action_idx]
	if anim != "attack":
		_weapon_overlay.visible = false
		return
	var w_id: String = WEAPONS[_current_weapon_idx]
	var frames: Array = _weapon_frames.get(w_id, [])
	var f_idx := _body_sprite.frame
	if f_idx >= 0 and f_idx < frames.size():
		_weapon_overlay.texture = frames[f_idx]
		_weapon_overlay.visible = true
	else:
		_weapon_overlay.visible = false


func _update_hud() -> void:
	var anim := ACTION_KEYS[_current_action_idx]
	var w_id: String = WEAPONS[_current_weapon_idx]
	_hud_line1.text = "Catgirl 96x96 离线图集原型 | 动作: %s | 武器: %s | %s" % [
		anim.to_upper(), w_id, "暂停" if _paused else "播放"
	]
	_hud_line2.text = "[1-8]动作  [W]切换4武器叠层  [Space]暂停  [左右]步进"


func _draw() -> void:
	draw_rect(Rect2(0, 0, 640, 360), Color(0.086, 0.094, 0.133, 1.0), true)
	draw_rect(Rect2(0, 0, 640, 40), Color(0.063, 0.071, 0.102, 1.0), true)
	draw_line(Vector2(0, 40), Vector2(640, 40), Color(0.34, 0.51, 0.70, 1.0), 1.0)
	draw_rect(Rect2(0, 328, 640, 32), Color(0.204, 0.227, 0.282, 1.0), true)
	draw_line(Vector2(0, 328), Vector2(640, 328), Color(0.455, 0.502, 0.596, 1.0), 1.0)
