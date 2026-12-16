class_name CodexCatalog
extends RefCounted

const PATH := "res://data/meta/codex_entries.json"
const AUTHORS := ["赫默", "莉娜", "诺希斯", "露米"]
const CHAPTERS := MetaSaveStore.ENCOUNTER_CATEGORIES
const ROBOT_BOSS := "robot_boss"

var _book := {}


func load_book(path: String = PATH) -> String:
	_book.clear()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var error := validate(data)
	if error.is_empty():
		_book = data
	return error


static func validate(data: Variant) -> String:
	if not data is Dictionary or data.size() != CHAPTERS.size():
		return "图鉴章节无效"
	var expected := {"contracts": {}, "enemies": {}, "events": {}}
	var contracts := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var events := EventCatalog.events()
	if contracts.size() != 176 or events.size() != 31:
		return "实战目录不完整"
	for contract: Dictionary in contracts:
		var family := ContractDraft.tier_family(contract.id)
		if not expected.contracts.has(family):
			expected.contracts[family] = []
		expected.contracts[family].append(contract.id)
	for event: Dictionary in events:
		expected.events[event.id] = event.title
	for kind in Enemy.ENEMY_KINDS:
		expected.enemies[kind] = true
	for profiles: Dictionary in EnemyWaveCatalog.PROFILES.values():
		for profile: Dictionary in profiles.values():
			expected.enemies[profile.id] = true
	expected.enemies[ROBOT_BOSS] = true
	for chapter in CHAPTERS:
		if not data.get(chapter) is Dictionary or data[chapter].size() != expected[chapter].size():
			return "章节数量不符 " + chapter
		for id: String in expected[chapter]:
			var entry: Variant = data[chapter].get(id)
			if not entry is Dictionary:
				return "缺少条目 " + id
			for field in ["title", "mechanism", "archive", "author", "note"]:
				if not DataValidator.is_non_empty_string(entry.get(field)):
					return "条目字段无效 %s/%s" % [id, field]
			var sentences: PackedStringArray = entry.archive.split("。")
			if entry.author not in AUTHORS or sentences.size() != 3 or sentences[2] != "" \
					or sentences[0].strip_edges().is_empty() or sentences[1].strip_edges().is_empty() \
					or entry.note.right(1) not in ["。", "！", "？"] or entry.note.length() < 2 \
					or entry.note.count("。") + entry.note.count("！") + entry.note.count("？") != 1:
				return "手记格式无效 " + id
			if chapter == "contracts" and (entry.get("variants") != expected.contracts[id] \
					or entry.mechanism.split("\n", false).size() != expected.contracts[id].size()):
				return "契约档位不符 " + id
			if chapter == "events" and entry.title != expected.events[id]:
				return "事件名称不符 " + id
	return ""


func ids(chapter: String) -> Array:
	return _book.get(chapter, {}).keys()


func progress(chapter: String, payload: Dictionary) -> Dictionary:
	var seen: Array = payload.get("encountered", {}).get(chapter, [])
	var entries := ids(chapter)
	var count := 0
	for id in entries:
		if id in seen:
			count += 1
	return {"encountered_count": count, "total_count": entries.size()}


func card(chapter: String, id: String, payload: Dictionary) -> Dictionary:
	var entry: Dictionary = _book.get(chapter, {}).get(id, {})
	if entry.is_empty():
		return {}
	var seen: bool = id in payload.get("encountered", {}).get(chapter, [])
	var complete: bool = 22 in payload.get("unlocked_nodes", [])
	var result := {"title": "???", "seen": seen}
	if seen or complete:
		result.title = entry.title
		result.mechanism = entry.mechanism
	if complete:
		for key in ["archive", "author", "note"]:
			result[key] = entry[key]
	return result
