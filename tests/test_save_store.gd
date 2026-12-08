extends GdUnitTestSuite

const MAIN := "meta_save.json"
const BACKUP := MAIN + ".bak"
const TEMP := MAIN + ".tmp"
const BACKUP_TEMP := BACKUP + ".tmp"

var _root: String


func before_test() -> void:
	var temp_dir := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if temp_dir.is_empty():
		temp_dir = ProjectSettings.globalize_path("res://reports")
	temp_dir = temp_dir.replace("\\", "/").simplify_path()
	_root = temp_dir.path_join("save-store-test-" + Crypto.new().generate_random_bytes(12).hex_encode())
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)


func after_test() -> void:
	for file_name in DirAccess.get_files_at(_root):
		assert_int(DirAccess.remove_absolute(_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(_root)).is_equal(OK)


func test_empty_archive_round_trips_a_complete_envelope() -> void:
	var store := SaveStore.new(_root)
	assert_int(store.read().status).is_equal(SaveStore.Status.EMPTY)
	assert_int(store.write(_envelope(7))).is_equal(OK)
	var result := store.read()
	assert_int(result.status).is_equal(SaveStore.Status.OK)
	assert_bool(result.recovered_from_backup).is_false()
	for field in ["schema_version", "revision", "saved_at_unix"]:
		assert_int(typeof(result.envelope[field])).is_equal(TYPE_INT)
	assert_dict(result.envelope).is_equal(_envelope(7))


func test_integer_fields_accept_boundaries_and_reject_invalid_variant_and_json_values() -> void:
	var store := SaveStore.new(_root)
	assert_int(store.write(_envelope(0))).is_equal(OK)
	assert_int(store.write(_envelope(2147483647.0))).is_equal(OK)
	var main_bytes := _bytes(MAIN)
	for field in ["schema_version", "revision", "saved_at_unix"]:
		for value in [-1, 0.25, 2147483648, INF, NAN, true, "1", null]:
			var invalid := _envelope(3)
			invalid[field] = value
			assert_int(store.write(invalid)).override_failure_message("%s=%s" % [field, value]).is_equal(ERR_INVALID_DATA)
		assert_bool(_bytes(MAIN) == main_bytes).is_true()
		var missing := _envelope(3)
		missing.erase(field)
		assert_int(store.write(missing)).is_equal(ERR_INVALID_DATA)

	var schema := SaveSchema.new()
	for token in ["-1", "0.25", "2147483648", "1e30", "NaN", "Infinity"]:
		var contents := '{"schema_version":1,"archive_kind":"meta_save","revision":%s,"saved_at_unix":0,"payload":{}}' % token
		var json := JSON.new()
		if json.parse(contents) == OK:
			assert_dict(schema.validate_envelope(json.data, "meta_save")).is_empty()
		_put(MAIN, contents.to_utf8_buffer())
		assert_int(store.read().status).is_equal(SaveStore.Status.OK)
		assert_bool(store.read().recovered_from_backup).is_true()


func test_kind_payload_and_required_fields_are_enforced() -> void:
	var store := SaveStore.new(_root)
	for field in ["archive_kind", "payload"]:
		var missing := _envelope(3)
		missing.erase(field)
		assert_int(store.write(missing)).is_equal(ERR_INVALID_DATA)
	var invalid := _envelope(3)
	invalid["archive_kind"] = "run_slot"
	assert_int(store.write(invalid)).is_equal(ERR_INVALID_DATA)
	_put(MAIN, JSON.stringify(invalid).to_utf8_buffer())
	assert_int(store.read().status).is_equal(SaveStore.Status.CORRUPT)
	DirAccess.remove_absolute(_root.path_join(MAIN))
	invalid["archive_kind"] = "meta_save"
	for value in [[], null, {"nested": INF}, {"nested": Vector2.ZERO}]:
		invalid["payload"] = value
		assert_int(store.write(invalid)).is_equal(ERR_INVALID_DATA)
	assert_int(store.read().status).is_equal(SaveStore.Status.EMPTY)


func test_commit_rotates_exact_old_main_bytes_and_mirror_copies_current_generation() -> void:
	var store := SaveStore.new(_root)
	var old_bytes := JSON.stringify(_envelope(1), "\t").to_utf8_buffer()
	_put(MAIN, old_bytes)
	assert_int(store.write(_envelope(2))).is_equal(OK)
	assert_int(store.read().envelope["revision"]).is_equal(2)
	assert_bool(_bytes(BACKUP) == old_bytes).is_true()
	assert_bool(FileAccess.file_exists(_root.path_join(TEMP))).is_false()
	assert_bool(FileAccess.file_exists(_root.path_join(BACKUP_TEMP))).is_false()
	assert_int(store.mirror_backup()).is_equal(OK)
	assert_bool(_bytes(BACKUP) == _bytes(MAIN)).is_true()
	assert_int(DirAccess.remove_absolute(_root.path_join(MAIN))).is_equal(OK)
	var result := store.read()
	assert_bool(result.recovered_from_backup).is_true()
	assert_int(result.envelope["revision"]).is_equal(2)
	assert_int(store.mirror_backup()).is_equal(OK)


func test_failed_temp_write_leaves_committed_files_untouched() -> void:
	_assert_stage_failure(TEMP, false)


func test_short_temp_write_leaves_committed_files_untouched() -> void:
	_assert_stage_failure(TEMP, true)


func test_same_length_temp_corruption_is_detected_before_rotation() -> void:
	var store := _with_two_generations()
	var old_main := _bytes(MAIN)
	var old_backup := _bytes(BACKUP)
	var fault := func(path: String, contents: PackedByteArray) -> Variant:
		if path.get_file() != TEMP:
			return null
		var changed := contents.duplicate()
		changed[0] = 32
		_put(TEMP, changed)
		return OK
	var faulty := _store_with_hooks({"write": fault})
	assert_int(faulty.write(_envelope(3))).is_equal(ERR_FILE_CANT_WRITE)
	assert_int(_bytes(TEMP).size()).is_equal(JSON.stringify(_envelope(3)).to_utf8_buffer().size())
	assert_bool(_bytes(MAIN) == old_main).is_true()
	assert_bool(_bytes(BACKUP) == old_backup).is_true()
	assert_int(store.read().envelope["revision"]).is_equal(2)


func test_backup_temp_write_failure_never_replaces_main() -> void:
	_assert_stage_failure(BACKUP_TEMP, false)


func test_short_backup_temp_write_never_replaces_main() -> void:
	_assert_stage_failure(BACKUP_TEMP, true)


func test_windows_style_backup_rename_failure_leaves_latest_main() -> void:
	var store := _with_two_generations()
	var main := _bytes(MAIN)
	var faulty := _store_with_hooks({"rename": _lose_destination_on_rename.bind(BACKUP)})
	assert_int(faulty.write(_envelope(3))).is_equal(ERR_FILE_CANT_WRITE)
	assert_bool(FileAccess.file_exists(_root.path_join(BACKUP))).is_false()
	assert_bool(_bytes(MAIN) == main).is_true()
	assert_int(store.read().envelope["revision"]).is_equal(2)
	assert_int(store.write(_envelope(3))).is_equal(OK)
	assert_bool(_bytes(BACKUP) == main).is_true()


func test_windows_style_main_rename_failure_recovers_verified_previous_generation() -> void:
	var store := _with_two_generations()
	var main := _bytes(MAIN)
	var faulty := _store_with_hooks({"rename": _lose_destination_on_rename.bind(MAIN)})
	assert_int(faulty.write(_envelope(3))).is_equal(ERR_FILE_CANT_WRITE)
	assert_bool(FileAccess.file_exists(_root.path_join(MAIN))).is_false()
	assert_bool(_bytes(BACKUP) == main).is_true()
	var result := store.read()
	assert_bool(result.recovered_from_backup).is_true()
	assert_int(result.envelope["revision"]).is_equal(2)
	assert_int(store.write(_envelope(3))).is_equal(OK)
	assert_bool(_bytes(BACKUP) == main).is_true()


func test_corrupt_main_falls_back_and_write_keeps_original_backup_bytes() -> void:
	var store := _with_two_generations()
	var backup := _bytes(BACKUP)
	_put(MAIN, "{broken".to_utf8_buffer())
	var result := store.read()
	assert_int(result.status).is_equal(SaveStore.Status.OK)
	assert_bool(result.recovered_from_backup).is_true()
	assert_int(result.envelope["revision"]).is_equal(1)
	assert_int(store.write(_envelope(3))).is_equal(OK)
	assert_bool(_bytes(BACKUP) == backup).is_true()
	assert_int(store.read().envelope["revision"]).is_equal(3)


func test_temporary_files_are_always_ignored_by_reads() -> void:
	var store := SaveStore.new(_root)
	_put(TEMP, JSON.stringify(_envelope(3, 2)).to_utf8_buffer())
	_put(BACKUP_TEMP, JSON.stringify(_envelope(4, 2)).to_utf8_buffer())
	assert_int(store.read().status).is_equal(SaveStore.Status.EMPTY)
	assert_int(store.write(_envelope(1))).is_equal(OK)
	assert_int(store.read().envelope["revision"]).is_equal(1)


func test_future_main_and_backup_lock_all_mutations_regardless_of_other_copy() -> void:
	var store := SaveStore.new(_root, SaveSchema.META_SAVE, 0, SaveSchema.new(1, {}, _validate_current_payload))
	var future := _envelope(2, 2)
	var nested_value: Variant = true
	for _level in range(130):
		nested_value = [nested_value]
	future["payload"] = {"different_schema": nested_value}
	var future_bytes := JSON.stringify(future).to_utf8_buffer()
	var current_bytes := JSON.stringify(_envelope(1)).to_utf8_buffer()
	_put(MAIN, future_bytes)
	_put(BACKUP, current_bytes)
	_put(TEMP, "pending".to_utf8_buffer())
	_assert_future_is_protected(store)
	assert_bool(_bytes(MAIN) == future_bytes).is_true()
	assert_bool(_bytes(BACKUP) == current_bytes).is_true()
	_put(MAIN, current_bytes)
	_put(BACKUP, future_bytes)
	_assert_future_is_protected(store)
	assert_bool(_bytes(MAIN) == current_bytes).is_true()
	assert_bool(_bytes(BACKUP) == future_bytes).is_true()
	_put(MAIN, "broken".to_utf8_buffer())
	_assert_future_is_protected(store)
	assert_int(DirAccess.remove_absolute(_root.path_join(MAIN))).is_equal(OK)
	_assert_future_is_protected(store)


func test_double_corruption_is_quarantined_losslessly_and_never_overwritten() -> void:
	var main := "broken-main".to_utf8_buffer()
	var backup := "broken-backup".to_utf8_buffer()
	_put(MAIN, main)
	_put(BACKUP, backup)
	var store := SaveStore.new(_root)
	assert_int(store.read().status).is_equal(SaveStore.Status.CORRUPT)
	assert_int(store.write(_envelope(1))).is_equal(ERR_FILE_CORRUPT)
	assert_bool(_bytes(MAIN) == main).is_true()
	assert_bool(_bytes(BACKUP) == backup).is_true()
	assert_int(store.quarantine_corrupt()).is_equal(OK)
	assert_int(store.read().status).is_equal(SaveStore.Status.EMPTY)
	var paths := SaveStore.new(_root).quarantined_paths()
	assert_int(paths.size()).is_equal(2)
	var pattern := RegEx.create_from_string("^meta_save\\.json(\\.bak)?\\.corrupt\\.[0-9]+$")
	for path in paths:
		assert_bool(pattern.search(path.get_file()) != null).is_true()
		var expected := backup if path.get_file().begins_with(BACKUP) else main
		assert_bool(FileAccess.get_file_as_bytes(path) == expected).is_true()
	_put(MAIN, "another-corrupt-main".to_utf8_buffer())
	assert_int(store.quarantine_corrupt()).is_equal(OK)
	assert_int(store.quarantined_paths().size()).is_equal(3)


func test_io_error_does_not_recover_overwrite_quarantine_or_delete() -> void:
	_with_two_generations()
	_put(TEMP, "pending".to_utf8_buffer())
	var before := [_bytes(MAIN), _bytes(BACKUP), _bytes(TEMP)]
	for blocked in [MAIN, BACKUP]:
		var fault := func(path: String) -> Variant:
			return {"error": ERR_FILE_NO_PERMISSION} if path.get_file() == blocked else null
		var store := _store_with_hooks({"read": fault})
		assert_int(store.read().status).is_equal(SaveStore.Status.IO_ERROR)
		assert_int(store.read().error).is_equal(ERR_FILE_NO_PERMISSION)
		assert_int(store.write(_envelope(3))).is_equal(ERR_FILE_NO_PERMISSION)
		assert_int(store.delete_archive()).is_equal(ERR_FILE_NO_PERMISSION)
		assert_int(store.mirror_backup()).is_equal(ERR_FILE_NO_PERMISSION)
		assert_int(store.quarantine_corrupt()).is_equal(ERR_FILE_NO_PERMISSION)
		assert_array(store.quarantined_paths()).is_empty()
		assert_array([_bytes(MAIN), _bytes(BACKUP), _bytes(TEMP)]).is_equal(before)


func test_migration_chain_validates_each_version_and_leaves_source_bytes_until_write() -> void:
	var schema := SaveSchema.new(3, {1: _migrate_one, 2: _migrate_two}, _validate_migrated_payload)
	var store := SaveStore.new(_root, SaveSchema.META_SAVE, 0, schema)
	var original := _envelope(7)
	var bytes := JSON.stringify(original).to_utf8_buffer()
	_put(MAIN, bytes)
	var migrated := store.read()
	assert_int(migrated.status).is_equal(SaveStore.Status.OK)
	assert_int(migrated.envelope["schema_version"]).is_equal(3)
	assert_dict(migrated.envelope["payload"]).is_equal({"label": "存档", "converted": true})
	assert_int(migrated.envelope["revision"]).is_equal(7)
	assert_dict(original["payload"]).is_equal({"value": "存档"})
	assert_bool(_bytes(MAIN) == bytes).is_true()
	assert_int(store.write(migrated.envelope)).is_equal(OK)
	assert_bool(_bytes(BACKUP) == bytes).is_true()


func test_unknown_old_schema_missing_step_and_invalid_step_are_rejected() -> void:
	_put(MAIN, JSON.stringify(_envelope(7, 0)).to_utf8_buffer())
	assert_int(SaveStore.new(_root).read().status).is_equal(SaveStore.Status.CORRUPT)
	var original := JSON.stringify(_envelope(7)).to_utf8_buffer()
	_put(MAIN, original)
	var incomplete := SaveSchema.new(3, {1: _migrate_one})
	var bad_step := func(_payload: Dictionary) -> Variant: return []
	var invalid := SaveSchema.new(2, {1: bad_step})
	for schema in [incomplete, invalid]:
		var store := SaveStore.new(_root, SaveSchema.META_SAVE, 0, schema)
		assert_int(store.read().status).is_equal(SaveStore.Status.CORRUPT)
		assert_bool(_bytes(MAIN) == original).is_true()


func test_delete_archive_leaves_other_slots_and_legacy_files_in_isolated_root() -> void:
	assert_bool(_root.begins_with(OS.get_user_data_dir())).is_false()
	var touch := "legacy-touch".to_utf8_buffer()
	var feel := "legacy-feel".to_utf8_buffer()
	_put("touch_settings.cfg", touch)
	_put("feel_parameters.json", feel)
	var meta := _with_two_generations()
	var run := SaveStore.new(_root, SaveSchema.RUN_SLOT, 2)
	var run_envelope := _envelope(1)
	run_envelope["archive_kind"] = SaveSchema.RUN_SLOT
	assert_int(run.write(run_envelope)).is_equal(OK)
	assert_int(run.read().status).is_equal(SaveStore.Status.OK)
	assert_int(SaveStore.new(_root, SaveSchema.RUN_SLOT, 1).read().status).is_equal(SaveStore.Status.EMPTY)
	_put(TEMP, "pending".to_utf8_buffer())
	_put(BACKUP_TEMP, "pending-backup".to_utf8_buffer())
	assert_int(meta.delete_archive()).is_equal(OK)
	assert_int(meta.delete_archive()).is_equal(OK)
	assert_array(Array(DirAccess.get_files_at(_root))).is_equal(
		["feel_parameters.json", "run_slot_2.json", "touch_settings.cfg"],
	)
	assert_bool(_bytes("touch_settings.cfg") == touch).is_true()
	assert_bool(_bytes("feel_parameters.json") == feel).is_true()
	assert_int(run.read().status).is_equal(SaveStore.Status.OK)
	assert_int(SaveStore.new(_root, SaveSchema.RUN_SLOT, 3).write(run_envelope)).is_equal(ERR_INVALID_PARAMETER)


func test_delete_stops_before_main_when_backup_removal_fails() -> void:
	var store := _with_two_generations()
	_put(TEMP, "pending".to_utf8_buffer())
	_put(BACKUP_TEMP, "pending-backup".to_utf8_buffer())
	var removals: Array[String] = []
	var fault := func(path: String) -> Variant:
		removals.append(path.get_file())
		return ERR_FILE_NO_PERMISSION if path.get_file() == BACKUP else null
	var faulty := _store_with_hooks({"remove": fault})
	assert_int(faulty.delete_archive()).is_equal(ERR_FILE_NO_PERMISSION)
	assert_array(removals).is_equal([TEMP, BACKUP_TEMP, BACKUP])
	assert_int(store.read().envelope.get("revision", -1)).is_equal(2)
	assert_int(store.delete_archive()).is_equal(OK)
	assert_int(store.read().status).is_equal(SaveStore.Status.EMPTY)


func _assert_stage_failure(failed_path: String, short_write: bool) -> void:
	var store := _with_two_generations()
	var before := [_bytes(MAIN), _bytes(BACKUP)]
	var fault := func(path: String, contents: PackedByteArray) -> Variant:
		if path.get_file() != failed_path:
			return null
		if not short_write:
			return ERR_FILE_CANT_WRITE
		_put(failed_path, contents.slice(0, contents.size() - 1))
		return OK
	var faulty := _store_with_hooks({"write": fault})
	assert_int(faulty.write(_envelope(3))).is_equal(ERR_FILE_CANT_WRITE)
	assert_array([_bytes(MAIN), _bytes(BACKUP)]).is_equal(before)
	assert_int(store.read().envelope["revision"]).is_equal(2)


func _assert_future_is_protected(store: SaveStore) -> void:
	var result := store.read()
	assert_int(result.status).is_equal(SaveStore.Status.FUTURE_VERSION)
	assert_int(result.envelope["schema_version"]).is_equal(2)
	assert_bool(result.recovered_from_backup).is_false()
	assert_int(store.write(_envelope(3))).is_equal(ERR_UNAVAILABLE)
	assert_int(store.delete_archive()).is_equal(ERR_UNAVAILABLE)
	assert_int(store.mirror_backup()).is_equal(ERR_UNAVAILABLE)
	assert_int(store.quarantine_corrupt()).is_equal(ERR_UNAVAILABLE)
	assert_bool(_bytes(TEMP) == "pending".to_utf8_buffer()).is_true()
	assert_array(store.quarantined_paths()).is_empty()


func _with_two_generations() -> SaveStore:
	var store := SaveStore.new(_root)
	assert_int(store.write(_envelope(1))).is_equal(OK)
	assert_int(store.write(_envelope(2))).is_equal(OK)
	return store


func _store_with_hooks(hooks: Dictionary) -> SaveStore:
	return SaveStore.new(_root, SaveSchema.META_SAVE, 0, null, hooks)


func _lose_destination_on_rename(_source: String, destination: String, target: String) -> Variant:
	if destination.get_file() != target:
		return null
	assert_int(DirAccess.remove_absolute(destination)).is_equal(OK)
	return ERR_FILE_CANT_WRITE


func _put(file_name: String, contents: PackedByteArray) -> void:
	var file := FileAccess.open(_root.path_join(file_name), FileAccess.WRITE)
	assert_object(file).is_not_null()
	file.store_buffer(contents)
	file.close()


func _bytes(file_name: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(_root.path_join(file_name))


func _migrate_one(payload: Dictionary) -> Dictionary:
	payload["label"] = payload["value"]
	payload.erase("value")
	return payload


func _migrate_two(payload: Dictionary) -> Dictionary:
	payload["converted"] = true
	return payload


func _validate_current_payload(payload: Dictionary, _version: int) -> bool:
	return payload.get("value") is String


func _validate_migrated_payload(payload: Dictionary, version: int) -> bool:
	match version:
		1:
			return payload.get("value") is String
		2:
			return payload.get("label") is String and not payload.has("converted")
		3:
			return payload.get("label") is String and payload.get("converted") == true
	return false


func _envelope(revision: Variant, version: Variant = 1) -> Dictionary:
	return {
		"schema_version": version,
		"archive_kind": "meta_save",
		"revision": revision,
		"saved_at_unix": 2147483647,
		"payload": {"value": "存档"},
	}
