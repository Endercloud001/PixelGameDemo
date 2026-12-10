extends GdUnitTestSuite

## 平衡筛查工具回归（阶段 4 T6 拆分交付）。
##
## 覆盖：固定队列与分母、诊断状态（参考带内/越界/证据错误）、
## 分目标与前置缓冲、Boss 仅诊断、套利条件比值/分母/四分支终点、
## 生产依赖与证据绑定。工具不提供正式验收 PASS。

const BalanceRunner := preload("res://tests/balance_runner.gd")
const SMALL_QUEUE := 2
const QUEUE := 500
const EXPECTED_CELLS := 48
const EXPECTED_ARBITRAGE_PAIRS := 36


class FailingAdvanceState extends RefCounted:
	var route: Array[Dictionary] = []

	func _init(seed_value: int) -> void:
		route = RouteGenerator.generate(seed_value)

	func get_route() -> Array:
		return route

	func advance_to(_next_floor: int, _next_node: int, _node_type: String = "") -> bool:
		return false

	func is_run_defeated() -> bool:
		return false


func after_test() -> void:
	RunState._carryover = null


func _direction(ratio: float, samples: int = 150) -> Dictionary:
	return {
		"computed": true, "reason": "", "mean_ratio": ratio, "samples": samples,
		"p10": ratio, "p50": ratio, "p90": ratio,
	}


func _cell(decision: String, ratio: float, queue: int = QUEUE) -> Dictionary:
	var valid := 450
	var pre_boss := queue - valid
	return {
		"weapon": "longsword", "strategy": "greedy", "fork_floor": 0,
		"decision": decision, "queue_size": queue, "attempts": queue,
		"valid_pairs": valid, "samples": valid, "pre_boss_deaths": pre_boss,
		"prefix_deaths": pre_boss, "transaction_errors": 0,
		"keep_executed": valid, "keep_not_executed": pre_boss, "keep_only": 0,
		"paired_valid": valid, "prefix_transaction_errors": 0, "keep_commit_errors": 0,
		"keep_post_transaction_errors": 0, "swap_post_transaction_errors": 0,
		"swap_failures": 0, "comparison_failed": 0,
		"invalid_pairs": 0, "shortfall": queue - valid,
		"ratio_vs_no_swap": ratio, "ratio_computed": true, "ratio_reason": "",
		"directions": {} if decision == "no_swap" else {
			"dual_blades": _direction(0.98),
			"bow": _direction(1.01),
			"staff": _direction(0.97),
		},
		"mean_effective_dps": 10.0, "median_kill_seconds": 1.0,
	}


func _floor_metrics() -> Dictionary:
	var metrics := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		metrics[floor_idx] = {}
		for weapon: String in BalanceRunner.WEAPONS:
			metrics[floor_idx][weapon] = {
				"samples": 450, "killed": 400, "non_kill_count": 50,
				"non_kill_rate": 50.0 / 450.0, "mean_seconds": 10.0,
				"median_seconds": 9.0, "p90_seconds": 120.0,
			}
	return metrics


func _boss_comparison() -> Dictionary:
	var comparison := {}
	for strategy: String in BalanceRunner.STRATEGIES:
		comparison[strategy] = {}
		for fork_floor: int in BalanceRunner.FORK_FLOORS:
			var per_weapon := {}
			var medians := {}
			for weapon: String in BalanceRunner.WEAPONS:
				per_weapon[weapon] = {
					"seeds": QUEUE, "pre_boss_death": 50, "boss_not_killed": 20,
					"killed": 430, "interrupted": 0,
				}
				medians[weapon] = 9.0
			comparison[strategy][fork_floor] = {
				"queue_size": QUEUE, "seeds": QUEUE, "common_killed_seeds": 380,
				"condition": "test", "per_weapon": per_weapon,
				"killed_medians": medians, "killed_samples": {
					"longsword": 380, "dual_blades": 380, "bow": 380, "staff": 380,
				},
				"own_killed_medians": medians, "own_killed_samples": {
					"longsword": 430, "dual_blades": 430, "bow": 430, "staff": 430,
				},
				"own_all_medians": medians, "proxy": fork_floor in BalanceRunner.BOSS_PROXY_FLOORS,
				"reference_interval": BalanceRunner.BOSS_REFERENCE_INTERVALS[fork_floor],
			}
	return comparison


func _valid_paired(queue: int = QUEUE) -> Dictionary:
	return {
		"cells": [_cell("no_swap", 1.0, queue), _cell("swap", 0.98, queue)],
		"floor_boss_metrics": _floor_metrics(),
		"floor_denominators": {
			2: {
				"queue_attempts": 6000, "reached_floor": 5400, "prefix_deaths": 600,
				"prefix_transaction_errors": 0, "keep_commit_errors": 0,
				"keep_post_transaction_errors": 0, "transaction_errors": 0,
				"keep_only": 0, "comparison_failed": 0, "invalid_pairs": 0,
				"denominator_consistent": true, "boss_reached": 5400,
				"boss_not_killed": 600, "completed": 4800, "died_before_boss": 0,
				"interrupted": 0, "note": "test",
			},
		},
		"boss_comparison": _boss_comparison(),
	}


func _valid_arbitrage(queue: int = QUEUE) -> Dictionary:
	return {
		"pairs": [{
			"pair": "longsword->bow->longsword", "strategy": "greedy",
			"weapon_a": "longsword", "weapon_b": "bow",
			"queue_size": queue, "attempts": queue, "valid_sets": 300, "samples": 300,
			"denominators": {
				"not_reached_first_reselect": 150, "prefix_transaction_errors": 0,
				"preview_invalid": 0, "commit_invalid": 0, "transaction_errors": 0,
				"not_reached_second_reselect_aa": 25,
				"not_reached_second_reselect_ab": 25,
				"not_reached_second_reselect_both": 0,
				"valid_sets": 300,
				"sum": queue, "sum_matches_attempts": true,
			},
			"deaths": 200, "transaction_errors": 0, "evidence_error": false,
			"condition": "test",
			"conditional": {
				"computed": true, "mean_dps_aaa": 10.0, "mean_dps_abb": 10.0,
				"mean_dps_aab": 10.0, "mean_dps_aba": 9.5, "upper_bound": 10.0,
				"ratio_vs_upper": 0.95, "ratio_vs_keep": 0.95,
			},
			"endpoints": {
				"aaa": {"reached_reselect": 0, "died": 20, "boss_killed": 280, "completed": 280, "not_executed": 0},
				"abb": {"reached_reselect": 0, "died": 25, "boss_killed": 275, "completed": 275, "not_executed": 0},
				"aab": {"reached_reselect": 0, "died": 22, "boss_killed": 278, "completed": 278, "not_executed": 0},
				"aba": {"reached_reselect": 0, "died": 24, "boss_killed": 276, "completed": 276, "not_executed": 0},
			},
			"invariant_failures": 0, "finding": false,
		}],
		"summary": {
			"pair_count": 1, "strategy_count": 3, "queue_size": queue,
			"findings": 0, "pairs_without_valid_sets": 0, "denominator_mismatch": 0,
		},
	}


func _evaluate(paired: Dictionary, arbitrage: Dictionary, queue: int = QUEUE) -> Dictionary:
	return BalanceRunner._evaluate_diagnostics(paired, arbitrage, queue)


func test_small_run_is_diagnostic_and_keeps_denominators() -> void:
	var report := BalanceRunner.run_simulation(SMALL_QUEUE, "", false, true)
	assert_str(str(report["meta"]["tier"])).is_equal("quick")
	assert_bool(bool(report["meta"]["no_formal_acceptance"])).is_true()
	assert_bool(str(report["status"]) in [
		"DIAGNOSTIC_IN_BAND", "DIAGNOSTIC_OUT_OF_BAND", "EVIDENCE_ERROR",
	]).is_true()
	assert_dict(report).contains_keys([
		"meta", "status", "evidence", "diagnostics", "cells", "arbitrage_pairs",
		"boss_comparison", "production_regressions", "seed_plan", "model_limitations",
	])
	assert_array(report["cells"]).has_size(EXPECTED_CELLS)
	assert_array(report["arbitrage_pairs"]).has_size(EXPECTED_ARBITRAGE_PAIRS)
	assert_array(report["production_regressions"]).has_size(5)
	assert_array(report["model_limitations"]).is_not_empty()
	assert_int(int(report["seed_plan"]["paired"].size())).is_equal(6)
	assert_int(int(report["seed_plan"]["arbitrage"].size())).is_equal(36)
	assert_int(str(report["meta"]["model_fingerprint"]).length()).is_equal(64)
	assert_int(str(report["meta"]["data_hash"]).length()).is_equal(64)
	assert_int(str(report["meta"]["candidate_sha"]).length()).is_equal(40)
	assert_bool(str(report["meta"]["baseline_source"]).is_empty()).is_false()
	for cell: Dictionary in report["cells"]:
		assert_int(int(cell["queue_size"])).is_equal(SMALL_QUEUE)
		assert_int(int(cell["attempts"])).is_equal(SMALL_QUEUE)
		assert_int(int(cell["samples"])).is_equal(int(cell["valid_pairs"]))
		if cell["decision"] == "no_swap":
			assert_int(int(cell["keep_executed"]) + int(cell["keep_not_executed"])).is_equal(
				SMALL_QUEUE
			)
			assert_int(int(cell["keep_only"])).is_equal(
				int(cell["keep_executed"]) - int(cell["paired_valid"])
			)
		else:
			assert_int(int(cell["valid_pairs"]) + int(cell["invalid_pairs"]) \
				+ int(cell["transaction_errors"]) + int(cell["prefix_deaths"])).is_equal(SMALL_QUEUE)
	for pair: Dictionary in report["arbitrage_pairs"]:
		assert_int(int(pair["attempts"])).is_equal(SMALL_QUEUE)
		assert_bool(bool(pair["denominators"]["sum_matches_attempts"])).is_true()
		assert_int(int(pair["denominators"]["sum"])).is_equal(SMALL_QUEUE)
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		assert_bool(report["diagnostics"]["boss"].has(floor_idx)).is_true()
		assert_bool(report["diagnostics"]["boss"][floor_idx].has("proxy")).is_true()
	# 第 3 层固定队列分母可追溯。
	assert_bool(report["diagnostics"]["boss"][2]["fixed_queue"].is_empty()).is_false()
	assert_bool(bool(
		report["diagnostics"]["boss"][2]["fixed_queue"]["denominator_consistent"]
	)).is_true()
	# 工具不输出正式 PASS/FAIL 标签。
	assert_bool(str(report["status"]).contains("PASS")).is_false()


func test_rerun_is_deterministic() -> void:
	var first := BalanceRunner.run_simulation(SMALL_QUEUE, "", false, true)
	var second := BalanceRunner.run_simulation(SMALL_QUEUE, "", false, true)
	assert_str(str(first["meta"]["data_hash"])).is_equal(str(second["meta"]["data_hash"]))
	assert_str(str(first["meta"]["model_fingerprint"])).is_equal(
		str(second["meta"]["model_fingerprint"])
	)
	var first_cells: Array = first["cells"]
	var second_cells: Array = second["cells"]
	for i in first_cells.size():
		assert_bool(bool(first_cells[i]["ratio_computed"])).is_equal(
			bool(second_cells[i]["ratio_computed"])
		)
		if bool(first_cells[i]["ratio_computed"]):
			assert_float(float(first_cells[i]["ratio_vs_no_swap"])).is_equal(
				float(second_cells[i]["ratio_vs_no_swap"])
			)


func test_reference_in_band_is_diagnostic_in_band() -> void:
	var result := _evaluate(_valid_paired(), _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("DIAGNOSTIC_IN_BAND")
	assert_bool(bool(result["evidence"]["complete"])).is_true()
	assert_int(int(result["reference"]["counts"]["mixed_failures"])).is_zero()
	assert_int(int(result["reference"]["counts"]["direction_failures"])).is_zero()
	assert_int(int(result["prebuffer"]["counts"]["mixed_failures"])).is_zero()
	assert_int(int(result["boss"][2]["per_weapon"].size())).is_equal(4)


func test_reference_out_of_band_is_diagnostic_not_evidence_error() -> void:
	var paired := _valid_paired()
	paired["cells"][1]["ratio_vs_no_swap"] = 0.85
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("DIAGNOSTIC_OUT_OF_BAND")
	assert_bool(bool(result["evidence"]["complete"])).is_true()
	assert_int(int(result["reference"]["counts"]["mixed_failures"])).is_equal(1)
	assert_float(float(result["reference"]["mixed_failures"][0]["ratio"])).is_equal_approx(
		0.85, 0.0001
	)


func test_direction_out_of_band_is_detected_even_when_mixed_in_band() -> void:
	var paired := _valid_paired()
	paired["cells"][1]["ratio_vs_no_swap"] = 0.98
	paired["cells"][1]["directions"]["bow"] = _direction(0.85)
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("DIAGNOSTIC_OUT_OF_BAND")
	assert_int(int(result["reference"]["counts"]["mixed_failures"])).is_zero()
	assert_int(int(result["reference"]["counts"]["direction_failures"])).is_equal(1)
	assert_float(float(result["reference"]["direction_failures"][0]["ratio"])).is_equal_approx(
		0.85, 0.0001
	)


func test_prebuffer_is_reported_but_does_not_change_status() -> void:
	var paired := _valid_paired()
	paired["cells"][1]["ratio_vs_no_swap"] = 0.92
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("DIAGNOSTIC_IN_BAND")
	assert_int(int(result["prebuffer"]["counts"]["mixed_failures"])).is_equal(1)
	assert_int(int(result["reference"]["counts"]["mixed_failures"])).is_zero()


func test_incomplete_queue_is_evidence_error() -> void:
	var paired := _valid_paired()
	paired["cells"][1]["attempts"] = QUEUE - 1
	paired["cells"][1]["pre_boss_deaths"] = QUEUE - 1 - 450
	paired["cells"][1]["prefix_deaths"] = QUEUE - 1 - 450
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("EVIDENCE_ERROR")
	assert_bool(bool(result["evidence"]["complete"])).is_false()
	var kinds: Array = result["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["queue_not_completed"])


func test_denominator_mismatch_is_evidence_error() -> void:
	var paired := _valid_paired()
	paired["cells"][1]["pre_boss_deaths"] = 0
	paired["cells"][1]["prefix_deaths"] = 0
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("EVIDENCE_ERROR")
	var kinds: Array = result["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["denominator_mismatch"])


func test_arbitrage_finding_and_denominator_mismatch() -> void:
	var arbitrage := _valid_arbitrage()
	arbitrage["pairs"][0]["finding"] = true
	var found := _evaluate(_valid_paired(), arbitrage)
	assert_str(str(found["status"])).is_equal("DIAGNOSTIC_OUT_OF_BAND")
	assert_int(int(found["counts"]["arbitrage_findings"])).is_equal(1)
	assert_dict(found["arbitrage"]["findings"][0]).contains_keys(
		["pair", "strategy", "ratio_vs_upper", "valid_sets", "denominators"]
	)
	arbitrage["pairs"][0]["conditional"]["computed"] = false
	arbitrage["pairs"][0]["conditional"]["ratio_vs_upper"] = null
	arbitrage["pairs"][0]["invariant_failures"] = 1
	var no_estimate := _evaluate(_valid_paired(), arbitrage)
	assert_int(no_estimate["arbitrage"]["no_estimate_pairs"]).is_equal(1)
	assert_int(no_estimate["currency_anomalies"]["arbitrage"]).is_equal(1)

	var mismatch := _valid_arbitrage()
	mismatch["pairs"][0]["denominators"]["sum"] = QUEUE - 1
	mismatch["pairs"][0]["denominators"]["sum_matches_attempts"] = false
	var bad := _evaluate(_valid_paired(), mismatch)
	assert_str(str(bad["status"])).is_equal("EVIDENCE_ERROR")
	var kinds: Array = bad["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["arbitrage_denominator_mismatch"])


func test_model_dependencies_include_production_inputs() -> void:
	var dependencies := BalanceRunner._model_dependencies()
	for path in [
		"res://scripts/actors/player.gd",
		"res://scripts/actors/enemy_profile.gd",
		"res://scripts/actors/enemy_wave_catalog.gd",
		"res://scripts/rooms/robot_boss_encounter.gd",
		"res://scripts/combat/hit_stop_table.gd",
		"res://scripts/run/shop_inventory.gd",
		"res://scripts/data/economy_rules.gd",
		"res://scripts/data/shop_rules.gd",
		"res://scripts/data/shop_items.gd",
		"res://scripts/data/event_catalog.gd",
		"res://scripts/build/run_build.gd",
		"res://scripts/run/route_generator.gd",
		"res://scripts/build/contract_draft.gd",
		"res://scripts/combat/weapon_actions.gd",
	]:
		assert_bool(dependencies.has(path)).is_true()
		assert_int(str(dependencies[path]).length()).is_equal(64)
	var fingerprint := BalanceRunner._fingerprint_from_dependencies(dependencies)
	assert_int(fingerprint.length()).is_equal(64)


func test_missing_evidence_is_detectable() -> void:
	var data := BalanceRunner.load_sim_data()
	assert_bool(data.valid).is_true()
	assert_array(data.missing_data).is_empty()
	assert_array(data.missing_dependencies).is_empty()
	assert_dict(data.dependencies).is_not_empty()


func test_queue_size_parser_rejects_invalid_and_out_of_bounds() -> void:
	var bad_text := BalanceRunner._parse_queue_size("abc")
	assert_bool(bool(bad_text["ok"])).is_false()
	assert_str(str(bad_text["error"])).is_equal("runs_per_cell_not_integer")
	var zero := BalanceRunner._parse_queue_size("0")
	assert_bool(bool(zero["ok"])).is_false()
	assert_str(str(zero["error"])).is_equal("runs_per_cell_below_one")
	var negative := BalanceRunner._parse_queue_size("-3")
	assert_bool(bool(negative["ok"])).is_false()
	assert_str(str(negative["error"])).is_equal("runs_per_cell_below_one")
	var huge := BalanceRunner._parse_queue_size(str(BalanceRunner.MAX_QUEUE_SIZE + 1))
	assert_bool(bool(huge["ok"])).is_false()
	assert_str(str(huge["error"])).is_equal("runs_per_cell_above_max")
	var good := BalanceRunner._parse_queue_size("5")
	assert_bool(bool(good["ok"])).is_true()
	assert_int(int(good["value"])).is_equal(5)


func test_zero_or_out_of_bounds_queue_is_evidence_error() -> void:
	for queue in [0, BalanceRunner.MAX_QUEUE_SIZE + 1]:
		var report := BalanceRunner.run_simulation(queue, "", false, true)
		assert_str(str(report["status"])).is_equal("EVIDENCE_ERROR")
		var kinds: Array = report["evidence"]["failures"].map(
			func(failure: Dictionary) -> String: return str(failure["kind"])
		)
		assert_array(kinds).contains(["queue_size_out_of_bounds"])


func test_no_estimate_is_explicit_not_zero_out_of_band() -> void:
	var paired := _valid_paired()
	var swap_cell: Dictionary = paired["cells"][1]
	swap_cell["ratio_computed"] = false
	swap_cell["ratio_vs_no_swap"] = null
	swap_cell["ratio_reason"] = "no_comparable_samples"
	for target in ["dual_blades", "bow", "staff"]:
		swap_cell["directions"][target] = {
			"computed": false, "reason": "zero_baseline", "mean_ratio": null, "samples": 150,
		}
	var result := _evaluate(paired, _valid_arbitrage())
	assert_str(str(result["status"])).is_equal("DIAGNOSTIC_NO_ESTIMATE")
	assert_bool(bool(result["evidence"]["complete"])).is_true()
	assert_int(int(result["counts"]["no_estimate_cells"])).is_equal(1)
	assert_int(int(result["counts"]["no_estimate_directions"])).is_equal(3)
	assert_int(int(result["reference"]["counts"]["mixed_failures"])).is_zero()
	assert_int(int(result["reference"]["counts"]["direction_failures"])).is_zero()
	assert_str(str(result["reference"]["no_estimate_cells"][0]["reason"])).is_equal(
		"no_comparable_samples"
	)


func test_paired_ratio_stats_marks_no_samples_and_zero_baseline() -> void:
	var empty := BalanceRunner._paired_ratio_stats([], [])
	assert_bool(bool(empty["computed"])).is_false()
	assert_str(str(empty["reason"])).is_equal("no_comparable_samples")
	assert_bool(empty["mean_ratio"] == null).is_true()
	var zero := BalanceRunner._paired_ratio_stats(
		[{"effective_dps": 5.0}], [{"effective_dps": 0.0}]
	)
	assert_bool(bool(zero["computed"])).is_false()
	assert_str(str(zero["reason"])).is_equal("zero_baseline")
	assert_bool(zero["mean_ratio"] == null).is_true()


func test_baseline_resolution_and_sha_validation() -> void:
	assert_bool(BalanceRunner._valid_sha("50c189eb4feae1b7e523b8e7a624652f6eb8a904")).is_true()
	assert_bool(BalanceRunner._valid_sha("0".repeat(40))).is_true()
	assert_bool(BalanceRunner._valid_sha("bad")).is_false()
	assert_bool(BalanceRunner._valid_sha("z".repeat(40))).is_false()
	var explicit := BalanceRunner._resolve_baseline("50c189eb4feae1b7e523b8e7a624652f6eb8a904")
	assert_bool(bool(explicit["valid"])).is_true()
	assert_str(str(explicit["source"])).is_equal("explicit")
	var missing := BalanceRunner._resolve_baseline("0".repeat(40))
	assert_bool(bool(missing["valid"])).is_false()
	assert_str(str(missing["source"])).is_equal("explicit")
	var fallback := BalanceRunner._resolve_baseline("")
	assert_bool(bool(fallback["valid"])).is_true()


func test_floor_three_denominator_mismatch_is_evidence_error() -> void:
	var inconsistent := _valid_paired()
	inconsistent["floor_denominators"][2]["denominator_consistent"] = false
	var first := _evaluate(inconsistent, _valid_arbitrage())
	assert_str(str(first["status"])).is_equal("EVIDENCE_ERROR")
	var first_kinds: Array = first["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(first_kinds).contains(["floor_denominator_mismatch"])
	var unaccounted := _valid_paired()
	unaccounted["floor_denominators"][2]["completed"] = 0
	var second := _evaluate(unaccounted, _valid_arbitrage())
	assert_str(str(second["status"])).is_equal("EVIDENCE_ERROR")
	var second_kinds: Array = second["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(second_kinds).contains(["floor_boss_denominator_mismatch"])


func test_report_write_failure_returns_evidence_error() -> void:
	var occupied := "user://balance_occupied_review"
	var file := FileAccess.open(occupied, FileAccess.WRITE)
	file.store_string("occupied")
	file.close()
	var report := BalanceRunner.run_simulation(1, occupied + "/", true, true)
	assert_str(str(report["status"])).is_equal("EVIDENCE_ERROR")
	var kinds: Array = report["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["report_write_failed"])
	assert_bool(FileAccess.file_exists(occupied)).is_true()
	assert_int(DirAccess.remove_absolute(ProjectSettings.globalize_path(occupied))).is_equal(OK)


func test_markdown_directory_blocks_publication_and_preserves_old_json() -> void:
	var root := "user://report_write_%s" % Crypto.new().generate_random_bytes(6).hex_encode()
	var abs_root := ProjectSettings.globalize_path(root)
	assert_int(DirAccess.make_dir_recursive_absolute(abs_root)).is_equal(OK)
	var md_dir := abs_root.path_join("balance_summary.md")
	assert_int(DirAccess.make_dir_recursive_absolute(md_dir)).is_equal(OK)
	var old_json := abs_root.path_join("balance_report.json")
	var old_file := FileAccess.open(old_json, FileAccess.WRITE)
	old_file.store_string('{"marker":"old"}')
	old_file.close()

	var failed := BalanceRunner.run_simulation(1, root + "/", true, true)
	assert_str(str(failed["status"])).is_equal("EVIDENCE_ERROR")
	var kinds: Array = failed["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["report_write_failed"])
	assert_str(FileAccess.get_file_as_string(old_json)).is_equal('{"marker":"old"}')
	assert_bool(DirAccess.dir_exists_absolute(md_dir)).is_true()
	for file_name in DirAccess.get_files_at(abs_root):
		assert_bool(file_name.contains(".tmp") or file_name.contains(".bak")).is_false()

	assert_int(DirAccess.remove_absolute(md_dir)).is_equal(OK)
	assert_int(DirAccess.remove_absolute(old_json)).is_equal(OK)
	var published := BalanceRunner.run_simulation(1, root + "/", true, true)
	assert_str(str(published["status"])).is_not_equal("EVIDENCE_ERROR")
	var md_path := abs_root.path_join("balance_summary.md")
	var json_path := abs_root.path_join("balance_report.json")
	assert_bool(FileAccess.file_exists(md_path)).is_true()
	assert_bool(FileAccess.file_exists(json_path)).is_true()
	var md_bytes := FileAccess.get_file_as_string(md_path)
	var json_bytes := FileAccess.get_file_as_string(json_path)
	var parsed: Variant = JSON.parse_string(json_bytes)
	assert_bool(parsed is Dictionary).is_true()
	assert_bool(bool(parsed["evidence"]["complete"])).is_true()

	var rerun := BalanceRunner.run_simulation(1, root + "/", true, true)
	assert_str(str(rerun["status"])).is_equal("EVIDENCE_ERROR")
	var rerun_kinds: Array = rerun["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(rerun_kinds).contains(["report_write_failed"])
	assert_str(FileAccess.get_file_as_string(md_path)).is_equal(md_bytes)
	assert_str(FileAccess.get_file_as_string(json_path)).is_equal(json_bytes)
	for file_name in DirAccess.get_files_at(abs_root):
		assert_bool(file_name.contains(".tmp") or file_name.contains(".bak")).is_false()

	for file_name in DirAccess.get_files_at(abs_root):
		assert_int(DirAccess.remove_absolute(abs_root.path_join(file_name))).is_equal(OK)
	assert_int(DirAccess.remove_absolute(abs_root)).is_equal(OK)


func test_sha_parser_ignores_git_warning_lines() -> void:
	var sha := "50c189eb4feae1b7e523b8e7a624652f6eb8a904"
	assert_str(BalanceRunner._sha_from_output(["warning: dubious ownership", sha])).is_equal(sha)
	assert_str(BalanceRunner._sha_from_output(["warning only"])).is_equal("unknown")
	assert_str(BalanceRunner._sha_from_output([sha.to_upper()])).is_equal(sha)


func test_advance_failure_is_transaction_not_death() -> void:
	var state := FailingAdvanceState.new(1)
	var result := BalanceRunner._simulate_single_floor(
		state, BalanceRunner.load_sim_data(), "greedy", 0
	)
	assert_bool(bool(result["transaction_error"])).is_true()
	assert_bool(bool(result["died"])).is_false()
	assert_bool(bool(result["reached_reselect"])).is_false()
	assert_str(BalanceRunner._advance_failure_classification(false)).is_equal("transaction")
	assert_str(BalanceRunner._advance_failure_classification(true)).is_equal("died")
	assert_str(BalanceRunner._report_failure_classification(false)).is_equal("transaction")
	assert_str(BalanceRunner._report_failure_classification(true)).is_equal("ok")


func test_keep_actual_is_counted_when_comparison_fails() -> void:
	var paired := _valid_paired()
	var keep_cell: Dictionary = paired["cells"][0]
	keep_cell["keep_executed"] = 10
	keep_cell["keep_not_executed"] = 490
	keep_cell["paired_valid"] = 8
	keep_cell["keep_only"] = 2
	keep_cell["comparison_failed"] = 2
	keep_cell["valid_pairs"] = 10
	keep_cell["samples"] = 10
	var result := _evaluate(paired, _valid_arbitrage())
	assert_bool(bool(result["evidence"]["complete"])).is_true()
	assert_str(str(result["status"])).is_not_equal("EVIDENCE_ERROR")

	var mismatch := _valid_paired()
	var bad_keep: Dictionary = mismatch["cells"][0]
	bad_keep["keep_executed"] = 10
	bad_keep["keep_not_executed"] = 490
	bad_keep["paired_valid"] = 8
	bad_keep["keep_only"] = 0
	bad_keep["valid_pairs"] = 10
	bad_keep["samples"] = 10
	var bad := _evaluate(mismatch, _valid_arbitrage())
	assert_str(str(bad["status"])).is_equal("EVIDENCE_ERROR")
	var bad_kinds: Array = bad["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(bad_kinds).contains(["keep_denominator_mismatch"])


func test_arbitrage_transaction_error_is_evidence_error_and_not_a_zero_dps_sample() -> void:
	var arbitrage := _valid_arbitrage()
	var pair: Dictionary = arbitrage["pairs"][0]
	pair["transaction_errors"] = 1
	pair["denominators"]["prefix_transaction_errors"] = 1
	pair["denominators"]["transaction_errors"] = 1
	pair["denominators"]["not_reached_first_reselect"] = 149
	pair["denominators"]["sum"] = QUEUE
	pair["endpoints"]["aaa"]["completed"] = 7
	pair["evidence_error"] = true
	var result := _evaluate(_valid_paired(), arbitrage)
	assert_str(str(result["status"])).is_equal("EVIDENCE_ERROR")
	var kinds: Array = result["evidence"]["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["arbitrage_transaction_error"])
	var matched: Array = result["evidence"]["failures"].filter(
		func(failure: Dictionary) -> bool: return str(failure["kind"]) == "arbitrage_transaction_error"
	)
	assert_array(matched).has_size(1)
	assert_int(int(matched[0]["endpoints"]["aaa"]["completed"])).is_equal(7)
	# 事务失败组不进有效组，不会被当成 0 DPS 的可比较样本。
	assert_int(int(pair["valid_sets"])).is_equal(300)
	assert_bool(bool(pair["conditional"]["computed"])).is_true()


func test_arbitrage_endpoint_rejects_transaction_error_without_losing_completed_branch() -> void:
	var endpoint := {
		"completed": 0, "died": 0, "boss_killed": 0, "reached_reselect": 0,
		"not_executed": 0, "transaction_errors": 0,
	}
	var endpoints := {
		"aaa": endpoint.duplicate(), "abb": endpoint.duplicate(),
		"aab": endpoint.duplicate(), "aba": endpoint.duplicate(),
	}
	assert_bool(BalanceRunner._record_arbitrage_endpoint(
		endpoints, "aaa", ["abb", "aab", "aba"], {"boss_killed": true}
	)).is_true()
	assert_bool(BalanceRunner._record_arbitrage_endpoint(
		endpoints, "abb", ["aab", "aba"],
		{"transaction_error": true, "died": false, "effective_dps": 0.0}
	)).is_false()
	assert_int(endpoints["aaa"]["completed"]).is_equal(1)
	assert_int(endpoints["abb"]["transaction_errors"]).is_equal(1)
	assert_int(endpoints["abb"]["completed"]).is_equal(0)
	assert_int(endpoints["abb"]["died"]).is_equal(0)
	assert_int(endpoints["aab"]["not_executed"]).is_equal(1)
	assert_int(endpoints["aba"]["not_executed"]).is_equal(1)


func test_time_distortion_uses_real_short_tap_proxy() -> void:
	assert_bool(BalanceRunner._staff_uses_tap(
		{"time_distortion": {"charge_ticks": 20}, "accelerando": {}}, 0
	)).is_true()
	assert_bool(BalanceRunner._staff_uses_tap({"accelerando": {}}, 0)).is_false()
	assert_bool(BalanceRunner._staff_uses_tap({"ice_lance": {}}, 0)).is_true()
	var notes: Array = BalanceRunner.MODEL_LIMITATIONS.filter(
		func(item: Dictionary) -> bool: return item["id"] == "time_distortion_short_tap_proxy"
	)
	assert_array(notes).has_size(1)
	assert_str(str(notes[0]["note"])).contains("短按")


func test_stage5_normal_and_elite_waves_keep_production_roles_and_profiles() -> void:
	for entry: Array in [[1, "fantasy_beast"], [1, "robot"], [2, ""]]:
		var floor_idx: int = entry[0]
		var variant: String = entry[1]
		for node_type: String in [RouteGenerator.TYPE_COMBAT, RouteGenerator.TYPE_ELITE]:
			var plan := EnemyWaveCatalog.wave_for(31, floor_idx, 2, node_type, variant)
			var waves := BalanceRunner._encounter_waves(31, floor_idx, 2, node_type, variant)
			assert_array(waves).has_size(1)
			assert_array(waves[0].kinds).is_equal(plan.kinds)
			assert_array(waves[0].profiles).is_equal(plan.profiles)


func test_stage5_boss_profiles_and_robot_batches() -> void:
	for entry: Array in [[1, "fantasy_beast"], [2, ""]]:
		var wave := BalanceRunner._encounter_waves(31, entry[0], 7, RouteGenerator.TYPE_BOSS, entry[1])
		var family := EnemyWaveCatalog.family_for(entry[0], entry[1])
		assert_array(wave[0].kinds).is_equal([Enemy.KIND_CHIMERA_BOSS])
		assert_dict(wave[0].profiles[0]).is_equal(EnemyWaveCatalog.profile(family, EnemyWaveCatalog.ROLE_BOSS))
	var robot_waves := BalanceRunner._encounter_waves(31, 1, 7, RouteGenerator.TYPE_BOSS, "robot")
	assert_array(robot_waves).has_size(3)
	var batch_hp := []
	for wave: Dictionary in robot_waves:
		var total := 0
		for profile: Dictionary in wave.profiles:
			total += int(profile.max_health)
		batch_hp.append(total)
	assert_array(batch_hp).is_equal([30, 30, 50])
	assert_array(robot_waves[2].kinds).is_equal([Enemy.KIND_ELITE, Enemy.KIND_PLANT])
	var data := BalanceRunner.load_sim_data()
	var robot_seed := 0
	while RouteGenerator.node_at(RouteGenerator.generate(robot_seed), 1, 7).variant != "robot":
		robot_seed += 1
	var state := RunState.new(robot_seed)
	var result := BalanceRunner._simulate_battle(state, data, "tag_optimal", 1, 7, RouteGenerator.TYPE_BOSS)
	assert_bool(result.won).is_true()
	assert_int(result.actual_damage).is_equal(110)


func test_stage5_area_mechanics_hit_secondary_targets(
	weapon: String, id: String,
	test_parameters := [
		["longsword", "longsword_cleave_arc"], ["dual_blades", "dual_blades_whirl_blades"],
		["bow", "bow_blast_shot"], ["staff", "staff_frost_nova"],
	]
) -> void:
	var data := BalanceRunner.load_sim_data()
	var state := RunState.new(12, [], weapon)
	var kinds := [Enemy.KIND_CHASER, Enemy.KIND_CHASER]
	var ordinary := _mechanic_encounter(state, data, kinds, 36)
	state.positive_marks.append(data.contracts_by_id[id].mark)
	var purified := _mechanic_encounter(state, data, kinds, 36)
	assert_float(purified.seconds).is_less(ordinary.seconds)
	assert_int(purified.actual_damage).is_equal(72)


func test_stage5_execution_and_hunter_mark_improve_purified_single_target_output(
	weapon: String, id: String,
	test_parameters := [["longsword", "longsword_execution"], ["bow", "bow_hunter_mark"]]
) -> void:
	var data := BalanceRunner.load_sim_data()
	var state := RunState.new(12, [], weapon)
	var kinds := [Enemy.KIND_CHIMERA_BOSS]
	var ordinary := _mechanic_encounter(state, data, kinds, 96)
	state.positive_marks.append(data.contracts_by_id[id].mark)
	var purified := _mechanic_encounter(state, data, kinds, 96)
	assert_float(purified.seconds).is_less(ordinary.seconds)


func test_overdrive_self_damage_precedes_hit_and_purification_restores_leech() -> void:
	var data := BalanceRunner.load_sim_data()
	var state := RunState.new(12, [], "dual_blades")
	var contract: Dictionary = data.contracts_by_id["dual_blades_overdrive"]
	state.positive_marks.append(contract.mark)
	state.negative_marks.append(contract.negative_mark)
	state.health = 1
	state.last_stand_charges = 0
	var lost := _mechanic_encounter(state, data, [Enemy.KIND_CHASER], 10)
	assert_bool(lost.won).is_false()
	assert_int(lost.actual_damage).is_equal(0)
	state.negative_marks.clear()
	var purified := _mechanic_encounter(state, data, [Enemy.KIND_CHASER], 10)
	assert_bool(purified.won).is_true()
	assert_int(purified.healing_done).is_greater(0)


func test_siphon_uses_actual_loss_and_splash_obeys_per_target_cap() -> void:
	var data := BalanceRunner.load_sim_data()
	var state := RunState.new(12, [], "staff")
	var contract: Dictionary = data.contracts_by_id["staff_siphon_orb"]
	state.positive_marks.append(contract.mark)
	state.health = 1
	var res := _mechanic_encounter(state, data, [Enemy.KIND_CHASER], 1)
	assert_int(res.healing_done).is_equal(roundi(contract.params.heal_ratio))
	assert_int(res.end_barrier).is_equal(roundi(contract.params.barrier_ratio))
	var hits: Array[int] = [30]
	BalanceRunner._append_secondary_hits(hits, 3, {
		"splash_scale": 10.0, "splash_radius_pixels": 56, "splash_max_targets": 1,
	}, 10, RunBuild.mechanic_damage_limit(10, RunBuild.MAX_MECHANIC_MULTIPLIER))
	assert_array(hits).is_equal([30, 30])


func _mechanic_encounter(
	state: RunState, data: BalanceRunner.SimData, kinds: Array, enemy_hp: int
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	return BalanceRunner._run_encounter(state, data, "tag_optimal", kinds, enemy_hp, 0, rng)
