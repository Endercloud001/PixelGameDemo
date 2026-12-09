extends GdUnitTestSuite

## 平衡模拟器轻量回归测试（阶段 4 T6）。
##
## 只调用公开静态入口 `run_simulation` 与纯判定函数 `_evaluate_assertions`：
## 小样本复现确定性、报告数据结构，以及三项硬断言的判定逻辑本身。
## 完整 500 样本验收由 `godot --headless --script res://tests/balance_runner.gd` 单独执行。

const BalanceRunner := preload("res://tests/balance_runner.gd")
const SMALL_RUNS := 2
const EXPECTED_CELLS := 48
const EXPECTED_ARBITRAGE_PAIRS := 12


func after_test() -> void:
	# 模拟器会把共享 carryover 写进 RunState 静态缓存，测试结束还原，避免影响其他用例。
	RunState._carryover = null


func _valid_floor_boss_metrics(median_seconds: float = 8.0) -> Dictionary:
	var metrics := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		metrics[floor_idx] = {}
		for weapon: String in BalanceRunner.WEAPONS:
			metrics[floor_idx][weapon] = {"median_seconds": median_seconds}
	return metrics


func _valid_paired_matrix() -> Dictionary:
	return {
		"cells": [
			{
				"weapon": "longsword", "strategy": "greedy", "fork_floor": 0,
				"decision": "no_swap", "ratio_vs_no_swap": 3.0,
			},
			{
				"weapon": "longsword", "strategy": "greedy", "fork_floor": 0,
				"decision": "swap", "ratio_vs_no_swap": 1.05,
			},
		],
		"floor_boss_metrics": _valid_floor_boss_metrics(),
		"max_ui_screens": 1,
	}


func _valid_arbitrage_matrix() -> Dictionary:
	return {
		"pairs": [{"pair": "longsword->bow->longsword", "passed": true}],
		"max_ui_screens": 1,
	}


func _assertion_1(result: Dictionary) -> Dictionary:
	return result["assertion_1_swap_ratio_090_110"]


func _assertion_2(result: Dictionary) -> Dictionary:
	return result["assertion_2_boss_kill_interval"]


func _assertion_3(result: Dictionary) -> Dictionary:
	return result["assertion_3_no_arbitrage_and_ui_le_1"]


func test_small_run_writes_expected_report_structure() -> void:
	var report := BalanceRunner.run_simulation(SMALL_RUNS, "", false)

	assert_dict(report).contains_keys([
		"meta", "assertions", "passed", "paired_summary", "cells",
		"floor_boss_metrics", "arbitrage_pairs",
	])
	var meta: Dictionary = report["meta"]
	assert_int(int(meta["runs_per_cell"])).is_equal(SMALL_RUNS)
	assert_bool(str(meta["godot_version"]).begins_with("4.3")).is_true()
	assert_int(str(meta["data_hash"]).length()).is_equal(64)
	assert_array(report["cells"]).has_size(EXPECTED_CELLS)
	assert_array(report["arbitrage_pairs"]).has_size(EXPECTED_ARBITRAGE_PAIRS)

	for cell: Dictionary in report["cells"]:
		assert_dict(cell).contains_keys([
			"weapon", "strategy", "fork_floor", "decision",
			"ratio_vs_no_swap", "mean_effective_dps",
		])
		assert_bool(str(cell["decision"]) in ["no_swap", "swap"]).is_true()
	for pair: Dictionary in report["arbitrage_pairs"]:
		assert_dict(pair).contains_keys([
			"pair", "mean_dps_aaa", "mean_dps_aba", "upper_bound", "passed",
		])
		assert_bool(str(pair["pair"]).split("->").size() == 3).is_true()


func test_rerun_is_deterministic_for_the_same_sample_count() -> void:
	var first := BalanceRunner.run_simulation(SMALL_RUNS, "", false)
	var second := BalanceRunner.run_simulation(SMALL_RUNS, "", false)

	assert_str(str(first["meta"]["data_hash"])).is_equal(str(second["meta"]["data_hash"]))
	assert_int(int(first["meta"]["total_paired_runs"])).is_equal(
		int(second["meta"]["total_paired_runs"])
	)
	assert_int(int(first["meta"]["total_arbitrage_runs"])).is_equal(
		int(second["meta"]["total_arbitrage_runs"])
	)
	var first_cells: Array = first["cells"]
	var second_cells: Array = second["cells"]
	for i in first_cells.size():
		assert_float(float(first_cells[i]["ratio_vs_no_swap"])).is_equal(
			float(second_cells[i]["ratio_vs_no_swap"])
		)
		assert_float(float(first_cells[i]["mean_effective_dps"])).is_equal(
			float(second_cells[i]["mean_effective_dps"])
		)
	var first_pairs: Array = first["arbitrage_pairs"]
	var second_pairs: Array = second["arbitrage_pairs"]
	for i in first_pairs.size():
		assert_float(float(first_pairs[i]["mean_dps_aba"])).is_equal(
			float(second_pairs[i]["mean_dps_aba"])
		)


func test_assertions_accept_in_band_reference_matrix() -> void:
	var result := BalanceRunner._evaluate_assertions(_valid_paired_matrix(), _valid_arbitrage_matrix())

	assert_bool(bool(result["all_passed"])).is_true()
	assert_bool(bool(_assertion_1(result)["passed"])).is_true()
	assert_bool(bool(_assertion_2(result)["passed"])).is_true()
	assert_bool(bool(_assertion_3(result)["passed"])).is_true()
	assert_int(int(_assertion_3(result)["max_ui_screens"])).is_equal(1)
	assert_array(_assertion_2(result)["floors"].keys()).has_size(RouteGenerator.FLOOR_COUNT)


func test_swap_ratio_outside_band_fails_assertion_1() -> void:
	var matrix := _valid_paired_matrix()
	matrix["cells"][1]["ratio_vs_no_swap"] = 1.2
	var result := BalanceRunner._evaluate_assertions(matrix, _valid_arbitrage_matrix())

	assert_bool(bool(_assertion_1(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()
	assert_int(_assertion_1(result)["failures"].size()).is_equal(1)
	assert_float(float(_assertion_1(result)["failures"][0]["ratio"])).is_equal_approx(1.2, 0.0001)
	# 不换分支的比值不参与断言 1 判定。
	assert_bool(bool(_assertion_2(result)["passed"])).is_true()


func test_boss_median_outside_floor_interval_fails_assertion_2() -> void:
	var matrix := _valid_paired_matrix()
	matrix["floor_boss_metrics"][0]["bow"]["median_seconds"] = 20.0
	var result := BalanceRunner._evaluate_assertions(matrix, _valid_arbitrage_matrix())

	assert_bool(bool(_assertion_2(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()
	assert_int(_assertion_2(result)["failures"].size()).is_equal(1)
	assert_bool(bool(_assertion_2(result)["floors"][0]["passed"])).is_false()
	assert_bool(bool(_assertion_2(result)["floors"][1]["passed"])).is_true()
	assert_bool(bool(_assertion_1(result)["passed"])).is_true()


func test_arbitrage_or_ui_overflow_fails_assertion_3() -> void:
	var arbitrage := _valid_arbitrage_matrix()
	arbitrage["pairs"][0]["passed"] = false
	var failed_arbitrage := BalanceRunner._evaluate_assertions(_valid_paired_matrix(), arbitrage)
	assert_bool(bool(_assertion_3(failed_arbitrage)["passed"])).is_false()
	assert_array(_assertion_3(failed_arbitrage)["failures"]).contains([
		"longsword->bow->longsword",
	])

	var paired := _valid_paired_matrix()
	paired["max_ui_screens"] = 2
	var too_many_screens := BalanceRunner._evaluate_assertions(paired, _valid_arbitrage_matrix())
	assert_bool(bool(_assertion_3(too_many_screens)["passed"])).is_false()
	assert_int(int(_assertion_3(too_many_screens)["max_ui_screens"])).is_equal(2)
	assert_bool(bool(too_many_screens["all_passed"])).is_false()
	assert_bool(bool(_assertion_1(too_many_screens)["passed"])).is_true()
