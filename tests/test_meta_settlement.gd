extends GdUnitTestSuite

const MAIN := "meta_save.json"
const BACKUP := MAIN + ".bak"
const SLOT_0 := "run_slot_0.json"
const SLOT_1 := "run_slot_1.json"

var _root: String


func before_test() -> void:
	var temp_dir := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp_dir.is_empty():
		temp_dir = ProjectSettings.globalize_path("res://reports")
	_root = temp_dir.replace("\\", "/").path_join(
		"meta-settlement-test-" + Crypto.new().generate_random_bytes(12).hex_encode(),
	)
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)


func after_test() -> void:
	for file_name in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)


func test_cross_slot_retry_keeps_nine_currency_with_a_receipt() -> void:
	_assert_cross_slot_retry("")


func test_cross_slot_retry_keeps_nine_currency_with_only_a_backup() -> void:
	_assert_cross_slot_retry(".bak")


func _assert_cross_slot_retry(remaining_suffix: String) -> void:
	var fault := func(path: String) -> Variant:
		return ERR_FILE_NO_PERMISSION if path.get_file() == SLOT_0 + remaining_suffix else null
	var coordinator := SettlementCoordinator.new(_root, {"remove": fault})
	assert_int(_put_run(0, "A")).is_equal(OK)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(ERR_FILE_NO_PERMISSION)
	assert_int(coordinator.settle(_receipt(1, "B", 5))).is_equal(OK)
	if remaining_suffix == ".bak":
		# The old non-terminal generation is the only survivor when A is revisited.
		assert_int(DirAccess.remove_absolute(_root.path_join(SLOT_0))).is_equal(OK)
	var restarted := SettlementCoordinator.new(_root)
	assert_int(restarted.reconcile()[0].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
	var meta := restarted.read_meta()
	assert_int(meta.envelope["payload"]["meta_currency"]).is_equal(9)
	assert_array(meta.envelope["payload"]["settled_run_ids_by_slot"]).is_equal(["A", "B", ""])
	assert_int(meta.envelope["revision"]).is_equal(2)
	_assert_slot_empty(0)


func test_meta_payload_requires_currency_and_three_physical_slot_ids() -> void:
	var store := SaveStore.new(_root, SaveSchema.META_SAVE, 0, MetaSaveStore.schema())
	var valid := {"meta_currency": 5, "settled_run_ids_by_slot": ["", "B", ""],
		"unknown_legacy_enemies": [], "unlocked_nodes": [], "encountered": {"contracts": [], "enemies": [], "events": []},
		"collection_prefs": MetaSaveStore.DEFAULT_PREFS.duplicate(true)}
	var envelope := _meta_envelope(valid)
	assert_int(store.write(envelope)).is_equal(OK)
	var loaded: Dictionary = SettlementCoordinator.new(_root).read_meta().envelope["payload"]
	assert_dict(loaded).is_equal(valid)
	assert_int(typeof(loaded["meta_currency"])).is_equal(TYPE_INT)
	for fields in [
		{"meta_currency": -1}, {"meta_currency": 2.5}, {"meta_currency": "5"},
		{"meta_currency": true}, {"meta_currency": INF}, {"meta_currency": 9007199254740992},
		{"settled_run_ids_by_slot": ["", "B"]}, {"settled_run_ids_by_slot": ["", "", "", ""]},
		{"settled_run_ids_by_slot": ["", 3, ""]}, {"settled_run_ids_by_slot": {"1": "B"}},
		{"tech_tree": []}, {"unlocked_nodes": [0]}, {"unlocked_nodes": [2]},
		{"unlocked_nodes": [15]}, {"unlocked_nodes": [22]}, {"unlocked_nodes": [26]},
		{"unlocked_nodes": [1, 1]}, {"unlocked_nodes": [2, 1]}, {"unlocked_nodes": [1.5]},
		{"encountered": {}}, {"encountered": {"contracts": [1], "enemies": [], "events": []}},
		{"collection_prefs": {}},
	]:
		var malformed := valid.duplicate(true)
		malformed.merge(fields, true)
		assert_int(store.write(_meta_envelope(malformed))).is_equal(ERR_INVALID_DATA)
	assert_int(store.write(_meta_envelope({"meta_currency": 0}))).is_equal(ERR_INVALID_DATA)


func test_first_credit_replays_receipt_after_main_corruption_before_mirror() -> void:
	var fault := func(path: String, contents: PackedByteArray) -> Variant:
		if path.get_file() == BACKUP + ".tmp" and contents.get_string_from_utf8().contains('"meta_currency":4'):
			return ERR_FILE_CANT_WRITE
		return null
	var interrupted := SettlementCoordinator.new(_root, {"write": fault})
	assert_int(interrupted.settle(_receipt(0, "A", 4))).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(_balance(interrupted)).is_equal(4)
	assert_str(_slot_payload(0)["resume_phase"]).is_equal("terminal_receipt")
	assert_int(_put(MAIN, "broken main")).is_equal(OK)
	var restarted := SettlementCoordinator.new(_root)
	assert_bool(restarted.read_meta().recovered_from_backup).is_true()
	assert_int(_balance(restarted)).is_equal(0)
	assert_int(restarted.reconcile()[0].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
	assert_int(_balance(restarted)).is_equal(4)
	_assert_slot_empty(0)
	_assert_mirrored()


func test_corrupt_main_recovers_all_currency_from_mirrored_backup_after_clear() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	var victory := _receipt(2, "C", 8)
	victory["outcome"] = "victory"
	assert_int(coordinator.settle(victory)).is_equal(OK)
	_assert_slot_empty(0)
	_assert_slot_empty(2)
	_assert_mirrored()
	assert_int(_put(MAIN, "broken main")).is_equal(OK)
	var restarted := SettlementCoordinator.new(_root)
	assert_bool(restarted.read_meta().recovered_from_backup).is_true()
	assert_int(_balance(restarted)).is_equal(12)
	assert_int(restarted.reconcile()[2].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
	assert_int(_balance(restarted)).is_equal(12)


func test_double_corruption_survives_restart_until_explicit_reset_then_replays() -> void:
	assert_int(_put(MAIN, "old main")).is_equal(OK)
	assert_int(_put(BACKUP, "old backup")).is_equal(OK)
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(1, "B", 5))).is_equal(ERR_FILE_CORRUPT)
	var paths := SaveStore.new(_root).quarantined_paths()
	assert_int(paths.size()).is_equal(2)
	for path in paths:
		var expected := "old backup" if path.get_file().begins_with(BACKUP) else "old main"
		assert_str(FileAccess.get_file_as_string(path)).is_equal(expected)
	var restarted := SettlementCoordinator.new(_root)
	assert_int(restarted.read_meta().status).is_equal(SaveStore.Status.CORRUPT)
	assert_int(restarted.purchase_node(1)).is_equal(ERR_FILE_CORRUPT)
	assert_int(restarted.record_encounter("contracts", "c")).is_equal(ERR_FILE_CORRUPT)
	assert_int(restarted.update_collection_prefs({})).is_equal(ERR_FILE_CORRUPT)
	var pending := restarted.reconcile()[1]
	assert_int(pending.status).is_equal(SettlementCoordinator.SlotStatus.PENDING_SETTLEMENT)
	assert_int(pending.error).is_equal(ERR_FILE_CORRUPT)
	assert_str(_slot_payload(1)["resume_phase"]).is_equal("terminal_receipt")
	assert_bool(FileAccess.file_exists(_root.path_join(MAIN))).is_false()
	assert_bool(FileAccess.file_exists(_root.path_join(BACKUP))).is_false()
	assert_int(restarted.confirm_reset_meta()).is_equal(OK)
	_assert_mirrored()
	assert_int(_balance(restarted)).is_equal(0)
	assert_int(restarted.reconcile()[1].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
	assert_int(_balance(restarted)).is_equal(5)
	_assert_slot_empty(1)
	assert_array(Array(SaveStore.new(_root).quarantined_paths())).is_equal(Array(paths))


func test_confirm_reset_can_retry_after_its_mirror_failed() -> void:
	assert_int(_put(MAIN, "old main")).is_equal(OK)
	assert_int(_put(BACKUP, "old backup")).is_equal(OK)
	var fault := func(path: String, _contents: PackedByteArray) -> Variant:
		return ERR_FILE_CANT_WRITE if path.get_file() == BACKUP + ".tmp" else null
	var coordinator := SettlementCoordinator.new(_root, {"write": fault})
	assert_int(coordinator.confirm_reset_meta()).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(coordinator.read_meta().status).is_equal(SaveStore.Status.IO_ERROR)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(ERR_FILE_CANT_WRITE)
	assert_str(_slot_payload(0)["resume_phase"]).is_equal("terminal_receipt")
	var restarted := SettlementCoordinator.new(_root)
	assert_int(restarted.confirm_reset_meta()).is_equal(OK)
	_assert_mirrored()
	assert_int(restarted.reconcile()[0].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
	assert_int(_balance(restarted)).is_equal(4)


func test_abandon_only_deletes_its_slot_and_reports_incomplete_deletion() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	for suffix in ["", ".bak", ".tmp", ".bak.tmp"]:
		assert_int(_put_run(0, "new-run", suffix)).is_equal(OK)
	assert_int(_put_run(1, "keep-me")).is_equal(OK)
	var removed: Array[String] = []
	var fault := func(path: String) -> Variant:
		removed.append(path.get_file())
		return ERR_FILE_NO_PERMISSION if path.get_file() == SLOT_0 + ".bak" else null
	var interrupted := SettlementCoordinator.new(_root, {"remove": fault})
	assert_int(interrupted.abandon_slot(0)).is_equal(ERR_FILE_NO_PERMISSION)
	assert_array(removed).is_equal([SLOT_0 + ".tmp", SLOT_0 + ".bak.tmp", SLOT_0 + ".bak"])
	assert_int(coordinator.reconcile()[0].status).is_equal(SettlementCoordinator.SlotStatus.RESUMABLE)
	var no_op := func(_path: String) -> Variant: return OK
	var incomplete := SettlementCoordinator.new(_root, {"remove": no_op})
	assert_int(incomplete.abandon_slot(0)).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(coordinator.abandon_slot(0)).is_equal(OK)
	_assert_slot_empty(0)
	assert_str(_slot_payload(1)["run_id"]).is_equal("keep-me")
	assert_int(_balance(coordinator)).is_equal(4)


func test_future_and_io_error_slots_are_protected_from_both_cleanup_paths() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	assert_int(coordinator.settle(_receipt(1, "B", 5))).is_equal(OK)
	assert_int(_put_run(0, "A")).is_equal(OK)
	assert_int(_put_run(0, "A", ".bak", RunSaveCodec.RUN_SLOT_SCHEMA_VERSION + 1)).is_equal(OK)
	assert_int(_put_run(1, "B")).is_equal(OK)
	var fault := func(path: String) -> Variant:
		return {"error": ERR_FILE_NO_PERMISSION} if path.get_file() == SLOT_1 else null
	var guarded := SettlementCoordinator.new(_root, {"read": fault})
	var results := guarded.reconcile()
	assert_int(results[0].status).is_equal(SettlementCoordinator.SlotStatus.FUTURE_VERSION)
	assert_int(results[1].status).is_equal(SettlementCoordinator.SlotStatus.IO_ERROR)
	assert_int(guarded.abandon_slot(0)).is_equal(ERR_UNAVAILABLE)
	assert_int(guarded.abandon_slot(1)).is_equal(ERR_FILE_NO_PERMISSION)
	assert_bool(FileAccess.file_exists(_root.path_join(SLOT_0 + ".bak"))).is_true()
	assert_str(_slot_payload(1)["run_id"]).is_equal("B")
	assert_int(_balance(guarded)).is_equal(9)


func test_future_meta_leaves_the_receipt_pending_and_refuses_reset() -> void:
	var future := _meta_envelope({"future_payload": []})
	future["schema_version"] = MetaSaveStore.META_SAVE_SCHEMA_VERSION + 1
	var contents := JSON.stringify(future)
	assert_int(_put(BACKUP, contents)).is_equal(OK)
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(2, "C", 5))).is_equal(ERR_UNAVAILABLE)
	var pending := coordinator.reconcile()[2]
	assert_int(pending.status).is_equal(SettlementCoordinator.SlotStatus.PENDING_SETTLEMENT)
	assert_int(pending.error).is_equal(ERR_UNAVAILABLE)
	assert_str(_slot_payload(2)["resume_phase"]).is_equal("terminal_receipt")
	assert_int(coordinator.confirm_reset_meta()).is_equal(ERR_UNAVAILABLE)
	assert_int(coordinator.purchase_node(1)).is_equal(ERR_UNAVAILABLE)
	assert_int(coordinator.record_encounter("contracts", "c")).is_equal(ERR_UNAVAILABLE)
	assert_int(coordinator.update_collection_prefs({})).is_equal(ERR_UNAVAILABLE)
	assert_str(FileAccess.get_file_as_string(_root.path_join(BACKUP))).is_equal(contents)
	assert_bool(FileAccess.file_exists(_root.path_join(MAIN))).is_false()


func test_new_run_is_kept_when_its_backup_matches_the_last_settled_run() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	assert_int(_put_run(0, "new-run")).is_equal(OK)
	assert_int(_put_run(0, "A", ".bak")).is_equal(OK)
	assert_int(coordinator.reconcile()[0].status).is_equal(SettlementCoordinator.SlotStatus.RESUMABLE)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(ERR_ALREADY_IN_USE)
	assert_str(_slot_payload(0)["run_id"]).is_equal("new-run")
	assert_int(_balance(coordinator)).is_equal(4)


func test_invalid_receipt_is_rejected_before_any_write() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	for fields in [
		{"slot_index": -1}, {"slot_index": 3}, {"slot_index": "0"}, {"run_id": ""},
		{"outcome": "draw"}, {"meta_currency_earned": -5}, {"meta_currency_earned": 0.5},
	]:
		var receipt := _receipt(0, "A", 4)
		receipt.merge(fields, true)
		assert_int(coordinator.settle(receipt)).is_equal(ERR_INVALID_PARAMETER)
	assert_array(Array(DirAccess.get_files_at(_root))).is_empty()


func _meta_envelope(payload: Dictionary) -> Dictionary:
	return {"archive_kind": SaveSchema.META_SAVE, "schema_version": 3,
		"revision": 1, "saved_at_unix": 1, "payload": payload}


func _balance(coordinator: SettlementCoordinator) -> int:
	return coordinator.read_meta().envelope.get("payload", {}).get("meta_currency", -1)


func _slot_payload(slot: int) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(_root.path_join("run_slot_%d.json" % slot)))["payload"]


func _assert_mirrored() -> void:
	var primary := FileAccess.get_file_as_bytes(_root.path_join(MAIN))
	var backup := FileAccess.get_file_as_bytes(_root.path_join(BACKUP))
	assert_bool(not primary.is_empty() and primary == backup).is_true()


func _receipt(slot: int, run_id: String, earned: int) -> Dictionary:
	return {"slot_index": slot, "run_id": run_id, "outcome": "defeat", "meta_currency_earned": earned}


func _put_run(slot: int, run_id: String, suffix: String = "", version: int = 1) -> Error:
	var envelope := {
		"archive_kind": SaveSchema.RUN_SLOT, "schema_version": version,
		"revision": 1, "saved_at_unix": 1,
		"payload": {"slot_index": slot, "run_id": run_id, "resume_phase": "map"},
	}
	return _put("run_slot_%d.json%s" % [slot, suffix], JSON.stringify(envelope))


func _put(file_name: String, content: String) -> Error:
	var file := FileAccess.open(_root.path_join(file_name), FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(content)
	return file.get_error()


func _assert_slot_empty(slot: int) -> void:
	for suffix in [".tmp", ".bak.tmp", ".bak", ""]:
		assert_bool(FileAccess.file_exists(_root.path_join("run_slot_%d.json%s" % [slot, suffix]))).is_false()


func test_minimal_terminal_receipts_skip_the_resumable_validator() -> void:
	for version in [1, 2]:
		var slot: int = version - 1
		var receipt := _receipt(slot, "minimal-%d" % version, version + 3)
		receipt["resume_phase"] = SettlementCoordinator.TERMINAL_RECEIPT
		var record := {
			"archive_kind": SaveSchema.RUN_SLOT, "schema_version": version,
			"revision": 1, "saved_at_unix": 1, "payload": receipt,
		}
		assert_int(_put("run_slot_%d.json" % slot, JSON.stringify(record))).is_equal(OK)
	var coordinator := SettlementCoordinator.new(_root, {}, RunSaveCodec.validation_error)
	var reconciled := coordinator.reconcile()
	for slot in [0, 1]:
		assert_int(reconciled[slot].status).is_equal(SettlementCoordinator.SlotStatus.EMPTY)
		_assert_slot_empty(slot)
	assert_int(_balance(coordinator)).is_equal(9)

	assert_int(coordinator.settle(_receipt(2, "minimal-written", 6))).is_equal(OK)
	_assert_slot_empty(2)
	assert_int(_balance(coordinator)).is_equal(15)


	var invalid := _receipt(2, "invalid-weapon", 6)
	invalid["run_state"] = {"weapon_id": "sword"}
	assert_int(coordinator.settle(invalid)).is_equal(ERR_INVALID_DATA)
	_assert_slot_empty(2)
	assert_int(_balance(coordinator)).is_equal(15)


func test_v1_migrates_without_inventing_unlocks_or_encounters() -> void:
	var legacy := _meta_envelope({"meta_currency": 55, "settled_run_ids_by_slot": ["A", "B", "C"]})
	legacy["schema_version"] = 1
	assert_int(_put(MAIN, JSON.stringify(legacy))).is_equal(OK)
	var migrated := SettlementCoordinator.new(_root).read_meta().envelope
	assert_int(migrated["schema_version"]).is_equal(3)
	assert_dict(migrated["payload"]).is_equal({
		"meta_currency": 55, "settled_run_ids_by_slot": ["A", "B", "C"],
		"unknown_legacy_enemies": [], "unlocked_nodes": [], "encountered": {"contracts": [], "enemies": [], "events": []},
		"collection_prefs": {"selected_background": "camp", "selected_bgm": "default", "character_skins": {}},
	})


func test_purchase_spends_legacy_balance_once_and_recovers_both_fields() -> void:
	var legacy := _meta_envelope({"meta_currency": 55, "settled_run_ids_by_slot": ["A", "B", "C"]})
	legacy.schema_version = 1
	assert_int(_put(MAIN, JSON.stringify(legacy))).is_equal(OK)
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.purchase_node(2)).is_not_equal(OK)
	for id in [7, 1, 2, 3, 4, 5, 6] + range(8, 26):
		assert_int(coordinator.purchase_node(id)).is_equal(OK)
		assert_int(coordinator.purchase_node(id)).is_not_equal(OK)
	_assert_mirrored()
	assert_int(_put(MAIN, "broken")).is_equal(OK)
	var meta := SettlementCoordinator.new(_root).read_meta()
	assert_bool(meta.recovered_from_backup).is_true()
	assert_int(meta.envelope.payload.meta_currency).is_equal(0)
	assert_array(meta.envelope.payload.unlocked_nodes).is_equal(range(1, 26))
	assert_array(meta.envelope.payload.settled_run_ids_by_slot).is_equal(["A", "B", "C"])
	assert_int(meta.envelope.revision).is_equal(26)


func test_failed_main_rename_preserves_balance_and_ownership() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.purchase_node(1)).is_not_equal(OK)
	assert_int(coordinator.settle(_receipt(0, "A", 1))).is_equal(OK)
	var fault := func(_source: String, dest: String) -> Variant:
		return ERR_FILE_CANT_WRITE if dest.get_file() == MAIN else null
	var blocked := SettlementCoordinator.new(_root, {"rename": fault})
	assert_int(blocked.purchase_node(1)).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(_balance(coordinator)).is_equal(1)
	assert_array(coordinator.read_meta().envelope.payload.unlocked_nodes).is_empty()
	_assert_mirrored()


func test_purchase_retry_after_mirror_failure_never_charges_twice() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	var fault := func(path: String, bytes: PackedByteArray) -> Variant:
		if path.get_file() == BACKUP + ".tmp" and bytes.get_string_from_utf8().contains('"meta_currency":3'):
			return ERR_FILE_CANT_WRITE
		return null
	var interrupted := SettlementCoordinator.new(_root, {"write": fault})
	assert_int(interrupted.purchase_node(1)).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(coordinator.purchase_node(1)).is_equal(ERR_ALREADY_EXISTS)
	_assert_mirrored()
	assert_int(coordinator.settle(_receipt(0, "A", 4))).is_equal(OK)
	assert_int(_balance(coordinator)).is_equal(3)
	assert_array(coordinator.read_meta().envelope.payload.unlocked_nodes).is_equal([1])


func test_encounters_are_shared_across_settlements_and_duplicate_batches_skip_writes() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	var batch := {"contracts": ["c2", "c1", "c1"], "enemies": ["boss"]}
	assert_int(coordinator.record_encounters(batch)).is_equal(OK)
	assert_int(coordinator.record_encounter("events", "event")).is_equal(OK)
	assert_int(coordinator.record_encounters({"events": ["extra"], "contracts": [" "]})).is_not_equal(OK)
	assert_int(coordinator.record_encounter("slots", "extra")).is_not_equal(OK)
	for slot in 3:
		assert_int(coordinator.settle(_receipt(slot, str(slot), 1))).is_equal(OK)
	var fault := func(_path: String, _bytes: PackedByteArray) -> Error: return ERR_FILE_CANT_WRITE
	var restarted := SettlementCoordinator.new(_root, {"write": fault})
	assert_int(restarted.record_encounters(batch)).is_equal(OK)
	assert_int(restarted.record_encounter("events", "event")).is_equal(OK)
	var meta: Dictionary = restarted.read_meta().envelope
	assert_int(meta.revision).is_equal(5)
	assert_int(meta.payload.meta_currency).is_equal(3)
	assert_dict(meta.payload.encountered).is_equal({
		"contracts": ["c1", "c2"], "enemies": ["boss"], "events": ["event"],
	})
	_assert_mirrored()


func test_collection_preferences_require_ownership_and_cannot_change_gameplay() -> void:
	var coordinator := SettlementCoordinator.new(_root)
	var prefs := {"selected_background": "ancient_forest", "selected_bgm": "variation_1",
		"character_skins": {"hermo": "alternate"}}
	assert_int(coordinator.settle(_receipt(0, "A", 30))).is_equal(OK)
	for key in prefs:
		assert_int(coordinator.update_collection_prefs({key: prefs[key]})).is_not_equal(OK)
	for id in [1, 2, 3, 4, 5, 19, 20, 21, 23, 24, 25]:
		assert_int(coordinator.purchase_node(id)).is_equal(OK)
	for key in prefs:
		assert_int(coordinator.update_collection_prefs({key: prefs[key]})).is_equal(OK)
	for patch in [{"unlocked_nodes": []}, {"meta_currency": 55}, {"selected_bgm": "missing"},
			{"selected_background": 1}, {"character_skins": {"lina": "alternate"}},
			{"character_skins": {"hermo": "unknown"}}, {"ui_theme": "A"}]:
		assert_int(coordinator.update_collection_prefs(patch)).is_not_equal(OK)
	var payload: Dictionary = SettlementCoordinator.new(_root).read_meta().envelope.payload
	assert_dict(payload.collection_prefs).is_equal(prefs)
	assert_int(payload.meta_currency).is_equal(1)
	assert_array(payload.unlocked_nodes).is_equal([1, 2, 3, 4, 5, 19, 20, 21, 23, 24, 25])
	_assert_mirrored()
