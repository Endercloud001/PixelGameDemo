extends "res://tests/stage7/t0_3/legacy_fixture.gd"


func _single(old_id: String, expected: String) -> void:
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DIR + "empty.json"))
	old.payload.encountered.enemies = [old_id]
	var current := MetaSaveStore.schema().migrate(old, SaveSchema.META_SAVE)
	assert_int(current.schema_version).is_equal(3)
	assert_array(current.payload.encountered.enemies).is_equal([expected])
	assert_array(old.payload.encountered.enemies).is_equal([old_id])
	assert_dict(MetaSaveStore.schema().migrate(current, SaveSchema.META_SAVE)).is_equal(current)


func test_chaser_to_fern_beetle() -> void:
	_single("chaser", "fern_beetle")


func test_plant_to_sea_lily() -> void:
	_single("plant", "sea_lily")


func test_elite_to_lepiceros() -> void:
	_single("elite", "lepiceros")


func test_fantasy_beast_moss_stalker_to_cockatrice() -> void:
	_single("fantasy_beast_moss_stalker", "cockatrice")


func test_fantasy_beast_spore_spitter_to_fresno_nightcrawler() -> void:
	_single("fantasy_beast_spore_spitter", "fresno_nightcrawler")


func test_fantasy_beast_thorn_charger_to_griffon() -> void:
	_single("fantasy_beast_thorn_charger", "griffon")


func test_robot_scrap_crawler_to_greenhouse_bot() -> void:
	_single("robot_scrap_crawler", "greenhouse_bot")


func test_robot_turret_drone_to_scanner_drone() -> void:
	_single("robot_turret_drone", "scanner_drone")


func test_robot_siege_ram_to_shield_rammer() -> void:
	_single("robot_siege_ram", "shield_rammer")


func test_humanoid_blade_raider_to_goblin_scout() -> void:
	_single("humanoid_blade_raider", "goblin_scout")


func test_humanoid_hex_caster_to_tiefling_lanternist() -> void:
	_single("humanoid_hex_caster", "tiefling_lanternist")


func test_humanoid_templar_charger_to_orc_vanguard() -> void:
	_single("humanoid_templar_charger", "orc_vanguard")


func test_chimera_boss_to_permian_therapsid() -> void:
	_single("chimera_boss", "permian_therapsid")


func test_fantasy_beast_boss_to_quetzalcoatl() -> void:
	_single("fantasy_beast_boss", "quetzalcoatl")


func test_robot_boss_to_central_mainframe() -> void:
	_single("robot_boss", "central_mainframe")


func test_humanoid_boss_to_wardens() -> void:
	_single("humanoid_boss", "wardens")


func _chapter(name: String, count: int, complete: bool) -> void:
	var old := _install(name)
	var path := _root.path_join(MAIN)
	var original := FileAccess.get_file_as_bytes(path)
	var book := CodexCatalog.new()
	assert_str(book.load_book()).is_empty()
	var current := MetaSaveStore.new(_root).read().envelope
	assert_int(current.schema_version).is_equal(3)
	var payload: Dictionary = current.payload
	assert_dict(book.progress("enemies", payload)).is_equal({"encountered_count": count, "total_count": 43})
	for id in book.ids("enemies"):
		assert_bool(book.card("enemies", id, payload).has("archive")).is_equal(complete)
	for field in ["collection_prefs", "settled_run_ids_by_slot", "meta_currency", "unlocked_nodes"]:
		assert_str(JSON.stringify(payload[field])).is_equal(JSON.stringify(old.payload[field]))
	for chapter in ["events", "contracts"]:
		assert_array(payload.encountered[chapter]).is_equal(old.payload.encountered[chapter])
	assert_bool(FileAccess.get_file_as_bytes(path) == original).is_true()


func test_empty() -> void:
	_chapter("empty", 0, false)


func test_partial() -> void:
	_chapter("partial", 4, false)


func test_partial22() -> void:
	_chapter("partial22", 4, true)


func test_full22() -> void:
	_chapter("full22", 16, true)
	var store := MetaSaveStore.new(_root)
	var revision: int = store.read().envelope.revision
	assert_int(store.record_encounters({"enemies": ["chaser", "fern_beetle", "humanoid_boss", "wardens"]})).is_equal(OK)
	assert_int(store.read().envelope.revision).is_equal(revision)
	assert_int(store.record_encounters({"enemies": ["jackalope", "jackalope"]})).is_equal(OK)
	var saved: Dictionary = MetaSaveStore.new(_root).read().envelope
	assert_int(saved.payload.encountered.enemies.size()).is_equal(17)
	assert_int(saved.revision).is_equal(revision + 1)
	assert_int(int(JSON.parse_string(FileAccess.get_file_as_string(_root.path_join(MAIN))).schema_version)).is_equal(3)


func test_full22_backup() -> void:
	_install("partial")
	_install("full22_backup", MAIN + ".bak")
	assert_int(MetaSaveStore.new(_root).read().envelope.payload.encountered.enemies.size()).is_equal(4)
	_write(MAIN, "{")
	var restored := MetaSaveStore.new(_root).read()
	assert_bool(restored.recovered_from_backup).is_true()
	assert_int(restored.envelope.payload.encountered.enemies.size()).is_equal(16)


func _write(name: String, value: String) -> void:
	var file := FileAccess.open(_root.path_join(name), FileAccess.WRITE)
	file.store_string(value)


func test_unknown() -> void:
	_chapter("unknown", 1, false)
	var old := _install("unknown")
	old.payload.encountered.enemies.push_front("jackalope")
	_write(MAIN, JSON.stringify(old))
	var store := MetaSaveStore.new(_root)
	assert_array(store.read().envelope.payload.encountered.enemies).is_equal(["sea_lily"])
	assert_int(store.record_encounters({"enemies": ["jackalope"]})).is_equal(OK)
	var saved: Dictionary = MetaSaveStore.new(_root).read().envelope.payload
	assert_array(saved.unknown_legacy_enemies).is_equal(["jackalope", "synthetic_unknown"])
	assert_array(saved.encountered.enemies).is_equal(["jackalope", "sea_lily"])
	for invalid in [["plant", "plant"], ["plant", "chaser"]]:
		old.payload.encountered.enemies = invalid
		assert_dict(MetaSaveStore.schema().migrate(old, SaveSchema.META_SAVE)).is_empty()


func test_failed_upgrade_preserves_source() -> void:
	_install("partial")
	var fail := func(_from: String, to: String) -> Variant:
		return ERR_FILE_NO_PERMISSION if to.get_file() == MAIN else null
	var store := MetaSaveStore.new(_root, {"rename": fail})
	assert_int(store.record_encounters({"enemies": ["jackalope"]})).is_equal(ERR_FILE_NO_PERMISSION)
	assert_str(FileAccess.get_file_as_string(_root.path_join(MAIN))).is_equal(FileAccess.get_file_as_string(DIR + "partial.json"))
	assert_int(MetaSaveStore.new(_root).read().envelope.payload.encountered.enemies.size()).is_equal(4)


func test_future_backup_and_corrupt_pair_lock_writes() -> void:
	var future := _install("partial")
	future.schema_version = 4
	_write(MAIN + ".bak", JSON.stringify(future))
	var store := MetaSaveStore.new(_root)
	assert_int(store.record_encounters({"enemies": ["jackalope"]})).is_equal(ERR_UNAVAILABLE)
	assert_str(FileAccess.get_file_as_string(_root.path_join(MAIN))).is_equal(FileAccess.get_file_as_string(DIR + "partial.json"))
	_write(MAIN, "{")
	_write(MAIN + ".bak", "{")
	assert_int(store.record_encounters({"enemies": ["jackalope"]})).is_equal(ERR_FILE_CORRUPT)
	assert_int(MetaSaveStore.new(_root).read().status).is_equal(SaveStore.Status.CORRUPT)


func test_purchase22_changes_only_read_access_in_book() -> void:
	_install("partial")
	var store := MetaSaveStore.new(_root)
	var before: Dictionary = store.read().envelope.payload.encountered
	for id in [1, 2, 3, 4, 5, 17, 18, 19, 22]:
		assert_int(store.purchase_node(id)).is_equal(OK)
	var payload: Dictionary = MetaSaveStore.new(_root).read().envelope.payload
	assert_dict(payload.encountered).is_equal(before)
	assert_int(payload.meta_currency).is_equal(11)
	var book := CodexCatalog.new()
	assert_str(book.load_book()).is_empty()
	assert_int(book.ids("enemies").size()).is_equal(43)
	for id in book.ids("enemies"):
		assert_bool(book.card("enemies", id, payload).has("archive")).is_true()


func test_pending_receipt_after_upgrade_never_credits_twice() -> void:
	_install("full22")
	var fail := func(path: String) -> Variant:
		return ERR_FILE_NO_PERMISSION if path.get_file() == "run_slot_1.json" else null
	var coordinator := SettlementCoordinator.new(_root, {"remove": fail})
	var receipt := {"slot_index": 1, "run_id": "pending", "meta_currency_earned": 4, "outcome": "victory"}
	assert_int(coordinator.settle(receipt)).is_equal(ERR_FILE_NO_PERMISSION)
	assert_int(coordinator.read_meta().envelope.payload.meta_currency).is_equal(15)
	for boot in 2:
		var fresh := SettlementCoordinator.new(_root)
		assert_int(fresh.reconcile()[1].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
		var paid: Dictionary = fresh.read_meta().envelope.payload
		assert_int(paid.meta_currency).is_equal(15)
		assert_array(paid.settled_run_ids_by_slot).is_equal(["synthetic-0", "pending", "synthetic-2"])
		assert_int(paid.encountered.enemies.size()).is_equal(16)


# 来源取自冻结的阶段 6 全收集档。逐对期望由上面的规格 §3 单键用例给出。
func test_legacy_roster_maps_bijectively_into_live_book() -> void:
	var frozen := _install("full22")
	var old_ids: Array = frozen.payload.encountered.enemies
	var sources := MetaSaveStore.LEGACY_ENEMIES.keys()
	sources.sort()
	assert_array(sources).is_equal(old_ids)
	assert_int(sources.size()).is_equal(16)
	var book := CodexCatalog.new()
	assert_str(book.load_book()).is_empty()
	var ids := book.ids("enemies")
	assert_int(ids.size()).is_equal(43)
	var store := MetaSaveStore.new(_root)
	var migrated: Dictionary = store.read().envelope.payload
	assert_array(migrated.unknown_legacy_enemies).is_empty()
	var targets: Array = migrated.encountered.enemies
	assert_int(targets.size()).is_equal(16)
	for target in targets:
		assert_int(targets.count(target)).is_equal(1)
		assert_bool(target in ids).is_true()
		assert_bool(book.card("enemies", target, migrated).seen).is_true()
	var revision: int = store.read().envelope.revision
	assert_int(store.record_encounters({"enemies": old_ids + targets})).is_equal(OK)
	assert_int(store.read().envelope.revision).is_equal(revision)
