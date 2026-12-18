class_name AudioEventRouter
extends RefCounted

const PICKUP_SCALE := ["C5", "D5", "E5", "G5", "A5", "C6"]
const PICKUP_RESET_MS := 1500
const BOSS_PROFILE_IDS := ["permian_therapsid", "quetzalcoatl", "central_mainframe", "wardens"]

var _manager: Node
var _tree: SceneTree
var _active_rooms: Array[BattleRoom] = []
var _run_controllers: Array[RunController] = []
var _room_had_boss := {}
var _player_health := {}
var _player_last_stand_charges := {}
var _player_attack_box := {}
var _enemy_telegraph := {}
var _enemy_dying := {}
var _staff_beam_cast_id := -1
var _last_pickup_msec := -PICKUP_RESET_MS
var _pickup_step := -1
var _last_run_coins := {}


func attach(manager: Node, tree: SceneTree) -> void:
	_manager = manager
	_tree = tree
	if _tree != null and not _tree.node_added.is_connected(_on_node_added):
		_tree.node_added.connect(_on_node_added)
		_scan_existing(_tree.root)


func detach() -> void:
	if _tree != null and _tree.node_added.is_connected(_on_node_added):
		_tree.node_added.disconnect(_on_node_added)
	_active_rooms.clear()
	_run_controllers.clear()
	_room_had_boss.clear()
	_player_health.clear()
	_player_last_stand_charges.clear()
	_player_attack_box.clear()
	_enemy_telegraph.clear()
	_enemy_dying.clear()
	_last_run_coins.clear()
	_staff_beam_cast_id = -1
	_pickup_step = -1


func reset_pickup_scale() -> void:
	_pickup_step = -1
	_last_pickup_msec = -PICKUP_RESET_MS


func has_active_combat() -> bool:
	return not _active_rooms.is_empty()


func play_pickup_coin(step: int = -1) -> bool:
	if _manager == null:
		return false
	var now := Time.get_ticks_msec()
	if step >= 0:
		_pickup_step = clampi(step, 0, PICKUP_SCALE.size() - 1)
	else:
		if now - _last_pickup_msec > PICKUP_RESET_MS:
			_pickup_step = 0
		else:
			_pickup_step = mini(_pickup_step + 1, PICKUP_SCALE.size() - 1)
	_last_pickup_msec = now
	return _manager.play_sfx("pickup_coin_scale:" + PICKUP_SCALE[_pickup_step])


func on_audio_event(event_name: String, payload: Dictionary = {}) -> bool:
	if _manager == null:
		return false
	match event_name:
		"pickup_coin":
			return play_pickup_coin(int(payload.get("step", -1)))
		"bgm_change":
			var track_id := str(payload.get("id", ""))
			return _play_music_with_fallback(track_id, str(payload.get("fallback", "default")))
		"sfx":
			return _manager.play_sfx(str(payload.get("id", "")))
		"enemy_warning":
			return _manager.play_sfx("enemy_warning")
		"enemy_fade":
			return _manager.play_sfx("enemy_fade")
		"player_hurt":
			return _manager.play_sfx("player_hurt")
		"last_stand":
			return _manager.play_sfx("combat_last_stand_shatter")
		"ui_page_next":
			return _manager.play_sfx("ui_page_next")
		"ui_menu_confirm":
			return _manager.play_sfx("ui_menu_confirm")
	return false


func step_physics() -> void:
	_prune_invalid()
	for room in _active_rooms:
		_poll_room_player(room)
		_poll_room_enemies(room)
	for ctrl in _run_controllers:
		_poll_run_coins(ctrl)


func _scan_existing(node: Node) -> void:
	if node == null:
		return
	_on_node_added(node)
	for child in node.get_children():
		_scan_existing(child)


func _on_node_added(node: Node) -> void:
	if _manager == null or _manager.is_custom_manifest():
		return
	if node is RunController:
		_bind_run_controller(node as RunController)
	elif node is TitleView:
		_bind_title_view(node as TitleView)
	elif node is SaveSlotView:
		_bind_save_slot_view(node as SaveSlotView)
	elif node is ContractView:
		_bind_contract_view(node as ContractView)
	elif node is WeaponReselectView:
		_bind_reselect_view(node as WeaponReselectView)
	elif node is RouteView:
		_bind_route_view(node as RouteView)
	elif node is ShopView:
		_bind_shop_view(node as ShopView)
	elif node is RestView:
		_bind_rest_view(node as RestView)
	elif node is EventView:
		_bind_event_view(node as EventView)
	elif node is BattleRoom:
		_bind_battle_room(node as BattleRoom)
	elif node is RoomCombat:
		_bind_room_combat(node as RoomCombat)
	elif node is Player:
		_bind_player(node as Player)
	elif node is BaseButton:
		_bind_ui_button(node as BaseButton)
	if node.has_signal("audio_event"):
		var cb := Callable(self, "on_audio_event")
		if not node.is_connected("audio_event", cb):
			node.connect("audio_event", cb)


func _bind_run_controller(ctrl: RunController) -> void:
	if not _run_controllers.has(ctrl):
		_run_controllers.append(ctrl)
	var rid := ctrl.get_instance_id()
	_last_run_coins[rid] = 0
	var exit_cb := Callable(self, "_on_run_controller_exiting").bind(ctrl)
	if not ctrl.tree_exiting.is_connected(exit_cb):
		ctrl.tree_exiting.connect(exit_cb, Object.CONNECT_ONE_SHOT)


func _on_run_controller_exiting(ctrl: RunController) -> void:
	_run_controllers.erase(ctrl)
	_last_run_coins.erase(ctrl.get_instance_id())
	if _run_controllers.is_empty() and _active_rooms.is_empty():
		_manager.stop_all()


func _bind_title_view(view: TitleView) -> void:
	var vis_cb := Callable(self, "_on_title_visibility_changed").bind(view)
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)
	if not view.ready.is_connected(vis_cb):
		view.ready.connect(vis_cb, Object.CONNECT_ONE_SHOT)
	var bgm_cb := Callable(self, "_on_title_bgm_selected")
	if not view.bgm_selected.is_connected(bgm_cb):
		view.bgm_selected.connect(bgm_cb)
	var sfx_cb := Callable(_manager, "play_sfx").bind("ui_menu_confirm")
	for sig in ["start_requested", "tech_tree_requested", "settings_requested", "reset_confirmed"]:
		if not view.is_connected(sig, sfx_cb):
			view.connect(sig, sfx_cb)
	for sig in ["background_selected", "bgm_selected"]:
		var arg_cb := Callable(self, "_play_ui_confirm_arg")
		if not view.is_connected(sig, arg_cb):
			view.connect(sig, arg_cb)
	if view.is_node_ready():
		_on_title_visibility_changed(view)


func _on_title_visibility_changed(view: TitleView) -> void:
	if not is_instance_valid(view) or not view.visible:
		return
	var selected := str(view.get("_track"))
	_play_music_with_fallback(selected if not selected.is_empty() else "default", "default")


func _on_title_bgm_selected(track_id: String) -> void:
	_play_music_with_fallback(track_id, "default")


func _bind_save_slot_view(view: SaveSlotView) -> void:
	var sfx_cb := Callable(_manager, "play_sfx").bind("ui_menu_confirm")
	if not view.back_requested.is_connected(sfx_cb):
		view.back_requested.connect(sfx_cb)
	for sig in ["start_requested", "resume_requested", "abandon_requested"]:
		var arg_cb := Callable(self, "_play_ui_confirm_multi")
		if not view.is_connected(sig, arg_cb):
			view.connect(sig, arg_cb)


func _bind_contract_view(view: ContractView) -> void:
	var cb := Callable(self, "_play_ui_confirm_arg")
	if not view.contract_chosen.is_connected(cb):
		view.contract_chosen.connect(cb)


func _bind_reselect_view(view: WeaponReselectView) -> void:
	var cb := Callable(self, "_play_ui_confirm_reselect")
	if not view.submitted.is_connected(cb):
		view.submitted.connect(cb)
	var vis_cb := Callable(self, "_on_intermission_view_shown").bind(view)
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)


func _bind_route_view(view: RouteView) -> void:
	var cb := Callable(self, "_play_ui_confirm_multi")
	if not view.node_selected.is_connected(cb):
		view.node_selected.connect(cb)
	var vis_cb := Callable(self, "_on_intermission_view_shown").bind(view)
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)


func _bind_shop_view(view: ShopView) -> void:
	var vis_cb := Callable(self, "_on_facility_view_shown").bind(view, "shop")
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)


func _bind_rest_view(view: RestView) -> void:
	var vis_cb := Callable(self, "_on_facility_view_shown").bind(view, "rest")
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)


func _bind_event_view(view: EventView) -> void:
	var vis_cb := Callable(self, "_on_intermission_view_shown").bind(view)
	if not view.visibility_changed.is_connected(vis_cb):
		view.visibility_changed.connect(vis_cb)


func _on_facility_view_shown(view: Node, track_id: String) -> void:
	if not is_instance_valid(view) or not bool(view.get("visible")):
		return
	if _manager.has_music(track_id):
		_manager.play_music(track_id)


func _on_intermission_view_shown(view: Node) -> void:
	if not is_instance_valid(view) or not bool(view.get("visible")):
		return
	var ctrl := _find_run_controller_ancestor(view)
	if ctrl == null or ctrl.get_run_state() == null:
		return
	var state := ctrl.get_run_state()
	var theme_id := RunController.battle_theme_id(ctrl.get_route(), state.floor_index, maxi(0, state.node_index))
	_play_music_with_fallback(_theme_to_track(theme_id), "forest")


func _bind_battle_room(room: BattleRoom) -> void:
	if not _active_rooms.has(room):
		_active_rooms.append(room)
	_manager.set_physics_process(true)
	var ready_cb := Callable(self, "_sync_room_music").bind(room)
	if not room.ready.is_connected(ready_cb):
		room.ready.connect(ready_cb, Object.CONNECT_ONE_SHOT)
	var wave_cb := Callable(self, "_on_room_wave_spawned").bind(room)
	if not room.wave_spawned.is_connected(wave_cb):
		room.wave_spawned.connect(wave_cb)
	var won_cb := Callable(self, "_on_room_battle_won").bind(room)
	if not room.battle_won.is_connected(won_cb):
		room.battle_won.connect(won_cb)
	var exit_cb := Callable(self, "_on_battle_room_exiting").bind(room)
	if not room.tree_exiting.is_connected(exit_cb):
		room.tree_exiting.connect(exit_cb, Object.CONNECT_ONE_SHOT)
	if room.is_node_ready():
		_sync_room_music(room)


func _on_room_wave_spawned(_enemies: Array[Enemy], _robot_boss: bool, room: BattleRoom) -> void:
	_sync_room_music(room)


func _on_room_battle_won(room: BattleRoom) -> void:
	var ctrl := _find_run_controller_ancestor(room)
	if ctrl != null:
		_poll_run_coins(ctrl)


func _on_battle_room_exiting(room: BattleRoom) -> void:
	_active_rooms.erase(room)
	_room_had_boss.erase(room.get_instance_id())
	for enemy in room.get_enemies():
		if is_instance_valid(enemy):
			var eid := enemy.get_instance_id()
			_enemy_telegraph.erase(eid)
			_enemy_dying.erase(eid)
	var player := room.get_player()
	if is_instance_valid(player):
		var pid := player.get_instance_id()
		_player_health.erase(pid)
		_player_last_stand_charges.erase(pid)
		_player_attack_box.erase(pid)
	var ctrl := _find_run_controller_ancestor(room)
	if ctrl == null or ctrl.is_queued_for_deletion():
		if _active_rooms.is_empty():
			_manager.stop_all()
	_manager.set_physics_process(has_active_combat())


func _sync_room_music(room: BattleRoom) -> void:
	if not is_instance_valid(room) or _manager.is_custom_manifest():
		return
	var is_boss := _is_boss_room(room)
	_room_had_boss[room.get_instance_id()] = is_boss
	var theme_id := room.get_theme_id()
	if is_boss:
		if theme_id == "l2b_boss_industrial" and _manager.has_music("machine"):
			_manager.play_music("machine")
		elif theme_id == "l3_ancient_city" and _manager.has_music("wardens"):
			_manager.play_music("wardens")
		else:
			_play_music_with_fallback("boss", "forest")
	else:
		_play_music_with_fallback(_theme_to_track(theme_id), "forest")


func _is_boss_room(room: BattleRoom) -> bool:
	if bool(room.get("_robot_boss_configured")):
		return true
	var ctrl := _find_run_controller_ancestor(room)
	if ctrl != null and ctrl.get_run_state() != null:
		if ctrl.get_run_state().current_node_type() == RouteGenerator.TYPE_BOSS:
			return true
	for enemy in room.get_enemies():
		if not is_instance_valid(enemy):
			continue
		if enemy.get_kind() == Enemy.KIND_CHIMERA_BOSS:
			return true
		var profile: Dictionary = enemy.get_profile()
		if str(profile.get("tier", "")) == "boss" or str(profile.get("id", "")) in BOSS_PROFILE_IDS:
			return true
	return false


static func _theme_to_track(theme_id: String) -> String:
	match theme_id:
		"l2a_baroque":
			return "palace"
		"l2b_lab":
			return "lab"
		"l3_ancient_city":
			return "city"
		_:
			return "forest"


func _play_music_with_fallback(primary: String, fallback: String) -> bool:
	if not primary.is_empty() and _manager.has_music(primary):
		return _manager.play_music(primary)
	if not fallback.is_empty() and _manager.has_music(fallback):
		return _manager.play_music(fallback)
	if _manager.has_music("default"):
		return _manager.play_music("default")
	return false


func _bind_room_combat(combat: RoomCombat) -> void:
	var cue_cb := Callable(_manager, "play_sfx").bind("bow_full_charge")
	if not combat.bow_perfect_cue.is_connected(cue_cb):
		combat.bow_perfect_cue.connect(cue_cb)
	var volley_cb := Callable(self, "_on_player_volley_fired").bind(combat)
	if not combat.player_volley_fired.is_connected(volley_cb):
		combat.player_volley_fired.connect(volley_cb)
	var receipt_cb := Callable(self, "_on_damage_receipt").bind(combat)
	if not combat.damage_receipt.is_connected(receipt_cb):
		combat.damage_receipt.connect(receipt_cb)


func _on_player_volley_fired(_attack_id: int, _kind: String, _count: int, combat: RoomCombat) -> void:
	var player := _combat_player(combat)
	if player == null:
		return
	match player.get_weapon_id():
		WeaponActions.BOW:
			_manager.play_sfx("bow_release")
		WeaponActions.STAFF:
			_manager.play_sfx("staff_cast")


func _on_damage_receipt(receipt: Dictionary, combat: RoomCombat) -> void:
	var source_kind := str(receipt.get("source_kind", "primary"))
	if source_kind == "dot" or source_kind == "echo":
		return
	var player := receipt.get("source") as Player
	if player == null:
		player = _combat_player(combat)
	if player == null:
		return
	match player.get_weapon_id():
		WeaponActions.LONGSWORD:
			_manager.play_sfx("longsword_impact")
		WeaponActions.DUAL_BLADES:
			_manager.play_sfx("dual_blades_impact")
		WeaponActions.BOW:
			_manager.play_sfx("bow_impact")
		WeaponActions.STAFF:
			var attack_id := int(receipt.get("attack_id", -1))
			if source_kind in ["beam", "chain"] and attack_id != _staff_beam_cast_id:
				_staff_beam_cast_id = attack_id
				_manager.play_sfx("staff_cast")
			_manager.play_sfx("staff_burst")


func _bind_player(player: Player) -> void:
	var pid := player.get_instance_id()
	_player_health[pid] = player.get_health()
	_player_last_stand_charges[pid] = player.get_last_stand_charges()
	_player_attack_box[pid] = player.has_attack_box() if player.is_node_ready() else false
	var ls_cb := Callable(self, "_on_player_last_stand")
	if not player.last_stand_triggered.is_connected(ls_cb):
		player.last_stand_triggered.connect(ls_cb)
	var charges_cb := Callable(self, "_on_player_last_stand_charges_changed").bind(player)
	if not player.last_stand_charges_changed.is_connected(charges_cb):
		player.last_stand_charges_changed.connect(charges_cb)
	var hp_cb := Callable(self, "_on_player_health_changed").bind(player)
	if not player.health_changed.is_connected(hp_cb):
		player.health_changed.connect(hp_cb)
	var exit_cb := Callable(self, "_on_player_exiting").bind(player)
	if not player.tree_exiting.is_connected(exit_cb):
		player.tree_exiting.connect(exit_cb, Object.CONNECT_ONE_SHOT)


func _on_player_last_stand() -> void:
	_manager.play_sfx("combat_last_stand_shatter")


func _on_player_last_stand_charges_changed(remaining: int, player: Player) -> void:
	if is_instance_valid(player):
		_player_last_stand_charges[player.get_instance_id()] = remaining


func _on_player_health_changed(current_health: int, _max_health: int, player: Player) -> void:
	if not is_instance_valid(player):
		return
	var pid := player.get_instance_id()
	var prev_health: int = int(_player_health.get(pid, current_health))
	var current_charges: int = player.get_last_stand_charges()
	var prev_charges: int = int(_player_last_stand_charges.get(pid, current_charges))
	_player_health[pid] = current_health
	_player_last_stand_charges[pid] = current_charges
	# Player._lose_health 先于 health_changed 扣减 _last_stand_charges，随后才发 last_stand_triggered；
	# 若本事件已消耗锁血次数，则抑制 player_hurt，避免与 last_stand_shatter 叠播。
	if current_health < prev_health and current_charges >= prev_charges:
		_manager.play_sfx("player_hurt")


func _on_player_exiting(player: Player) -> void:
	var pid := player.get_instance_id()
	_player_health.erase(pid)
	_player_last_stand_charges.erase(pid)
	_player_attack_box.erase(pid)


func _poll_room_player(room: BattleRoom) -> void:
	var player := room.get_player()
	if not is_instance_valid(player) or not player.is_node_ready() or player.weapon_actions == null:
		return
	var pid := player.get_instance_id()
	var active := player.has_attack_box()
	var prev := bool(_player_attack_box.get(pid, false))
	_player_attack_box[pid] = active
	if active and not prev:
		match player.get_weapon_id():
			WeaponActions.LONGSWORD:
				_manager.play_sfx("longsword_swing")
			WeaponActions.DUAL_BLADES:
				var second := player.weapon_actions != null and player.weapon_actions.is_second_slash
				_manager.play_sfx("dual_blades_second" if second else "dual_blades_first")


func _poll_room_enemies(room: BattleRoom) -> void:
	for enemy in room.get_enemies():
		if not is_instance_valid(enemy):
			continue
		var eid := enemy.get_instance_id()
		var telegraphing := enemy.is_telegraphing()
		var prev_tele := bool(_enemy_telegraph.get(eid, false))
		_enemy_telegraph[eid] = telegraphing
		if telegraphing and not prev_tele:
			_manager.play_sfx("enemy_warning")
		var dying := enemy.is_dying()
		var prev_dying := bool(_enemy_dying.get(eid, false))
		_enemy_dying[eid] = dying
		if dying and not prev_dying:
			_manager.play_sfx("enemy_fade")


func _poll_run_coins(ctrl: RunController) -> void:
	if not is_instance_valid(ctrl):
		return
	var state := ctrl.get_run_state()
	if state == null:
		return
	var rid := ctrl.get_instance_id()
	var coins := state.collected_coins
	var prev := int(_last_run_coins.get(rid, coins))
	_last_run_coins[rid] = coins
	if coins > prev:
		play_pickup_coin()


func _bind_ui_button(button: BaseButton) -> void:
	if _is_inside_codex_paging(button):
		var page_cb := Callable(_manager, "play_sfx").bind("ui_page_next")
		if not button.pressed.is_connected(page_cb):
			button.pressed.connect(page_cb)
		return
	if _has_ui_ancestor(button):
		var cb := Callable(_manager, "play_sfx").bind("ui_menu_confirm")
		if not button.pressed.is_connected(cb):
			button.pressed.connect(cb)


static func _is_inside_codex_paging(button: BaseButton) -> bool:
	if button.name not in ["Prev", "Next"]:
		return false
	var current: Node = button.get_parent()
	while current != null:
		if current is CodexView:
			return true
		current = current.get_parent()
	return false


static func _has_ui_ancestor(node: Node) -> bool:
	var current: Node = node.get_parent()
	while current != null:
		if current is TitleView or current is SaveSlotView or current is TechTreeView \
				or current is TouchSettings or current is PauseMenuView or current is CodexView \
				or current is ShopView or current is RestView or current is EventView \
				or current is ContractView or current is WeaponReselectView or current is RouteView:
			return true
		current = current.get_parent()
	return false


func _prune_invalid() -> void:
	_active_rooms = _active_rooms.filter(func(r): return is_instance_valid(r) and r.is_inside_tree())
	_run_controllers = _run_controllers.filter(func(c): return is_instance_valid(c) and c.is_inside_tree())
	if _active_rooms.is_empty():
		_manager.set_physics_process(false)


static func _combat_player(combat: RoomCombat) -> Player:
	if not is_instance_valid(combat):
		return null
	var p: Variant = combat.get("_player")
	return p as Player if p is Player and is_instance_valid(p) else null


static func _find_run_controller_ancestor(node: Node) -> RunController:
	var current: Node = node.get_parent()
	while current != null:
		if current is RunController:
			return current as RunController
		current = current.get_parent()
	return null


func _play_ui_confirm_arg(_a = null) -> void:
	_manager.play_sfx("ui_menu_confirm")


func _play_ui_confirm_multi(_a = null, _b = null, _c = null, _d = null, _e = null) -> void:
	_manager.play_sfx("ui_menu_confirm")


func _play_ui_confirm_reselect(_a = null, _b = null, _c = null) -> void:
	_manager.play_sfx("ui_menu_confirm")
