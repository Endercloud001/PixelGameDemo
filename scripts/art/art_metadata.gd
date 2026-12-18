class_name ArtMetadata
extends RefCounted

## 分表使用项目相对路径，EnemyProfile 使用 res:// 加同一相对路径。
const EXCLUDED := ["addons", "tests", "reports", "docs", "android", "build"]
const PLAYER_ACTIONS := ["idle", "run", "stop", "attack", "jump", "land", "hurt", "knockback"]


static func runtime_path(value: Variant, extension: String) -> bool:
	if not value is String or value.get_extension() != extension or ":" in value or "\\" in value:
		return false
	var parts: PackedStringArray = value.split("/")
	if parts[0].to_lower() in EXCLUDED or "catgirl_anchor_96" in value.to_lower():
		return false
	var parent := "res://"
	for part: String in parts:
		if part.is_empty() or part.begins_with("."):
			return false
		parent = parent.path_join(part)
		if FileAccess.file_exists(parent.path_join(".gdignore")):
			return false
	return ResourceLoader.exists(parent) if extension == "png" else FileAccess.file_exists(parent)


static func offline_anchor_path(value: Variant) -> bool:
	if not value is String or value.get_extension().to_lower() != "png" or ":" in value or "\\" in value:
		return false
	var parts: PackedStringArray = value.split("/")
	if parts.size() < 4 or parts[0] != "docs" or parts[1] != "images" or parts[2] != "anchors":
		return false
	for part: String in parts:
		if part.is_empty() or part.begins_with("."):
			return false
	return true


static func find_duplicate_json_key(raw: String) -> Dictionary:
	var text := raw.substr(1) if not raw.is_empty() and raw.unicode_at(0) == 0xFEFF else raw
	var frames: Array = []
	var i := 0
	var n := text.length()
	while i < n:
		var ch := text[i]
		if ch == " " or ch == "\t" or ch == "\n" or ch == "\r":
			i += 1
			continue
		if ch == "{":
			frames.append({"obj": true, "keys": {}, "state": 0})
			i += 1
		elif ch == "}":
			if frames.is_empty() or not frames.back().obj:
				return {"duplicate": false, "key": ""}
			frames.pop_back()
			if not frames.is_empty() and frames.back().obj and frames.back().state == 2:
				frames.back().state = 3
			i += 1
		elif ch == "[":
			frames.append({"obj": false})
			i += 1
		elif ch == "]":
			if frames.is_empty() or frames.back().obj:
				return {"duplicate": false, "key": ""}
			frames.pop_back()
			if not frames.is_empty() and frames.back().obj and frames.back().state == 2:
				frames.back().state = 3
			i += 1
		elif ch == ":":
			if not frames.is_empty() and frames.back().obj and frames.back().state == 1:
				frames.back().state = 2
			i += 1
		elif ch == ",":
			if not frames.is_empty() and frames.back().obj and frames.back().state == 3:
				frames.back().state = 0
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
				return {"duplicate": false, "key": ""}
			var token := text.substr(start, i - start + 1)
			i += 1
			if not frames.is_empty() and frames.back().obj:
				var top: Dictionary = frames.back()
				if top.state == 0:
					var key_val: Variant = token.substr(1, token.length() - 2) if not has_escape else JSON.parse_string(token)
					if not key_val is String:
						return {"duplicate": false, "key": ""}
					var key: String = key_val
					if top.keys.has(key):
						return {"duplicate": true, "key": key}
					top.keys[key] = true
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
	return {"duplicate": false, "key": ""}


static func parse_json_strict(raw: String) -> Dictionary:
	var dup := find_duplicate_json_key(raw)
	if dup.duplicate:
		var key_label := '""' if str(dup.key).is_empty() else str(dup.key)
		return {"ok": false, "data": {}, "error": "重复键 %s" % key_label}
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return {"ok": false, "data": {}, "error": "JSON 必须为对象"}
	return {"ok": true, "data": parsed, "error": ""}


static func read_strict(path: Variant) -> Dictionary:
	if not runtime_path(path, "json"):
		return {"ok": false, "data": {}, "error": "缺失或非规范 JSON 路径"}
	return parse_json_strict(FileAccess.get_file_as_string("res://" + path))


static func read(path: Variant) -> Dictionary:
	var result := read_strict(path)
	return result.data if result.ok else {}


static func _numbers(values: Variant, count: int) -> bool:
	if not values is Array or values.size() != count:
		return false
	for value: Variant in values:
		if not (value is int or value is float) or not is_finite(value) or value != int(value):
			return false
	return true


static func _rect(rect: Variant) -> bool:
	return _numbers(rect, 4) and rect[2] > 0 and rect[3] > 0


static func _inside(rect: Variant, size: Array) -> bool:
	return _rect(rect) and rect[0] >= 0 and rect[1] >= 0 and rect[0] + rect[2] <= size[0] and rect[1] + rect[3] <= size[1]


static func validate_rig(meta: Dictionary) -> String:
	if not runtime_path(meta.get("atlas_path"), "png"):
		return "atlas_path"
	if not _numbers(meta.get("atlas_size"), 2):
		return "atlas_size"
	var parts: Variant = meta.get("parts")
	var poses: Variant = meta.get("poses")
	if not parts is Dictionary or parts.is_empty():
		return "parts"
	for name: String in parts:
		if not _inside(parts[name], meta.atlas_size):
			return "parts." + name
	if not poses is Dictionary or not poses.has("idle"):
		return "poses.idle"
	for name: String in poses:
		if not poses[name] is Array or poses[name].is_empty():
			return "poses." + name
		for item: Variant in poses[name]:
			if not item is Dictionary or not parts.has(item.get("part")) or not _numbers(item.get("offset"), 2):
				return "poses.%s.part / offset" % name
	var boxes: Variant = meta.get("hitboxes")
	if not boxes is Dictionary or not boxes.has_all(["contact_box", "attack_claw_box"]):
		return "hitboxes"
	var hurt := false
	for name: String in boxes:
		if not _rect(boxes[name]):
			return "hitboxes." + name
		hurt = hurt or name.begins_with("hurtbox")
	return "" if hurt else "hitboxes.hurtbox"


static func validate_sprite(meta: Dictionary, player := false) -> String:
	if not meta.get("body_sheet") is Dictionary or not runtime_path(meta.body_sheet.get("path"), "png"):
		return "body_sheet.path"
	if not _numbers(meta.get("cell_size"), 2) or not _numbers(meta.get("pivot_in_cell"), 2):
		return "cell_size / pivot_in_cell"
	var grid := [meta.body_sheet.get("columns"), meta.body_sheet.get("rows")]
	if not _numbers(grid, 2) or grid.min() <= 0 or meta.cell_size.min() <= 0:
		return "body_sheet.columns / rows / cell_size"
	var size := [grid[0] * meta.cell_size[0], grid[1] * meta.cell_size[1]]
	if not meta.get("frames") is Array or meta.frames.is_empty():
		return "frames"
	var frames := {}
	for frame: Variant in meta.frames:
		if not frame is Dictionary or not _numbers([frame.get("index")], 1) or not _inside(frame.get("rect"), size):
			return "frames.index / rect"
		if frame.index < 0 or frames.has(int(frame.index)):
			return "frames.index"
		frames[int(frame.index)] = true
	if not meta.get("actions") is Dictionary or not meta.actions.has_all(PLAYER_ACTIONS if player else ["idle"]):
		return "actions"
	for name: String in meta.actions:
		var action: Variant = meta.actions[name]
		if not action is Dictionary or not action.get("loop") is bool or not action.get("cues") is Array or action.cues.is_empty():
			return "actions.%s.cues" % name
		for cue: Variant in action.cues:
			if not _numbers(cue, 2) or not frames.has(int(cue[0])) or cue[1] <= 0:
				return "actions.%s.cues" % name
	if player:
		var weapon: Variant = meta.get("weapon_sheet")
		if not weapon is Dictionary or not runtime_path(weapon.get("path"), "png"):
			return "weapon_sheet.path"
		if not _numbers([weapon.get("columns"), weapon.get("rows")], 2) or weapon.rows != 4 or weapon.columns <= frames.keys().max():
			return "weapon_sheet.columns / rows"
		var rows: Variant = weapon.get("weapon_rows")
		if not rows is Dictionary or not rows.has_all(["longsword", "dual_blades", "bow", "staff"]):
			return "weapon_sheet.weapon_rows"
		var indices: Array = rows.values()
		if not _numbers(indices, 4):
			return "weapon_sheet.weapon_rows"
		indices.sort()
		for i in 4:
			if indices[i] != i:
				return "weapon_sheet.weapon_rows"
	return ""
