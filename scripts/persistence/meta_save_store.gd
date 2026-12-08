class_name MetaSaveStore
extends RefCounted
## Owns the v1 meta payload. SettlementCoordinator serializes calls that mutate it.

const SLOT_COUNT := 3
const MAX_CURRENCY := 9007199254740991

var _store: SaveStore


func _init(save_root: String = "user://", io_hooks: Dictionary = {}) -> void:
	_store = SaveStore.new(save_root, SaveSchema.META_SAVE, 0, schema(), io_hooks)


static func schema() -> SaveSchema:
	return SaveSchema.new(SaveSchema.CURRENT_SCHEMA_VERSION, {}, _validate_payload)


## CORRUPT remains visible after the damaged files have been quarantined.
func read() -> SaveStore.ReadResult:
	var result := _store.read()
	if result.status == SaveStore.Status.CORRUPT:
		var error := _store.quarantine_corrupt()
		if error != OK:
			return SaveStore.ReadResult.new(SaveStore.Status.IO_ERROR, {}, false, error)
		return result
	if result.status == SaveStore.Status.EMPTY and not _store.quarantined_paths().is_empty():
		return SaveStore.ReadResult.new(SaveStore.Status.CORRUPT)
	if result.status == SaveStore.Status.OK:
		# A reset authorized before an interruption may still need its backup.
		if _is_reset_generation(result):
			var error := mirror_backup()
			if error != OK:
				return SaveStore.ReadResult.new(SaveStore.Status.IO_ERROR, {}, false, error)
		var payload: Dictionary = result.envelope["payload"]
		payload["meta_currency"] = int(payload["meta_currency"])
		var settled_ids: Array[String] = []
		settled_ids.assign(payload["settled_run_ids_by_slot"])
		payload["settled_run_ids_by_slot"] = settled_ids
	return result


func credit(slot_index: int, run_id: String, earned: int) -> Error:
	var meta := read()
	var error := unavailable_error(meta)
	if error != OK:
		return error
	var envelope: Dictionary = meta.envelope if meta.status == SaveStore.Status.OK else _initial_envelope()
	var payload: Dictionary = envelope["payload"]
	if payload["settled_run_ids_by_slot"][slot_index] == run_id:
		return OK
	if earned > MAX_CURRENCY - int(payload["meta_currency"]):
		return ERR_INVALID_DATA
	if meta.status == SaveStore.Status.EMPTY:
		# The first credit also needs a previous generation for a pre-mirror recovery.
		error = _store.write(envelope)
		if error != OK:
			return error
	payload["meta_currency"] += earned
	payload["settled_run_ids_by_slot"][slot_index] = run_id
	envelope["revision"] += 1
	envelope["saved_at_unix"] = int(Time.get_unix_time_from_system())
	return _store.write(envelope)


func mirror_backup() -> Error:
	var meta := _store.read()
	if meta.recovered_from_backup:
		# Restore a second usable copy before giving up the recovery receipt.
		var error := _store.write(meta.envelope)
		if error != OK:
			return error
	return _store.mirror_backup()


## A quarantined archive is reset only by an explicit call to this method.
func confirm_reset() -> Error:
	var meta := read()
	if _is_reset_generation(meta):
		return OK
	if meta.status != SaveStore.Status.CORRUPT:
		var unavailable := unavailable_error(meta)
		return ERR_INVALID_DATA if unavailable == OK else unavailable
	var error := _store.write(_initial_envelope())
	if error != OK:
		return error
	return mirror_backup()


func _is_reset_generation(meta: SaveStore.ReadResult) -> bool:
	return meta.status == SaveStore.Status.OK and meta.envelope["revision"] == 0 \
		and not _store.quarantined_paths().is_empty()


static func unavailable_error(meta: SaveStore.ReadResult) -> Error:
	match meta.status:
		SaveStore.Status.CORRUPT:
			return ERR_FILE_CORRUPT
		SaveStore.Status.FUTURE_VERSION:
			return ERR_UNAVAILABLE
		SaveStore.Status.IO_ERROR:
			return meta.error
	return OK


static func is_currency_integer(value: Variant) -> bool:
	# Godot's JSON parser returns floats for numeric tokens.
	if value is int:
		return value >= 0 and value <= MAX_CURRENCY
	return value is float and is_finite(value) and value >= 0.0 \
		and value <= float(MAX_CURRENCY) and floorf(value) == value


static func _validate_payload(payload: Dictionary, _version: int) -> bool:
	if payload.size() != 2 or not is_currency_integer(payload.get("meta_currency")):
		return false
	var settled: Variant = payload.get("settled_run_ids_by_slot")
	if not settled is Array or settled.size() != SLOT_COUNT:
		return false
	for run_id in settled:
		if not run_id is String:
			return false
	return true


static func _initial_envelope() -> Dictionary:
	return {
		"schema_version": SaveSchema.CURRENT_SCHEMA_VERSION,
		"archive_kind": SaveSchema.META_SAVE,
		"revision": 0,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"payload": {"meta_currency": 0, "settled_run_ids_by_slot": ["", "", ""]},
	}
