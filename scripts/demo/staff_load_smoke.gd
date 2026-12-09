extends Node

const ROOM := preload("res://scenes/rooms/room_01.tscn")
const MECHANISMS := ["staff_accelerando", "staff_time_distortion", "staff_bloodfire"]
const MEASURE_USEC := 2_200_000
const ENEMY_SHOT_SPEED := 12.0

var _room: BattleRoom
var _combat: RoomCombat
var _player: Player
var _heat: Control
var _charge: Control
var _start := -1
var _deadline: int
var _fps := [0, 0]


func _ready() -> void:
	_room = ROOM.instantiate() as BattleRoom
	add_child(_room)
	_room.configure_wave([Enemy.KIND_CHASER, Enemy.KIND_CHASER], [170, 380])
	_player = _room.get_player()
	_combat = _room.get_node("RoomCombat") as RoomCombat
	_heat = _room.get_node("HealthHud/Lives/Mechanisms/overheat") as Control
	_charge = _room.get_node("HealthHud/Lives/Mechanisms/charge") as Control
	_player.equip_weapon("staff")
	var marks: Array = []
	for contract: Dictionary in ContractDraft.load_catalog(ContractDraft.CATALOG_PATH):
		if contract.id in MECHANISMS:
			marks.append_array([contract.mark, contract.negative_mark])
	_player.apply_run_marks(marks)
	var source := ScriptedInputSource.new()
	var press := ActionState.new()
	press.attack_pressed = true
	press.attack_held = true
	var hold := ActionState.new()
	hold.attack_held = true
	var frames: Array[ActionState] = [press]
	for _tick in 600:
		frames.append(hold)
	source.set_frames(frames)
	_player.set_input_source(source)
	_init_workload.call_deferred()


func _init_workload() -> void:
	await get_tree().create_timer(0.45).timeout
	var target := _room.get_enemies()[0]
	target.set_physics_process(false)
	target.global_position = _player.global_position + Vector2(48, 0)
	# A real lethal staff hit seeds the burn pool using the catalog duration and radius.
	var health := target.get_health()
	_combat._apply_damage(target, _player.weapon_actions.next_attack_id(), health,
		_player.global_position, health, "primary", 0.0, false, "tap")
	var shots: Array = []
	for index in 8:
		shots.append({"origin": _player.get_visual_anchor() + Vector2(12 + index * 5, -30),
			"velocity": Vector2(12, 0), "damage": 1, "lifetime_ticks": 180, "radius": 2})
	_combat.request_player_volley(shots, "tap")
	_room._on_enemy_projectile_requested(_player.get_visual_anchor() + Vector2(30, 0),
		Vector2(ENEMY_SHOT_SPEED, 0), 1, Vector2(4, 4))
	_deadline = Time.get_ticks_usec() + 4_000_000
	RenderingServer.frame_post_draw.connect(_sample)


func _sample() -> void:
	var now := Time.get_ticks_usec()
	var overlap := false
	for zone: RoomCombat.BurnZone in _combat._burn_pool.active_items():
		if _combat._in_distortion_sector(zone.center + Vector2(0, 8)):
			overlap = true
	var slowed := false
	for shot: EnemyProjectile in _room.get_active_projectiles():
		if _combat._in_distortion_sector(shot.global_position) and shot.velocity.length() < ENEMY_SHOT_SPEED:
			slowed = true
	var ready := (_heat.is_visible_in_tree() and _charge.is_visible_in_tree()
		and _combat.get_player_projectiles().size() == 8 and overlap and slowed
		and float(_combat._distortion_sector.get("speed_scale", 1.0)) < 1.0
		and not _combat._clear_distortion)
	if ready:
		if _start < 0:
			_start = now
			print("STAFF_LOAD_BEGIN")
		var second := floori(float(now - _start) / 1_000_000.0)
		if second < _fps.size():
			_fps[second] += 1
		if now - _start >= MEASURE_USEC:
			_finish(true)
			return
	else:
		_start = -1
		_fps.fill(0)
	if now >= _deadline:
		_finish(false)


func _finish(passed: bool) -> void:
	RenderingServer.frame_post_draw.disconnect(_sample)
	print("STAFF_LOAD " + JSON.stringify({"complete": passed, "fps": _fps if passed else [],
		"overlap_usec": Time.get_ticks_usec() - _start if _start >= 0 else 0,
		"overheat_visible": _heat.is_visible_in_tree(), "charge_visible": _charge.is_visible_in_tree(),
		"player_projectiles": _combat.get_player_projectiles().size(), "contracts": MECHANISMS}))
