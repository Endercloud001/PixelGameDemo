class_name CodexCatalog
extends RefCounted

const PATH := "res://data/meta/codex_entries.json"
const AUTHORS := ["赫默", "莉娜", "诺希斯", "露米"]
const CHAPTERS := MetaSaveStore.ENCOUNTER_CATEGORIES
const ROBOT_BOSS := "central_mainframe"
const BOSSES := ["permian_therapsid", "quetzalcoatl", ROBOT_BOSS, "wardens"]
const FLOOR_TITLES := {
	"codex_l1.json": {
		"fern_beetle": "蕨芽甲虫",
		"sea_lily": "海百合",
		"hallucigenia": "怪诞虫",
		"anomalocaris": "奇虾",
		"trilobite": "三叶虫",
		"calamite_stick": "芦木竹节虫",
		"cycad_newt": "苏铁球螈",
		"lepiceros": "鳞木巨角兽",
		"cameroceras": "房角石浮母",
		"arthropleura": "节胸巨马陆",
		"permian_therapsid": "二叠纪兽孔融合兽"
	},
	"codex_l2a.json": {
		"cockatrice": "鸡蛇兽",
		"jackalope": "鹿角兔",
		"tsuchinoko": "槌之子",
		"fresno_nightcrawler": "弗雷斯诺夜行者",
		"kelpie": "凯尔派幼驹",
		"mandrake": "曼德拉草妖",
		"bifang": "毕方雏鸟",
		"griffon": "狮鹫",
		"golem": "哥莱姆",
		"mothman": "天蛾人",
		"quetzalcoatl": "羽蛇神"
	},
	"codex_l2b.json": {
		"greenhouse_bot": "园艺滚轮球机",
		"scanner_drone": "悬浮扫描无人机",
		"sample_carrier": "标本转运车",
		"pruner_spider": "激光修剪蜘蛛机",
		"mist_sweeper": "气压清洁喷雾机",
		"prism_relay": "磁悬浮棱镜节点",
		"grow_light_orb": "自动补光浮灯",
		"shield_rammer": "重型防撞盾机",
		"bio_handler_mech": "温室生态机甲",
		"calibration_turret": "多联装校准塔",
		"central_mainframe": "粗野重工中央主机"
	},
	"codex_l3.json": {
		"goblin_scout": "地精短刃斥候",
		"half_elf_archer": "半精灵星纹射手",
		"tiefling_lanternist": "提夫林提灯祭司",
		"gnome_crossbowman": "侏儒发条弩手",
		"halfling_troubadour": "半身人吟游乐师",
		"dwarf_hammerer": "矮人石锤护卫",
		"orc_vanguard": "半兽人重盾卫士",
		"tiefling_astrologer": "提夫林星穹神官",
		"dragonborn_halberdier": "龙裔长戟仪仗兵",
		"wardens": "守望者"
	}
}

var _book := {}


func load_book(path: String = PATH) -> String:
	_book.clear()
	if not FileAccess.file_exists(path):
		return "缺少图鉴 " + path
	var parsed := StrictJson.parse_strict(FileAccess.get_file_as_string(path))
	if not parsed.ok:
		return "图鉴无效 %s %s" % [path, parsed.error]
	return _assemble(parsed.data, path.get_base_dir(), _book, path)


static func validate(data: Variant) -> String:
	return _assemble(data, PATH.get_base_dir(), {}, PATH)


static func _assemble(
	index: Variant,
	directory: String,
	book: Dictionary,
	index_path: String = PATH
) -> String:
	if not index is Dictionary:
		return "图鉴章节无效 " + index_path
	for chapter in CHAPTERS:
		if not index.has(chapter):
			return "图鉴章节无效 %s/%s" % [index_path, chapter]
	if index.size() != CHAPTERS.size():
		for key in index:
			if str(key) not in CHAPTERS:
				return "图鉴章节无效 %s/%s" % [index_path, str(key)]
		return "图鉴章节无效 " + index_path
	if not index.get("enemies") is Array or index.enemies != FLOOR_TITLES.keys():
		return "怪物分表目录无效 %s/enemies" % index_path
	var cards := {}
	var titles := {}
	var enemy_sources := {}
	for table: String in index.enemies:
		var path := directory.path_join(table)
		if not FileAccess.file_exists(path):
			return "缺少分表 " + path
		var rows_res := StrictJson.parse_strict(FileAccess.get_file_as_string(path))
		if not rows_res.ok:
			return "分表无效 %s %s" % [path, rows_res.error]
		if not rows_res.data is Array:
			return "分表无效 " + path
		var rows: Array = rows_res.data
		var floor_titles: Dictionary = FLOOR_TITLES[table]
		for row_index in rows.size():
			var row: Variant = rows[row_index]
			if not row is Dictionary:
				return "分表条目无效 %s[%d]" % [path, row_index]
			var row_id: Variant = row.get("id")
			if not DataValidator.is_non_empty_string(row_id):
				return "分表条目无效 %s[%d]/id" % [path, row_index]
			var id_text := str(row_id)
			if cards.has(id_text):
				return "重复条目 %s[%d] %s/id" % [path, row_index, id_text]
			if not floor_titles.has(id_text):
				return "楼层条目不符 %s[%d] %s/id" % [path, row_index, id_text]
			cards[id_text] = row
			enemy_sources[id_text] = "%s[%d]" % [path, row_index]
		for id: String in floor_titles:
			if not cards.has(id):
				return "缺少条目 %s %s/id" % [path, id]
			titles[id] = floor_titles[id]
	# 先按规格顺序排列普通与精英，末尾集中展示四场 Boss。
	var ordered := {}
	for id: String in titles:
		if id not in BOSSES:
			ordered[id] = cards[id]
	for id in BOSSES:
		ordered[id] = cards[id]
	var data: Dictionary = index.duplicate()
	data.enemies = ordered
	var error := _validate_entries(data, titles, index_path, enemy_sources)
	if error.is_empty():
		book.merge(data)
	return error


static func _validate_entries(
	data: Dictionary,
	titles: Dictionary,
	index_path: String = PATH,
	enemy_sources: Dictionary = {}
) -> String:
	var expected := {"contracts": {}, "enemies": titles, "events": {}}
	var contracts := ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	var events := EventCatalog.events()
	var catalog_err := _catalog_completeness_error(contracts.size(), events.size())
	if not catalog_err.is_empty():
		return catalog_err
	for contract: Dictionary in contracts:
		var family := ContractDraft.tier_family(contract.id)
		if not expected.contracts.has(family):
			expected.contracts[family] = []
		expected.contracts[family].append(contract.id)
	for event: Dictionary in events:
		expected.events[event.id] = event.title
	for chapter in CHAPTERS:
		var chapter_err := _validate_chapter_header(data, chapter, expected[chapter], index_path)
		if not chapter_err.is_empty():
			return chapter_err
		for id: String in expected[chapter]:
			var source: String = enemy_sources.get(id, index_path) if chapter == "enemies" else index_path
			var entry_err := _validate_entry(chapter, id, data[chapter].get(id), expected[chapter][id], source)
			if not entry_err.is_empty():
				return entry_err
	return ""


static func _catalog_completeness_error(contract_count: int, event_count: int) -> String:
	if contract_count != 176:
		return "实战目录不完整 %s/contracts" % ContractDraft.CATALOG_PATH
	if event_count != 31:
		return "实战目录不完整 %s/events" % EventCatalog.PATH
	return ""


static func _validate_chapter_header(
	data: Dictionary,
	chapter: String,
	expected_chapter: Dictionary,
	index_path: String
) -> String:
	var chapter_data: Variant = data.get(chapter)
	if not chapter_data is Dictionary:
		return "章节数量不符 %s/%s" % [index_path, chapter]
	if chapter_data.size() == expected_chapter.size():
		return ""
	for id: String in expected_chapter:
		if not chapter_data.has(id):
			return "章节数量不符 %s/%s 缺少 %s" % [index_path, chapter, id]
	for key in chapter_data:
		if not expected_chapter.has(key):
			return "章节数量不符 %s/%s 条目无效 %s" % [index_path, chapter, str(key)]
	return "章节数量不符 %s/%s" % [index_path, chapter]


static func _validate_entry(
	chapter: String,
	id: String,
	entry: Variant,
	expected_value: Variant,
	source: String
) -> String:
	if not entry is Dictionary:
		return "缺少条目 %s %s/id" % [source, id]
	for field in ["title", "mechanism", "archive", "author", "note"]:
		if not DataValidator.is_non_empty_string(entry.get(field)):
			return "条目字段无效 %s %s/%s" % [source, id, field]
	if entry.author not in AUTHORS:
		return "手记格式无效 %s %s/author" % [source, id]
	var sentences: PackedStringArray = entry.archive.split("。")
	if sentences.size() != 3 or sentences[2] != "" \
			or sentences[0].strip_edges().is_empty() or sentences[1].strip_edges().is_empty():
		return "手记格式无效 %s %s/archive" % [source, id]
	if entry.note.right(1) not in ["。", "！", "？"] or entry.note.length() < 2 \
			or entry.note.count("。") + entry.note.count("！") + entry.note.count("？") != 1:
		return "手记格式无效 %s %s/note" % [source, id]
	if chapter == "contracts":
		if entry.get("variants") != expected_value:
			return "契约档位不符 %s %s/variants" % [source, id]
		if entry.mechanism.split("\n", false).size() != expected_value.size():
			return "契约档位不符 %s %s/mechanism" % [source, id]
	if chapter in ["enemies", "events"] and entry.title != expected_value:
		return "条目名称不符 %s %s/title" % [source, id]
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
