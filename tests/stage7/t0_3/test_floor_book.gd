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
	assert_str(book.load_book(path)).is_equal("缺少分表 codex_l2a.json")
	assert_array(book.ids("enemies")).is_empty()


func test_index_rejects_duplicate_missing_unknown_or_reordered_references() -> void:
	var index: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CodexCatalog.PATH))
	for refs in [TABLES.slice(1), TABLES + [TABLES[0]], ["other.json"] + TABLES.slice(1),
			[TABLES[1], TABLES[0], TABLES[2], TABLES[3]]]:
		index.enemies = refs
		assert_str(CodexCatalog.validate(index)).is_equal("怪物分表目录无效")


func test_same_size_swap_between_floors_is_invalid() -> void:
	var path := _copy_book()
	var first := _rows(TABLES[0])
	var second := _rows(TABLES[1])
	var tmp: Dictionary = first[0]
	first[0] = second[0]
	second[0] = tmp
	_write_table(TABLES[0], first)
	_write_table(TABLES[1], second)
	assert_str(CodexCatalog.new().load_book(path)).is_equal("楼层条目不符 codex_l1.json/cockatrice")


func test_duplicate_and_dangling_ids_fail_before_publication() -> void:
	var path := _copy_book()
	var rows := _rows(TABLES[0])
	var book := CodexCatalog.new()
	rows.append(rows[0])
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).is_equal("重复条目 fern_beetle")
	rows.pop_back()
	rows.remove_at(0)
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).is_equal("缺少条目 fern_beetle")
	rows[0].id = "not_in_catalog"
	_write_table(TABLES[0], rows)
	assert_str(book.load_book(path)).contains("not_in_catalog")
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
