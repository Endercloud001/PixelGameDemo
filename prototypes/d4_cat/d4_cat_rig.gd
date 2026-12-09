class_name D4CatRig
extends Node2D

## D4 六层部件猫的装配体：6 个层节点 + 一层特效。
##
## 层（自底向上，命名与构想 §4 的部件分层一一对应）：
##   TailScarf      1. 尾巴 + 围巾下摆
##   BackHand       2. 后手
##   Legs           3. 腿部（双腿合并的 4 帧极简序列）
##   Torso          4. 躯干（角色基准点）
##   Head           5. 头部（头 + 耳，表情是叠加的 3×3 / 4×4 小贴图）
##   FrontHandWeapon 6. 前手 + 武器
##
## 动画默认全部由**整数像素偏移表**驱动；只有候选 B 额外启用两类强化：
##  - 尾巴/围巾改用 3–4 节点整数对齐 Verlet 链；
##  - 停步/挥砍的 0.08–0.15 秒挤压拉伸（整行映射缩放，仍不产生 mixel）。

const LAYERS := ["TailScarf", "BackHand", "Legs", "Torso", "Head", "FrontHandWeapon"]

## 单动作关键帧预算：每动作 ≤ 3 张、6 个动作合计 ≤ 18 张（本原型只做 4 个动作）。
const KEYFRAMES := {"idle": 1, "run": 4, "stop": 1, "attack": 2}

const IDLE_LOOP := 96
const RUN_LOOP := 32
const STOP_TICKS := 20
const ATTACK_TICKS := 26

## 待机呼吸：每 0.4 秒（24 tick）下沉 1px，头部延迟 2 tick。
const IDLE_SWAY := [Vector2i(0, 0), Vector2i(1, -1), Vector2i(0, -2), Vector2i(-1, -1)]
const IDLE_SCARF := [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(-1, 1), Vector2i(0, 1)]
const RUN_BOB := [0, 1, 0, -1]
const RUN_ARM := [0, -1, 0, 1]
const WEAPON_ROTATION_DEG := [0.0, -34.0, 22.0]

var parts: Dictionary
var plan: Dictionary
var style: Dictionary
var candidate_id := "A"

var state := "idle"
var tick := 0

var _layers: Dictionary = {}
var _sprites: Dictionary = {}
var _squash: Dictionary = {}
var _texture_cache: Dictionary = {}
var _tail_chain: D4CatVerlet
var _scarf_chain: D4CatVerlet
var _weapon_grip_offset := Vector2.ZERO
var _layer_root: Node2D


func setup(parts_in: Dictionary, candidate: String, style_in: Dictionary) -> void:
	parts = parts_in
	plan = parts["plan"]
	style = style_in
	candidate_id = candidate
	name = "Rig_" + candidate
	_build_layers()
	_build_squash_variants()
	if _uses_verlet():
		_build_verlet()
	_apply_pose(pose_at(state, 0))


func _uses_verlet() -> bool:
	return bool(style.get("verlet", false))


func _uses_squash() -> bool:
	return bool(style.get("squash", false))


func _rotate_weapon() -> bool:
	return bool(style.get("code_rotate_weapon", false))


func _tex(image: Image) -> ImageTexture:
	var key := image.get_instance_id()
	if not _texture_cache.has(key):
		_texture_cache[key] = ImageTexture.create_from_image(image)
	return _texture_cache[key]


# ---------------------------------------------------------------- 建树

func _new_layer(layer_name: String) -> Node2D:
	var node := Node2D.new()
	node.name = layer_name
	_layers[layer_name] = node
	return node


func _new_sprite(parent: Node2D, key: String, image: Image, at: Vector2, centered: bool = false) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.name = key
	sprite.texture = _tex(image)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.centered = centered
	sprite.position = at
	parent.add_child(sprite)
	_sprites[key] = sprite
	return sprite


func _build_layers() -> void:
	_layer_root = Node2D.new()
	_layer_root.name = "Layers"
	add_child(_layer_root)
	# 6 层按构想 §4 的顺序自底向上挂到 Layers 下，Fx 永远压在最上面。
	var tail := _new_layer("TailScarf")
	var back := _new_layer("BackHand")
	var legs := _new_layer("Legs")
	var torso := _new_layer("Torso")
	var head := _new_layer("Head")
	var front := _new_layer("FrontHandWeapon")
	for layer in [tail, back, legs, torso, head, front]:
		_layer_root.add_child(layer)

	_new_sprite(tail, "tail", parts["tail"], Vector2(D4CatArt.part_anchor(parts, "tail")))
	_new_sprite(tail, "scarf", parts["scarf"], Vector2(D4CatArt.part_anchor(parts, "scarf")))
	_new_sprite(back, "back_hand", parts["back_hand"], Vector2(D4CatArt.part_anchor(parts, "back_hand")))
	_new_sprite(legs, "legs", parts["legs"][0], Vector2(D4CatArt.part_anchor(parts, "legs")))
	_new_sprite(torso, "torso", parts["torso"], Vector2(D4CatArt.part_anchor(parts, "torso")))
	_new_sprite(head, "head", parts["head"], Vector2(D4CatArt.part_anchor(parts, "head")))
	var anchors := D4CatArt.eye_anchors_for(plan)
	_new_sprite(head, "eye_left", parts["eyes"]["open"], Vector2(anchors[0]))
	_new_sprite(head, "eye_right", parts["eyes"]["open"], Vector2(anchors[1]))
	_new_sprite(head, "mouth", parts["mouth"], Vector2(D4CatArt.mouth_anchor_for(plan)))
	_new_sprite(front, "front_hand", parts["front_hand"], Vector2(D4CatArt.part_anchor(parts, "front_hand")))

	# 武器绕握把旋转，枢轴必须落在前手上；X 用代码旋转（mixel 反例）。
	var weapon_image: Image = parts["weapons"][0]
	var grip := Vector2(5.0, float(weapon_image.get_height()) - 3.0)
	_weapon_grip_offset = Vector2(weapon_image.get_size()) * 0.5 - grip
	var weapon_at := Vector2(D4CatArt.part_anchor(parts, "weapon")) + grip
	var weapon := _new_sprite(front, "weapon", weapon_image, weapon_at, true)
	weapon.offset = _weapon_grip_offset

	var fx := Node2D.new()
	fx.name = "Fx"
	_layer_root.add_child(fx)
	_layers["Fx"] = fx
	var slash := _new_sprite(fx, "slash", parts["slashes"][0], Vector2(D4CatArt.part_anchor(parts, "slash")))
	slash.visible = false


func _build_squash_variants() -> void:
	if not _uses_squash():
		return
	for tag in ["squash", "stretch"]:
		var factor := 0.85 if tag == "squash" else 1.08
		_squash[tag] = {
			"head": D4CatArt.scale_rows(parts["head"], factor),
			"torso": D4CatArt.scale_rows(parts["torso"], factor),
		}


func _build_verlet() -> void:
	var tail_anchor: Vector2i = D4CatArt.part_anchor(parts, "tail")
	var scarf_anchor: Vector2i = D4CatArt.part_anchor(parts, "scarf")
	_tail_chain = D4CatVerlet.new()
	_tail_chain.setup(
		Vector2(tail_anchor + Vector2i(0, 17)),
		[Vector2(3, -1), Vector2(3, -2), Vector2(2, -3), Vector2(1, -3)],
		3.0
	)
	_scarf_chain = D4CatVerlet.new()
	_scarf_chain.setup(
		Vector2(scarf_anchor + Vector2i(18, 5)),
		[Vector2(-3, 1), Vector2(-4, 1), Vector2(-4, 2), Vector2(-3, 2)],
		3.2
	)
	_sprites["tail"].visible = false
	_sprites["scarf"].visible = false
	for index in 4:
		_new_sprite(
			_layers["TailScarf"],
			"tail_node_%d" % index,
			parts["chain_tip"] if index == 3 else parts["chain_fur"],
			Vector2.ZERO
		)
	for index in 4:
		_new_sprite(_layers["TailScarf"], "scarf_node_%d" % index, parts["chain_scarf"], Vector2.ZERO)


# ---------------------------------------------------------------- 姿态

func set_state(next_state: String) -> void:
	if not KEYFRAMES.has(next_state):
		return
	state = next_state
	tick = 0
	_apply_pose(pose_at(state, 0))


func advance(count: int = 1) -> void:
	tick += count
	_apply_pose(pose_at(state, tick))


## 确定性步进：不依赖 `_process`，同一 tick 序列必得同一姿态。
func step_deterministic(count: int) -> void:
	tick += count
	_apply_pose(pose_at(state, tick))


func current_pose() -> Dictionary:
	return pose_at(state, tick)


## 纯函数：给定状态与 tick 返回整数像素姿态，不含随机数。
func pose_at(state_name: String, at_tick: int) -> Dictionary:
	var pose := {
		"tail": Vector2i.ZERO,
		"scarf": Vector2i.ZERO,
		"back_hand": Vector2i.ZERO,
		"legs_frame": 0,
		"torso": Vector2i.ZERO,
		"head": Vector2i.ZERO,
		"front_hand": Vector2i.ZERO,
		"weapon": Vector2i.ZERO,
		"weapon_angle": 0,
		"slash": -1,
		"expression": "open",
		"squash": "",
	}
	match state_name:
		"idle":
			_pose_idle(pose, at_tick)
		"run":
			_pose_run(pose, at_tick)
		"stop":
			_pose_stop(pose, at_tick)
		"attack":
			_pose_attack(pose, at_tick)
	return pose


func _pose_idle(pose: Dictionary, at_tick: int) -> void:
	var phase := at_tick % IDLE_LOOP
	var breathe := 1 if phase >= 24 and phase < 48 else 0
	var head_breathe := 1 if phase >= 26 and phase < 50 else 0
	pose["torso"] = Vector2i(0, breathe)
	pose["back_hand"] = Vector2i(0, breathe)
	pose["front_hand"] = Vector2i(0, breathe)
	pose["head"] = Vector2i(0, head_breathe)
	pose["tail"] = IDLE_SWAY[(at_tick / 12) % 4]
	pose["scarf"] = IDLE_SCARF[(at_tick / 12) % 4]
	pose["expression"] = _idle_expression(at_tick)


func _idle_expression(at_tick: int) -> String:
	var period := 96 if _uses_verlet() else 132
	var phase := at_tick % period
	if phase < 4:
		return "blink"
	if _uses_verlet() and phase >= 60 and phase < 68:
		return "happy"
	return "open"


func _pose_run(pose: Dictionary, at_tick: int) -> void:
	var frame := (at_tick / 8) % 4
	pose["legs_frame"] = frame
	var bob: int = RUN_BOB[frame]
	var lagged: int = RUN_BOB[(frame + 3) % 4]
	pose["torso"] = Vector2i(1, bob)
	pose["head"] = Vector2i(1, lagged)
	pose["back_hand"] = Vector2i(0, RUN_ARM[frame])
	pose["front_hand"] = Vector2i(0, -RUN_ARM[frame])
	pose["weapon"] = pose["front_hand"]
	pose["tail"] = Vector2i(-1, -1 + bob)
	pose["scarf"] = Vector2i(-1, -bob)
	pose["expression"] = "open"


func _pose_stop(pose: Dictionary, at_tick: int) -> void:
	var phase := at_tick
	pose["legs_frame"] = 1
	if phase < 3:
		pose["torso"] = Vector2i(-1, 1)
		pose["head"] = Vector2i(-1, 2)
		pose["back_hand"] = Vector2i(0, 1)
		pose["front_hand"] = Vector2i(0, 1)
		pose["squash"] = "squash"
	elif phase < 8:
		pose["torso"] = Vector2i(-1, 0)
		pose["head"] = Vector2i(-1, 1)
		pose["squash"] = "squash"
	elif phase < STOP_TICKS:
		pose["head"] = Vector2i(0, 1)
	else:
		_pose_idle(pose, at_tick)
		return
	pose["tail"] = Vector2i(-2, -1)
	pose["scarf"] = Vector2i(-2, 1)
	pose["weapon"] = pose["front_hand"]


func _pose_attack(pose: Dictionary, at_tick: int) -> void:
	var phase := at_tick
	pose["legs_frame"] = 0
	if phase < 6:
		# 蓄力：重心后压，武器上扬。
		pose["weapon_angle"] = 0
		pose["torso"] = Vector2i(-1, 0)
		pose["head"] = Vector2i(-1, 0)
		pose["front_hand"] = Vector2i(0, -1)
		pose["expression"] = "open"
	elif phase < 9:
		# 挥砍：整体前冲 2px。
		pose["weapon_angle"] = 1
		pose["torso"] = Vector2i(2, 0)
		pose["head"] = Vector2i(2, 0)
		pose["front_hand"] = Vector2i(1, 1)
		pose["slash"] = 0
		pose["expression"] = "sparkle" if _uses_verlet() else "open"
		pose["squash"] = "stretch"
	elif phase < 14:
		# 1–2 帧定格 + 刀光推进。
		pose["weapon_angle"] = 1
		pose["torso"] = Vector2i(2, 0)
		pose["head"] = Vector2i(2, 0)
		pose["front_hand"] = Vector2i(1, 1)
		pose["slash"] = 1 if phase < 11 else 2
		pose["expression"] = "sparkle" if _uses_verlet() else "open"
	elif phase < ATTACK_TICKS:
		pose["weapon_angle"] = 2
		pose["torso"] = Vector2i(1, 0)
		pose["head"] = Vector2i(1, 0)
		pose["front_hand"] = Vector2i(0, 0)
		pose["expression"] = "open"
	else:
		_pose_idle(pose, at_tick)
		return
	pose["tail"] = Vector2i(-2, -1)
	pose["scarf"] = Vector2i(-2, 0)
	pose["weapon"] = pose["front_hand"]


# ---------------------------------------------------------------- 应用姿态

func _apply_pose(pose: Dictionary) -> void:
	if _sprites.is_empty():
		return
	var head_shift: Vector2i = pose["head"]
	var torso_shift: Vector2i = pose["torso"]
	var squash_tag: String = pose["squash"]
	if squash_tag != "" and _squash.has(squash_tag):
		var head_image: Image = _squash[squash_tag]["head"]
		var torso_image: Image = _squash[squash_tag]["torso"]
		var torso_delta: int = parts["torso"].get_height() - torso_image.get_height()
		var head_delta: int = parts["head"].get_height() - head_image.get_height()
		# 底边锚定的整行缩放：躯干从髋部压，头随躯干下移，因此头再减自身压缩量。
		torso_shift += Vector2i(0, torso_delta)
		head_shift += Vector2i(0, torso_delta + head_delta)
		_sprites["torso"].texture = _tex(torso_image)
		_sprites["head"].texture = _tex(head_image)
	elif _squash.has("squash"):
		_sprites["torso"].texture = _tex(parts["torso"])
		_sprites["head"].texture = _tex(parts["head"])

	_sprites["legs"].texture = _tex(parts["legs"][int(pose["legs_frame"]) % 4])
	_sprites["torso"].position = Vector2(D4CatArt.part_anchor(parts, "torso") + torso_shift)
	_sprites["head"].position = Vector2(D4CatArt.part_anchor(parts, "head") + head_shift)
	_sprites["back_hand"].position = Vector2(
		D4CatArt.part_anchor(parts, "back_hand") + Vector2i(pose["back_hand"]) + Vector2i(torso_shift.x, 0)
	)
	_sprites["front_hand"].position = Vector2(
		D4CatArt.part_anchor(parts, "front_hand") + Vector2i(pose["front_hand"]) + torso_shift
	)

	# 表情：头动，眼睛跟着头动。
	var expression: String = pose["expression"]
	var eye_anchors := D4CatArt.eye_anchors_for(plan)
	_sprites["eye_left"].texture = _tex(parts["eyes"][expression])
	_sprites["eye_right"].texture = _sprites["eye_left"].texture
	_sprites["eye_left"].position = Vector2(Vector2i(eye_anchors[0]) + head_shift)
	_sprites["eye_right"].position = Vector2(Vector2i(eye_anchors[1]) + head_shift)
	_sprites["mouth"].position = Vector2(D4CatArt.mouth_anchor_for(plan) + head_shift)
	_sprites["mouth"].visible = expression == "happy" or expression == "hurt"

	# 尾巴与围巾。
	if _uses_verlet():
		var tail_root: Vector2i = D4CatArt.part_anchor(parts, "tail") + Vector2i(pose["tail"])
		_tail_chain.step(Vector2(tail_root) + Vector2(0, 17))
		var scarf_anchor: Vector2i = D4CatArt.part_anchor(parts, "scarf")
		_scarf_chain.step(Vector2(scarf_anchor) + Vector2(18, 5) + Vector2(Vector2i(pose["scarf"])))
		var tail_nodes := _tail_chain.integer_nodes()
		var scarf_nodes := _scarf_chain.integer_nodes()
		for index in 4:
			var tail_node: Sprite2D = _sprites["tail_node_%d" % index]
			var tail_at: Vector2i = tail_nodes[mini(index + 1, tail_nodes.size() - 1)]
			tail_node.position = Vector2(tail_at - Vector2i(1, 1))
			var scarf_node: Sprite2D = _sprites["scarf_node_%d" % index]
			var scarf_at: Vector2i = scarf_nodes[mini(index + 1, scarf_nodes.size() - 1)]
			scarf_node.position = Vector2(scarf_at - Vector2i(1, 1))
	else:
		_sprites["tail"].position = Vector2(D4CatArt.part_anchor(parts, "tail") + Vector2i(pose["tail"]))
		_sprites["scarf"].position = Vector2(D4CatArt.part_anchor(parts, "scarf") + Vector2i(pose["scarf"]))

	# 武器：预绘角度贴图切换；X 走代码旋转（会出杂像素）。
	var angle := int(pose["weapon_angle"])
	var weapon_at: Vector2i = D4CatArt.part_anchor(parts, "weapon")
	weapon_at += Vector2i(5, parts["weapons"][0].get_height() - 3)
	weapon_at += Vector2i(pose["front_hand"]) + torso_shift
	var weapon: Sprite2D = _sprites["weapon"]
	weapon.position = Vector2(weapon_at)
	if _rotate_weapon():
		weapon.rotation = deg_to_rad(WEAPON_ROTATION_DEG[angle % 3])
		weapon.texture = _tex(parts["weapons"][1])
	else:
		weapon.rotation = 0.0
		weapon.texture = _tex(parts["weapons"][angle % 3])

	var slash_frame := int(pose["slash"])
	var slash: Sprite2D = _sprites["slash"]
	slash.visible = slash_frame >= 0
	if slash_frame >= 0:
		slash.texture = _tex(parts["slashes"][slash_frame % 3])
		slash.position = Vector2(D4CatArt.part_anchor(parts, "slash"))


# ---------------------------------------------------------------- 报告

func layer_node(layer_name: String) -> Node2D:
	return _layers.get(layer_name)


func layer_count() -> int:
	return LAYERS.size()


func keyframe_total() -> int:
	var total := 0
	for key in KEYFRAMES:
		total += int(KEYFRAMES[key])
	return total


func texture_bytes() -> int:
	var total := D4CatArt.texture_bytes(parts)
	for tag in _squash:
		for key in _squash[tag]:
			total += D4CatArt._image_bytes(_squash[tag][key])
	return total


## 供无头校验取样：当前所有部件精灵的整数位置、贴图与可见性指纹。
func pose_fingerprint() -> String:
	var pieces: Array[String] = []
	for key in _sprites:
		var sprite: Sprite2D = _sprites[key]
		var texture_size := Vector2i.ZERO
		if sprite.texture != null:
			texture_size = sprite.texture.get_size()
		pieces.append(
			"%s@%d,%d:%dx%d%s" % [
				key,
				int(sprite.position.x),
				int(sprite.position.y),
				texture_size.x,
				texture_size.y,
				"" if sprite.visible else ":hidden",
			]
		)
	pieces.sort()
	return "|".join(pieces)
