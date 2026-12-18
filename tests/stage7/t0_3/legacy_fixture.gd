extends GdUnitTestSuite

const Fixture = preload("res://tests/support/run_scene_fixture.gd")
const DIR := "res://tests/stage7/t0_3/fixtures/"
const MAIN := "meta_save.json"
var _root: String


func before_test() -> void:
	_root = Fixture.scratch_root()
	assert_int(DirAccess.make_dir_recursive_absolute(_root)).is_equal(OK)


func after_test() -> void:
	for file in DirAccess.get_files_at(_root):
		DirAccess.remove_absolute(_root.path_join(file))
	DirAccess.remove_absolute(_root)


func _install(name: String, target: String = MAIN) -> Dictionary:
	var source := ProjectSettings.globalize_path(DIR + name + ".json")
	assert_int(DirAccess.copy_absolute(source, _root.path_join(target))).is_equal(OK)
	return JSON.parse_string(FileAccess.get_file_as_string(source))
