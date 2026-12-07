extends GdUnitTestSuite

## 运行时可见文本的字体覆盖门禁。
##
## 背景：`assets/fonts/fusion-pixel-*-ui.ttf` 是静态子集字体，缺字在无头回归里
## 无法暴露，直到真机截图才出现豆腐块 □（阶段 1 复盘 P0-1）。本套件从场景、
## 数据与脚本中提取实际会显示在界面上的非 ASCII 字符，逐一确认 FONT_10 与
## FONT_8 都有对应字形；扫描边界经确认只取运行时可见文本，不扫描注释。

const SCAN_ROOTS := {
	"res://scenes": ["tscn", "tres"],
	"res://data": ["json", "tres"],
	"res://scripts": ["gd"],
}

const BOM := "\uFEFF"
const QUOTE_DOUBLE := 0x22
const QUOTE_SINGLE := 0x27
const BACKSLASH := 0x5C
const HASH := 0x23
const NEWLINE := 0x0A


func test_runtime_visible_non_ascii_is_covered_by_font_10_and_font_8() -> void:
	var found := _collect_runtime_non_ascii()
	assert_bool(found.size() > 0)\
		.override_failure_message("没有扫描到任何运行时非 ASCII 文本，请检查扫描根与扩展名配置。")\
		.is_true()
	var codes: Array = found.keys()
	codes.sort()
	for code in codes:
		var character := String.chr(code)
		var source_path: String = found[code]
		assert_bool(UiFont.FONT_10.has_char(code)).override_failure_message(
			"FONT_10 缺少运行时字符「%s」（U+%04X），首次出现于 %s" % [character, code, source_path]
		).is_true()
		assert_bool(UiFont.FONT_8.has_char(code)).override_failure_message(
			"FONT_8 缺少运行时字符「%s」（U+%04X），首次出现于 %s" % [character, code, source_path]
		).is_true()


func test_extractor_ignores_hash_comments() -> void:
	var source := "# 行注释里的生僻字：龘\n## 文档注释里的测试字：靐\nvar visible := \"可见文案\"\n"
	var extracted := _extract_string_literals(source)
	assert_str(extracted).contains("可见文案")
	assert_bool(extracted.contains("龘")).is_false()
	assert_bool(extracted.contains("靐")).is_false()


func test_extractor_keeps_hash_inside_strings_and_handles_escapes() -> void:
	var source := "var a := \"带#井号的中文\"\n" + "var b := '单引号\\'转义：符号'\n" + "var c := \"反斜杠\\\\与引号\\\"：测试\"\n"
	var extracted := _extract_string_literals(source)
	assert_str(extracted).contains("带#井号的中文")
	assert_str(extracted).contains("单引号'转义：符号")
	assert_str(extracted).contains("反斜杠\\与引号\"：测试")


func test_extractor_supports_triple_quoted_strings() -> void:
	var source := "var a := \"\"\"三引号：内容#不是注释\"\"\"\n" + "var b := '''三单引号：内容'''\n"
	var extracted := _extract_string_literals(source)
	assert_str(extracted).contains("三引号：内容#不是注释")
	assert_str(extracted).contains("三单引号：内容")


func test_plain_text_scan_skips_bom_and_semicolon_comments() -> void:
	var source := BOM + "; 注释行里的生僻字：龘\n[node name=\"Root\"]\ntext = \"可见文本\"\n"
	var content := _plain_text_content(source, "tscn")
	assert_bool(content.begins_with(BOM)).is_false()
	assert_str(content).contains("可见文本")
	assert_bool(content.contains("龘")).is_false()


## 递归扫描场景、数据与脚本，返回 {码位: 首次出现的文件路径}。
func _collect_runtime_non_ascii() -> Dictionary:
	var found: Dictionary = {}
	for root_path in SCAN_ROOTS:
		var extensions: Array = SCAN_ROOTS[root_path]
		for path in _collect_files(root_path, extensions):
			var text := _read_text(path)
			if text.is_empty():
				continue
			var extension := path.get_extension()
			var content: String
			if extension == "gd":
				content = _extract_string_literals(text)
			else:
				content = _plain_text_content(text, extension)
			for index in content.length():
				var code := content.unicode_at(index)
				if code > 127 and not found.has(code):
					found[code] = path
	return found


func _collect_files(root_path: String, extensions: Array) -> Array[String]:
	var files: Array[String] = []
	_collect_files_into(root_path, extensions, files)
	files.sort()
	return files


func _collect_files_into(dir_path: String, extensions: Array, files: Array[String]) -> void:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return
	var child_dirs: Array[String] = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if not entry.begins_with("."):
			var child_path := dir_path.path_join(entry)
			if dir.current_is_dir():
				child_dirs.append(child_path)
			elif extensions.has(child_path.get_extension()):
				files.append(child_path)
		entry = dir.get_next()
	dir.list_dir_end()
	child_dirs.sort()
	for child_dir in child_dirs:
		_collect_files_into(child_dir, extensions, files)


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	var text := file.get_as_text()
	file.close()
	return text


## 提取 `.gd` 源码中的字符串字面量内容，跳过 `#` / `##` 注释。
## 支持 `"..."`、`'...'`、`"""..."""`、`'''...'''`，并处理 `\"`、`\'`、`\\`、
## `\uXXXX`、`\UXXXXXX` 等转义；注释里的引号不会被误判为字符串。
func _extract_string_literals(text: String) -> String:
	var extracted := ""
	var index := 0
	var total := text.length()
	while index < total:
		var code := text.unicode_at(index)
		if code == HASH:
			index = _skip_line(text, index)
			continue
		if code == QUOTE_DOUBLE or code == QUOTE_SINGLE:
			var literal := _read_string_literal(text, index, code)
			extracted += literal["text"]
			index = literal["end"]
			continue
		index += 1
	return extracted


## 从字符串起始引号读到收尾引号，返回 {text: 内容, end: 下个扫描位置}。
func _read_string_literal(text: String, start: int, quote_code: int) -> Dictionary:
	var total := text.length()
	var triple := (
		start + 2 < total
		and text.unicode_at(start + 1) == quote_code
		and text.unicode_at(start + 2) == quote_code
	)
	var index := start + (3 if triple else 1)
	var content := ""
	while index < total:
		var code := text.unicode_at(index)
		if code == BACKSLASH:
			if index + 1 >= total:
				index += 1
				break
			var escaped := text.unicode_at(index + 1)
			if escaped == 0x75 and _is_hex_at(text, index + 2, 4):
				content += String.chr(text.substr(index + 2, 4).hex_to_int())
				index += 6
			elif escaped == 0x55 and _is_hex_at(text, index + 2, 6):
				content += String.chr(text.substr(index + 2, 6).hex_to_int())
				index += 8
			else:
				content += String.chr(escaped)
				index += 2
			continue
		if code == quote_code:
			if triple:
				if (
					index + 2 < total
					and text.unicode_at(index + 1) == quote_code
					and text.unicode_at(index + 2) == quote_code
				):
					index += 3
					break
			else:
				index += 1
				break
		content += String.chr(code)
		index += 1
	return {"text": content, "end": index}


## `.tscn` / `.tres` / `.json` 直接取文本中的非 ASCII 字符：
## 去掉 UTF-8 BOM，并跳过 `.tscn` / `.tres` 顶部的 `;` 注释行。
func _plain_text_content(text: String, extension: String) -> String:
	var normalized := text
	if normalized.begins_with(BOM):
		normalized = normalized.substr(1)
	if extension != "tscn" and extension != "tres":
		return normalized
	var kept := PackedStringArray()
	for line in normalized.split("\n"):
		if not line.strip_edges(true, false).begins_with(";"):
			kept.append(line)
	return "\n".join(kept)


func _skip_line(text: String, start: int) -> int:
	var index := start
	while index < text.length() and text.unicode_at(index) != NEWLINE:
		index += 1
	return index


func _is_hex_at(text: String, start: int, count: int) -> bool:
	if start + count > text.length():
		return false
	for offset in count:
		var code := text.unicode_at(start + offset)
		var is_digit := code >= 0x30 and code <= 0x39
		var is_upper := code >= 0x41 and code <= 0x46
		var is_lower := code >= 0x61 and code <= 0x66
		if not (is_digit or is_upper or is_lower):
			return false
	return true
