class_name SaveStore
extends RefCounted
## Stores one archive. Separate instances share the same in-process transaction lock.

enum Status { EMPTY, OK, FUTURE_VERSION, CORRUPT, IO_ERROR }
const CURRENT_SCHEMA_VERSION := SaveSchema.CURRENT_SCHEMA_VERSION


class ReadResult:
	var status: Status
	var envelope: Dictionary
	var recovered_from_backup: bool
	var error: Error

	func _init(
		read_status: Status,
		read_envelope: Dictionary = {},
		from_backup: bool = false,
		io_error: Error = OK,
	) -> void:
		status = read_status
		envelope = read_envelope
		recovered_from_backup = from_backup
		error = io_error


class Candidate:
	var result: ReadResult
	var bytes: PackedByteArray

	func _init(read_result: ReadResult, read_bytes: PackedByteArray = PackedByteArray()) -> void:
		result = read_result
		bytes = read_bytes


class Archive:
	var primary: Candidate
	var backup: Candidate

	func _init(main_candidate: Candidate, backup_candidate: Candidate) -> void:
		primary = main_candidate
		backup = backup_candidate

	func read() -> ReadResult:
		# A newer backup locks the archive even if the current main is otherwise readable.
		for blocking_status in [Status.FUTURE_VERSION, Status.IO_ERROR]:
			for candidate in [primary, backup]:
				if candidate.result.status == blocking_status:
					return candidate.result
		if primary.result.status == Status.OK:
			return primary.result
		if backup.result.status == Status.OK:
			return ReadResult.new(Status.OK, backup.result.envelope, true)
		if primary.result.status == Status.EMPTY and backup.result.status == Status.EMPTY:
			return ReadResult.new(Status.EMPTY)
		return ReadResult.new(Status.CORRUPT)


static var _transaction_lock := Mutex.new()

var _root: String
var _main_path: String
var _archive_kind: String
var _schema: SaveSchema
var _io_hooks: Dictionary


## Hooks replace a single I/O operation:
## read(path) -> {error: Error, bytes: PackedByteArray}, or null to use the real read.
## write(path, bytes) -> Error, or null to use the real write.
## rename(source, destination) -> Error, or null to use the real rename.
## remove(path) -> Error, or null to use the real removal.
## Hooks and schema callbacks run inside the transaction and must not call SaveStore.
func _init(
	save_root: String = "user://",
	archive_kind: String = SaveSchema.META_SAVE,
	slot: int = 0,
	schema: SaveSchema = null,
	io_hooks: Dictionary = {},
) -> void:
	_root = ProjectSettings.globalize_path(save_root).simplify_path()
	_archive_kind = archive_kind
	_schema = schema if schema != null else SaveSchema.new()
	_io_hooks = io_hooks.duplicate()
	if not _root.is_absolute_path():
		return
	if archive_kind == SaveSchema.META_SAVE:
		_main_path = _root.path_join("meta_save.json")
	elif archive_kind == SaveSchema.RUN_SLOT and slot >= 0 and slot < 3:
		_main_path = _root.path_join("run_slot_%d.json" % slot)


func read() -> ReadResult:
	if _main_path.is_empty():
		return ReadResult.new(Status.IO_ERROR, {}, false, ERR_INVALID_PARAMETER)
	_transaction_lock.lock()
	var result := _read_archive().read()
	_transaction_lock.unlock()
	return result


## Writes the current schema. Callers supply revision and save time in the envelope.
func write(envelope: Dictionary) -> Error:
	return _mutate(_commit.bind(envelope))


## Copies the currently readable generation to .bak before a caller acknowledges settlement.
func mirror_backup() -> Error:
	return _mutate(_mirror)


## Removes working files and backup before the main file.
func delete_archive() -> Error:
	return _mutate(_delete_files)


## Preserves confirmed corrupt copies as *.corrupt.<unix_ts>. A retry can finish a partial move.
func quarantine_corrupt() -> Error:
	return _mutate(_quarantine)


## Lets a caller keep a reset pending after quarantine across process restarts.
## Returns absolute paths for this archive only, sorted by filename.
func quarantined_paths() -> PackedStringArray:
	var paths := PackedStringArray()
	if _main_path.is_empty():
		return paths
	_transaction_lock.lock()
	var directory := DirAccess.open(_root)
	var main_name := _main_path.get_file()
	if directory != null:
		for file_name in directory.get_files():
			if file_name.begins_with(main_name + ".corrupt.") or file_name.begins_with(main_name + ".bak.corrupt."):
				paths.append(_root.path_join(file_name))
	_transaction_lock.unlock()
	return paths


func _mutate(operation: Callable) -> Error:
	if _main_path.is_empty():
		return ERR_INVALID_PARAMETER
	_transaction_lock.lock()
	var archive := _read_archive()
	var read_result := archive.read()
	var error: Error
	match read_result.status:
		Status.FUTURE_VERSION:
			error = ERR_UNAVAILABLE
		Status.IO_ERROR:
			error = read_result.error
		_:
			error = operation.call(archive, read_result)
	_transaction_lock.unlock()
	return error


func _commit(archive: Archive, read_result: ReadResult, envelope: Dictionary) -> Error:
	if read_result.status == Status.CORRUPT:
		return ERR_FILE_CORRUPT
	var validated := _schema.validate_envelope(envelope, _archive_kind)
	if validated.is_empty() or validated["schema_version"] != _schema.target_version():
		return ERR_INVALID_DATA
	var bytes := JSON.stringify(validated, "", true, true).to_utf8_buffer()
	var error := DirAccess.make_dir_recursive_absolute(_root)
	if error != OK and error != ERR_ALREADY_EXISTS:
		return error
	var temporary := _main_path + ".tmp"
	error = _stage(temporary, bytes)
	if error != OK:
		return error
	if archive.primary.result.status == Status.OK:
		error = _replace_backup(archive.primary.bytes)
		if error != OK:
			return error
	return _rename(temporary, _main_path)


func _mirror(archive: Archive, read_result: ReadResult) -> Error:
	if read_result.status != Status.OK:
		return ERR_FILE_CORRUPT if read_result.status == Status.CORRUPT else ERR_FILE_NOT_FOUND
	if read_result.recovered_from_backup or archive.primary.bytes == archive.backup.bytes:
		return OK
	return _replace_backup(archive.primary.bytes)


func _delete_files(_archive: Archive, _read_result: ReadResult) -> Error:
	for suffix in [".tmp", ".bak.tmp", ".bak", ""]:
		var path := _main_path + str(suffix)
		if _exists(path):
			var error := _remove(path)
			if error != OK:
				return error
	return OK


func _quarantine(archive: Archive, read_result: ReadResult) -> Error:
	if read_result.status != Status.CORRUPT:
		return ERR_INVALID_DATA
	var timestamp := int(Time.get_unix_time_from_system())
	var main_prefix := _main_path + ".corrupt."
	var backup_prefix := _main_path + ".bak.corrupt."
	while _exists(main_prefix + str(timestamp)) or _exists(backup_prefix + str(timestamp)):
		timestamp += 1
	if archive.primary.result.status == Status.CORRUPT:
		var error := _rename(_main_path, main_prefix + str(timestamp))
		if error != OK:
			return error
	if archive.backup.result.status == Status.CORRUPT:
		return _rename(_main_path + ".bak", backup_prefix + str(timestamp))
	return OK


func _replace_backup(bytes: PackedByteArray) -> Error:
	var path := _main_path + ".bak"
	var error := _stage(path + ".tmp", bytes)
	if error != OK:
		return error
	return _rename(path + ".tmp", path)


func _stage(path: String, bytes: PackedByteArray) -> Error:
	var error := _write_bytes(path, bytes)
	if error != OK:
		return error
	var file := _read_bytes(path)
	if file.error != OK:
		return file.error
	var staged_bytes: PackedByteArray = file.bytes
	if staged_bytes.size() != bytes.size() or staged_bytes != bytes:
		return ERR_FILE_CANT_WRITE
	if _decode(staged_bytes).status != Status.OK:
		return ERR_INVALID_DATA
	return OK


func _read_archive() -> Archive:
	return Archive.new(_read_candidate(_main_path), _read_candidate(_main_path + ".bak"))


func _read_candidate(path: String) -> Candidate:
	var file := _read_bytes(path)
	if file.error == ERR_FILE_NOT_FOUND:
		return Candidate.new(ReadResult.new(Status.EMPTY))
	if file.error != OK:
		return Candidate.new(ReadResult.new(Status.IO_ERROR, {}, false, file.error))
	var bytes: PackedByteArray = file.bytes
	return Candidate.new(_decode(bytes), bytes)


func _decode(bytes: PackedByteArray) -> ReadResult:
	var parser := JSON.new()
	var content := bytes.get_string_from_utf8()
	if content.to_utf8_buffer() != bytes or parser.parse(content) != OK:
		return ReadResult.new(Status.CORRUPT)
	var envelope := _schema.validate_envelope(parser.data, _archive_kind)
	if envelope.is_empty():
		return ReadResult.new(Status.CORRUPT)
	if envelope["schema_version"] > _schema.target_version():
		return ReadResult.new(Status.FUTURE_VERSION, envelope)
	if envelope["schema_version"] < _schema.target_version():
		envelope = _schema.migrate(envelope, _archive_kind)
		if envelope.is_empty():
			return ReadResult.new(Status.CORRUPT)
	return ReadResult.new(Status.OK, envelope)


func _read_bytes(path: String) -> Dictionary:
	if _io_hooks.has("read"):
		var injected: Variant = _io_hooks["read"].call(path)
		if injected != null:
			return injected
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": FileAccess.get_open_error()}
	var length := file.get_length()
	var bytes := file.get_buffer(length)
	var error := file.get_error()
	file.close()
	if error != OK and error != ERR_FILE_EOF:
		return {"error": error}
	if bytes.size() != length:
		return {"error": ERR_FILE_CANT_READ}
	return {"error": OK, "bytes": bytes}


func _write_bytes(path: String, bytes: PackedByteArray) -> Error:
	if _io_hooks.has("write"):
		var injected: Variant = _io_hooks["write"].call(path, bytes)
		if injected != null:
			return injected
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(bytes)
	file.flush()
	var error := file.get_error()
	file.close()
	return error


func _rename(source: String, destination: String) -> Error:
	if _io_hooks.has("rename"):
		var injected: Variant = _io_hooks["rename"].call(source, destination)
		if injected != null:
			return injected
	return DirAccess.rename_absolute(source, destination)


func _remove(path: String) -> Error:
	if _io_hooks.has("remove"):
		var injected: Variant = _io_hooks["remove"].call(path)
		if injected != null:
			return injected
	return DirAccess.remove_absolute(path)


static func _exists(path: String) -> bool:
	return FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path)
