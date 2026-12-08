extends GdUnitTestSuite

## 共享运行时清单门禁：data/runtime_manifest.json 是 Windows 与 Android 导出校验
## 的唯一真源。新增 res://data/ 下的 JSON 数据表却没有登记时，这里会确定性失败
## 并点名缺失路径；登记了不存在的文件或非法 JSON 同样失败。

const MANIFEST_PATH := "res://data/runtime_manifest.json"
const DATA_ROOT := "res://data"


func _load_manifest() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST_PATH))
	if parsed is Dictionary:
		return parsed
	return {}


## 递归收集 res://data/ 下全部 JSON（排除清单自身），保持排序便于确定性比较。
func _scan_data_json(dir_path: String, found: Array[String]) -> Array[String]:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return found
	var child_dirs: Array[String] = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var child_path := dir_path.path_join(entry)
			if dir.current_is_dir():
				child_dirs.append(child_path)
			elif entry.to_lower().ends_with(".json") and child_path != MANIFEST_PATH:
				found.append(child_path)
		entry = dir.get_next()
	dir.list_dir_end()
	child_dirs.sort()
	for child_dir in child_dirs:
		_scan_data_json(child_dir, found)
	found.sort()
	return found


func test_manifest_lists_resources_and_data_json() -> void:
	var manifest := _load_manifest()
	assert_bool(manifest.is_empty()).override_failure_message(
		"data/runtime_manifest.json 缺失或不是 JSON 对象"
	).is_false()
	assert_int(int(manifest.get("version", 0))).override_failure_message(
		"data/runtime_manifest.json 的 version 必须为 1"
	).is_equal(1)
	assert_bool((manifest.get("required_resources", []) as Array).is_empty()).override_failure_message(
		"required_resources 不能为空"
	).is_false()
	assert_bool((manifest.get("required_data_json", []) as Array).is_empty()).override_failure_message(
		"required_data_json 不能为空"
	).is_false()


func test_required_data_json_covers_every_data_table() -> void:
	var expected: Array = _load_manifest().get("required_data_json", [])
	var actual: Array[String] = []
	_scan_data_json(DATA_ROOT, actual)
	for path in actual:
		assert_bool(expected.has(path)).override_failure_message(
			"新增数据表未登记到 data/runtime_manifest.json 的 required_data_json：" + path
		).is_true()
	for path: Variant in expected:
		assert_bool(actual.has(str(path))).override_failure_message(
			"required_data_json 登记了不存在的 JSON 数据表：" + str(path)
		).is_true()


func test_manifest_entries_exist_in_source_and_json_parses() -> void:
	var manifest := _load_manifest()
	for path: Variant in manifest.get("required_resources", []):
		var resource_path := str(path)
		assert_bool(FileAccess.file_exists(resource_path)).override_failure_message(
			"required_resources 指向不存在的源码文件：" + resource_path
		).is_true()
	for path: Variant in manifest.get("required_data_json", []):
		var json_path := str(path)
		assert_bool(FileAccess.file_exists(json_path)).override_failure_message(
			"required_data_json 指向不存在的 JSON 数据表：" + json_path
		).is_true()
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(json_path))
		assert_bool(parsed != null).override_failure_message(
			"required_data_json 不是合法且非空的 JSON：" + json_path
		).is_true()
