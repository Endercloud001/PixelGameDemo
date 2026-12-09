extends RefCounted

## T5-5 固定混战 tick 模拟（抛弃式原型，`merged_into_mainline=false`）。
##
## 用途：A/B/X 三组对照必须共享**完全一致**的 windup 时长、锁向帧、冲锋速度、
## 冲锋持续时间与伤害判定点，才能把三组的差异收敛到「预警表现」这一个变量。
## 因此本文件用与 `scripts/actors/enemy.gd` 同构的 tick 状态机推进三名敌人：
##
##   - 冲锋数值不复制第二份：全部引用 `Enemy.ELITE_*` / `Enemy.DEFAULT_*` /
##     `Player.BODY_BASE_BOX` 等基线常量，原型内没有可以漂移的魔数；
##   - 锁向时机与 `_advance_charge_windup()` 一致：预警期每 tick 朝向玩家，
##     进入冲撞的那一 tick 才把当时朝向写进 `charge_dir`；
##   - 移动顺序与 `_physics_process()` 一致：先写速度意图，再位移，再夹取场地边界，
##     最后判撞墙（`_post_behavior_move()`）。命中判定用基线同一套
##     `HitboxResolver` / `HitboxOffsets` 解算接触框与玩家受击框，且在三名敌人
##     位移之后结算（与 `room_combat.gd` 在本 tick 敌人移动后查接触的顺序一致）。
##
## 无头验证脚本会把这里的时序与真实 `enemy.tscn` 精英的时序逐 tick 对齐，
## 见 `verify_t5_5_telegraph.gd` 的 T2。

const TICK_DELTA := 1.0 / 60.0

## 与基线共享的数值（唯一来源：scripts/actors/enemy.gd、scripts/actors/player.gd）。
const WINDUP_TICKS := Enemy.ELITE_WINDUP_TICKS
const CHARGE_SPEED := Enemy.ELITE_CHARGE_SPEED
const CHARGE_MAX_TICKS := Enemy.ELITE_CHARGE_MAX_TICKS
const STUN_TICKS := Enemy.ELITE_STUN_TICKS
const CHARGE_COOLDOWN_TICKS := Enemy.ELITE_CHARGE_COOLDOWN_TICKS
const OPENING_COOLDOWN_TICKS := Enemy.ELITE_OPENING_COOLDOWN_TICKS
const MOVE_SPEED := Enemy.DEFAULT_MOVE_SPEED
const STOP_DISTANCE := Enemy.DEFAULT_STOP_DISTANCE
const FIELD_MIN_X := Enemy.DEFAULT_FIELD_MIN_X
const FIELD_MAX_X := Enemy.DEFAULT_FIELD_MAX_X
const CONTACT_INSET := Enemy.DEFAULT_CONTACT_INSET_PIXELS
const CONTACT_DAMAGE := Enemy.DEFAULT_CONTACT_DAMAGE
const PLANT_WINDUP_TICKS := Enemy.PLANT_WINDUP_TICKS
const PLANT_FIRE_COOLDOWN_TICKS := Enemy.PLANT_FIRE_COOLDOWN_TICKS
const PLANT_OPENING_COOLDOWN_TICKS := Enemy.PLANT_OPENING_COOLDOWN_TICKS
const PLANT_STAND_MIN := Enemy.PLANT_STAND_MIN_DISTANCE
const PLANT_STAND_MAX := Enemy.PLANT_STAND_MAX_DISTANCE
const PLANT_PROJECTILE_SPEED := Enemy.PLANT_PROJECTILE_SPEED
const PLANT_PROJECTILE_SIZE := Enemy.PLANT_PROJECTILE_SIZE
const PLAYER_BODY_BOX := Player.BODY_BASE_BOX
const PLAYER_HURT_INSET := Player.DEFAULT_HURTBOX_INSET_PIXELS

## 取景：与 `scenes/rooms/room_01.tscn` 的 Camera2D（position 160,90 / zoom 2,2）
## 在同一屏幕左上取景下等价，即世界 160±160 × 90±90 = 320×180。
const VIEW_SIZE := Vector2(320.0, 180.0)
const CAMERA_CENTER := Vector2(160.0, 90.0)

## 固定混战布置：三组共享，唯一种子只驱动装饰相位，不参与判定（见 `_rng`）。
const SEED := 20261210
const PLAYER_POS := Vector2(120.0, 150.0)
const ELITE_SPAWN := Vector2(340.0, 154.0)
const CHASER_SPAWN := Vector2(196.0, 154.0)
const PLANT_SPAWN := Vector2(250.0, 154.0)
## 每轮固定混战长度（9 秒）：覆盖「右侧首次冲锋」与「左侧第二次冲锋」两次预警后重放。
const LOOP_TICKS := 540

const STATE_CHASE := "chase"
const STATE_WINDUP := "windup"
const STATE_CHARGE := "charge"
const STATE_STUN := "stun"

var tick := 0
var seed_value := SEED
var _rng := RandomNumberGenerator.new()

var player_pos := PLAYER_POS

# —— 冲锋精英（首层 `elite`，从屏外右侧首次进入视野）——
var elite_pos := ELITE_SPAWN
var elite_state := STATE_CHASE
var elite_state_ticks := 0
var elite_cooldown := OPENING_COOLDOWN_TICKS
var elite_facing := -1
var elite_charge_dir := 0
## 锁向在 charge_start_tick 那一刻写入并保留；撞墙清零 `elite_charge_dir` 不覆盖它。
var locked_charge_dir := 0
var elite_vx := 0.0

# —— 追击怪（首层 `chaser`）——
var chaser_pos := CHASER_SPAWN
var chaser_facing := -1

# —— 远程怪（首层 `plant`，只发水平敌弹）——
var plant_pos := PLANT_SPAWN
var plant_state := STATE_CHASE
var plant_state_ticks := 0
var plant_cooldown := PLANT_OPENING_COOLDOWN_TICKS
var plant_facing := -1
var plant_fired_tick := -1

# —— 敌弹（与房间弹道池一样，同一时刻只有少量水平弹）——
var bullets: Array[Dictionary] = []

# —— 事件（A/B/X 必须逐字段相同）——
## 首次冲锋的事件只记录一次，供 HUD 与验证脚本比对；后续冲锋只更新当前预警进度。
var windup_start_tick := -1
var charge_start_tick := -1
## 当前这一次预警的起始 tick，用于进度条（第二次冲锋会覆盖它）。
var current_windup_tick := -1
## 本轮内每一次预警/冲锋的起始 tick：固定混战每轮会出现两次冲锋。
var windup_events: Array[int] = []
var charge_events: Array[int] = []
var first_hit_tick := -1
var hit_contact_box := Rect2()
var hit_player_box := Rect2()
var hit_elite_pos := Vector2.ZERO
var hit_count := 0
var last_hit_tick := -1


func _init(encounter_seed: int = SEED) -> void:
	seed_value = encounter_seed
	reset()


func reset() -> void:
	tick = 0
	_rng.seed = seed_value
	player_pos = PLAYER_POS

	elite_pos = ELITE_SPAWN
	elite_state = STATE_CHASE
	elite_state_ticks = 0
	elite_cooldown = OPENING_COOLDOWN_TICKS
	elite_facing = -1
	elite_charge_dir = 0
	elite_vx = 0.0

	chaser_pos = CHASER_SPAWN
	chaser_facing = -1

	plant_pos = PLANT_SPAWN
	plant_state = STATE_CHASE
	plant_state_ticks = 0
	plant_cooldown = PLANT_OPENING_COOLDOWN_TICKS
	plant_facing = -1
	plant_fired_tick = -1

	bullets.clear()

	windup_start_tick = -1
	charge_start_tick = -1
	locked_charge_dir = 0
	current_windup_tick = -1
	windup_events.clear()
	charge_events.clear()
	first_hit_tick = -1
	hit_contact_box = Rect2()
	hit_player_box = Rect2()
	hit_elite_pos = Vector2.ZERO
	hit_count = 0
	last_hit_tick = -1


## 推进一个战斗 tick；三组方案走的是同一份代码，差别只在表现层。
func step() -> void:
	tick += 1
	_step_elite()
	_step_chaser()
	_step_plant()
	_step_bullets()
	_resolve_elite_contact()


# —— 冲锋精英：与 `_update_elite_behavior()` 同构 ——

func _step_elite() -> void:
	elite_vx = 0.0
	var chasing := false
	match elite_state:
		STATE_CHASE:
			chasing = _elite_chase_intent()
			if elite_cooldown > 0:
				elite_cooldown -= 1
			elif _has_target():
				_enter_windup()
		STATE_WINDUP:
			_face_target()
			elite_state_ticks -= 1
			if elite_state_ticks <= 0:
				# 锁向在这里发生：冲撞那一 tick 才把朝向写进 charge_dir。
				elite_state = STATE_CHARGE
				elite_charge_dir = elite_facing
				elite_state_ticks = CHARGE_MAX_TICKS
				elite_vx = float(elite_charge_dir) * CHARGE_SPEED
				if charge_start_tick < 0:
					locked_charge_dir = elite_facing
					charge_start_tick = tick
				charge_events.append(tick)
		STATE_CHARGE:
			elite_vx = float(elite_charge_dir) * CHARGE_SPEED
			elite_state_ticks -= 1
			if elite_state_ticks <= 0:
				_enter_stun()
		STATE_STUN:
			elite_state_ticks -= 1
			if elite_state_ticks <= 0:
				elite_state = STATE_CHASE
				elite_cooldown = CHARGE_COOLDOWN_TICKS
	# 位移 → 夹取（`_clamp_after_move`）→ 撞墙（`_post_behavior_move`）。
	var next_x := elite_pos.x + elite_vx * TICK_DELTA
	if chasing:
		var direction := signf(player_pos.x - elite_pos.x)
		var limit := player_pos.x - direction * STOP_DISTANCE
		if (direction > 0.0 and next_x > limit) or (direction < 0.0 and next_x < limit):
			next_x = limit
	elite_pos.x = clampf(next_x, FIELD_MIN_X, FIELD_MAX_X)
	if elite_state != STATE_CHARGE:
		return
	if (elite_charge_dir < 0 and elite_pos.x <= FIELD_MIN_X + 0.5) \
			or (elite_charge_dir > 0 and elite_pos.x >= FIELD_MAX_X - 0.5):
		_enter_stun()


## 与 `_update_chase()` 一致：只在中心横距大于停止距离时贴近并转身。
func _elite_chase_intent() -> bool:
	var distance := absf(player_pos.x - elite_pos.x)
	if distance <= STOP_DISTANCE:
		return false
	var direction := signf(player_pos.x - elite_pos.x)
	if is_zero_approx(direction):
		return false
	elite_vx = direction * MOVE_SPEED
	elite_facing = 1 if direction > 0.0 else -1
	return true


func _enter_windup() -> void:
	elite_state = STATE_WINDUP
	elite_state_ticks = WINDUP_TICKS
	elite_vx = 0.0
	_face_target()
	current_windup_tick = tick
	windup_events.append(tick)
	if windup_start_tick < 0:
		windup_start_tick = tick


func _enter_stun() -> void:
	elite_state = STATE_STUN
	elite_state_ticks = STUN_TICKS
	elite_charge_dir = 0
	elite_vx = 0.0


func _face_target() -> void:
	var direction := signf(player_pos.x - elite_pos.x)
	if not is_zero_approx(direction):
		elite_facing = 1 if direction > 0.0 else -1


# —— 追击怪：与 `_update_chase()` 同构 ——

func _step_chaser() -> void:
	var distance := absf(player_pos.x - chaser_pos.x)
	if distance > STOP_DISTANCE:
		var direction := signf(player_pos.x - chaser_pos.x)
		if is_zero_approx(direction):
			return
		chaser_facing = 1 if direction > 0.0 else -1
		var next_x := chaser_pos.x + direction * MOVE_SPEED * TICK_DELTA
		var limit := player_pos.x - direction * STOP_DISTANCE
		if (direction > 0.0 and next_x > limit) or (direction < 0.0 and next_x < limit):
			next_x = limit
		chaser_pos.x = clampf(next_x, FIELD_MIN_X, FIELD_MAX_X)


# —— 远程怪：与 `_update_plant_behavior()` / `_update_plant_positioning()` 同构 ——

func _step_plant() -> void:
	_face_plant_target()
	if plant_state == STATE_WINDUP:
		plant_state_ticks -= 1
		if plant_state_ticks <= 0:
			_fire_horizontal_shot()
			plant_state = STATE_CHASE
			plant_state_ticks = 0
			plant_cooldown = PLANT_FIRE_COOLDOWN_TICKS
		return

	plant_state = STATE_CHASE
	if plant_cooldown > 0:
		plant_cooldown -= 1
	elif _has_target():
		plant_state = STATE_WINDUP
		plant_state_ticks = PLANT_WINDUP_TICKS
		return
	_step_plant_positioning()


func _step_plant_positioning() -> void:
	var delta_x := player_pos.x - plant_pos.x
	var distance := absf(delta_x)
	if is_zero_approx(delta_x):
		return
	var direction := 1.0 if delta_x > 0.0 else -1.0
	var move := 0.0
	if distance < PLANT_STAND_MIN:
		move = -direction * MOVE_SPEED
	elif distance > PLANT_STAND_MAX:
		move = direction * MOVE_SPEED * 0.5
	if not is_zero_approx(move):
		plant_pos.x = clampf(plant_pos.x + move * TICK_DELTA, FIELD_MIN_X, FIELD_MAX_X)


func _face_plant_target() -> void:
	var direction := signf(player_pos.x - plant_pos.x)
	if not is_zero_approx(direction):
		plant_facing = 1 if direction > 0.0 else -1


## 与 `_fire_projectile_at_target()` 一致：锚点 + 朝向 12 px、y 偏 -2，速度纯水平。
func _fire_horizontal_shot() -> void:
	var direction := signf(player_pos.x - plant_pos.x)
	if is_zero_approx(direction):
		direction = float(plant_facing)
	var origin := plant_anchor() + Vector2(direction * 12.0, -2.0)
	bullets.append({
		"pos": origin,
		"velocity": Vector2(direction * PLANT_PROJECTILE_SPEED, 0.0),
		"size": PLANT_PROJECTILE_SIZE,
	})
	plant_fired_tick = tick


func _step_bullets() -> void:
	var keep: Array[Dictionary] = []
	for bullet: Dictionary in bullets:
		var pos: Vector2 = bullet["pos"] + (bullet["velocity"] as Vector2) * TICK_DELTA
		bullet["pos"] = pos
		if pos.x < -12.0 or pos.x > VIEW_SIZE.x + 20.0:
			continue
		if HitboxResolver.overlaps(_bullet_box(bullet), player_hurt_box()):
			continue
		keep.append(bullet)
	bullets = keep


# —— 判定框：与基线同一套解算 ——

func elite_anchor() -> Vector2:
	return elite_pos.round()


func chaser_anchor() -> Vector2:
	return chaser_pos.round()


func plant_anchor() -> Vector2:
	return plant_pos.round()


func player_anchor() -> Vector2:
	return player_pos.round()


## 精英接触框：`Enemy.CONTACT_BASE_BOX` 每边收 `contact_inset_pixels`。
func elite_contact_box() -> Rect2:
	return HitboxResolver.resolve(
		Enemy.CONTACT_BASE_BOX,
		elite_anchor(),
		elite_facing,
		HitboxOffsets.uniform(-CONTACT_INSET)
	)


## 玩家受击框：`Player.BODY_BASE_BOX` 每边收 `hurtbox_inset_pixels`。
func player_hurt_box() -> Rect2:
	return HitboxResolver.resolve(
		PLAYER_BODY_BOX,
		player_anchor(),
		1,
		HitboxOffsets.uniform(-PLAYER_HURT_INSET)
	)


func _bullet_box(bullet: Dictionary) -> Rect2:
	var size: Vector2 = bullet["size"]
	return Rect2((bullet["pos"] as Vector2).round() - size * 0.5, size)


## 与 `room_combat.gd` 一样：本 tick 敌人位移之后结算接触，命中一次后进入冷却。
func _resolve_elite_contact() -> void:
	if hit_count > 0:
		return
	if not HitboxResolver.overlaps(player_hurt_box(), elite_contact_box()):
		return
	hit_count += 1
	first_hit_tick = tick
	last_hit_tick = tick
	hit_contact_box = elite_contact_box()
	hit_player_box = player_hurt_box()
	hit_elite_pos = elite_anchor()


# —— 供表现层与验证脚本读取的状态 ——

func _has_target() -> bool:
	return true


func get_elite_state() -> String:
	return elite_state


func get_elite_telegraph_dir() -> int:
	if elite_state == STATE_WINDUP:
		return elite_facing
	if elite_state == STATE_CHARGE or elite_state == STATE_STUN:
		return elite_charge_dir
	return elite_facing


func is_warning_window() -> bool:
	return elite_state == STATE_WINDUP


## 预警进度 0→1：0 在当前 windup 起始 tick，末帧为 (WINDUP_TICKS-1)/WINDUP_TICKS。
func windup_progress() -> float:
	if current_windup_tick < 0:
		return 0.0
	if elite_state == STATE_WINDUP:
		return clampf(float(tick - current_windup_tick) / float(WINDUP_TICKS), 0.0, 1.0)
	return 1.0


## 与基线 shader 预警脉冲同一节奏：`0.45 if ticks % 8 >= 4 else 1.0`。
func telegraph_pulse() -> float:
	return 1.0 if elite_state_ticks % 8 >= 4 else 0.45


func get_timeline() -> Dictionary:
	return {
		"seed": seed_value,
		"windup_start_tick": windup_start_tick,
		"charge_start_tick": charge_start_tick,
		"charge_dir": locked_charge_dir,
		"first_hit_tick": first_hit_tick,
		"windup_to_hit": first_hit_tick - windup_start_tick if first_hit_tick >= 0 else -1,
		"windup_to_charge": charge_start_tick - windup_start_tick if charge_start_tick >= 0 else -1,
		"contact_damage": CONTACT_DAMAGE,
		"hit_contact_box": hit_contact_box,
		"hit_player_box": hit_player_box,
		"hit_elite_pos": hit_elite_pos,
		"hit_count": hit_count,
		"elite_windup_ticks": WINDUP_TICKS,
		"elite_charge_speed": CHARGE_SPEED,
		"elite_charge_max_ticks": CHARGE_MAX_TICKS,
		"elite_opening_cooldown_ticks": OPENING_COOLDOWN_TICKS,
		"elite_contact_inset": CONTACT_INSET,
	}


## 三名敌人的逐 tick 位置指纹：A/B/X 必须逐字段相同。
func get_trajectory_key() -> Vector3i:
	return Vector3i(
		roundi(elite_pos.x * 100.0),
		roundi(chaser_pos.x * 100.0),
		roundi(plant_pos.x * 100.0)
	)


func get_bullet_positions() -> Array[Vector2]:
	var out: Array[Vector2] = []
	for bullet: Dictionary in bullets:
		out.append(bullet["pos"])
	return out
