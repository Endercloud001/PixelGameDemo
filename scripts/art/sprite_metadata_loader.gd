class_name SpriteMetadataLoader
extends RefCounted
## 资产无关的离线烘焙图集加载器：
## 根据 `*_meta.json` 自动构建 Godot `SpriteFrames`（供主体与武器层 `AnimatedSprite2D` 使用），
## 并返回脚底锚点偏移与元数据。未来替换正式美术图集时无需改动玩法代码。


## 从元数据 JSON 路径加载无武器主体精灵帧与配置。
## 返回字典：{"sprite_frames": SpriteFrames, "pivot_offset": Vector2, "meta": Dictionary, "error": String}
static func load_character_sheet(meta_path: String) -> Dictionary:
	var result := {
		"sprite_frames": null,
		"pivot_offset": Vector2.ZERO,
		"meta": {},
		"error": "",
	}
	var file := FileAccess.open(meta_path, FileAccess.READ)
	if file == null:
		result["error"] = "无法打开元数据文件: %s" % meta_path
		return result

	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary):
		result["error"] = "元数据 JSON 格式无效: %s" % meta_path
		return result

	var meta: Dictionary = parsed
	var body_info: Dictionary = meta.get("body_sheet", {})
	var sheet_rel: String = body_info.get("path", "")
	if sheet_rel.is_empty():
		result["error"] = "元数据缺少 body_sheet.path"
		return result

	var tex_path := sheet_rel if sheet_rel.begins_with("res://") else "res://" + sheet_rel
	var sheet_tex := load(tex_path) as Texture2D
	if sheet_tex == null:
		result["error"] = "无法加载图集纹理: %s" % tex_path
		return result

	var atlas_cache: Dictionary = {}
	for f_item: Variant in meta.get("frames", []):
		if not (f_item is Dictionary):
			continue
		var idx := int(f_item.get("index", -1))
		var r: Array = f_item.get("rect", [])
		if idx < 0 or r.size() != 4:
			continue
		var atlas := AtlasTexture.new()
		atlas.atlas = sheet_tex
		atlas.region = Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		atlas_cache[idx] = atlas

	var pivot_arr: Array = meta.get("pivot_in_cell", [48, 86])
	var pivot_offset := Vector2(-float(pivot_arr[0]), -float(pivot_arr[1])) if pivot_arr.size() == 2 else Vector2(-48.0, -86.0)

	result["sprite_frames"] = _build_sprite_frames(meta, atlas_cache)
	result["pivot_offset"] = pivot_offset
	result["meta"] = meta
	return result


## 为指定武器 ID（longsword / dual_blades / bow / staff）构建与主体动作完全同步的 SpriteFrames。
static func load_weapon_sprite_frames(meta: Dictionary, weapon_id: String) -> SpriteFrames:
	var w_info: Dictionary = meta.get("weapon_sheet", {})
	var sheet_rel: String = w_info.get("path", "")
	if sheet_rel.is_empty():
		return null
	var tex_path := sheet_rel if sheet_rel.begins_with("res://") else "res://" + sheet_rel
	var tex := load(tex_path) as Texture2D
	if tex == null:
		return null
	var rows: Dictionary = w_info.get("weapon_rows", {})
	if not rows.has(weapon_id):
		return null
	var row_idx := int(rows[weapon_id])
	var cell: Array = meta.get("cell_size", [96, 96])
	var cw := float(cell[0])
	var ch := float(cell[1])
	var cols := int(w_info.get("columns", 27))
	var atlas_cache: Dictionary = {}
	for fidx in range(cols):
		var at := AtlasTexture.new()
		at.atlas = tex
		at.region = Rect2(fidx * cw, row_idx * ch, cw, ch)
		atlas_cache[fidx] = at
	return _build_sprite_frames(meta, atlas_cache)


static func _build_sprite_frames(meta: Dictionary, atlas_cache: Dictionary) -> SpriteFrames:
	var sf := SpriteFrames.new()
	if sf.has_animation("default"):
		sf.remove_animation("default")
	var actions: Dictionary = meta.get("actions", {})
	for anim_name: String in actions:
		var action_cfg: Dictionary = actions[anim_name]
		sf.add_animation(anim_name)
		sf.set_animation_loop(anim_name, bool(action_cfg.get("loop", false)))
		sf.set_animation_speed(anim_name, 60.0)
		for cue: Variant in action_cfg.get("cues", []):
			if not (cue is Array) or cue.size() < 2:
				continue
			var frame_idx := int(cue[0])
			var ticks := maxf(1.0, float(cue[1]))
			if atlas_cache.has(frame_idx):
				sf.add_frame(anim_name, atlas_cache[frame_idx], ticks)
	return sf
