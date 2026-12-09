extends SubViewport
## 固定以 60 Hz 步进，状态与种子足以重放整条部件序列。

const Art := preload("res://prototypes/d4_cat_v2/cat_art.gd")
const OUTLINE_SHADER := preload("res://prototypes/d4_cat_v2/outline.gdshader")

enum Motion { IDLE, RUN, STOP, ATTACK }
const RUN_LIFT := [0, -2, 0, -2]
const RUN_ARMS := [Vector2i(-2, 0), Vector2i(-1, -1), Vector2i(2, -1), Vector2i(0, -2)]

var frame_count := 0
var texture_bytes := 0
var motion := Motion.IDLE
var tick := 0
var _next_blink := 0
var _rng := RandomNumberGenerator.new()
var _layers: Array[Sprite2D] = []
var _textures: Array
var _material: ShaderMaterial
var _indices := PackedInt32Array()


func _init(silver: bool) -> void:
	size = Art.SIZE
	transparent_bg = true
	disable_3d = true
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	var bank := Art.build(silver)
	_textures = bank.textures
	frame_count = bank.frames
	texture_bytes = bank.bytes
	for layer_name: String in Art.LAYERS:
		var sprite := Sprite2D.new()
		sprite.name = layer_name
		sprite.centered = false
		add_child(sprite)
		_layers.append(sprite)
	_indices.resize(_layers.size())
	_material = ShaderMaterial.new()
	_material.shader = OUTLINE_SHADER
	_material.set_shader_parameter("edge_color", Art.OUTLINE)
	set_motion(Motion.IDLE)


func make_view(scale_factor: float) -> Sprite2D:
	var view := Sprite2D.new()
	view.texture = get_texture()
	view.centered = false
	view.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	view.scale = Vector2.ONE * scale_factor
	view.material = _material
	return view


func set_outline(enabled: bool) -> void:
	_material.set_shader_parameter("outlined", enabled)


func set_motion(next: Motion, seed_value: int = 28) -> void:
	motion = next
	tick = 0
	_rng.seed = seed_value
	_next_blink = _rng.randi_range(85, 212)
	_apply_pose()


func step() -> void:
	tick += 1
	if motion == Motion.IDLE and tick == _next_blink + 6:
		_next_blink = tick + _rng.randi_range(100, 236)
	_apply_pose()


func pose_signature() -> Array:
	var signature: Array = [motion, _indices.duplicate()]
	for layer: Sprite2D in _layers:
		signature.append(layer.position)
	return signature


func _piece(layer: int, frame: int, offset := Vector2i.ZERO) -> void:
	var sprite := _layers[layer]
	var texture: ImageTexture = _textures[layer][frame]
	if sprite.texture != texture:
		sprite.texture = texture
	sprite.position = Vector2(offset * Art.PIXELS_PER_WORLD_UNIT)
	_indices[layer] = frame


@warning_ignore("integer_division")
func _apply_pose() -> void:
	var tail := (tick / 24) % 2
	var legs := 0
	var torso := 0
	var expression := 0
	var sword := 0
	var head_offset := Vector2i(0, ((tick + 22) / 24) % 2)
	var body_offset := Vector2i(0, (tick / 24) % 2)
	var rear_offset := body_offset
	var front_offset := body_offset
	match motion:
		Motion.IDLE:
			if tick >= _next_blink:
				expression = 1
		Motion.RUN:
			var stride := (tick / 7) % 4
			tail = 1 if stride == 0 or stride == 1 else 0
			legs = stride + 1
			body_offset = Vector2i(1, RUN_LIFT[stride])
			head_offset = body_offset + Vector2i(1, 0)
			rear_offset = RUN_ARMS[stride]
			front_offset = RUN_ARMS[(stride + 2) % 4]
			front_offset.x = mini(front_offset.x, 1)
		Motion.STOP:
			tail = 1 if tick < 9 else 0
			expression = 2 if tick < 9 else 0
			if tick < 8:
				torso = 1
				head_offset = Vector2i(2, 1)
				body_offset = Vector2i(1, 0)
				rear_offset = Vector2i(-2, 0)
				front_offset = Vector2i(1, 1)
			elif tick < 15:
				torso = 2
				head_offset = Vector2i(0, -1)
				body_offset = Vector2i.ZERO
				rear_offset = Vector2i.ZERO
				front_offset = Vector2i(0, -1)
			else:
				head_offset = Vector2i.ZERO
				body_offset = Vector2i.ZERO
				rear_offset = Vector2i.ZERO
				front_offset = Vector2i.ZERO
		Motion.ATTACK:
			tail = 1 if tick < 20 else 0
			expression = 2 if tick < 27 else 0
			if tick < 10:
				sword = 1
				torso = 1
				head_offset = Vector2i(-1, 1)
				body_offset = Vector2i(-1, 0)
				rear_offset = Vector2i(2, 0)
				front_offset = Vector2i(-1, 0)
			elif tick < 17:
				# 同一着力姿势停留七 tick，刀光随预绘剑帧出现。
				sword = 2
				torso = 2
				head_offset = Vector2i(2, -1)
				body_offset = Vector2i(1, 0)
				rear_offset = Vector2i(-3, 0)
				front_offset = Vector2i.ZERO
			else:
				head_offset = Vector2i.ZERO
				body_offset = Vector2i.ZERO
				rear_offset = Vector2i.ZERO
				front_offset = Vector2i.ZERO
	_piece(0, tail)
	_piece(1, 0, rear_offset + Vector2i(-1, 0))
	_piece(2, legs, Vector2i(-1, 0))
	_piece(3, torso, body_offset + Vector2i(-1, 0))
	_piece(4, expression, head_offset)
	_piece(5, sword, front_offset + Vector2i(-2, 0))
