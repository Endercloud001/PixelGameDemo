class_name MetaSaveStore
extends RefCounted
## Owns the v3 meta payload. SettlementCoordinator serializes calls that mutate it.

const META_SAVE_SCHEMA_VERSION := 3
const LEGACY_ENEMIES := {
	"chaser": "fern_beetle",
	"plant": "sea_lily",
	"elite": "lepiceros",
	"fantasy_beast_moss_stalker": "cockatrice",
	"fantasy_beast_spore_spitter": "fresno_nightcrawler",
	"fantasy_beast_thorn_charger": "griffon",
	"robot_scrap_crawler": "greenhouse_bot",
	"robot_turret_drone": "scanner_drone",
	"robot_siege_ram": "shield_rammer",
	"humanoid_blade_raider": "goblin_scout",
	"humanoid_hex_caster": "tiefling_lanternist",
	"humanoid_templar_charger": "orc_vanguard",
	"chimera_boss": "permian_therapsid",
	"fantasy_beast_boss": "quetzalcoatl",
	"robot_boss": "central_mainframe",
	"humanoid_boss": "wardens"
}
const ENCOUNTER_CATEGORIES := ["contracts", "enemies", "events"]
const DEFAULT_PREFS := {"selected_background": "camp", "selected_bgm": "default", "character_skins": {}}
const BACKGROUNDS := ["camp", "ancient_forest", "baroque_hall", "forest_lab", "twilight_city"]
const BGM_TRACKS := ["default", "variation_1", "variation_2", "variation_3"]
const RECRUITS := {"lina": 13, "gnosis": 14, "lumi": 15}
const SLOT_COUNT := 3
const MAX_CURRENCY := 9007199254740991

var _store: SaveStore
var _tree: TechTree


func _init(save_root: String = "user://", io_hooks: Dictionary = {}) -> void:
	_store = SaveStore.new(save_root, SaveSchema.META_SAVE, 0, schema(), io_hooks)


static func schema() -> SaveSchema:
	return SaveSchema.new(META_SAVE_SCHEMA_VERSION, {1: _migrate_v1, 2: _migrate_v2}, _validate_payload)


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
		payload["unlocked_nodes"] = _node_ids(payload.unlocked_nodes)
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
	return _commit(envelope)


func purchase_node(node_id: int) -> Error:
	var meta := read()
	var error := unavailable_error(meta)
	if error != OK:
		return error
	if meta.status == SaveStore.Status.EMPTY:
		return ERR_UNAVAILABLE
	var payload: Dictionary = meta.envelope.payload
	var owned: Array = payload.unlocked_nodes
	if node_id in owned:
		# A previous attempt may have committed the main file but missed its mirror.
		error = mirror_backup()
		return ERR_ALREADY_EXISTS if error == OK else error
	if _tree == null:
		_tree = TechTree.new()
	if not _tree.can_purchase(node_id, owned, payload.meta_currency):
		return ERR_UNAVAILABLE
	payload.meta_currency -= _tree.cost(node_id)
	owned.append(node_id)
	owned.sort()
	return _commit_and_mirror(meta.envelope)


## Batch keys are codex chapters, values are arrays of stable entry IDs.
func record_encounters(batch: Dictionary) -> Error:
	var meta := read()
	var error := unavailable_error(meta)
	if error != OK:
		return error
	var envelope := meta.envelope if meta.status == SaveStore.Status.OK else _initial_envelope()
	var encountered: Dictionary = envelope.payload.encountered
	var changed := false
	for category in batch:
		if category not in ENCOUNTER_CATEGORIES or not batch[category] is Array:
			return ERR_INVALID_PARAMETER
		var entries: Array = encountered[category]
		for id in batch[category]:
			if not _valid_entry_id(id):
				return ERR_INVALID_PARAMETER
			var key: String = LEGACY_ENEMIES.get(id, id) if category == "enemies" else id
			if key not in entries:
				entries.append(key)
				changed = true
		entries.sort()
	if not changed:
		return OK if meta.status == SaveStore.Status.EMPTY else _store.mirror_backup()
	return _commit_and_mirror(envelope)


## Top-level patch. Supplying character_skins replaces the complete per-character map.
func update_collection_prefs(patch: Dictionary) -> Error:
	var meta := read()
	var error := unavailable_error(meta)
	if error != OK:
		return error
	var envelope := meta.envelope if meta.status == SaveStore.Status.OK else _initial_envelope()
	var payload: Dictionary = envelope.payload
	var prefs: Dictionary = payload.collection_prefs.duplicate(true)
	prefs.merge(patch, true)
	if not _valid_prefs(prefs, payload.unlocked_nodes):
		return ERR_INVALID_PARAMETER
	if prefs == payload.collection_prefs:
		return OK if meta.status == SaveStore.Status.EMPTY else _store.mirror_backup()
	payload.collection_prefs = prefs
	return _commit_and_mirror(envelope)


func _commit_and_mirror(envelope: Dictionary) -> Error:
	var error := _commit(envelope)
	return mirror_backup() if error == OK else error


func _commit(envelope: Dictionary) -> Error:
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


static func _migrate_v1(payload: Dictionary) -> Dictionary:
	payload["unlocked_nodes"] = []
	payload["encountered"] = {"contracts": [], "enemies": [], "events": []}
	payload["collection_prefs"] = DEFAULT_PREFS.duplicate(true)
	return payload


static func _migrate_v2(payload: Dictionary) -> Dictionary:
	var inherited := []
	var unknown := []
	for id in payload.encountered.enemies:
		if LEGACY_ENEMIES.has(id):
			inherited.append(LEGACY_ENEMIES[id])
		else:
			unknown.append(id)
	inherited.sort()
	payload.encountered.enemies = inherited
	payload.unknown_legacy_enemies = unknown
	return payload


static func _validate_payload(payload: Dictionary, version: int) -> bool:
	if version not in [1, 2, 3] or not is_currency_integer(payload.get("meta_currency")):
		return false
	var settled: Variant = payload.get("settled_run_ids_by_slot")
	if not settled is Array or settled.size() != SLOT_COUNT:
		return false
	for run_id in settled:
		if not run_id is String:
			return false
	if version == 1:
		return payload.size() == 2
	if version == 3 and not _valid_ids(payload.get("unknown_legacy_enemies")):
		return false
	return payload.size() == (6 if version == 3 else 5) and _valid_nodes(payload.get("unlocked_nodes")) \
		and _valid_encounters(payload.get("encountered")) \
		and _valid_prefs(payload.get("collection_prefs"), _node_ids(payload.unlocked_nodes))


static func _valid_prefs(prefs: Variant, owned: Array) -> bool:
	if not prefs is Dictionary or prefs.size() != DEFAULT_PREFS.size():
		return false
	if prefs.get("selected_background") not in BACKGROUNDS or prefs.get("selected_bgm") not in BGM_TRACKS:
		return false
	if prefs.selected_background != "camp" and 25 not in owned:
		return false
	if prefs.selected_bgm != "default" and 24 not in owned:
		return false
	if not prefs.get("character_skins") is Dictionary:
		return false
	for character in prefs.character_skins:
		if not character is String:
			return false
		if character != "hermo" and (not RECRUITS.has(character) or RECRUITS[character] not in owned):
			return false
		var skin: Variant = prefs.character_skins[character]
		if skin not in ["default", "alternate"] or (skin == "alternate" and 23 not in owned):
			return false
	return true


static func _valid_entry_id(id: Variant) -> bool:
	return DataValidator.is_non_empty_string(id) and id == id.strip_edges()


static func _valid_encounters(chapters: Variant) -> bool:
	if not chapters is Dictionary or chapters.size() != ENCOUNTER_CATEGORIES.size():
		return false
	for category in ENCOUNTER_CATEGORIES:
		if not _valid_ids(chapters.get(category)):
			return false
	return true


static func _valid_ids(ids: Variant) -> bool:
	if not ids is Array:
		return false
	var previous := ""
	for id in ids:
		if not _valid_entry_id(id) or id <= previous:
			return false
		previous = id
	return true


# Godot parses JSON numbers as floats. Array membership distinguishes them from int IDs.
static func _node_ids(ids: Array) -> Array:
	return ids.map(func(id): return int(id))


static func _valid_nodes(ids: Variant) -> bool:
	if not ids is Array:
		return false
	var owned: Array[int] = []
	for id in ids:
		if not is_currency_integer(id) or (not owned.is_empty() and id <= owned.back()):
			return false
		if not TechTree.meets_prerequisites(int(id), owned):
			return false
		owned.append(int(id))
	return true


static func _initial_envelope() -> Dictionary:
	return {
		"schema_version": META_SAVE_SCHEMA_VERSION,
		"archive_kind": SaveSchema.META_SAVE,
		"revision": 0,
		"saved_at_unix": int(Time.get_unix_time_from_system()),
		"payload": _migrate_v2(_migrate_v1({"meta_currency": 0, "settled_run_ids_by_slot": ["", "", ""]})),
	}
