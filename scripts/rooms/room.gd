class_name BattleRoom
extends CombatSimulation

## 房间装配（#11）：从显式 Marker2D 刷怪点建立单个敌人，并把
## 「玩家 / 敌人 / 战斗协调」三者接起来。
##
## #16 的可刷新刷怪点会替换 _spawn_enemy 这一处；本票只做一次性出生。

const ENEMY_SCENE := preload("res://scenes/actors/enemy.tscn")

@onready var _spawn_point: Marker2D = $EnemySpawn
@onready var _player: Player = $Player
@onready var _enemies: Node2D = $Enemies
@onready var _combat: RoomCombat = $RoomCombat

var _enemy: Enemy


func _enter_tree() -> void:
	# 先为整个 tick 锁定推进权，再让角色、战斗协调和镜头处理。
	process_physics_priority = -1
	var combat := $RoomCombat as RoomCombat
	if not combat.enemy_hit.is_connected(_on_enemy_hit_for_hit_stop):
		combat.enemy_hit.connect(_on_enemy_hit_for_hit_stop)
		combat.contact_damage_dealt.connect(_on_contact_for_hit_stop)


func _on_enemy_hit_for_hit_stop(_damage: int, _direction: int, lethal: bool) -> void:
	request_hit_stop(HitStopTable.Level.HEAVY if lethal else HitStopTable.Level.MEDIUM)


func _on_contact_for_hit_stop(_damage: int) -> void:
	request_hit_stop(HitStopTable.Level.LIGHT)


func _ready() -> void:
	_enemy = _spawn_enemy()
	_combat.setup(_player, _enemy)


func get_enemy() -> Enemy:
	return _enemy


func get_player() -> Player:
	return _player


func _spawn_enemy() -> Enemy:
	var enemy := ENEMY_SCENE.instantiate() as Enemy
	enemy.position = _spawn_point.position
	enemy.set_target(_player)
	_enemies.add_child(enemy)
	return enemy
