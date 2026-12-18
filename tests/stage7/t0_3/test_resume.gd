extends "res://tests/stage7/t0_3/legacy_fixture.gd"


const SLOT := 1
# 规格 §3 的普通敌人按路线分组，允许新装配调整同层波次。
const L1 := ["fern_beetle", "sea_lily", "hallucigenia", "anomalocaris", "trilobite",
	"calamite_stick", "cycad_newt"]
const L2A := ["cockatrice", "jackalope", "tsuchinoko", "fresno_nightcrawler", "kelpie", "mandrake", "bifang"]
const L2B := ["greenhouse_bot", "scanner_drone", "sample_carrier", "pruner_spider",
	"mist_sweeper", "prism_relay", "grow_light_orb"]
const L3 := ["goblin_scout", "half_elf_archer", "tiefling_lanternist", "gnome_crossbowman",
	"halfling_troubadour", "dwarf_hammerer"]
var _run: RunController


func after_test() -> void:
	if is_instance_valid(_run):
		_run.free()
	super.after_test()


# 冻结的阶段 6 信封即逐字段期望值。统一整数和 JSON 数字后比较，保留数组顺序。
func _same(actual: Variant, expected: Variant) -> void:
	assert_str(JSON.stringify(actual)).is_equal(JSON.stringify(expected))


func _resume_twice(name: String, phase: String) -> void:
	_install(name, "run_slot_1.json")
	var original := FileAccess.get_file_as_string(DIR + name + ".json")
	var expected: Dictionary = JSON.parse_string(original).payload
	assert_int(int(expected.route_version)).is_equal(1)
	assert_str(expected.resume_phase).is_equal(phase)
	for boot in 2:
		if boot == 1:
			_run.free()
		_run = Fixture.instantiate(_root)
		add_child(_run)
		var record := RunSaveCodec.store(_root, SLOT).read()
		assert_int(record.status).is_equal(SaveStore.Status.OK)
		assert_int(record.envelope.schema_version).is_equal(3)
		assert_int(_run.resume_run(SLOT, record.envelope)).is_equal(OK)
		_same(_run.get_route(), expected.route)
		_same(_run.get_run_state().snapshot(), expected.run_state)
		_same(_run.get_offered_contracts(), expected.offered_contracts)
		for key in RunSaveCodec.TIMING_FIELDS:
			assert_float(_run.get_timing_stats()[key]).is_equal_approx(expected.timing[key], 0.000000001)
		assert_str(FileAccess.get_file_as_string(_root.path_join("run_slot_1.json"))).is_equal(original)


func _assert_spawn(allowed: Array, previous: Array = []) -> void:
	var enemies := _run.get_current_room().get_enemies()
	assert_bool(enemies.is_empty()).is_false()
	var expected := previous.duplicate()
	for enemy in enemies:
		var id: String = enemy.get_profile().get("id", enemy.get_kind())
		var canonical: String = MetaSaveStore.LEGACY_ENEMIES.get(id, id)
		assert_bool(canonical in allowed).override_failure_message("路线出敌不符 " + id).is_true()
		if canonical not in expected:
			expected.append(canonical)
	expected.sort()
	var actual: Array = MetaSaveStore.new(_root).read().envelope.payload.encountered.enemies
	assert_array(actual).is_equal(expected)


func test_opening() -> void:
	_resume_twice("opening", "map")
	assert_str(_run.get_run_state().character_id).is_equal("lina")
	assert_str(_run.get_run_state().initial_weapon_id).is_equal("bow")
	assert_bool(_run.select_node(0, 0)).is_true()
	_assert_spawn(L1)


func test_later_purchase() -> void:
	_install("later_purchase", "meta_save.json")
	_resume_twice("opening", "map")
	assert_array(MetaSaveStore.new(_root).read().envelope.payload.unlocked_nodes).is_equal([1, 2, 13])
	var opening: Dictionary = _run.get_run_state().snapshot().run_start_snapshot
	assert_str(opening.content_mode).is_equal("stage6")
	assert_bool(RunContent.unlocked(opening, 1)).is_true()
	assert_bool(RunContent.unlocked(opening, 2)).is_false()


func test_draft() -> void:
	_resume_twice("draft", "contract_draft")
	assert_str(_run.get_offered_contracts()[0].id).is_equal("bow_attack_recovery_rare")
	assert_bool(_run.choose_contract(0)).is_true()
	assert_bool(_run.choose_contract(0)).is_false()


func test_shelf() -> void:
	_resume_twice("shelf", "shop")
	assert_bool(_run.is_awaiting_shop()).is_true()
	assert_int(_run.get_run_state().shop_state.slots.size()).is_equal(6)


func test_choice() -> void:
	_resume_twice("choice", "event_choice")
	assert_bool(_run.submit_event_choice(0)).is_true()
	var expected: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "result.json"))
	_same(_run.get_run_state().snapshot(), expected.payload.run_state)
	assert_bool(_run.submit_event_choice(0)).is_false()


func test_result() -> void:
	_resume_twice("result", "event_result")
	assert_bool(_run.submit_event_choice(0)).is_false()
	assert_int(_run.get_run_state().health).is_equal(8)
	assert_int(_run.get_run_state().currency).is_equal(126)


func test_reselect0() -> void:
	_resume_twice("reselect0", "weapon_reselect")
	assert_bool(_run.continue_weapon_reselect()).is_true()
	assert_str(_run.get_route()[8].variant).is_equal("robot")
	assert_bool(_run.select_node(1, 0)).is_true()
	_assert_spawn(L2B)


func test_reselect1() -> void:
	_resume_twice("reselect1", "weapon_reselect")
	assert_bool(_run.continue_weapon_reselect()).is_true()
	assert_bool(_run.select_node(2, 0)).is_true()
	_assert_spawn(L3)


func test_fantasy() -> void:
	_resume_twice("fantasy", "map")
	assert_str(_run.get_route()[8].variant).is_equal("fantasy_beast")
	assert_bool(_run.select_node(1, 0)).is_true()
	_assert_spawn(L2A)


func test_door() -> void:
	_resume_twice("door", "map")
	assert_int(_run.get_run_state().health).is_equal(30)
	assert_int(_run.get_run_state().currency).is_equal(295)
	assert_str(FileAccess.get_file_as_string(DIR + "door.json")).is_equal(FileAccess.get_file_as_string(DIR + "interrupted.json"))


func test_interrupted() -> void:
	_resume_twice("interrupted", "map")
	assert_int(_run.get_run_state().floor_index).is_equal(2)
	assert_int(_run.get_run_state().node_index).is_equal(6)
	assert_object(_run.get_current_room()).is_null()
	assert_bool(_run.select_node(2, 7)).is_true()
	_assert_spawn(["wardens"])
	assert_array(MetaSaveStore.new(_root).read().envelope.payload.encountered.enemies).is_equal(["wardens"])
	assert_str(FileAccess.get_file_as_string(_root.path_join("run_slot_1.json"))).is_equal(FileAccess.get_file_as_string(DIR + "door.json"))


func test_after_spawn() -> void:
	_install("after_spawn", "meta_save.json")
	_resume_twice("interrupted", "map")
	var store := MetaSaveStore.new(_root)
	var before := store.read().envelope
	assert_int(before.payload.encountered.enemies.count("wardens")).is_equal(1)
	assert_bool(_run.select_node(2, 7)).is_true()
	_assert_spawn(["wardens"], before.payload.encountered.enemies)
	assert_int(store.read().envelope.revision).is_equal(before.revision)


func test_physical_slots_keep_separate_checkpoints() -> void:
	var names := ["opening", "draft", "result"]
	for slot in 3:
		var record: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + names[slot] + ".json"))
		record.payload.slot_index = slot
		record.payload.run_id = "physical-%d" % slot
		assert_int(RunSaveCodec.store(_root, slot).write(record)).is_equal(OK)
	for boot in 2:
		for slot in 3:
			var run := Fixture.instantiate(_root)
			add_child(run)
			var saved := RunSaveCodec.store(_root, slot).read().envelope
			assert_str(saved.payload.run_id).is_equal("physical-%d" % slot)
			assert_int(run.resume_run(slot, saved)).is_equal(OK)
			assert_bool(run.is_awaiting_contract()).is_equal(slot == 1)
			assert_bool(run.is_awaiting_event()).is_equal(slot == 2)
			_same(run.get_run_state().snapshot(), saved.payload.run_state)
			run.free()
