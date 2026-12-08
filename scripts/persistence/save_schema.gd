class_name SaveSchema
extends RefCounted
## Validates the shared envelope and advances payloads one registered version at a time.

const CURRENT_SCHEMA_VERSION := 1
const MAX_ENVELOPE_INTEGER := 2147483647
const META_SAVE := "meta_save"
const RUN_SLOT := "run_slot"
const _MAX_JSON_INTEGER := 9007199254740991

var _target_version: int
var _steps: Dictionary
var _validate_payload: Callable


## Each step takes a payload and returns the next version's payload, or null on failure.
## The optional validator takes (payload, version) and returns bool for a supported schema.
func _init(
	target_version: int = CURRENT_SCHEMA_VERSION,
	steps: Dictionary = {},
	validate_payload: Callable = Callable(),
) -> void:
	_target_version = target_version
	_steps = steps.duplicate()
	_validate_payload = validate_payload


func target_version() -> int:
	return _target_version


## Returns a normalized copy. A future payload stays opaque to the current schema.
func validate_envelope(value: Variant, archive_kind: String) -> Dictionary:
	if archive_kind != META_SAVE and archive_kind != RUN_SLOT:
		return {}
	if not value is Dictionary or not value.get("archive_kind") is String:
		return {}
	if value["archive_kind"] != archive_kind:
		return {}
	if not value.get("payload") is Dictionary:
		return {}
	for field in ["schema_version", "revision", "saved_at_unix"]:
		if not _is_envelope_integer(value.get(field)):
			return {}
	var version := int(value["schema_version"])
	var supported := version <= _target_version
	if supported:
		if not _is_json_value(value):
			return {}
		if _validate_payload.is_valid() and _validate_payload.call(value["payload"].duplicate(true), version) != true:
			return {}
	var envelope: Dictionary = value.duplicate(supported)
	envelope["schema_version"] = version
	envelope["revision"] = int(value["revision"])
	envelope["saved_at_unix"] = int(value["saved_at_unix"])
	return envelope


## Returns an empty dictionary when an old version has no complete, valid migration chain.
func migrate(value: Variant, archive_kind: String) -> Dictionary:
	var envelope := validate_envelope(value, archive_kind)
	if envelope.is_empty() or envelope["schema_version"] > _target_version:
		return {}
	while envelope["schema_version"] < _target_version:
		var version: int = envelope["schema_version"]
		var step: Variant = _steps.get(version)
		if not step is Callable or not step.is_valid():
			return {}
		envelope["payload"] = step.call(envelope["payload"].duplicate(true))
		envelope["schema_version"] = version + 1
		envelope = validate_envelope(envelope, archive_kind)
		if envelope.is_empty():
			return {}
	return envelope


static func _is_envelope_integer(value: Variant) -> bool:
	if value is int:
		return value >= 0 and value <= MAX_ENVELOPE_INTEGER
	if value is float:
		return is_finite(value) and floorf(value) == value and value >= 0.0 and value <= MAX_ENVELOPE_INTEGER
	return false


static func _is_json_value(value: Variant, depth: int = 0) -> bool:
	if depth > 128:
		return false
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING:
			return true
		TYPE_INT:
			return value >= -_MAX_JSON_INTEGER and value <= _MAX_JSON_INTEGER
		TYPE_FLOAT:
			return is_finite(value)
		TYPE_ARRAY:
			for item in value:
				if not _is_json_value(item, depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in value:
				if not key is String or not _is_json_value(value[key], depth + 1):
					return false
			return true
	return false
