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
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return _assemble(data, path.get_base_dir(), _book)


static func validate(data: Variant) -> String:
	return _assemble(data, PATH.get_base_dir(), {})


static func _assemble(index: Variant, directory: String, book: Dictionary) -> String:
	if not index is Dictionary or index.size() != CHAPTERS.size():
		return "图鉴章节无效"
	if not index.get("enemies") is Array or index.enemies != FLOOR_TITLES.keys():
		return "怪物分表目录无效"
	var cards := {}
	var titles := {}
	for table: String in index.enemies:
		var path := directory.path_join(table)
		if not FileAccess.file_exists(path):
			return "缺少分表 " + table
		var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not rows is Array:
			return "分表无效 " + table
		var floor_titles: Dictionary = FLOOR_TITLES[table]
		for row in rows:
			if not row is Dictionary or not row.get("id") is String:
				return "分表条目无效 " + table
			if cards.has(row.id):
				return "重复条目 " + row.id
			if not floor_titles.has(row.id):
				return "楼层条目不符 %s/%s" % [table, row.id]
			cards[row.id] = row
		for id: String in floor_titles:
			if not cards.has(id):
				return "缺少条目 " + id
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
	var error := _validate_entries(data, titles)
	if error.is_empty():
		book.merge(data)
	return error


static func _validate_entries(data: Dictionary, titles: Dictionary) -> String:
	var expected := {"contracts": {}, "enemies": titles, "events": {}}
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
			if chapter in ["enemies", "events"] and entry.title != expected[chapter][id]:
				return "条目名称不符 " + id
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
