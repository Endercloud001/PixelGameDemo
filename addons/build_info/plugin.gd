@tool
extends EditorPlugin


class BuildInfoExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "PixelGameDemoBuildInfo"

	func _export_begin(features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
		var build_info := OS.get_environment("PIXEL_GAME_BUILD_INFO")
		if (features.has("windows") or features.has("android")) and not build_info.is_empty():
			add_file("res://BUILD_INFO.txt", build_info.to_utf8_buffer(), false)


var _build_info_export: BuildInfoExport


func _enter_tree() -> void:
	_build_info_export = BuildInfoExport.new()
	add_export_plugin(_build_info_export)


func _exit_tree() -> void:
	remove_export_plugin(_build_info_export)
