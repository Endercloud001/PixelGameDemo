class_name BattleRoom
extends Node2D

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
