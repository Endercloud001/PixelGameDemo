extends "res://tests/stage7/t0_3/legacy_fixture.gd"

const TABLES := ["codex_l1.json", "codex_l2a.json", "codex_l2b.json", "codex_l3.json"]


func test_four_floor_tables_keep_original_book_order() -> void:
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CodexCatalog.PATH))
	assert_bool(index.enemies is Array and index.enemies == TABLES).is_true()
	var book := CodexCatalog.new()
	assert_str(book.load_book()).is_empty()
	var ids := book.ids("enemies")
	assert_int(ids.size()).is_equal(43)
	assert_str(ids[10]).is_equal("cockatrice")
	assert_array(ids.slice(39)).is_equal(["permian_therapsid", "quetzalcoatl", "central_mainframe", "wardens"])


func _copy_book() -> String:
	var root := CodexCatalog.PATH.get_base_dir()
	var index := CodexCatalog.PATH.get_file()
	for name in TABLES + [index]:
		var source := ProjectSettings.globalize_path(root.path_join(name))
		assert_int(DirAccess.copy_absolute(source, _root.path_join(name))).is_equal(OK)
	var path := _root.path_join(index)
	assert_str(CodexCatalog.new().load_book(path)).is_empty()
	return path


func _rows(table: String) -> Array:
	return JSON.parse_string(FileAccess.get_file_as_string(_root.path_join(table)))


func _write_table(table: String, rows: Array) -> void:
	var file := FileAccess.open(_root.path_join(table), FileAccess.WRITE)
	file.store_string(JSON.stringify(rows))


func test_missing_table_clears_previous_cards() -> void:
	var path := _copy_book()
	var book := CodexCatalog.new()
	assert_str(book.load_book(path)).is_empty()
	assert_int(DirAccess.remove_absolute(_root.path_join(TABLES[1]))).is_equal(OK)
	assert_str(book.load_book(path)).contains("缺少分表").contains("codex_l2a.json")
	assert_array(book.ids("enemies")).is_empty()


func test_index_rejects_duplicate_missing_unknown_or_reordered_references() -> void:
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CodexCatalog.PATH))
	for refs in [TABLES.slice(1), TABLES + [TABLES[0]], ["other.json"] + TABLES.slice(1),
			[TABLES[1], TABLES[0], TABLES[2], TABLES[3]]]:
		index.enemies = refs
		assert_str(CodexCatalog.validate(index)).contains("怪物分表目录无效").contains("codex_entries.json").contains("enemies")


func test_same_size_swap_between_floors_is_invalid() -> void:
	var path := _copy_book()
	var first := _rows(TABLES[0])
	var second := _rows(TABLES[1])
	var tmp: Dictionary = first[0]
	first[0] = second[0]
	second[0] = tmp
	_write_table(TABLES[0], first)
	_write_table(TABLES[1], second)
	assert_str(CodexCatalog.new().load_book(path)).contains("楼层条目不符").contains("codex_l1.json").contains("cockatrice").contains("id")


func test_duplicate_and_dangling_ids_fail_before_publication() -> void:
	var path := _copy_book()
	var rows := _rows(TABLES[0])
	var book := CodexCatalog.new()
	rows.append(rows[0])
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("重复条目").contains("codex_l1.json").contains("fern_beetle/id")
	rows.pop_back()
	rows.remove_at(0)
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("缺少条目").contains("codex_l1.json").contains("fern_beetle/id")
	rows[0].id = "not_in_catalog"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("楼层条目不符").contains("codex_l1.json").contains("not_in_catalog/id")
	assert_array(book.ids("enemies")).is_empty()


func test_table_order_cannot_shuffle_the_book() -> void:
	var path := _copy_book()
	var book := CodexCatalog.new()
	assert_str(book.load_book(path)).is_empty()
	var expected := book.ids("enemies")
	for i in TABLES.size():
		var rows := _rows(TABLES[i])
		assert_int(rows.size()).is_equal([11, 11, 11, 10][i])
		rows.reverse()
		_write_table(TABLES[i], rows)
	assert_str(book.load_book(path)).is_empty()
	assert_array(book.ids("enemies")).is_equal(expected)


func _write_raw(name: String, text: String) -> void:
	var file := FileAccess.open(_root.path_join(name), FileAccess.WRITE)
	file.store_string(text)


func _replace_once(text: String, needle: String, replacement: String) -> String:
	var pos := text.find(needle)
	assert_int(pos).is_greater_equal(0)
	return text.substr(0, pos) + replacement + text.substr(pos + needle.length())


func test_floor_tables_reject_raw_duplicate_keys_including_empty_key() -> void:
	var path := _copy_book()
	var book := CodexCatalog.new()
	assert_bool(StrictJson.parse_strict('[{"": 1}]').ok).is_true()
	assert_bool(StrictJson.parse_strict('[{"": 1, "": 2}]').ok).is_false()

	var l1_raw := FileAccess.get_file_as_string(_root.path_join(TABLES[0]))
	var dup_empty_l1 := _replace_once(l1_raw, '"id": "fern_beetle"', '"": 1, "": 2, "id": "fern_beetle"')
	_write_raw(TABLES[0], dup_empty_l1)
	var err_empty := book.load_book(path)
	assert_str(err_empty).contains("codex_l1.json").contains("[0]").contains("重复键").contains('""')
	assert_array(book.ids("enemies")).is_empty()

	var dup_id_l1 := _replace_once(l1_raw, '"id": "fern_beetle"', '"id": "fern_beetle", "id": "fern_beetle"')
	_write_raw(TABLES[0], dup_id_l1)
	assert_str(book.load_book(path)).contains("codex_l1.json").contains("[0]").contains("重复键").contains("id")

	path = _copy_book()
	var l2a_raw := FileAccess.get_file_as_string(_root.path_join(TABLES[1]))
	var dup_note_l2a := _replace_once(l2a_raw, '"note": "', '"note": "旧。", "note": "')
	_write_raw(TABLES[1], dup_note_l2a)
	assert_str(book.load_book(path)).contains("codex_l2a.json").contains("[0]").contains("重复键").contains("note")


func test_bad_floor_rows_and_fields_locate_file_position_id_and_field() -> void:
	var path := _copy_book()
	var book := CodexCatalog.new()
	var base_rows := _rows(TABLES[0])

	_write_raw(TABLES[0], '{"id": "fern_beetle"}')
	assert_str(book.load_book(path)).contains("分表无效").contains("codex_l1.json")

	var rows := base_rows.duplicate(true)
	rows[2] = "bad_row"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("分表条目无效").contains("codex_l1.json").contains("[2]")

	rows = base_rows.duplicate(true)
	rows[1].id = " "
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("分表条目无效").contains("codex_l1.json").contains("[1]").contains("id")

	rows = base_rows.duplicate(true)
	rows[0].mechanism = " "
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("条目字段无效").contains("codex_l1.json").contains("[0]").contains("fern_beetle/mechanism")

	rows = base_rows.duplicate(true)
	rows[0].author = "未知"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("手记格式无效").contains("codex_l1.json").contains("[0]").contains("fern_beetle/author")

	rows = base_rows.duplicate(true)
	rows[0].archive = "只有一句。"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("手记格式无效").contains("codex_l1.json").contains("[0]").contains("fern_beetle/archive")

	rows = base_rows.duplicate(true)
	rows[0].note = "缺少标点"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("手记格式无效").contains("codex_l1.json").contains("[0]").contains("fern_beetle/note")

	rows = base_rows.duplicate(true)
	rows[0].title = "错名"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("条目名称不符").contains("codex_l1.json").contains("[0]").contains("fern_beetle/title")
	assert_array(book.ids("enemies")).is_empty()
