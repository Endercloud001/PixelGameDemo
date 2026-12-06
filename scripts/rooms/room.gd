class_name BattleRoom
extends CombatSimulation

## 房间持有当前敌人。刷怪点负责重生的位置和倒计时。

const ENEMY_SCENE := preload("res://scenes/actors/enemy.tscn")

@onready var _spawn_point: EnemySpawnPoint = $EnemySpawn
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
	_spawn_point.spawn_requested.connect(_spawn_enemy)
	_spawn_enemy()


func get_enemy() -> Enemy:
	return _enemy


func get_player() -> Player:
	return _player


func _spawn_enemy() -> void:
	if is_instance_valid(_enemy):
		return
	_enemy = _acquire_enemy()
	_enemy.position = _enemies.to_local(_spawn_point.global_position)
	_enemy.set_target(_player)
	_enemy.on_death_fade_finished = _on_enemy_fade_finished
	_enemies.add_child(_enemy)
	_combat.setup(_player, _enemy)


func _acquire_enemy() -> Enemy:
	return ENEMY_SCENE.instantiate() as Enemy


func _release_enemy() -> void:
	var retired := _enemy
	_enemy = null
	_combat.setup(_player, null)
	_enemies.remove_child(retired)
	retired.queue_free()


func _on_enemy_fade_finished() -> void:
	_release_enemy()
	_spawn_point.schedule_respawn()


func respawn_enemy_now() -> void:
	_spawn_point.cancel_respawn()
	if is_instance_valid(_enemy):
		_release_enemy()
	_spawn_enemy()
