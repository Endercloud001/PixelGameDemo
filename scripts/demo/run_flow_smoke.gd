extends Node

## 导出产物真实入口全流程烟测：在无源码目录的导出 EXE 中启动 res://scenes/run/run.tscn，
## 验证非法种子拦截、固定种子走完 3 层 24 节点（含普通/精英/商店/休息回血/事件/第 1-2 层三步重塑/第 3 层通关）、
## 验证结算 M 实际入账与分项计时，以及同种子重开货币归 99。

const RUN_SCENE := preload("res://scenes/run/run.tscn")
const BattleSettlement = preload("res://scripts/demo/battle_settlement.gd")
const SEED := 42
const START_WEAPON := "dual_blades"
const BOSS_SWAP_WEAPONS := ["bow", "staff"]

var _run: RunController
var _save_root := ""
var _owns_save_root := false


func _ready() -> void:
	print(
		"SMOKE_RUN runtime exported=%s exec=%s"
		% [str(OS.has_feature("template")), OS.get_executable_path()]
	)
	call_deferred("_run_smoke")


func _fail(reason: String) -> void:
	push_error("SMOKE_RUN FAIL: %s" % reason)
	print("SMOKE_RUN FAIL: %s" % reason)
	get_tree().quit(1)


func _wait_ticks(count: int) -> void:
	for _i in count:
		await get_tree().physics_frame


func _exit_tree() -> void:
	if not _owns_save_root:
		return
	for file_name in DirAccess.get_files_at(_save_root):
		DirAccess.remove_absolute(_save_root.path_join(file_name))
	DirAccess.remove_absolute(_save_root)


## 离开驻留节点后必须回到地图、当前节点已结算，且下一节点已开放。
func _assert_map_after_leave(view, node_type: String, f: int, n: int) -> bool:
	var route_view := _run.get_node("RouteView") as RouteView
	var state := _run.get_run_state()
	if not state.is_node_settled():
		_fail("%s node did not settle after leave at (%d, %d)" % [node_type, f, n])
		return false
	if view.visible or _run.get_current_room() != null:
		_fail("%s view or room still visible after leave at (%d, %d)" % [node_type, f, n])
		return false
	if (
		not route_view.visible
		or _run.is_awaiting_node_option()
		or _run.is_awaiting_shop()
		or _run.is_awaiting_rest()
		or _run.is_awaiting_event()
	):
		_fail("%s leave did not return to an unlocked map at (%d, %d)" % [node_type, f, n])
		return false
	var next_floor := f
	var next_node := n + 1
	if next_node >= RouteGenerator.NODES_PER_FLOOR:
		next_floor += 1
		next_node = 0
	if next_floor < RouteGenerator.FLOOR_COUNT and not route_view.is_node_selectable(next_floor, next_node):
		_fail("%s leave did not open next node at (%d, %d)" % [node_type, f, n])
		return false
	return true


func _click_control(control: Control) -> void:
	var center := control.get_global_rect().get_center()
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = center
		event.global_position = center
		_run.get_viewport().push_input(event, true)


func _tap_control(control: Control) -> void:
	for pressed in [true, false]:
		var event := InputEventScreenTouch.new()
		event.pressed = pressed
		event.position = control.get_global_rect().get_center()
		_run.get_viewport().push_input(event, true)


func _run_smoke() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() not in [0, 1, 3]:
		_fail("expected an isolated save root, optionally followed by cold-resume M and run id")
		return
	var cold_resume := args.size() == 3
	if args.is_empty():
		var temp := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
		if temp.is_empty():
			temp = OS.get_environment("TMP") if OS.get_name() == "Windows" else "/tmp"
		if temp.is_empty():
			_fail("temporary directory is unavailable")
			return
		_save_root = temp.path_join("pixel-run-smoke-" + Crypto.new().generate_random_bytes(12).hex_encode())
		_owns_save_root = true
	else:
		_save_root = args[0]
	_save_root = _save_root.replace("\\", "/")
	if not _save_root.is_absolute_path() or cold_resume != DirAccess.dir_exists_absolute(_save_root):
		_fail("smoke requires an isolated path that exists only for the cold-resume invocation")
		return

	_run = RUN_SCENE.instantiate() as RunController
	if _run == null:
		_fail("unable to instantiate res://scenes/run/run.tscn")
		return
	_run.set_save_root(_save_root)
	add_child(_run)
	var title := _run.get_node("TitleView") as TitleView
	var slots := _run.get_node("SaveSlotView") as SaveSlotView
	if not title.visible or not (_run.get_node("TitleView/Main/Title") as Label).text == "Qliphoth":
		_fail("startup did not show the title")
		return
	if cold_resume and (_run.get_node("TitleView/Main/Balance") as Label).text != "累计 M：%s" % args[1]:
		_fail("cold title did not show the settled M balance")
		return
	await _wait_ticks(SaveMenuView.INPUT_GRACE_TICKS + 1)
	_click_control(title.get_node("Main/StartButton") as Control)
	if not slots.visible or slots.get_node("Main/Cards").get_child_count() != 3:
		_fail("Start Game did not show three save slots")
		return
	print("SMOKE_RUN title=pass slots=3")
	await _wait_ticks(SaveMenuView.INPUT_GRACE_TICKS + 1)
	if cold_resume:
		_check_cold_resume(slots, args[1], args[2])
		return
	_click_control(slots.get_node("Main/Cards/Slot0/PrimaryButton") as Control)
	await _wait_ticks(SaveMenuView.INPUT_GRACE_TICKS + 1)

	var input := slots.get_node("Dialog/SeedInput") as LineEdit
	var confirm := slots.get_node("Dialog/ConfirmButton") as Control
	input.text = "9999999999"
	_click_control(confirm)
	var hint := slots.get_node("Dialog/Hint") as Label
	if _run.get_run_state() != null or DirAccess.dir_exists_absolute(_save_root) \
			or not input.is_visible_in_tree() or hint.text != RouteView.SEED_ERROR_TEXT:
		_fail("invalid seed started a run or created a save")
		return
	print("SMOKE_RUN invalid_seed=pass")

	input.text = str(SEED)
	var weapons := slots.get_node("Dialog/Weapons")
	if weapons.get_child_count() != 4:
		_fail("expected four starting weapon buttons")
		return
	for weapon_id in ContractDraft.WEAPONS:
		var option := weapons.get_node_or_null(weapon_id) as Button
		if option == null or not option.is_visible_in_tree() or option.disabled:
			_fail("starting weapon unavailable: %s" % weapon_id)
			return
	_tap_control(weapons.get_node(START_WEAPON) as Control)
	_click_control(confirm)
	if _run.get_run_state() == null or _run.get_run_state().seed_value != SEED:
		_fail("valid seed submission did not start seed %d" % SEED)
		return
	if not _assert_weapon_checkpoint(START_WEAPON):
		return
	print("SMOKE_RUN start_weapons=4 weapon=%s" % START_WEAPON)
	await _wait_ticks(3)

	var route := _run.get_route()
	if route.size() != RouteGenerator.FLOOR_COUNT * RouteGenerator.NODES_PER_FLOOR:
		_fail("unexpected route size: %d" % route.size())
		return
	var floor_2_variant: String = str(RouteGenerator.node_at(route, 1, 0).get("variant", ""))
	if not (floor_2_variant in RouteGenerator.FLOOR_2_VARIANTS):
		_fail("missing floor 2 variant: %s" % floor_2_variant)
		return

	var took_first_damage := false
	var healed_at_rest := false
	for f in RouteGenerator.FLOOR_COUNT:
		for n in RouteGenerator.NODES_PER_FLOOR:
			var node_type: String = str(RouteGenerator.node_at(route, f, n).get("type", ""))
			if not _run.select_node(f, n):
				_fail("select_node failed at (%d, %d) type=%s" % [f, n, node_type])
				return
			if node_type in RunController.COMBAT_TYPES:
				var room := _run.get_current_room()
				if room == null:
					_fail("null room at (%d, %d)" % [f, n])
					return
				var state_in_battle := _run.get_run_state()
				var player := room.get_player()
				var camera := room.get_node("Camera") as FollowCamera
				if room.world_scale != 2.0 or camera.zoom != Vector2.ONE:
					_fail("normal run did not enter the 2x room")
					return
				if player.get_benedictions() != state_in_battle.owned_benedictions \
						or player.get_run_multipliers() != RunBuild.multipliers(
							RunBuild.merge([], state_in_battle.all_marks())
						):
					_fail("battle did not install the run benedictions or marks")
					return
				print("SMOKE_RUN battle floor=%d node=%d type=%s scale=%.0f kinds=%s marks=%d benedictions=%s" % [
					f, n, node_type, room.world_scale, room.get_enemy_kinds(),
					state_in_battle.all_marks().size(), state_in_battle.owned_benedictions,
				])
				room.parameters.edit("enemy.death_fade_ticks", 2)
				await get_tree().physics_frame
				if not took_first_damage:
					var enemies := room.get_enemies()
					if enemies.is_empty():
						_fail("no enemies to damage player at (%d, %d)" % [f, n])
						return
					if not player.take_damage(1, enemies[0].global_position):
						_fail("failed to damage player for rest verification")
						return
					took_first_damage = true
					await _wait_ticks(2)
				if not await BattleSettlement.win_node(room, _run, node_type, f):
					_fail("did not clear combat at (%d, %d) type=%s" % [f, n, node_type])
					return
				if node_type == RouteGenerator.TYPE_BOSS:
					if f < BOSS_SWAP_WEAPONS.size():
						await _wait_ticks(SaveMenuView.INPUT_GRACE_TICKS + 1)
						if not _swap_weapon_after_boss(f):
							return
				elif not _run.choose_contract((f + n) % 3):
					_fail("choose_contract failed at (%d, %d)" % [f, n])
					return
			elif node_type == RouteGenerator.TYPE_SHOP:
				var shop_view := _run.get_shop_view()
				var shop_state := _run.get_run_state()
				var bought_slot := -1
				var order := range(shop_state.shop_slots().size())
				if shop_state.owned_benedictions.is_empty() and order.has(ShopInventory.BENEDICTION_SLOT):
					order.erase(ShopInventory.BENEDICTION_SLOT)
					order.push_front(ShopInventory.BENEDICTION_SLOT)
				for slot_index in order:
					if not shop_state.can_buy_shop_slot(slot_index):
						continue
					if not _run.submit_shop_purchase(slot_index):
						# 弓契约冲突时，首次请求只打开确认框，确认后才会售出。
						var dialog := shop_view.get_node("ConflictDialog") as ContractConflictDialog
						if not dialog.is_visible_in_tree():
							_fail("shop slot %d purchase failed at (%d, %d)" % [slot_index, f, n])
							return
						dialog.confirm()
						print("SMOKE_RUN shop_conflict_confirmed floor=%d node=%d slot=%d" % [f, n, slot_index])
					if not bool(shop_state.shop_slots()[slot_index]["sold"]):
						_fail("shop slot %d not marked sold at (%d, %d)" % [slot_index, f, n])
						return
					bought_slot = slot_index
					break
				if bought_slot < 0:
					_fail("no affordable shop slot at (%d, %d)" % [f, n])
					return
				print("SMOKE_RUN purchase floor=%d node=%d slot=%d item=%s" % [
					f, n, bought_slot, shop_state.shop_slots()[bought_slot]["item_id"],
				])
				# 购买后必须仍驻留商店、当前节点未结算且地图不可见；只有显式离开才开放下一节点。
				if not _run.is_awaiting_shop() or not shop_view.visible or shop_state.is_node_settled():
					_fail("shop did not stay resident after purchase at (%d, %d)" % [f, n])
					return
				if (_run.get_node("RouteView") as RouteView).visible:
					_fail("route map visible during shop stay at (%d, %d)" % [f, n])
					return
				if not _run.submit_shop_leave():
					_fail("shop leave failed at (%d, %d)" % [f, n])
					return
				if not _assert_map_after_leave(shop_view, node_type, f, n):
					return
			elif node_type == RouteGenerator.TYPE_REST:
				var rest_view := _run.get_rest_view()
				var max_hp := _run.get_run_state().effective_max_health()
				if _run.get_run_state().health < max_hp:
					var hp_before := _run.get_run_state().health
					if not _run.submit_node_option_primary():
						_fail("rest heal failed at (%d, %d)" % [f, n])
						return
					var expected_hp := mini(max_hp, hp_before + RunState.rest_heal_amount(max_hp))
					if _run.get_run_state().health != expected_hp:
						_fail("rest heal amount mismatch: got=%d want=%d" % [_run.get_run_state().health, expected_hp])
						return
					healed_at_rest = true
				if _run.is_awaiting_rest() and not _run.submit_rest_leave():
					_fail("rest leave failed at (%d, %d)" % [f, n])
					return
				if not _assert_map_after_leave(rest_view, node_type, f, n):
					return
			else:
				if not _run.is_awaiting_event() or not _run.submit_node_option_leave():
					_fail("event leave failed at (%d, %d)" % [f, n])
					return
				if not _assert_map_after_leave(_run.get_event_view(), node_type, f, n):
					return
			print("SMOKE_RUN node_settled floor=%d node=%d type=%s" % [f, n, node_type])

	if not healed_at_rest:
		_fail("never healed at rest node during 24-node run")
		return

	var state := _run.get_run_state()
	if state.owned_benedictions.is_empty():
		_fail("24-node run did not purchase a benediction")
		return
	if state.seen_event_ids.size() != 6:
		_fail("expected six unique events during the 24-node run")
		return
	await get_tree().process_frame
	var summary := _run.get_summary_text()
	var earned := state.meta_currency_preview()
	var balance := MetaSaveStore.new(_save_root).read()
	if earned <= 0 or balance.status != SaveStore.Status.OK or balance.envelope["payload"]["meta_currency"] != earned:
		_fail("settlement did not persist the amount earned")
		return
	if RunSaveCodec.store(_save_root, 0).read().status != SaveStore.Status.EMPTY:
		_fail("settlement did not release slot 0")
		return
	print("SMOKE_RUN settlement=pass m=%d" % earned)
	for expected in [RunController.VICTORY_TITLE, "本局获得 M：%d" % earned, "累计 M：%d" % earned, "阶段1占位基线/取证"]:
		if not summary.contains(expected):
			_fail("summary missing '%s'" % expected)
			return

	var timings := _run.get_timing_stats()
	var total_s := float(timings["total_seconds"])
	var battle_s := float(timings["battle_seconds"])
	var non_battle_s := float(timings["non_battle_seconds"])
	if total_s <= 0.0 or battle_s <= 0.0 or non_battle_s <= 0.0 or absf(total_s - (battle_s + non_battle_s)) > 0.001:
		_fail("invalid timing stats: %s" % str(timings))
		return

	print("SMOKE_RUN route_nodes=%d floor2_variant=%s healed_at_rest=%s" % [route.size(), floor_2_variant, str(healed_at_rest)])
	print(
		"SMOKE_RUN summary currency=%d health=%d m=%d total_s=%.3f battle_s=%.3f non_battle_s=%.3f"
		% [
			state.currency,
			state.health,
			state.meta_currency_preview(),
			float(timings["total_seconds"]),
			float(timings["battle_seconds"]),
			float(timings["non_battle_seconds"]),
		]
	)

	# 黑场结束后检查玩家实际看到的滚动内容，重开按钮固定在滚动区域之外。
	await _wait_ticks(RunController.RESTART_GRACE_TICKS + 1)
	var roll := _run.get_node("Message/Settlement/Clip/Roll") as Label
	if not roll.is_visible_in_tree() or not roll.text.contains("累计 M：%d" % earned):
		_fail("settlement roll did not show the credited balance after blackout")
		return
	var start_y := roll.position.y
	await _wait_ticks(12)
	if roll.position.y >= start_y:
		_fail("settlement roll did not advance")
		return
	_click_control(_run.get_node("Message/RestartSameSeedButton") as Control)
	var restarted_save := RunSaveCodec.store(_save_root, 0).read()
	if _run.is_awaiting_restart() or restarted_save.status != SaveStore.Status.OK:
		_fail("restart_same_seed failed")
		return
	var reset_state := _run.get_run_state()
	if (
		reset_state.currency != EconomyRules.start_currency()
		or reset_state.seed_value != SEED
		or reset_state.health != EconomyRules.initial_health()
		or not reset_state.selected_marks.is_empty()
	):
		_fail("restart_same_seed did not reset state cleanly")
		return
	print("SMOKE_RUN restart currency=%d health=%d" % [reset_state.currency, reset_state.health])
	if not _owns_save_root:
		var run_id: String = restarted_save.envelope["payload"]["run_id"]
		if not _run.select_node(0, 0) or _run.get_current_room() == null:
			_fail("could not enter the first battle before the cold restart")
			return
		print("SMOKE_RUN cold_fixture m=%d run_id=%s" % [earned, run_id])
	print("SMOKE_RUN PASS")
	get_tree().quit(0)


func _assert_weapon_checkpoint(weapon_id: String) -> bool:
	var save := RunSaveCodec.store(_save_root, 0).read()
	if (save.status != SaveStore.Status.OK
			or save.envelope["payload"]["run_state"]["weapon_id"] != weapon_id
			or save.envelope["payload"]["resume_phase"] != RunSaveCodec.MAP):
		_fail("map checkpoint did not persist weapon %s" % weapon_id)
		return false
	return true


func _swap_weapon_after_boss(floor_index: int) -> bool:
	var view := _run.get_node("WeaponReselectView") as WeaponReselectView
	var weapon_id: String = BOSS_SWAP_WEAPONS[floor_index]
	if not view.visible or not _run.is_awaiting_weapon_reselect():
		_fail("missing weapon swap screen after floor %d" % (floor_index + 1))
		return false
	for action: String in ["Reshape", weapon_id, "ConfirmSwap"]:
		var control := view.get_node_or_null("Actions/" + action) as Control
		if control == null or not control.is_visible_in_tree() or (control is Button and control.disabled):
			_fail("weapon swap action unavailable after floor %d: %s" % [floor_index + 1, action])
			return false
		_tap_control(control)
	var route_view := _run.get_node("RouteView") as RouteView
	if (view.visible or not route_view.visible or _run.is_awaiting_weapon_reselect()
			or not route_view.is_node_selectable(floor_index + 1, 0)
			or _run.get_run_state().weapon_id != weapon_id):
		_fail("weapon swap did not restore the next floor map: %s" % weapon_id)
		return false
	if not _assert_weapon_checkpoint(weapon_id):
		return false
	print("SMOKE_RUN boss_swap floor=%d weapon=%s map=pass" % [floor_index + 1, weapon_id])
	return true


func _check_cold_resume(slots: SaveSlotView, earned: String, run_id: String) -> void:
	var primary := slots.get_node("Main/Cards/Slot0/PrimaryButton") as Control
	if (primary.get_node("Fill/Label") as Label).text != "读档":
		_fail("cold slot did not show Read Save")
		return
	var save := RunSaveCodec.store(_save_root, 0).read()
	if save.status != SaveStore.Status.OK or save.envelope["payload"]["run_id"] != run_id \
			or save.envelope["payload"]["resume_phase"] != RunSaveCodec.MAP:
		_fail("first battle did not preserve the same pre-battle checkpoint")
		return
	_click_control(primary)
	var state := _run.get_run_state()
	var map := _run.get_node("RouteView") as RouteView
	if state == null or state.seed_value != SEED or not map.visible or _run.get_current_room() != null:
		_fail("Read Save did not restore the same seed to the map")
		return
	if not _run.select_node(0, 0) or _run.get_current_room() == null:
		_fail("first battle could not be reentered after cold resume")
		return
	print("SMOKE_RUN cold_resume=pass m=%s run_id=%s" % [earned, run_id])
	get_tree().quit(0)
