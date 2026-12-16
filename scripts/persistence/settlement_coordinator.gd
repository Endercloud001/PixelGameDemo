class_name SettlementCoordinator
extends RefCounted
## Settles terminal receipts and reconciles the three physical run slots.

const TERMINAL_RECEIPT := "terminal_receipt"

enum SlotStatus {
	EMPTY, RESUMABLE, PENDING_SETTLEMENT, PENDING_CLEANUP, FUTURE_VERSION, CORRUPT, IO_ERROR,
}


class SlotResult:
	var status: SlotStatus
	var error: Error
	var archive: SaveStore.ReadResult

	func _init(slot_status: SlotStatus, source: SaveStore.ReadResult, io_error: Error = OK) -> void:
		status = slot_status
		error = io_error
		archive = source


# SaveStore locks individual operations. This lock covers the entire read/modify/write protocol.
static var _settlement_lock := Mutex.new()

var _root: String
var _meta: MetaSaveStore
var _slots: Array[SaveStore] = []
var _validate_resumable: Callable


func _init(
	save_root: String = "user://", io_hooks: Dictionary = {}, validate_resumable: Callable = Callable(),
) -> void:
	_root = ProjectSettings.globalize_path(save_root).simplify_path()
	_meta = MetaSaveStore.new(_root, io_hooks)
	_validate_resumable = validate_resumable
	for slot_index in range(MetaSaveStore.SLOT_COUNT):
		var schema := RunSaveCodec.schema(slot_index, _validate_slot_payload.bind(slot_index))
		_slots.append(SaveStore.new(_root, SaveSchema.RUN_SLOT, slot_index, schema, io_hooks))


func read_meta() -> SaveStore.ReadResult:
	_settlement_lock.lock()
	var result := _meta.read()
	_settlement_lock.unlock()
	return result


func purchase_node(node_id: int) -> Error:
	_settlement_lock.lock()
	var error := _meta.purchase_node(node_id)
	_settlement_lock.unlock()
	return error


func record_encounter(category: String, entry_id: String) -> Error:
	return record_encounters({category: [entry_id]})


func record_encounters(batch: Dictionary) -> Error:
	_settlement_lock.lock()
	var error := _meta.record_encounters(batch)
	_settlement_lock.unlock()
	return error


func update_collection_prefs(patch: Dictionary) -> Error:
	_settlement_lock.lock()
	var error := _meta.update_collection_prefs(patch)
	_settlement_lock.unlock()
	return error


## Writes the receipt first. A failure after that point leaves it available for reconcile().
## receipt contains slot_index, run_id, outcome, meta_currency_earned and optional summary_snapshot.
func settle(receipt: Dictionary) -> Error:
	var slot: Variant = receipt.get("slot_index")
	if not slot is int or not _valid_slot(slot) or not _valid_receipt(receipt, slot):
		return ERR_INVALID_PARAMETER
	_settlement_lock.lock()
	var error := _submit_receipt(slot, receipt)
	_settlement_lock.unlock()
	return error


## Call on startup and when opening the slot list. Results are indexed by physical slot.
func reconcile() -> Array[SlotResult]:
	_settlement_lock.lock()
	var meta := _meta.read()
	var results: Array[SlotResult] = []
	for slot_index in range(_slots.size()):
		results.append(_reconcile_slot(slot_index, meta))
	_settlement_lock.unlock()
	return results


func abandon_slot(slot_index: int) -> Error:
	if not _valid_slot(slot_index):
		return ERR_INVALID_PARAMETER
	_settlement_lock.lock()
	var error := _delete_slot(slot_index)
	_settlement_lock.unlock()
	return error


## A successful reset leaves deferred receipts ready for the next reconcile() call.
func confirm_reset_meta() -> Error:
	_settlement_lock.lock()
	var error := _meta.confirm_reset()
	_settlement_lock.unlock()
	return error


func _submit_receipt(slot: int, receipt: Dictionary) -> Error:
	var current := _slots[slot].read()
	var error := MetaSaveStore.unavailable_error(current)
	if error != OK:
		return error
	if current.status == SaveStore.Status.OK:
		var payload: Dictionary = current.envelope["payload"]
		if payload["run_id"] != receipt["run_id"]:
			return ERR_ALREADY_IN_USE
		if payload["resume_phase"] == TERMINAL_RECEIPT:
			# The committed award is authoritative when a caller retries.
			return _finish_receipt(slot, payload)
	var payload := receipt.duplicate(true)
	payload["resume_phase"] = TERMINAL_RECEIPT
	if not payload.has("run_state"):
		payload["run_state"] = {"weapon_id": ContractDraft.DEFAULT_WEAPON}
	var envelope := {
		"archive_kind": SaveSchema.RUN_SLOT,
		"schema_version": RunSaveCodec.RUN_SLOT_SCHEMA_VERSION,
		"revision": int(current.envelope.get("revision", 0)) + 1,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"payload": payload,
	}
	error = _slots[slot].write(envelope)
	if error != OK:
		return error
	return _finish_receipt(slot, payload)


func _finish_receipt(slot: int, receipt: Dictionary) -> Error:
	var error := _meta.credit(slot, receipt["run_id"], int(receipt["meta_currency_earned"]))
	if error != OK:
		return error
	return _mirror_and_delete_slot(slot)


func _reconcile_slot(slot: int, meta: SaveStore.ReadResult) -> SlotResult:
	var current := _slots[slot].read()
	match current.status:
		SaveStore.Status.FUTURE_VERSION:
			return SlotResult.new(SlotStatus.FUTURE_VERSION, current, ERR_UNAVAILABLE)
		SaveStore.Status.IO_ERROR:
			return SlotResult.new(SlotStatus.IO_ERROR, current, current.error)
		SaveStore.Status.CORRUPT:
			return SlotResult.new(SlotStatus.CORRUPT, current, ERR_FILE_CORRUPT)
		SaveStore.Status.EMPTY:
			if _has_slot_files(slot):
				return _cleanup_result(current, SlotStatus.PENDING_CLEANUP, _delete_slot(slot))
			return SlotResult.new(SlotStatus.EMPTY, current)
	var payload: Dictionary = current.envelope["payload"]
	if payload["resume_phase"] == TERMINAL_RECEIPT:
		return _cleanup_result(current, SlotStatus.PENDING_SETTLEMENT, _finish_receipt(slot, payload))
	if meta.status == SaveStore.Status.OK:
		var ids: Array = meta.envelope["payload"]["settled_run_ids_by_slot"]
		if ids[slot] == payload["run_id"]:
			return _cleanup_result(current, SlotStatus.PENDING_CLEANUP, _mirror_and_delete_slot(slot))
	return SlotResult.new(SlotStatus.RESUMABLE, current)


func _mirror_and_delete_slot(slot: int) -> Error:
	var error := _meta.mirror_backup()
	if error != OK:
		return error
	return _delete_slot(slot)


func _delete_slot(slot: int) -> Error:
	var error := _slots[slot].delete_archive()
	if error != OK:
		return error
	return ERR_FILE_CANT_WRITE if _has_slot_files(slot) else OK


func _has_slot_files(slot: int) -> bool:
	for suffix in [".tmp", ".bak.tmp", ".bak", ""]:
		var path := _root.path_join("run_slot_%d.json%s" % [slot, suffix])
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			return true
	return false


static func _cleanup_result(source: SaveStore.ReadResult, pending: SlotStatus, error: Error) -> SlotResult:
	if error != OK:
		return SlotResult.new(pending, source, error)
	return SlotResult.new(SlotStatus.EMPTY, SaveStore.ReadResult.new(SaveStore.Status.EMPTY))


static func _valid_slot(slot: int) -> bool:
	return slot >= 0 and slot < MetaSaveStore.SLOT_COUNT


func _validate_slot_payload(payload: Dictionary, version: int, slot: int) -> bool:
	var run_id: Variant = payload.get("run_id")
	var phase: Variant = payload.get("resume_phase")
	if version < 1 or not run_id is String or run_id.is_empty() or not phase is String or phase.is_empty():
		return false
	if version == RunSaveCodec.RUN_SLOT_SCHEMA_VERSION \
			and (phase != TERMINAL_RECEIPT or payload.has("run_state")):
		var state: Variant = payload.get("run_state")
		if not state is Dictionary or not ContractDraft.is_weapon(state.get("weapon_id")):
			return false
	if phase == TERMINAL_RECEIPT:
		return _valid_receipt(payload, slot)
	return not _validate_resumable.is_valid() or _validate_resumable.call(payload, slot, version) == ""


static func _valid_receipt(receipt: Dictionary, slot: int) -> bool:
	var index: Variant = receipt.get("slot_index")
	var run_id: Variant = receipt.get("run_id")
	var outcome: Variant = receipt.get("outcome")
	return MetaSaveStore.is_currency_integer(index) and int(index) == slot \
		and run_id is String and not run_id.is_empty() \
		and outcome is String and outcome in ["victory", "defeat"] \
		and MetaSaveStore.is_currency_integer(receipt.get("meta_currency_earned")) \
		and (not receipt.has("summary_snapshot") or receipt["summary_snapshot"] is Dictionary)
