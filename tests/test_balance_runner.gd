extends GdUnitTestSuite

## 平衡模拟器门禁回归（阶段 4 T6）。
##
## 覆盖：小样本仅筛查不判绿、少样本/空值/无效提交被完整性拦住、
## 混合均值不能掩盖分目标越界、安全缓冲更严、Boss 同种子轨迹与区间、
## 三策略套利与弓冲突生产守卫。完整 500 样本验收由 CLI 单独执行。

const BalanceRunner := preload("res://tests/balance_runner.gd")
const SMALL_RUNS := 2
const FORMAL_RUNS := 500
const EXPECTED_CELLS := 48
const EXPECTED_ARBITRAGE_PAIRS := 36


func after_test() -> void:
	RunState._carryover = null


func _assertion_0(result: Dictionary) -> Dictionary:
	return result["assertion_0_integrity"]


func _assertion_1(result: Dictionary) -> Dictionary:
	return result["assertion_1_swap_ratio_090_110"]


func _assertion_1_direction(result: Dictionary) -> Dictionary:
	return result["assertion_1_direction_band"]


func _assertion_1_safety(result: Dictionary) -> Dictionary:
	return result["assertion_1_safety_buffer_093_107"]


func _assertion_2(result: Dictionary) -> Dictionary:
	return result["assertion_2_boss_same_seed_interval"]


func _assertion_3(result: Dictionary) -> Dictionary:
	return result["assertion_3_arbitrage_only"]


func _floor_metrics(runs: int) -> Dictionary:
	var metrics := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		metrics[floor_idx] = {}
		for weapon: String in BalanceRunner.WEAPONS:
			metrics[floor_idx][weapon] = {
				"samples": runs, "killed": runs, "non_kill_count": 0, "non_kill_rate": 0.0,
				"mean_seconds": 1.0, "median_seconds": 1.0, "p90_seconds": 1.0,
			}
	return metrics


func _direction(ratio: float, samples: int = 167) -> Dictionary:
	return {"mean_ratio": ratio, "samples": samples, "p10": ratio, "p50": ratio, "p90": ratio}


func _valid_paired_matrix(runs: int = FORMAL_RUNS) -> Dictionary:
	return {
		"cells": [
			{
				"weapon": "longsword", "strategy": "greedy", "fork_floor": 0,
				"decision": "no_swap", "samples": runs, "valid_pairs": runs,
				"shortfall": 0, "invalid_pairs": 0, "ratio_vs_no_swap": 1.0,
				"directions": {},
			},
			{
				"weapon": "longsword", "strategy": "greedy", "fork_floor": 0,
				"decision": "swap", "samples": runs, "valid_pairs": runs,
				"shortfall": 0, "invalid_pairs": 0, "ratio_vs_no_swap": 0.98,
				"directions": {
					"dual_blades": _direction(0.98),
					"bow": _direction(1.01),
					"staff": _direction(0.97),
				},
			},
		],
		"floor_boss_metrics": _floor_metrics(runs),
	}


func _valid_arbitrage_matrix(runs: int = FORMAL_RUNS) -> Dictionary:
	var pairs: Array = []
	for strategy: String in BalanceRunner.STRATEGIES:
		for weapon_a: String in BalanceRunner.WEAPONS:
			for weapon_b: String in BalanceRunner._other_weapons(weapon_a):
				pairs.append({
					"pair": "%s->%s->%s" % [weapon_a, weapon_b, weapon_a],
					"strategy": strategy, "weapon_a": weapon_a, "weapon_b": weapon_b,
					"samples": runs, "shortfall": 0,
					"ratio_vs_upper": 0.9, "invariant_failures": 0, "passed": true,
				})
	return {
		"pairs": pairs,
		"conflict_guard": {
			"checked": true, "unconfirmed_rejected": true, "confirmed_accepted": true,
		},
	}


func _valid_boss_comparison(median: float = 70.0, common: int = 400) -> Dictionary:
	var comparison := {}
	for strategy: String in BalanceRunner.STRATEGIES:
		var per_weapon := {}
		var medians := {}
		var samples := {}
		for weapon: String in BalanceRunner.WEAPONS:
			per_weapon[weapon] = {
				"seeds": FORMAL_RUNS, "pre_boss_death": 10, "boss_not_killed": 5,
				"killed": common, "interrupted": 0,
			}
			medians[weapon] = median
			samples[weapon] = common
		comparison[strategy] = {
			0: {
				"seeds": FORMAL_RUNS, "common_killed_seeds": common,
				"min_common_required": 30, "per_weapon": per_weapon,
				"killed_medians": medians, "killed_samples": samples,
			},
		}
	return comparison


func _evaluate(paired: Dictionary, arbitrage: Dictionary, boss: Dictionary,
		runs: int = FORMAL_RUNS, formal: bool = true) -> Dictionary:
	return BalanceRunner._evaluate_assertions(paired, arbitrage, boss, runs, formal)


func test_small_run_is_screening_and_never_formal() -> void:
	var report := BalanceRunner.run_simulation(SMALL_RUNS, "", false)
	assert_dict(report).contains_keys([
		"meta", "assertions", "gate_passed", "passed", "verdict", "cells",
		"boss_comparison", "arbitrage_pairs", "floor_boss_metrics",
	])
	var meta: Dictionary = report["meta"]
	assert_str(str(meta["tier"])).is_equal("screening")
	assert_bool(bool(meta["formal_acceptance"])).is_false()
	assert_bool(bool(report["passed"])).is_false()
	assert_bool(str(report["verdict"]) != "PASS").is_true()
	assert_int(int(meta["runs_per_cell"])).is_equal(SMALL_RUNS)
	assert_int(str(meta["data_hash"]).length()).is_equal(64)
	assert_int(str(meta["model_fingerprint"]).length()).is_equal(64)
	assert_int(str(meta["main_baseline_sha"]).length()).is_equal(40)
	assert_int(str(meta["candidate_sha"]).length()).is_equal(40)
	assert_array(report["cells"]).has_size(EXPECTED_CELLS)
	assert_array(report["arbitrage_pairs"]).has_size(EXPECTED_ARBITRAGE_PAIRS)

	var strategies := {}
	for pair: Dictionary in report["arbitrage_pairs"]:
		strategies[str(pair["strategy"])] = true
	assert_int(strategies.size()).is_equal(BalanceRunner.STRATEGIES.size())
	assert_dict(report["arbitrage_summary"]).contains_keys(
		["pair_count", "strategy_count", "under_sampled_pairs", "invalid_sets"]
	)
	for cell: Dictionary in report["cells"]:
		assert_int(int(cell["valid_pairs"])).is_equal(SMALL_RUNS)
		assert_int(int(cell["samples"])).is_equal(SMALL_RUNS)
		assert_int(int(cell["shortfall"])).is_zero()
		assert_int(int(cell["invalid_pairs"])).is_zero()
	for strategy: String in BalanceRunner.STRATEGIES:
		assert_bool(report["boss_comparison"].has(strategy)).is_true()


func test_rerun_is_deterministic_for_the_same_sample_count() -> void:
	var first := BalanceRunner.run_simulation(SMALL_RUNS, "", false)
	var second := BalanceRunner.run_simulation(SMALL_RUNS, "", false)
	assert_str(str(first["meta"]["data_hash"])).is_equal(str(second["meta"]["data_hash"]))
	assert_str(str(first["meta"]["model_fingerprint"])).is_equal(
		str(second["meta"]["model_fingerprint"])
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


func test_gate_accepts_complete_in_band_reference() -> void:
	var result := _evaluate(
		_valid_paired_matrix(), _valid_arbitrage_matrix(), _valid_boss_comparison()
	)
	assert_bool(bool(result["all_passed"])).is_true()
	assert_bool(bool(_assertion_0(result)["passed"])).is_true()
	assert_bool(bool(_assertion_1(result)["passed"])).is_true()
	assert_bool(bool(_assertion_1_direction(result)["passed"])).is_true()
	assert_bool(bool(_assertion_1_safety(result)["passed"])).is_true()
	assert_bool(bool(_assertion_2(result)["passed"])).is_true()
	assert_bool(bool(_assertion_3(result)["passed"])).is_true()


func test_under_sampled_cell_fails_integrity() -> void:
	var paired := _valid_paired_matrix()
	paired["cells"][1]["samples"] = 1
	paired["cells"][1]["valid_pairs"] = 1
	paired["cells"][1]["shortfall"] = FORMAL_RUNS - 1
	var result := _evaluate(paired, _valid_arbitrage_matrix(), _valid_boss_comparison())
	assert_bool(bool(_assertion_0(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()
	var kinds: Array = _assertion_0(result)["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["under_sampled_cell"])


func test_empty_or_under_sampled_arbitrage_fails_integrity() -> void:
	var arbitrage := _valid_arbitrage_matrix()
	arbitrage["pairs"][0]["samples"] = 0
	var result := _evaluate(_valid_paired_matrix(), arbitrage, _valid_boss_comparison())
	assert_bool(bool(_assertion_0(result)["passed"])).is_false()
	var kinds: Array = _assertion_0(result)["failures"].map(
		func(failure: Dictionary) -> String: return str(failure["kind"])
	)
	assert_array(kinds).contains(["under_sampled_arbitrage"])


func test_invalid_commit_pairs_fail_integrity() -> void:
	var paired := _valid_paired_matrix()
	paired["cells"][1]["invalid_pairs"] = 7
	var result := _evaluate(paired, _valid_arbitrage_matrix(), _valid_boss_comparison())
	assert_bool(bool(_assertion_0(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()


func test_mixed_mean_cannot_hide_direction_out_of_band() -> void:
	var paired := _valid_paired_matrix()
	paired["cells"][1]["ratio_vs_no_swap"] = 0.98
	paired["cells"][1]["directions"]["bow"] = _direction(0.85)
	var result := _evaluate(paired, _valid_arbitrage_matrix(), _valid_boss_comparison())
	# 混合均值仍在 0.90–1.10，旧逻辑会误绿；分目标必须拦住。
	assert_bool(bool(_assertion_1(result)["passed"])).is_true()
	assert_bool(bool(_assertion_1_direction(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()
	assert_float(float(_assertion_1_direction(result)["failures"][0]["ratio"])).is_equal_approx(
		0.85, 0.0001
	)


func test_safety_buffer_is_stricter_than_spec_band() -> void:
	var paired := _valid_paired_matrix()
	paired["cells"][1]["ratio_vs_no_swap"] = 0.92
	var result := _evaluate(paired, _valid_arbitrage_matrix(), _valid_boss_comparison())
	assert_bool(bool(_assertion_1(result)["passed"])).is_true()
	assert_bool(bool(_assertion_1_safety(result)["passed"])).is_false()
	assert_bool(bool(result["all_passed"])).is_false()


func test_boss_requires_common_killed_seeds_and_interval() -> void:
	var insufficient := _evaluate(
		_valid_paired_matrix(), _valid_arbitrage_matrix(), _valid_boss_comparison(70.0, 10)
	)
	assert_bool(bool(_assertion_2(insufficient)["passed"])).is_false()
	var out_of_band := _evaluate(
		_valid_paired_matrix(), _valid_arbitrage_matrix(), _valid_boss_comparison(10.0, 400)
	)
	assert_bool(bool(_assertion_2(out_of_band)["passed"])).is_false()
	var failures: Array = _assertion_2(out_of_band)["failures"]
	assert_bool(failures.any(func(failure: Dictionary) -> bool:
		return str(failure.get("strategy", "")) == "greedy" \
			and str(failure.get("weapon", "")) == "longsword"
	)).is_true()
	# Boss 前死亡/未击杀/中断必须单列，不能被静默丢弃。
	var trajectories: Dictionary = _assertion_2(out_of_band)["floors"][0]["per_strategy"]["greedy"]["per_weapon"]["longsword"]
	assert_int(int(trajectories["pre_boss_death"])).is_equal(10)
	assert_int(int(trajectories["boss_not_killed"])).is_equal(5)


func test_arbitrage_failure_and_missing_conflict_guard_fail() -> void:
	var arbitrage := _valid_arbitrage_matrix()
	arbitrage["pairs"][0]["passed"] = false
	var failed := _evaluate(_valid_paired_matrix(), arbitrage, _valid_boss_comparison())
	assert_bool(bool(_assertion_3(failed)["passed"])).is_false()
	assert_bool(bool(failed["all_passed"])).is_false()

	var unguarded := _valid_arbitrage_matrix()
	unguarded["conflict_guard"]["unconfirmed_rejected"] = false
	var guard_failed := _evaluate(_valid_paired_matrix(), unguarded, _valid_boss_comparison())
	assert_bool(bool(_assertion_0(guard_failed)["passed"])).is_false()
	assert_bool(bool(guard_failed["all_passed"])).is_false()


func test_bow_conflict_guard_uses_production_rule() -> void:
	var guard: Dictionary = BalanceRunner._production_bow_conflict_guard()
	assert_bool(bool(guard["checked"])).is_true()
	assert_bool(bool(guard["unconfirmed_rejected"])).is_true()
	assert_bool(bool(guard["confirmed_accepted"])).is_true()
