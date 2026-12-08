extends RefCounted

const RUN_SCENE := preload("res://scenes/run/run.tscn")


static func scratch_root() -> String:
	var base := OS.get_environment("TEMP") if OS.get_name() == "Windows" else OS.get_environment("TMPDIR")
	if base.is_empty():
		base = ProjectSettings.globalize_path("res://reports")
	return base.replace("\\", "/").path_join("pixel-run-test-" + Crypto.new().generate_random_bytes(12).hex_encode())


static func instantiate(save_root: String = "") -> RunController:
	var run := RUN_SCENE.instantiate() as RunController
	run.set_save_root(scratch_root() if save_root.is_empty() else save_root)
	return run
