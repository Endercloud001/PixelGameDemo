class_name RoomCombat
extends Node2D

## 房间的薄战斗协调节点（#11）。
##
## 职责只有一件：在玩家与敌人本 tick 都完成移动之后，用 HitboxResolver 做一次
## AABB 检测，并在唯一入口结算「敌人接触 → 玩家受伤」。
##
## 不自己算判定框、不自己扣血、不保存战斗状态：矩形由双方节点解算，
## 伤害与无敌由 Player 处理，接触冷却由 Enemy 处理。
## TODO(#12)：玩家攻击 → 敌人受伤同样从 _settle_damage 这一个入口接入。

signal contact_damage_dealt(amount: int)

@export var player_path: NodePath

var _player: Player
var _enemy: Enemy
var _contact_hit_count: int = 0


func _ready() -> void:
	_player = get_node_or_null(player_path) as Player


## 敌人由房间从刷怪点实例化，因此在我方 _ready 之后才注入。
func setup(player: Player, enemy: Enemy) -> void:
	_player = player
	_enemy = enemy


func get_contact_hit_count() -> int:
	return _contact_hit_count


func _physics_process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		return
	if _enemy == null or not is_instance_valid(_enemy):
		return
	if not _enemy.can_contact_attack():
		return
	if not HitboxResolver.overlaps(_player.get_hurt_box(), _enemy.get_contact_box()):
		return
	_settle_damage(_player, _enemy)


## 本票的唯一伤害结算入口。返回本次是否真的造成了伤害。
##
## 敌人接触是当前唯一来源；#12 的玩家攻击只需在这里增加一条调用，
## 无敌、接触冷却、事件派发都留在同一处，不会出现第二个结算点。
func _settle_damage(target: Player, source: Enemy) -> bool:
	var damage := source.get_contact_damage()
	if not target.take_damage(damage, source.get_visual_anchor()):
		return false
	source.notify_contact_landed()
	_contact_hit_count += 1
	contact_damage_dealt.emit(damage)
	return true
