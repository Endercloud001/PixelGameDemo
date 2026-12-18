class_name StrictJson
extends RefCounted

## 通用严格 JSON 解析器（ADR-0003）。
##
## 扫描原文拒绝任意层级的对象重复键（含空键 `""`），兼容根对象与根数组，
## 并在失败时定位重复键路径或解析失败信息，供美术目录与图鉴目录复用。


static func _strip_bom(raw: String) -> String:
	return raw.substr(1) if not raw.is_empty() and raw.unicode_at(0) == 0xFEFF else raw


static func _ancestor_path(frames: Array) -> String:
	var path := ""
	for idx in frames.size() - 1:
		var frame: Dictionary = frames[idx]
		var segment := ""
		if frame.obj:
			if not frame.get("has_key", false):
				continue
			var key_text: String = frame.current_key
			segment = '""' if key_text.is_empty() else key_text
		else:
			segment = "[%d]" % int(frame.index)
		if path.is_empty() or segment.begins_with("["):
			path += segment
		else:
			path += "/" + segment
	return path


static func find_duplicate_json_key(raw: String) -> Dictionary:
	var text := _strip_bom(raw)
	var frames: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			i += 1
			continue
		if ch == "{":
			frames.append({"obj": true, "keys": {}, "state": 0, "has_key": false, "current_key": ""})
			i += 1
		elif ch == "}":
			if frames.is_empty() or not frames.back().obj:
				return {"duplicate": false, "key": "", "path": ""}
			frames.pop_back()
			if not frames.is_empty() and frames.back().obj and frames.back().state == 2:
				frames.back().state = 3
			i += 1
		elif ch == "[":
			frames.append({"obj": false, "index": 0})
			i += 1
		elif ch == "]":
			if frames.is_empty() or frames.back().obj:
				return {"duplicate": false, "key": "", "path": ""}
			frames.pop_back()
			if not frames.is_empty() and frames.back().obj and frames.back().state == 2:
				frames.back().state = 3
			i += 1
		elif ch == ":":
			if not frames.is_empty() and frames.back().obj and frames.back().state == 1:
				frames.back().state = 2
			i += 1
		elif ch == ",":
			if not frames.is_empty():
				if frames.back().obj and frames.back().state == 3:
					frames.back().state = 0
					frames.back().has_key = false
					frames.back().current_key = ""
				elif not frames.back().obj:
					frames.back().index += 1
			i += 1
		elif ch == "\"":
			var start := i
			i += 1
			var has_escape := false
			while i < n:
				var c := text[i]
				if c == "\\":
					has_escape = true
					i += 2
					continue
				if c == "\"":
					break
				i += 1
			if i >= n:
				return {"duplicate": false, "key": "", "path": ""}
			var token := text.substr(start, i - start + 1)
			i += 1
			if not frames.is_empty() and frames.back().obj:
				var top: Dictionary = frames.back()
				if top.state == 0:
					var key_val: Variant = token.substr(1, token.length() - 2) if not has_escape else JSON.parse_string(token)
					if not key_val is String:
						return {"duplicate": false, "key": "", "path": ""}
					var key: String = key_val
					if top.keys.has(key):
						return {"duplicate": true, "key": key, "path": _ancestor_path(frames)}
					top.keys[key] = true
					top.has_key = true
					top.current_key = key
					top.state = 1
				elif top.state == 2:
					top.state = 3
		else:
			while i < n:
				var c := text[i]
				if c == " " or c == "\t" or c == "\n" or c == "\r" or c == "," or c == "}" or c == "]" or c == ":":
					break
				i += 1
			if not frames.is_empty() and frames.back().obj and frames.back().state == 2:
				frames.back().state = 3
	return {"duplicate": false, "key": "", "path": ""}


static func parse_strict(raw: String) -> Dictionary:
	var text := _strip_bom(raw)
	var dup := find_duplicate_json_key(text)
	if dup.duplicate:
		var key_label := '""' if str(dup.key).is_empty() else str(dup.key)
		var path_text := str(dup.get("path", ""))
		var location := key_label if path_text.is_empty() else "%s/%s" % [path_text, key_label]
		return {"ok": false, "data": null, "error": "重复键 %s" % location}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "data": null, "error": "JSON 格式无效"}
	return {"ok": true, "data": json.data, "error": ""}
