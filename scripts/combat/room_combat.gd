class_name RoomCombat
extends Node2D

## 房间的薄战斗协调节点（#11 接触伤害，#12 攻击命中）。
##
## 职责只有一件：在玩家与敌人本 tick 都完成移动之后，用 HitboxResolver 做
## AABB 检测，并按固定顺序结算：
##   1. 玩家有效攻击框 × 敌人实际受击框 → 敌人受伤（每剑每目标最多 1 次）；
##   2. 敌人实际接触框 × 玩家实际受击框 → 玩家受伤。
## 先攻击后接触：若攻击当帧致死，敌人立即失去接触能力，同一帧不会再碰伤玩家。
##
## 不自己算判定框、不自己扣血、不保存战斗状态：矩形由双方节点解算，
## 伤害与无敌由 Player 处理，受击/死亡由 Enemy 处理，接触冷却由 Enemy 处理。

signal contact_damage_dealt(amount: int)

## 仅在玩家攻击成功结算时发出一次，供后续票接命中特效、伤害数字与顿帧。
## direction：击退方向（+1 右 / -1 左）；lethal：这一下是否让敌人进入死亡。
signal enemy_hit(damage: int, direction: int, lethal: bool)
signal enemy_hit_at(damage: int, world_point: Vector2)

@export var player_path: NodePath

var _player: Player
var _enemies: Array[Enemy] = []
var _contact_hit_count: int = 0
var _hit_count: int = 0


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player


## 敌人由房间从刷怪点实例化，因此在我方 _ready 之后才注入。
## 兼容旧的单怪注入：既接受 Array[Enemy]，也接受单个 Enemy。
func setup(player: Player, enemies: Variant) -> void:
	_player = player
	_enemies.clear()
	if enemies is Array:
		for entry: Variant in enemies:
			if entry is Enemy:
				_enemies.append(entry as Enemy)
	elif enemies is Enemy:
		_enemies.append(enemies as Enemy)


func set_enemies(enemies: Array) -> void:
	setup(_player, enemies)


func get_contact_hit_count() -> int:
	return _contact_hit_count


func get_hit_count() -> int:
	return _hit_count


func _physics_process(_delta: float) -> void:
	var simulation := get_parent() as CombatSimulation
	if simulation != null and simulation.is_combat_tick_frozen():
		return

	if _player == null or not is_instance_valid(_player):
		return
	_prune_enemies()
	if _enemies.is_empty():
		return

	# 先判断玩家攻击；同一剑对每只敌人最多结算一次，可同时劈中多个目标。
	for enemy in _enemies.duplicate():
		if is_instance_valid(enemy):
			_settle_player_attack(enemy)

	# 再结算接触伤害；玩家无敌会拒绝后续敌人，同一 tick 最多掉一次血。
	for enemy in _enemies.duplicate():
		if not is_instance_valid(enemy):
			continue
		if not enemy.can_contact_attack():
			continue
		if not HitboxResolver.overlaps(_player.get_hurt_box(), enemy.get_contact_box()):
			continue
		if _settle_damage(_player, enemy):
			return


func _prune_enemies() -> void:
	var alive: Array[Enemy] = []
	for enemy in _enemies:
		if is_instance_valid(enemy):
			alive.append(enemy)
	_enemies = alive


## 玩家攻击的唯一结算路径。返回本次是否真的造成了伤害。
##
## 沿用 LongswordSlash 的「每剑已结算目标集合」：同一剑对同一敌人只登记一次，
## 因此有效帧内持续重叠 5 帧也只会扣 1 点、只发 1 次事件。
func _settle_player_attack(enemy: Enemy) -> bool:
	if not _player.has_attack_box():
		return false
	if not enemy.is_targetable():
		return false
	if _player.is_attack_target_resolved(enemy):
		return false
	if not HitboxResolver.overlaps(_player.get_attack_box(), enemy.get_hurt_box()):
		return false

	var damage := _player.get_attack_damage()
	if _player.roll_crit():
		damage = maxi(1, roundi(float(damage) * Player.CRIT_DAMAGE_MULTIPLIER))
	if not enemy.take_damage(damage, _player.get_visual_anchor()):
		return false

	_player.register_attack_target(enemy)
	_hit_count += 1
	var lethal := not enemy.is_targetable()
	var world_point := enemy.get_visual_anchor()
	enemy_hit.emit(damage, enemy.get_knockback_direction(), lethal)
	enemy_hit_at.emit(damage, world_point)
	return true


## 敌人接触的唯一伤害结算入口。返回本次是否真的造成了伤害。
##
## 无敌、接触冷却、事件派发都留在同一处，不会出现第二个结算点。
func _settle_damage(target: Player, source: Enemy) -> bool:
	var damage := source.get_contact_damage()
	if not target.take_damage(damage, source.get_visual_anchor()):
		return false
	source.notify_contact_landed()
	_contact_hit_count += 1
	contact_damage_dealt.emit(damage)
	return true
