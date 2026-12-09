extends SceneTree

## 无头纯 GDScript 蒙特卡洛平衡模拟器（阶段 4 T6 / Issue #80）。
##
## 用法：
##   godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=500
##   godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=500 --output=reports/balance-custom/

const WEAPONS: Array[String] = ["longsword", "dual_blades", "bow", "staff"]
const STRATEGIES: Array[String] = ["random", "greedy", "tag_optimal"]
const FORK_FLOORS: Array[int] = [0, 1]

const RATIO_MIN := 0.90
const RATIO_MAX := 1.10
## 安全缓冲区：正式验收比规格更严，避免贴边绿；规格断言仍按 0.90–1.10 报告。
const SAFETY_RATIO_MIN := 0.93
const SAFETY_RATIO_MAX := 1.07
const MAX_BOSS_SECONDS := 120.0
const BOSS_INTERVAL_MAX_WIDTH_RATIO := 1.65
const TICK_RATE := 60.0
const CRIT_MULT := Player.CRIT_DAMAGE_MULTIPLIER
const OVERFLOW_COEFF := 0.6
const FULL_POOL_BONUS := 0.35
## 500 档以下只允许 --tier=screening；正式验收必须每单元 ≥ 500 个有效配对种子。
const FORMAL_RUNS_PER_CELL := 500
const DIRECTION_MIN_SAMPLES := 30

const DATA_FILES: Array[String] = [
	"res://data/contracts/vertical_slice_2.json",
	"res://data/contracts/weapon_carryover.json",
	"res://data/contracts/weapon_counterparts.json",
	"res://data/economy/economy_rules.json",
	"res://data/economy/events.json",
	"res://data/economy/shop_items.json",
	"res://data/economy/shop_rules.json",
	"res://data/enemies/status_resistance.json",
]

## 同源指纹：决定模拟结论的代码/数据文件；证据必须绑定到实际候选而非仅 HEAD 标签。
const MODEL_FILES: Array[String] = [
	"res://tests/balance_runner.gd",
	"res://scripts/combat/weapon_actions.gd",
	"res://scripts/combat/room_combat.gd",
	"res://scripts/combat/run_build.gd",
	"res://scripts/actors/enemy.gd",
	"res://scripts/run/run_state.gd",
	"res://scripts/run/run_controller.gd",
	"res://scripts/build/weapon_carryover.gd",
	"res://scripts/build/contract_selection.gd",
]

## 规格候选初值：首层 Boss 击杀 55–90s（Issue #80 / stage-4 spec 第 135 行）。
## 第 2/3 层 Boss 内容尚未实装（生产战波次仅为追击虫占位），只作为代理诊断，不参与硬断言。
const FLOOR_TARGET_INTERVALS := {
	0: {"min": 55.0, "max": 90.0, "source": "spec-candidate"},
	1: {"min": 6.4, "max": 9.4, "source": "proxy-diagnostic"},
	2: {"min": 5.6, "max": 8.4, "source": "proxy-diagnostic"},
}
const ASSERTED_BOSS_FLOORS: Array[int] = [0]


class SimData extends RefCounted:
	var catalog: Array = []
	var counterparts: Dictionary = {}
	var carryover_rules: Dictionary = {}
	var economy: Dictionary = {}
	var shop_rules: Dictionary = {}
	var shop_items: Dictionary = {}
	var events: Array = []
	## 生产严格校验后的敌人异常抗性（Enemy._load_duration_scales）。
	var duration_scales: Dictionary = {}
	var contracts_by_id: Dictionary = {}
	var data_hash: String = ""
	var model_fingerprint: String = ""
	var valid: bool = false


func _initialize() -> void:
	var args := _parse_cli_args()
	var runs_per_cell: int = int(args["runs_per_cell"])
	var tier: String = str(args["tier"])
	if tier == "acceptance" and runs_per_cell < FORMAL_RUNS_PER_CELL:
		print("BALANCE_REFUSED tier=acceptance runs_per_cell=%d formal_requires=%d hint=--tier=screening" % [
			runs_per_cell, FORMAL_RUNS_PER_CELL,
		])
		quit(1)
		return
	var report := run_simulation(runs_per_cell, str(args["output"]), true, tier)
	quit(0 if bool(report.get("gate_passed", false)) else 1)


static func _parse_cli_args() -> Dictionary:
	var runs_per_cell := FORMAL_RUNS_PER_CELL
	var output := ""
	var tier := "acceptance"
	var raw_args := PackedStringArray()
	raw_args.append_array(OS.get_cmdline_user_args())
	raw_args.append_array(OS.get_cmdline_args())
	for arg: String in raw_args:
		if arg.begins_with("--runs-per-cell="):
			runs_per_cell = maxi(1, int(arg.trim_prefix("--runs-per-cell=")))
		elif arg.begins_with("--output="):
			output = arg.trim_prefix("--output=").strip_edges()
		elif arg.begins_with("--tier="):
			tier = arg.trim_prefix("--tier=").strip_edges()
	if tier not in ["acceptance", "screening"]:
		tier = "acceptance"
	if output.is_empty():
		output = "reports/balance-%s/" % _utc_timestamp()
	if not output.ends_with("/"):
		output += "/"
	return {"runs_per_cell": runs_per_cell, "output": output, "tier": tier}


static func _utc_timestamp() -> String:
	var dt := Time.get_datetime_dict_from_system(true)
	return "%04d%02d%02dT%02d%02d%02dZ" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]
	]


static func load_sim_data() -> SimData:
	var data := SimData.new()
	data.catalog = ContractDraft.load_catalog(ContractDraft.CATALOG_PATH)
	if data.catalog.is_empty():
		return data
	data.counterparts = ContractDraft.load_counterparts(data.catalog)
	data.carryover_rules = WeaponCarryover.load_rules()
	data.economy = EconomyRules.rules()
	data.shop_rules = ShopRules.rules()
	data.shop_items = ShopItems.items()
	data.events = EventCatalog.events()
	# 与生产同源：复用 Enemy 的严格校验读取异常抗性，不再自行宽松解析 JSON。
	data.duration_scales = Enemy._load_duration_scales()
	if data.counterparts.is_empty() or data.carryover_rules.is_empty() \
			or data.economy.is_empty() or data.shop_rules.is_empty() \
			or data.shop_items.is_empty() or data.events.is_empty() \
			or data.duration_scales.is_empty():
		return data
	for entry: Dictionary in data.catalog:
		data.contracts_by_id[entry["id"]] = entry
	data.data_hash = _compute_data_hash()
	data.model_fingerprint = _compute_model_fingerprint()
	data.valid = true
	return data


static func _compute_model_fingerprint() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for path: String in MODEL_FILES:
		ctx.update(path.to_utf8_buffer())
		if FileAccess.file_exists(path):
			ctx.update(FileAccess.get_file_as_string(path).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _compute_data_hash() -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var sorted := DATA_FILES.duplicate()
	sorted.sort()
	for path: String in sorted:
		ctx.update(path.to_utf8_buffer())
		if FileAccess.file_exists(path):
			ctx.update(FileAccess.get_file_as_string(path).to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _git_ref_sha(ref: String) -> String:
	var output := []
	var code := OS.execute("git", ["rev-parse", ref], output, true)
	if code == 0 and not output.is_empty():
		return str(output[0]).strip_edges()
	return "unknown"


static func _git_head_sha() -> String:
	return _git_ref_sha("HEAD")


static func _git_dirty() -> bool:
	var output := []
	var code := OS.execute("git", ["status", "--porcelain"], output, false)
	if code != 0:
		return true
	for line: String in output:
		if not line.strip_edges().is_empty():
			return true
	return false


## 供 CLI 与 gdUnit4 回归测试共用的纯模拟入口。
## tier 为空时按样本量推导：≥500 为 acceptance，其余为 screening（仅筛查，不构成验收）。
static func run_simulation(
	runs_per_cell: int = FORMAL_RUNS_PER_CELL, output_dir: String = "",
	write_files: bool = false, tier := "",
) -> Dictionary:
	var start_msec := Time.get_ticks_msec()
	var effective_tier := tier
	if effective_tier.is_empty():
		effective_tier = "acceptance" if runs_per_cell >= FORMAL_RUNS_PER_CELL else "screening"
	var formal := effective_tier == "acceptance" and runs_per_cell >= FORMAL_RUNS_PER_CELL
	var data := load_sim_data()
	if not data.valid:
		push_error("balance_runner: 无法加载或校验 res://data/ 数据表")
		return {
			"passed": false, "gate_passed": false,
			"formal_acceptance": formal, "error": "invalid_data",
		}

	var carryover := WeaponCarryover.new(data.catalog, data.counterparts, data.carryover_rules)
	# 提前缓存到 RunState._carryover，避免重复加载。
	RunState._carryover = carryover

	var paired_matrix := _run_paired_matrix(data, carryover, runs_per_cell)
	var arbitrage_matrix := _run_arbitrage_matrix(data, carryover, runs_per_cell)
	var boss_comparison: Dictionary = paired_matrix["boss_comparison"]
	var assertions := _evaluate_assertions(
		paired_matrix, arbitrage_matrix, boss_comparison, runs_per_cell, formal
	)

	var elapsed_ms := Time.get_ticks_msec() - start_msec
	var gate_passed := bool(assertions["all_passed"])
	var report := {
		"meta": {
			"godot_version": Engine.get_version_info().get("string", "unknown"),
			"main_baseline_sha": _git_ref_sha("main"),
			"candidate_sha": _git_head_sha(),
			"dirty": _git_dirty(),
			"model_fingerprint": data.model_fingerprint,
			"data_hash": data.data_hash,
			"runs_per_cell": runs_per_cell,
			"tier": effective_tier,
			"formal_acceptance": formal,
			"total_paired_runs": paired_matrix["total_runs"],
			"total_arbitrage_runs": arbitrage_matrix["total_runs"],
			"elapsed_ms": elapsed_ms,
			"timestamp_utc": _utc_timestamp(),
		},
		"assertions": assertions,
		"gate_passed": gate_passed,
		"passed": formal and gate_passed,
		"verdict": (
			"PASS" if formal and gate_passed else ("SCREENING_PASS" if gate_passed else "FAIL")
		),
		"paired_summary": paired_matrix["summary"],
		"cells": paired_matrix["cells"],
		"floor_boss_metrics": paired_matrix["floor_boss_metrics"],
		"boss_comparison": boss_comparison,
		"arbitrage_pairs": arbitrage_matrix["pairs"],
		"arbitrage_summary": arbitrage_matrix["summary"],
	}

	if write_files and not output_dir.is_empty():
		_write_reports(output_dir, report)
		_print_console_summary(report, output_dir)

	return report


static func _run_paired_matrix(data: SimData, carryover: WeaponCarryover, runs_per_cell: int) -> Dictionary:
	var cells: Array = []
	var floor_boss_samples := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		floor_boss_samples[floor_idx] = {}
		for weapon in WEAPONS:
			floor_boss_samples[floor_idx][weapon] = []

	# 同一（策略, 分叉层）共享种子池：同种子下四武器只差武器本身，供 Boss 同投入对照。
	var cell_state := {}
	for weapon: String in WEAPONS:
		for strategy: String in STRATEGIES:
			for fork_floor: int in FORK_FLOORS:
				var buckets := {}
				for other: String in _other_weapons(weapon):
					buckets[other] = {"keep": [], "swap": []}
				cell_state[_cell_key(weapon, strategy, fork_floor)] = {
					"weapon": weapon, "strategy": strategy, "fork": fork_floor,
					"keep": [], "swap": [], "buckets": buckets,
					"attempts": 0, "deaths": 0, "invalid": 0, "paired": 0,
					"boss_reached": 0, "boss_not_killed": 0, "pre_boss_death": 0,
				}

	var total_runs := 0
	var boss_traj := {}

	for strategy: String in STRATEGIES:
		for fork_floor: int in FORK_FLOORS:
			var seed_base := 30000 + STRATEGIES.find(strategy) * 100000 + fork_floor * 50000
			var cursor := 0
			var pending := true
			while pending and cursor < runs_per_cell * 6:
				var seed := seed_base + cursor
				cursor += 1
				var route := RouteGenerator.generate(seed)
				pending = false
				for weapon: String in WEAPONS:
					var cell: Dictionary = cell_state[_cell_key(weapon, strategy, fork_floor)]
					if int(cell["paired"]) >= runs_per_cell:
						continue
					pending = true
					cell["attempts"] = int(cell["attempts"]) + 1
					var state := RunState.new(seed, route, weapon)
					var prefix_res := _simulate_floors_until_reselect(state, data, strategy, 0, fork_floor)
					var boss_sample := _boss_sample_for_floor(prefix_res["boss_samples"], fork_floor)
					if boss_sample.is_empty():
						cell["pre_boss_death"] = int(cell["pre_boss_death"]) + 1
					else:
						cell["boss_reached"] = int(cell["boss_reached"]) + 1
						if not bool(boss_sample["killed"]):
							cell["boss_not_killed"] = int(cell["boss_not_killed"]) + 1
					_record_boss_trajectory(boss_traj, strategy, fork_floor, seed, weapon, prefix_res, boss_sample)

					# 收集第 0 层（以及不换分支的第 1/2 层）Boss 样本（包括未击杀）。
					if fork_floor == 0:
						for sample: Dictionary in prefix_res["boss_samples"]:
							floor_boss_samples[sample["floor"]][weapon].append(sample)

					if not prefix_res["reached_reselect"]:
						cell["deaths"] = int(cell["deaths"]) + 1
						continue

					var snap := state.snapshot()
					var others: Array = _other_weapons(weapon)
					var target_weapon: String = others[int(cell["paired"]) % others.size()]

					# 分支 1：不换武器（A -> A）；提交失败必须记为无效配对，不得静默继续。
					var keep_state := RunState.from_snapshot(snap, route)
					if not keep_state.commit_weapon_reselect(""):
						cell["invalid"] = int(cell["invalid"]) + 1
						continue
					var keep_post := _simulate_single_floor(keep_state, data, strategy, fork_floor + 1)

					# 分支 2：换武器（A -> target_weapon）
					var swap_state := RunState.from_snapshot(snap, route)
					var preview := carryover.preview(snap, target_weapon)
					if preview.is_empty():
						cell["invalid"] = int(cell["invalid"]) + 1
						continue
					var pick := _choose_reselect_candidates(swap_state, preview, strategy, seed, fork_floor)
					if not swap_state.commit_weapon_reselect(target_weapon, pick["ids"], pick["confirmed"]):
						cell["invalid"] = int(cell["invalid"]) + 1
						continue
					var swap_post := _simulate_single_floor(swap_state, data, strategy, fork_floor + 1)

					cell["keep"].append(keep_post)
					cell["swap"].append(swap_post)
					var bucket: Dictionary = cell["buckets"][target_weapon]
					bucket["keep"].append(keep_post)
					bucket["swap"].append(swap_post)
					cell["paired"] = int(cell["paired"]) + 1
					total_runs += 2
					if fork_floor == 0 or fork_floor == 1:
						for sample: Dictionary in keep_post["boss_samples"]:
							floor_boss_samples[sample["floor"]][weapon].append(sample)

	for weapon: String in WEAPONS:
		for strategy: String in STRATEGIES:
			for fork_floor: int in FORK_FLOORS:
				var cell: Dictionary = cell_state[_cell_key(weapon, strategy, fork_floor)]
				var keep_samples: Array = cell["keep"]
				var swap_samples: Array = cell["swap"]
				var cell_keep := _aggregate_post_samples(
					weapon, strategy, "no_swap", fork_floor, keep_samples, keep_samples,
					int(cell["attempts"]), int(cell["deaths"])
				)
				var cell_swap := _aggregate_post_samples(
					weapon, strategy, "swap", fork_floor, swap_samples, keep_samples,
					int(cell["attempts"]), int(cell["deaths"])
				)
				for decision_cell: Dictionary in [cell_keep, cell_swap]:
					decision_cell["valid_pairs"] = int(cell["paired"])
					decision_cell["shortfall"] = maxi(0, runs_per_cell - int(cell["paired"]))
					decision_cell["invalid_pairs"] = int(cell["invalid"])
					decision_cell["pre_boss_deaths"] = int(cell["pre_boss_death"])
					decision_cell["boss_reached"] = int(cell["boss_reached"])
					decision_cell["boss_not_killed"] = int(cell["boss_not_killed"])
				var dir_summary := {}
				for other: String in _other_weapons(weapon):
					var bucket: Dictionary = cell["buckets"][other]
					dir_summary[other] = _paired_ratio_stats(bucket["swap"], bucket["keep"])
				cell_swap["directions"] = dir_summary
				cells.append(cell_keep)
				cells.append(cell_swap)

	var floor_metrics := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		floor_metrics[floor_idx] = {}
		for weapon: String in WEAPONS:
			floor_metrics[floor_idx][weapon] = _summarize_boss_samples(floor_boss_samples[floor_idx][weapon])

	return {
		"cells": cells,
		"floor_boss_metrics": floor_metrics,
		"boss_comparison": _build_boss_comparison(boss_traj),
		"total_runs": total_runs,
		"summary": {
			"cell_count": cells.size(),
			"total_runs": total_runs,
			"required_pairs_per_cell": runs_per_cell,
			"under_sampled_cells": _count_shortfalls(cells),
			"invalid_pairs": _sum_cell_field(cells, "invalid_pairs"),
		},
	}





static func _run_arbitrage_matrix(data: SimData, carryover: WeaponCarryover, runs_per_cell: int) -> Dictionary:
	var pairs: Array = []
	var total_runs := 0
	var invalid_sets := 0

	for strategy: String in STRATEGIES:
		for weapon_a: String in WEAPONS:
			for weapon_b: String in _other_weapons(weapon_a):
				var keep_dps: Array[float] = []
				var single_f1_dps: Array[float] = []
				var single_f2_dps: Array[float] = []
				var roundtrip_dps: Array[float] = []
				var invariant_failures := 0
				var attempts := 0
				var valid_sets := 0
				var seed_cursor := 8000000 + STRATEGIES.find(strategy) * 1000000 \
					+ WEAPONS.find(weapon_a) * 100000 + WEAPONS.find(weapon_b) * 10000

				while valid_sets < runs_per_cell and attempts < runs_per_cell * 6:
					seed_cursor += 1
					attempts += 1
					var route := RouteGenerator.generate(seed_cursor)

					# 轨迹 1/2/3/4 共享第 1 层前缀（A）
					var s0 := RunState.new(seed_cursor, route, weapon_a)
					var f0 := _simulate_floors_until_reselect(s0, data, strategy, 0, 0)
					if not f0["reached_reselect"]:
						continue
					var snap_f1 := s0.snapshot()

					# 在第 1 层 Boss 后分出两条前缀：A->A 与 A->B
					var s_aa := RunState.from_snapshot(snap_f1, route)
					if not s_aa.commit_weapon_reselect(""):
						invalid_sets += 1
						continue
					var f1_aa := _simulate_single_floor(s_aa, data, strategy, 1)

					var s_ab := RunState.from_snapshot(snap_f1, route)
					var prev_ab := carryover.preview(snap_f1, weapon_b)
					if prev_ab.is_empty():
						invalid_sets += 1
						continue
					var pick_ab := _choose_reselect_candidates(s_ab, prev_ab, strategy, seed_cursor, 0)
					var currency_before := s_ab.currency
					if not s_ab.commit_weapon_reselect(weapon_b, pick_ab["ids"], pick_ab["confirmed"]):
						invalid_sets += 1
						continue
					if s_ab.currency != currency_before:
						invariant_failures += 1
					var f1_ab := _simulate_single_floor(s_ab, data, strategy, 1)

					if not f1_aa["reached_reselect"] or not f1_ab["reached_reselect"]:
						continue

					var snap_aa := s_aa.snapshot()
					var snap_ab := s_ab.snapshot()

					# 1) A -> A -> A
					var t_aaa := RunState.from_snapshot(snap_aa, route)
					if not t_aaa.commit_weapon_reselect(""):
						invalid_sets += 1
						continue
					var res_aaa := _simulate_single_floor(t_aaa, data, strategy, 2)

					# 2) A -> A -> B
					var t_aab := RunState.from_snapshot(snap_aa, route)
					var prev_aab := carryover.preview(snap_aa, weapon_b)
					if prev_aab.is_empty():
						invalid_sets += 1
						continue
					var pick_aab := _choose_reselect_candidates(t_aab, prev_aab, strategy, seed_cursor, 1)
					if not t_aab.commit_weapon_reselect(weapon_b, pick_aab["ids"], pick_aab["confirmed"]):
						invalid_sets += 1
						continue
					var res_aab := _simulate_single_floor(t_aab, data, strategy, 2)

					# 3) A -> B -> B
					var t_abb := RunState.from_snapshot(snap_ab, route)
					if not t_abb.commit_weapon_reselect(""):
						invalid_sets += 1
						continue
					var res_abb := _simulate_single_floor(t_abb, data, strategy, 2)

					# 4) A -> B -> A（反复换回）
					var t_aba := RunState.from_snapshot(snap_ab, route)
					var prev_aba := carryover.preview(snap_ab, weapon_a)
					if prev_aba.is_empty():
						invalid_sets += 1
						continue
					var pick_aba := _choose_reselect_candidates(t_aba, prev_aba, strategy, seed_cursor, 1)
					var currency_before_aba := t_aba.currency
					if not t_aba.commit_weapon_reselect(weapon_a, pick_aba["ids"], pick_aba["confirmed"]):
						invalid_sets += 1
						continue
					if t_aba.currency != currency_before_aba:
						invariant_failures += 1
					var res_aba := _simulate_single_floor(t_aba, data, strategy, 2)

					keep_dps.append(float(res_aaa["effective_dps"]))
					single_f1_dps.append(float(res_abb["effective_dps"]))
					single_f2_dps.append(float(res_aab["effective_dps"]))
					roundtrip_dps.append(float(res_aba["effective_dps"]))
					valid_sets += 1
					total_runs += 4

				var mean_aaa := _mean(keep_dps)
				var mean_abb := _mean(single_f1_dps)
				var mean_aab := _mean(single_f2_dps)
				var mean_aba := _mean(roundtrip_dps)
				var upper := maxf(mean_aaa, maxf(mean_abb, mean_aab))
				pairs.append({
					"pair": "%s->%s->%s" % [weapon_a, weapon_b, weapon_a],
					"strategy": strategy,
					"weapon_a": weapon_a,
					"weapon_b": weapon_b,
					"samples": valid_sets,
					"shortfall": maxi(0, runs_per_cell - valid_sets),
					"mean_dps_aaa": mean_aaa,
					"mean_dps_abb": mean_abb,
					"mean_dps_aab": mean_aab,
					"mean_dps_aba": mean_aba,
					"upper_bound": upper,
					"ratio_vs_upper": mean_aba / upper if upper > 0.0 else 0.0,
					"ratio_vs_keep": mean_aba / mean_aaa if mean_aaa > 0.0 else 0.0,
					"invariant_failures": invariant_failures,
					"passed": valid_sets > 0 and mean_aba <= upper * 1.0001 and invariant_failures == 0,
				})

	return {
		"pairs": pairs,
		"total_runs": total_runs,
		"conflict_guard": _production_bow_conflict_guard(),
		"summary": {
			"pair_count": pairs.size(),
			"strategy_count": STRATEGIES.size(),
			"under_sampled_pairs": _count_pair_shortfalls(pairs),
			"invalid_sets": invalid_sets,
		},
	}


static func _cell_key(weapon: String, strategy: String, fork_floor: int) -> String:
	return "%s|%s|%d" % [weapon, strategy, fork_floor]


static func _boss_sample_for_floor(samples: Array, floor_idx: int) -> Dictionary:
	for sample: Dictionary in samples:
		if int(sample.get("floor", -1)) == floor_idx:
			return sample
	return {}


static func _record_boss_trajectory(
	boss_traj: Dictionary, strategy: String, fork_floor: int, seed: int,
	weapon: String, prefix_res: Dictionary, boss_sample: Dictionary,
) -> void:
	if not boss_traj.has(strategy):
		boss_traj[strategy] = {}
	var by_fork: Dictionary = boss_traj[strategy]
	if not by_fork.has(fork_floor):
		by_fork[fork_floor] = {}
	var by_seed: Dictionary = by_fork[fork_floor]
	if not by_seed.has(seed):
		by_seed[seed] = {}
	var killed := not boss_sample.is_empty() and bool(boss_sample.get("killed", false))
	by_seed[seed][weapon] = {
		"reached_boss": not boss_sample.is_empty(),
		"killed": killed,
		"seconds": float(boss_sample.get("raw_seconds", MAX_BOSS_SECONDS)) if killed else MAX_BOSS_SECONDS,
		"reached_reselect": bool(prefix_res["reached_reselect"]),
	}


static func _build_boss_comparison(boss_traj: Dictionary) -> Dictionary:
	var comparison := {}
	for strategy: String in STRATEGIES:
		comparison[strategy] = {}
		for fork_floor: int in FORK_FLOORS:
			var by_seed: Dictionary = boss_traj.get(strategy, {}).get(fork_floor, {})
			var per_weapon := {}
			for weapon: String in WEAPONS:
				per_weapon[weapon] = {
					"seeds": 0, "pre_boss_death": 0, "boss_not_killed": 0,
					"killed": 0, "interrupted": 0,
				}
			var common_killed: Array = []
			for seed: int in by_seed.keys():
				var rows: Dictionary = by_seed[seed]
				var all_killed := true
				for weapon: String in WEAPONS:
					if not rows.has(weapon):
						all_killed = false
						continue
					var row: Dictionary = rows[weapon]
					per_weapon[weapon]["seeds"] = int(per_weapon[weapon]["seeds"]) + 1
					if not bool(row["reached_boss"]):
						per_weapon[weapon]["pre_boss_death"] = int(per_weapon[weapon]["pre_boss_death"]) + 1
						all_killed = false
					elif not bool(row["killed"]):
						per_weapon[weapon]["boss_not_killed"] = int(per_weapon[weapon]["boss_not_killed"]) + 1
						all_killed = false
					elif not bool(row["reached_reselect"]):
						per_weapon[weapon]["interrupted"] = int(per_weapon[weapon]["interrupted"]) + 1
						all_killed = false
					else:
						per_weapon[weapon]["killed"] = int(per_weapon[weapon]["killed"]) + 1
				if all_killed:
					common_killed.append(seed)
			var medians := {}
			var samples := {}
			for weapon: String in WEAPONS:
				var times: Array[float] = []
				for seed: int in common_killed:
					times.append(float(by_seed[seed][weapon]["seconds"]))
				medians[weapon] = _percentile(times, 0.5) if not times.is_empty() else -1.0
				samples[weapon] = times.size()
			comparison[strategy][fork_floor] = {
				"seeds": by_seed.size(),
				"common_killed_seeds": common_killed.size(),
				"min_common_required": DIRECTION_MIN_SAMPLES,
				"per_weapon": per_weapon,
				"killed_medians": medians,
				"killed_samples": samples,
			}
	return comparison


static func _count_shortfalls(cells: Array) -> int:
	var n := 0
	for cell: Dictionary in cells:
		if int(cell.get("shortfall", 0)) > 0:
			n += 1
	return n


static func _sum_cell_field(cells: Array, field: String) -> int:
	var n := 0
	for cell: Dictionary in cells:
		n += int(cell.get(field, 0))
	return n


static func _count_pair_shortfalls(pairs: Array) -> int:
	var n := 0
	for pair_res: Dictionary in pairs:
		if int(pair_res.get("shortfall", 0)) > 0:
			n += 1
	return n


## 生产接缝守卫：未确认的弓冲突候选必须被 WeaponCarryover.select 拒绝，确认后才放行。
static func _production_bow_conflict_guard() -> Dictionary:
	var scatter_mark := {
		"id": "bow_scatter_shot_up", "kind": "bow", "effect": "mechanic.scatter_shot",
		"amount": 0.5, "claim_id": 1, "rarity": "rare", "source_contract_id": "bow_scatter_shot",
	}
	var rapid_contract := {
		"id": "bow_rapid_shot", "rarity": "rare", "mechanic_id": "rapid_shot",
		"params": {"shots_per_bonus": 4, "bonus_damage_scale": 1.0},
		"enhanced": {"bonus_damage_scale": 1.25},
		"mark": {
			"id": "bow_rapid_shot_up", "kind": "bow", "effect": "mechanic.rapid_shot",
			"amount": 0.5, "description": "快速射击",
		},
		"negative_mark": {
			"id": "bow_rapid_shot_down", "kind": "bow", "effect": "mechanic.rapid_shot",
			"amount": -0.5, "description": "攻击间隔延长",
		},
	}
	var preview := {
		"kept": [scatter_mark], "converted": [], "points": 8, "points_left": 8,
		"positive_marks": [scatter_mark], "negative_marks": [],
		"selected_marks": [scatter_mark], "next_claim_id": 2,
		"candidates": [{"contract": rapid_contract, "price": 4}],
	}
	var unconfirmed: Dictionary = WeaponCarryover.select(preview, ["bow_rapid_shot"], [])
	var confirmed: Dictionary = WeaponCarryover.select(
		preview, ["bow_rapid_shot"], ["bow_rapid_shot"]
	)
	return {
		"checked": true,
		"unconfirmed_rejected": unconfirmed.is_empty(),
		"confirmed_accepted": not confirmed.is_empty(),
	}


static func _simulate_floors_until_reselect(
	state: RunState, data: SimData, strategy: String, start_floor: int, target_fork_floor: int
) -> Dictionary:
	var all_boss_samples: Array = []
	for floor_idx in range(start_floor, target_fork_floor + 1):
		var floor_res := _simulate_single_floor(state, data, strategy, floor_idx)
		all_boss_samples.append_array(floor_res["boss_samples"])
		if not floor_res["reached_reselect"]:
			return {"reached_reselect": false, "boss_samples": all_boss_samples}
		if floor_idx < target_fork_floor:
			state.commit_weapon_reselect("")
	return {"reached_reselect": state.is_weapon_reselect_pending(), "boss_samples": all_boss_samples}


static func _simulate_single_floor(state: RunState, data: SimData, strategy: String, floor_idx: int) -> Dictionary:
	var boss_samples: Array = []
	var total_actual_damage := 0.0
	var total_combat_seconds := 0.0
	var total_barrier_absorbed := 0
	var total_healing_done := 0
	var died := false
	var boss_killed := false

	for node_idx in RouteGenerator.NODES_PER_FLOOR:
		var node := RouteGenerator.node_at(state.get_route(), floor_idx, node_idx)
		var node_type: String = node["type"]
		if not state.advance_to(floor_idx, node_idx, node_type):
			died = true
			break
		if node_type in RunState.COMBAT_NODE_TYPES:
			state.begin_battle()
			var battle := _simulate_battle(state, data, strategy, floor_idx, node_idx, node_type)
			total_actual_damage += float(battle["actual_damage"])
			total_combat_seconds += float(battle["seconds"])
			total_barrier_absorbed += int(battle["barrier_absorbed"])
			total_healing_done += int(battle["healing_done"])
			state.report_battle_result(battle["won"], battle["end_hp"], battle["end_last_stand"])

			if node_type == RouteGenerator.TYPE_BOSS:
				boss_killed = bool(battle["won"])
				boss_samples.append({
					"floor": floor_idx,
					"killed": boss_killed,
					"seconds": float(battle["seconds"]) if boss_killed else MAX_BOSS_SECONDS,
					"raw_seconds": float(battle["seconds"]),
					"actual_damage": float(battle["actual_damage"]),
				})
			if not battle["won"]:
				died = true
				break
			if node_type != RouteGenerator.TYPE_BOSS:
				var rng := RandomNumberGenerator.new()
				rng.seed = hash("%d:%d" % [state.seed_value, state.reward_index])
				var offered := ContractDraft.draw(data.catalog, state.pity_offset_permille, rng, state.weapon_id)
				state.apply_pity_update(ContractDraft.next_offset(state.pity_offset_permille, offered))
				_pick_and_claim_contract(state, data, offered, strategy, floor_idx, node_idx)
		else:
			state.begin_node_option()
			if node_type == RouteGenerator.TYPE_SHOP:
				_bot_shop(state, data, strategy, floor_idx, node_idx)
			elif node_type == RouteGenerator.TYPE_REST:
				_bot_rest(state, data, strategy, floor_idx, node_idx)
			elif node_type == RouteGenerator.TYPE_EVENT:
				_bot_event(state, strategy, floor_idx, node_idx)
			if state.is_run_defeated():
				died = true
				break

	# 死亡样本不剔除：同时记录标准木桩有效 DPS（死亡时按实伤/惩罚分母折算，永不除零）
	var benchmark := _evaluate_build_boss_benchmark(state, data, strategy, floor_idx)
	var floor_dps := total_actual_damage / maxf(1.0, total_combat_seconds + (12.0 if died else 0.0))
	return {
		"died": died,
		"boss_killed": boss_killed,
		"reached_reselect": (not died) and state.is_weapon_reselect_pending(),
		"effective_dps": float(benchmark["effective_dps"]),
		"floor_dps": floor_dps,
		"actual_damage": total_actual_damage,
		"combat_seconds": total_combat_seconds,
		"barrier_absorbed": total_barrier_absorbed,
		"healing_done": total_healing_done,
		"boss_samples": boss_samples,
	}


## 对接真实游戏数值与机制规则的离散事件战斗模型。
static func _simulate_battle(
	state: RunState, data: SimData, strategy: String, floor_idx: int, node_idx: int, node_type: String
) -> Dictionary:
	var kinds := RunController.battle_wave_kinds(state.seed_value, floor_idx, node_idx, node_type)
	var enemy_hp_each := int(RunController.ENEMY_MAX_HEALTH_BY_TYPE.get(node_type, 30))
	var contact_damage := RunController.battle_contact_damage(floor_idx, node_type)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:combat:%d:%d:%s" % [state.seed_value, floor_idx, node_idx, state.weapon_id])
	return _run_encounter(state, data, strategy, kinds, enemy_hp_each, contact_damage, rng, false, false, node_type)


static func _evaluate_build_boss_benchmark(
	state: RunState, data: SimData, strategy: String, floor_idx: int
) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:bench:%d" % [state.seed_value, floor_idx])
	var boss_hp := int(RunController.ENEMY_MAX_HEALTH_BY_TYPE[RouteGenerator.TYPE_BOSS])
	var res := _run_encounter(state, data, strategy, [Enemy.KIND_CHIMERA_BOSS], boss_hp, 15, rng, false, true, RouteGenerator.TYPE_BOSS)
	var secs := maxf(0.1, float(res["seconds"]))
	var eff_dps := float(res["actual_damage"]) / secs
	if not res["won"]:
		eff_dps = float(res["actual_damage"]) / maxf(secs, 20.0)
	return {"effective_dps": eff_dps, "seconds": secs, "won": res["won"]}


static func _run_encounter(
	state: RunState, data: SimData, strategy: String, kinds: Array, enemy_hp_each: int,
	contact_damage: int, rng: RandomNumberGenerator, ignore_player_death := false,
	start_full_hp := false, node_type := ""
) -> Dictionary:
	var marks := RunBuild.merge([], state.all_marks())
	var mults := RunBuild.multipliers(marks)
	var weapon := state.weapon_id
	var mechs := RunBuild.mechanic_parameters(marks, weapon)
	var target_count := kinds.size()

	# 玩家基础战斗属性（精确对齐 Player._refresh_effective_values）
	var base_attack := int(data.economy.get("base_attack_damage", 10))
	var supp_atk := 0.0
	var supp_crit := 0.0
	var supp_dr := 0.0
	for supp: Dictionary in state.active_supplements:
		match str(supp.get("effect", "")):
			"next_attack_damage": supp_atk += float(supp.get("amount", 0.0))
			"next_crit_chance": supp_crit += float(supp.get("amount", 0.0))
			"floor_damage_reduction": supp_dr += float(supp.get("amount", 0.0))
	supp_dr = clampf(supp_dr, 0.0, Player.MAX_SUPPLEMENT_DAMAGE_REDUCTION)

	var max_hp := state.effective_max_health()
	var hp := max_hp if start_full_hp else maxi(1, state.health)
	var last_stand := EconomyRules.last_stand_per_floor() if start_full_hp else state.last_stand_charges
	var desperate_active := state.has_benediction(RunState.BENEDICTION_DESPERATE_POWER) \
		and hp <= ceili(float(max_hp) * Player.DESPERATE_POWER_HEALTH_RATIO)
	var dmg_mult := clampf(float(mults.get("player.attack_damage", 1.0)) + supp_atk + (0.3 if desperate_active else 0.0), 0.0, RunBuild.MAX_MULTIPLIER)
	var base_dmg := maxi(1, roundi(float(base_attack) * dmg_mult))
	var crit_chance := clampf(float(mults.get("player.crit_chance", 1.0)) - 1.0 + supp_crit, 0.0, 1.0)
	var ant_mult := float(mults.get("player.attack_anticipation_ticks", 1.0))
	var rec_mult := float(mults.get("player.attack_recovery_ticks", 1.0))
	var box_mult := float(mults.get("player.attack_box", 1.0))
	var speed_mult := float(mults.get("player.max_speed", 1.0))
	var atk_move_mult := float(mults.get("player.attack_move_speed", 1.0))
	var invuln_mult := float(mults.get("player.invulnerability_ticks", 1.0))
	var single_cap := RunBuild.mechanic_damage_limit(base_dmg, RunBuild.MAX_MECHANIC_MULTIPLIER)

	var opening_guard := 1.0
	if state.has_benediction(RunState.BENEDICTION_OPENING_SURGE):
		opening_guard = float(ShopItems.benediction_effect(RunState.BENEDICTION_OPENING_SURGE).get("amount", 0.5))

	var is_boss := kinds.has(Enemy.KIND_CHIMERA_BOSS) or node_type == RouteGenerator.TYPE_BOSS
	var is_elite := kinds.has(Enemy.KIND_ELITE) or node_type == RouteGenerator.TYPE_ELITE
	var enemy_kind: String = str(kinds[0])
	# 与生产同源：Enemy._load_duration_scales() 返回已严格校验的抗性表。
	var res_scale := float(data.duration_scales.get(enemy_kind, 1.0))

	# 敌人生命列表
	var enemy_hps: Array[int] = []
	for _i in target_count:
		enemy_hps.append(enemy_hp_each)

	var barrier := 0
	var barrier_absorbed := 0
	var healing_done := 0
	var actual_damage := 0
	var elapsed_ticks := 0
	var max_ticks := int(MAX_BOSS_SECONDS * TICK_RATE)

	# 状态与机制计时器
	var staff_charge_hp := 0
	var staff_heat := 0
	var staff_lockout := 0
	var staff_interval := 12
	var snowball_ticks := 0
	var rapid_counter := 0
	var combo_haste_bonus := 0.0
	var petrify_ticks := 0
	var enemy_slow_ticks := 0
	var enemy_slow_ratio := 0.0
	var perm_slow_ratio := 0.0
	var burn_zones_left := 0
	var bleed_ticks_left := 0
	var bleed_dmg := 0
	var next_bleed_tick := 0
	var next_burn_tick := 0

	# 敌人攻击周期（Chaser ~95 tick, Plant ~180 tick, Elite ~140 tick, Boss ~115 tick）
	var base_enemy_interval := 115 if is_boss else (130 if is_elite else 110)
	var next_enemy_tick := 75 if is_boss else 65
	var first_hit_guard := state.has_benediction(RunState.BENEDICTION_OPENING_SURGE)

	# 策略操控参数
	var skill_perfect := 0.77 if strategy == "random" else (0.725 if strategy == "greedy" else 0.755)
	var skill_air := 0.24 if strategy == "random" else (0.34 if strategy == "greedy" else 0.37)
	var skill_rear := 0.38 if strategy == "random" else (0.64 if strategy == "greedy" else 0.76)
	var db_cancel_prob := 0.14 if strategy == "random" else (0.03 if strategy == "greedy" else 0.01)

	while elapsed_ticks < max_ticks:
		var alive_indices := _alive_indices(enemy_hps)
		if alive_indices.is_empty():
			break

		var cycle_ticks := 20
		var cycle_dmg_list: Array[int] = [] # 每项为对某存活敌人的单次 attack_id 总伤害

		if weapon == "longsword":
			var windup_scale := float(mechs.get("-heavy_slash", {}).get("windup_scale", 1.0))
			var rec_scale := float(mechs.get("-guard_barrier", {}).get("recovery_scale", 1.0))
			var ant := maxi(1, roundi(4.0 * ant_mult))
			var windup := maxi(1, floori(ant * windup_scale) if windup_scale < 1.0 else roundi(ant * windup_scale))
			var rec := maxi(1, roundi(maxi(1, roundi(8.0 * rec_mult)) * rec_scale))
			var hitstop := HitStopTable.DEFAULT_MEDIUM_TICKS
			var uptime := 0.402 if is_boss else (0.534 if is_elite else 0.686)
			uptime += clampf((box_mult - 1.0) * 0.05 + (speed_mult - 1.0) * 0.05 + (atk_move_mult - 1.0) * 0.04, -0.03, 0.01)
			if mechs.has("-heavy_slash"):
				uptime *= 0.855
			if petrify_ticks > 0:
				uptime += 0.15
			uptime = clampf(uptime, 0.30, 0.90)
			cycle_ticks = roundi(float(windup + 5 + rec + hitstop) / uptime)

			if mechs.has("guard_barrier"):
				barrier += int(mechs["guard_barrier"]["barrier_hp"])

			var scale := float(mechs.get("heavy_slash", {}).get("damage_scale", 1.0))
			scale *= float(mechs.get("-blade_wave", {}).get("melee_damage_scale", 1.0))
			scale *= float(mechs.get("-bleeding_slash", {}).get("first_hit_scale", 1.0))
			var pre_crit := mini(maxi(1, roundi(float(base_dmg) * scale)), single_cap)
			if mechs.has("blade_wave"):
				var wave_bonus := base_dmg if mechs.has("-blade_wave") else roundi(float(base_dmg) * 0.12)
				pre_crit = mini(pre_crit + wave_bonus, single_cap)
			var is_crit := rng.randf() < crit_chance
			var dmg := roundi(float(pre_crit) * CRIT_MULT) if is_crit else pre_crit
			cycle_dmg_list.append(dmg)
			# 剑气可能顺带打到第 2 个目标
			if alive_indices.size() > 1 and (mechs.has("blade_wave") or box_mult > 1.05):
				cycle_dmg_list.append(base_dmg if mechs.has("blade_wave") else dmg)
			if mechs.has("bleeding_slash"):
				bleed_dmg = int(mechs["bleeding_slash"]["bleed_damage"])
				bleed_ticks_left = int(mechs["bleeding_slash"]["bleed_ticks"])
				if next_bleed_tick <= elapsed_ticks:
					next_bleed_tick = elapsed_ticks + 30

		elif weapon == "dual_blades":
			var db_dmg := maxi(1, roundi(float(base_dmg) * 0.5))
			var haste_scale := 1.0 - combo_haste_bonus
			var s1_ticks := maxi(1, roundi(2.0 * haste_scale)) + 3 + maxi(1, roundi(6.0 * haste_scale)) + HitStopTable.DEFAULT_LIGHT_TICKS
			var cancelled := rng.randf() < db_cancel_prob
			var s2_ticks := 0
			if not cancelled:
				s2_ticks = 2 + 3 + 6 + HitStopTable.DEFAULT_LIGHT_TICKS
			var uptime := 0.456 if is_boss else (0.552 if is_elite else 0.692)
			uptime += clampf((speed_mult - 1.0) * 0.10 + (box_mult - 1.0) * 0.08 + (atk_move_mult - 1.0) * 0.06, -0.06, 0.08)
			if petrify_ticks > 0:
				uptime += 0.14
			uptime = clampf(uptime, 0.32, 0.90)
			cycle_ticks = roundi(float(s1_ticks + s2_ticks) / uptime)

			var rear := rng.randf() < clampf(skill_rear + (speed_mult - 1.0) * 0.2, 0.15, 0.75)
			var crit_bonus := float(mechs.get("backstab", {}).get("crit_ratio", 0.0)) if rear else 0.0
			var front_scale := 1.0 if rear else float(mechs.get("-backstab", {}).get("front_damage_scale", 1.0))

			# 第一斩
			var d1_pre := mini(maxi(1, roundi(float(db_dmg) * front_scale)), single_cap)
			var d1 := roundi(float(d1_pre) * CRIT_MULT) if rng.randf() < clampf(crit_chance + crit_bonus, 0.0, 1.0) else d1_pre
			cycle_dmg_list.append(d1)

			# 第二斩
			if not cancelled:
				var airborne := rng.randf() < skill_air
				var s2_scale := front_scale
				if mechs.has("aerial_followup") or mechs.has("-aerial_followup"):
					s2_scale *= float(mechs.get("aerial_followup", {}).get("air_damage_scale", 1.0)) if airborne \
						else float(mechs.get("-aerial_followup", {}).get("ground_damage_scale", 1.0))
				var d2_pre := mini(maxi(1, roundi(float(db_dmg) * s2_scale)), single_cap)
				var d2 := roundi(float(d2_pre) * CRIT_MULT) if rng.randf() < clampf(crit_chance + crit_bonus, 0.0, 1.0) else d2_pre
				# 用负号合并到同一目标或在下面逐个结算
				cycle_dmg_list[0] += d2
				if mechs.has("combo_haste"):
					combo_haste_bonus = float(mechs["combo_haste"]["haste_ratio"])
				if mechs.has("shadow_leech"):
					# 与生产一致：吸血按目标 actual_hp_loss 结算（扣掉过量溢出伤害）。
					var actual_loss := 0
					if not alive_indices.is_empty():
						var target_hp := enemy_hps[alive_indices[0]]
						var first_loss := mini(d1, target_hp)
						var second_loss := mini(d2, maxi(0, target_hp - first_loss))
						actual_loss = first_loss + second_loss
					var leech := roundi(float(actual_loss) * float(mechs["shadow_leech"]["heal_ratio"]))
					if leech > 0 and hp < max_hp:
						var gained := mini(max_hp - hp, leech)
						hp += gained
						healing_done += gained
			else:
				combo_haste_bonus = 0.0
				if mechs.has("-shadow_leech"):
					var miss_cost := int(mechs["-shadow_leech"]["miss_hp"])
					hp = maxi(1 if last_stand > 0 else 0, hp - miss_cost)
					if hp == 1 and last_stand > 0:
						last_stand -= 1

		elif weapon == "bow":
			var allows_charge := not mechs.has("-rapid_shot")
			var uptime := 0.875 if is_boss else (0.90 if is_elite else 0.922)
			if mechs.has("-heavy_shot"):
				uptime *= 0.865
			if mechs.has("-bloom_shot"):
				uptime *= 0.95
			uptime = clampf(uptime + (speed_mult - 1.0) * 0.06, 0.65, 0.97)

			if not allows_charge:
				var tap_interval := ceili(7.0 * float(mechs.get("-scatter_shot", {}).get("light_interval_scale", 1.0))) + HitStopTable.DEFAULT_MEDIUM_TICKS
				cycle_ticks = roundi(float(tap_interval) / uptime)
				var light_scale := 0.2 * float(mechs.get("-repeat_shot", {}).get("light_damage_scale", 1.0))
				var total_pre := float(base_dmg) * light_scale
				if mechs.has("rapid_shot"):
					rapid_counter += 1
					if rapid_counter % int(mechs["rapid_shot"]["shots_per_bonus"]) == 0:
						total_pre += float(base_dmg) * light_scale * float(mechs["rapid_shot"]["bonus_damage_scale"])
				var pre_crit := mini(maxi(1, roundi(total_pre)), single_cap)
				var dmg := roundi(float(pre_crit) * CRIT_MULT) if rng.randf() < crit_chance else pre_crit
				cycle_dmg_list.append(dmg)
			else:
				var rate := float(mechs.get("heavy_shot", {}).get("charge_rate_scale", 1.0))
				var roll := rng.randf()
				var shot_kind := "overload"
				# 复用生产常量：58 tick 蓄力 + 30 tick 过载窗；伤害倍率同样取生产值。
				var raw_charge_ticks := float(WeaponActions.BOW_CHARGE_TICKS + WeaponActions.BOW_OVERLOAD_TICKS) / rate
				var shot_scale := WeaponActions.BOW_OVERLOAD_DAMAGE_SCALE
				var charge_progress := 0.5
				if roll < skill_perfect:
					shot_kind = "perfect"
					var perfect_mid := 0.5 * (WeaponActions.BOW_PERFECT_START + WeaponActions.BOW_PERFECT_END)
					raw_charge_ticks = (perfect_mid * float(WeaponActions.BOW_CHARGE_TICKS)) / rate
					shot_scale = WeaponActions.BOW_PERFECT_DAMAGE_SCALE
				elif roll < skill_perfect + (1.0 - skill_perfect) * 0.72:
					shot_kind = "charge"
					raw_charge_ticks = (charge_progress * float(WeaponActions.BOW_CHARGE_TICKS)) / rate
					shot_scale = lerpf(
						WeaponActions.BOW_CHARGE_DAMAGE_SCALE_MIN,
						WeaponActions.BOW_CHARGE_DAMAGE_SCALE_MAX, charge_progress
					)
				cycle_ticks = roundi((raw_charge_ticks + float(HitStopTable.DEFAULT_MEDIUM_TICKS)) / uptime)

				var airborne := rng.randf() < skill_air
				var sky_scale := 1.0
				if mechs.has("sky_shot") or mechs.has("-sky_shot"):
					sky_scale = float(mechs.get("sky_shot", {}).get("air_damage_scale", 1.0)) if airborne \
						else float(mechs.get("-sky_shot", {}).get("ground_damage_scale", 1.0))
				var heavy_scale := float(mechs.get("heavy_shot", {}).get("perfect_damage_scale", 1.0)) if shot_kind == "perfect" else 1.0
				var per_arrow := float(base_dmg) * shot_scale * sky_scale * heavy_scale

				var arrows := 1
				if shot_kind == "perfect" and mechs.has("scatter_shot"):
					arrows = int(mechs["scatter_shot"]["arrow_count"])
					# 对单一目标仅部分散射箭命中（约 1.30 根），多怪时多根分别命中
					if target_count == 1:
						arrows = 2 if rng.randf() < 0.30 else 1
				if mechs.has("rapid_shot"):
					rapid_counter += 1
					if rapid_counter % int(mechs["rapid_shot"]["shots_per_bonus"]) == 0:
						arrows += 1
				var pre_crit := mini(maxi(1, roundi(per_arrow)), single_cap)
				if mechs.has("repeat_shot"):
					var rep: Dictionary = mechs["repeat_shot"]
					var rep_dmg := roundi(float(maxi(1, roundi(per_arrow * float(rep["repeat_damage_scale"]))) * int(rep["repeat_count"])) * 0.72)
					pre_crit = mini(pre_crit + rep_dmg, single_cap)
				# 同一目标单次攻击（多段/溢出合计）机制总伤硬顶：每目标独立预算，暴击另乘。
				var budgets := {}
				var first_target_damage := 0
				for a_idx in arrows:
					var target_idx := a_idx if a_idx < alive_indices.size() else 0
					if not budgets.has(target_idx):
						budgets[target_idx] = single_cap
					var per_pre := mini(pre_crit, int(budgets[target_idx]))
					budgets[target_idx] = int(budgets[target_idx]) - per_pre
					var arrow_dmg := roundi(float(per_pre) * CRIT_MULT) if rng.randf() < crit_chance else per_pre
					if a_idx < alive_indices.size():
						cycle_dmg_list.append(arrow_dmg)
					elif not cycle_dmg_list.is_empty():
						cycle_dmg_list[0] += arrow_dmg
					if target_idx == 0:
						first_target_damage += arrow_dmg
				if shot_kind == "perfect" and mechs.has("bloom_shot"):
					var heal_amt := roundi(
						float(mini(first_target_damage, enemy_hps[alive_indices[0]])) \
						* float(mechs["bloom_shot"]["heal_ratio"])
					)
					if heal_amt > 0 and hp < max_hp:
						var gained := mini(max_hp - hp, heal_amt)
						hp += gained
						healing_done += gained

		elif weapon == "staff":
			var uptime := 0.862 if is_boss else 0.900
			if mechs.has("-sweeping_ray"):
				uptime *= 0.91
			if mechs.has("-super_beam"):
				uptime *= 0.90
			uptime = clampf(uptime + (speed_mult - 1.0) * 0.08, 0.65, 0.96)

			# 判断本周期策略：若持有冰之长枪/寒流且无长按独占形态，按点按流转；否则按长按优先级
			var use_tap := (mechs.has("ice_lance") or (mechs.has("cold_current") and not mechs.has("sweeping_ray") and not mechs.has("super_beam"))) \
				and (snowball_ticks > 0 or not mechs.has("accelerando"))

			if use_tap:
				var interval_scale := float(mechs.get("-electrodynamics", {}).get("interval_scale", 1.0))
				var tap_ticks := ceili(12.0 * interval_scale) + HitStopTable.DEFAULT_MEDIUM_TICKS
				cycle_ticks = roundi(float(tap_ticks) / (uptime * (0.86 if snowball_ticks > 0 else 1.0)))
				var ice: Dictionary = mechs.get("ice_lance", {})
				if not ice.is_empty() and snowball_ticks == 0 and staff_charge_hp >= int(ice["charge_hp"]):
					staff_charge_hp = 0
					snowball_ticks = int(ice["window_ticks"])
				var orb_scale := WeaponActions.STAFF_ORB_DAMAGE_SCALE * (float(ice["snowball_damage_scale"]) if snowball_ticks > 0 else 1.0)
				if snowball_ticks > 0:
					perm_slow_ratio = maxf(perm_slow_ratio, float(ice["permanent_slow_ratio"]))
				var pre_crit := mini(maxi(1, roundi(float(base_dmg) * orb_scale)), single_cap)
				var dmg := roundi(float(pre_crit) * CRIT_MULT) if rng.randf() < crit_chance else pre_crit
				var hits_count := mini(int(mechs.get("electrodynamics", {}).get("max_targets", 1)), alive_indices.size())
				if snowball_ticks > 0:
					hits_count = alive_indices.size()
				for t_idx in hits_count:
					cycle_dmg_list.append(dmg)
				var actual_first := mini(dmg, enemy_hps[alive_indices[0]])
				if not ice.is_empty() and snowball_ticks == 0:
					staff_charge_hp = mini(int(ice["charge_hp"]), staff_charge_hp + actual_first)
				if mechs.has("cold_current"):
					barrier += roundi(float(actual_first) * float(mechs["cold_current"]["barrier_ratio"]))
				if mechs.has("electrodynamics"):
					enemy_slow_ticks = maxi(enemy_slow_ticks, roundi(float(mechs["electrodynamics"]["slow_ticks"]) * res_scale))
					enemy_slow_ratio = maxf(enemy_slow_ratio, float(mechs["electrodynamics"]["slow_ratio"]))
			else:
				# 长按优先级：1. 就绪一次性大招（super_beam / petrification）
				if mechs.has("super_beam") and staff_charge_hp >= int(mechs["super_beam"]["charge_hp"]):
					staff_charge_hp = 0
					var beam: Dictionary = mechs["super_beam"]
					var beam_scale := float(beam["beam_damage_scale"])
					if barrier > 0 and mechs.has("hailstorm"):
						beam_scale *= float(mechs["hailstorm"]["shielded_damage_scale"])
					var dmg := mini(maxi(1, roundi(float(base_dmg) * beam_scale)), single_cap)
					dmg = roundi(float(dmg) * CRIT_MULT) if rng.randf() < crit_chance else dmg
					cycle_ticks = roundi((16.0 + float(HitStopTable.DEFAULT_MEDIUM_TICKS)) / (uptime * 0.91))
					for _t in alive_indices.size():
						cycle_dmg_list.append(dmg)
				elif mechs.has("petrification") and staff_charge_hp >= int(mechs["petrification"]["charge_hp"]):
					staff_charge_hp = 0
					petrify_ticks = maxi(petrify_ticks, roundi(float(mechs["petrification"]["petrify_ticks"]) * res_scale))
					cycle_ticks = 14
				elif mechs.has("time_distortion"):
					# 交替展开延异视阈清弹与短按输出
					var td: Dictionary = mechs["time_distortion"]
					var hold_t := roundi(float(td["charge_ticks"]) * 0.78)
					cycle_ticks = hold_t + 24
					enemy_slow_ticks = maxi(enemy_slow_ticks, 30)
					enemy_slow_ratio = maxf(enemy_slow_ratio, 0.35)
					var pre_crit := mini(maxi(1, roundi(float(base_dmg) * 0.6)), single_cap)
					var dmg := roundi(float(pre_crit) * CRIT_MULT) if rng.randf() < crit_chance else pre_crit
					cycle_dmg_list.append(dmg)
				elif mechs.has("sweeping_ray"):
					var ray: Dictionary = mechs["sweeping_ray"]
					var pulse_t := int(ray["pulse_interval_ticks"]) + HitStopTable.DEFAULT_MEDIUM_TICKS + 2
					cycle_ticks = roundi(float(pulse_t) / (uptime * 0.905))
					var ray_scale := float(ray["pulse_damage_scale"])
					if barrier > 0 and mechs.has("hailstorm"):
						ray_scale *= float(mechs["hailstorm"]["shielded_damage_scale"])
					var dmg := mini(maxi(1, roundi(float(base_dmg) * ray_scale)), single_cap)
					dmg = roundi(float(dmg) * CRIT_MULT) if rng.randf() < crit_chance else dmg
					for _t in alive_indices.size():
						cycle_dmg_list.append(dmg)
				else:
					# 基础长按法球 + accelerando + electrodynamics
					var overheat: Dictionary = mechs.get("accelerando", mechs.get("-accelerando", {}))
					if staff_lockout > 0:
						cycle_ticks = staff_lockout
						staff_lockout = 0
						staff_heat = 0
						staff_interval = 12
					else:
						if mechs.has("accelerando"):
							staff_interval = maxi(int(mechs["accelerando"]["min_interval_ticks"]), staff_interval - int(mechs["accelerando"]["speed_step_ticks"]))
						var eff_interval := ceili(float(staff_interval) * float(mechs.get("-electrodynamics", {}).get("interval_scale", 1.0)))
						cycle_ticks = roundi(float(eff_interval + HitStopTable.DEFAULT_MEDIUM_TICKS) / uptime)
						if mechs.has("-accelerando"):
							staff_heat += eff_interval
							if staff_heat >= int(overheat["heat_limit_ticks"]):
								staff_lockout = int(overheat["lockout_ticks"])
						var orb_scale := WeaponActions.STAFF_ORB_DAMAGE_SCALE
						if barrier > 0 and mechs.has("hailstorm"):
							orb_scale *= float(mechs["hailstorm"]["shielded_damage_scale"])
						var pre_crit := mini(maxi(1, roundi(float(base_dmg) * orb_scale)), single_cap)
						var dmg := roundi(float(pre_crit) * CRIT_MULT) if rng.randf() < crit_chance else pre_crit
						var hits_count := mini(int(mechs.get("electrodynamics", {}).get("max_targets", 1)), alive_indices.size())
						for t_idx in hits_count:
							cycle_dmg_list.append(dmg)
						var actual_first := mini(dmg, enemy_hps[alive_indices[0]])
						for cid in ["super_beam", "petrification"]:
							if mechs.has(cid):
								staff_charge_hp = mini(int(mechs[cid]["charge_hp"]), staff_charge_hp + actual_first)
						if mechs.has("electrodynamics"):
							enemy_slow_ticks = maxi(enemy_slow_ticks, roundi(float(mechs["electrodynamics"]["slow_ticks"]) * res_scale))
							enemy_slow_ratio = maxf(enemy_slow_ratio, float(mechs["electrodynamics"]["slow_ratio"]))

		# 结算本周期伤害到敌人
		for i in mini(cycle_dmg_list.size(), alive_indices.size()):
			var target_idx := alive_indices[i]
			var dealt := mini(cycle_dmg_list[i], enemy_hps[target_idx])
			enemy_hps[target_idx] -= dealt
			actual_damage += dealt
			if enemy_hps[target_idx] == 0:
				if mechs.has("bloodfire"):
					burn_zones_left += 1
					if next_burn_tick <= elapsed_ticks:
						next_burn_tick = elapsed_ticks + int(mechs["bloodfire"]["burn_interval_ticks"])
				if barrier == 0 and mechs.has("-hailstorm"):
					var self_cost := int(mechs["-hailstorm"]["unshielded_kill_hp"])
					if not ignore_player_death:
						if last_stand > 0 and hp - self_cost <= 0:
							last_stand -= 1
							hp = 1
						else:
							hp = maxi(0, hp - self_cost)

		# 推进周期时间与持续效果（流血 / 灼烧 / 石化 / 减速 / 冰之长枪窗口）
		elapsed_ticks += cycle_ticks
		if snowball_ticks > 0:
			snowball_ticks = maxi(0, snowball_ticks - cycle_ticks)
		if petrify_ticks > 0:
			petrify_ticks = maxi(0, petrify_ticks - cycle_ticks)
		if enemy_slow_ticks > 0:
			enemy_slow_ticks = maxi(0, enemy_slow_ticks - cycle_ticks)
			if enemy_slow_ticks == 0:
				enemy_slow_ratio = 0.0

		if bleed_ticks_left > 0:
			while next_bleed_tick <= elapsed_ticks and bleed_ticks_left > 0:
				var alive := _alive_indices(enemy_hps)
				if alive.is_empty():
					break
				var b_dealt := mini(bleed_dmg, enemy_hps[alive[0]])
				enemy_hps[alive[0]] -= b_dealt
				actual_damage += b_dealt
				bleed_ticks_left -= 30
				next_bleed_tick += 30

		if burn_zones_left > 0 and mechs.has("bloodfire"):
			var bf: Dictionary = mechs["bloodfire"]
			while next_burn_tick <= elapsed_ticks:
				var alive := _alive_indices(enemy_hps)
				if alive.is_empty():
					break
				for idx in alive:
					var f_dealt := mini(int(bf["burn_damage"]), enemy_hps[idx])
					enemy_hps[idx] -= f_dealt
					actual_damage += f_dealt
				next_burn_tick += int(bf["burn_interval_ticks"])

		# 敌人反击与玩家躲避/承伤（受石化、减速、移速、无敌帧影响）
		if not ignore_player_death and not _alive_indices(enemy_hps).is_empty():
			var eff_slow := maxf(perm_slow_ratio, enemy_slow_ratio)
			var enemy_cadence := roundi(float(base_enemy_interval) * (1.0 + eff_slow * 0.45))
			while next_enemy_tick <= elapsed_ticks and hp > 0:
				next_enemy_tick += enemy_cadence
				# 石化只冻结移动，不取消已起手动作/Boss 阶段行为；这里不再跳过整段敌人行为。
				# 玩家躲避率随移速、策略和远程距离提高
				var base_dodge := 0.75 if weapon in ["bow", "staff"] else (0.66 if weapon == "longsword" else 0.645)
				if weapon == "dual_blades":
					base_dodge += 0.06 # 起跳取消
				if mechs.has("time_distortion"):
					base_dodge += 0.14
				base_dodge += (speed_mult - 1.0) * 0.25 + (invuln_mult - 1.0) * 0.12
				if strategy == "random":
					base_dodge -= 0.08
				elif strategy == "tag_optimal":
					base_dodge += 0.06
				base_dodge = clampf(base_dodge, 0.30, 0.94)
				if rng.randf() >= base_dodge:
					var incoming := contact_damage
					if supp_dr > 0.0:
						incoming = maxi(1, roundi(float(incoming) * (1.0 - supp_dr)))
					if first_hit_guard:
						incoming = maxi(1, roundi(float(incoming) * opening_guard))
						first_hit_guard = false
					incoming += int(mechs.get("-bloodfire", {}).get("extra_damage", 0))
					var absorbed := mini(barrier, incoming)
					barrier -= absorbed
					barrier_absorbed += absorbed
					var rem := incoming - absorbed
					if rem > 0:
						if last_stand > 0 and hp - rem <= 0:
							last_stand -= 1
							hp = 1
						else:
							hp = maxi(0, hp - rem)
					if hp == 0:
						break
		if hp <= 0 and not ignore_player_death:
			break

	var won := _alive_indices(enemy_hps).is_empty() and (ignore_player_death or hp > 0)
	return {
		"won": won,
		"seconds": float(elapsed_ticks) / TICK_RATE,
		"actual_damage": actual_damage,
		"end_hp": hp,
		"end_last_stand": last_stand,
		"barrier_absorbed": barrier_absorbed,
		"healing_done": healing_done,
	}


static func _alive_indices(hps: Array[int]) -> Array[int]:
	var alive: Array[int] = []
	for i in hps.size():
		if hps[i] > 0:
			alive.append(i)
	return alive


static func _pick_and_claim_contract(
	state: RunState, data: SimData, offered: Array, strategy: String, floor_idx: int, node_idx: int
) -> void:
	if offered.is_empty():
		return
	var chosen_idx := 0
	if strategy == "random":
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%d:bot_draft:%d:%d" % [state.seed_value, floor_idx, node_idx])
		chosen_idx = rng.randi_range(0, offered.size() - 1)
	else:
		var best_score := -INF
		for i in offered.size():
			var sc := _score_contract(state, data, offered[i], strategy)
			if sc > best_score:
				best_score = sc
				chosen_idx = i
	state.claim_contract_reward(state.pending_reward_id(), offered[chosen_idx], true)


static func _bot_shop(state: RunState, data: SimData, strategy: String, floor_idx: int, node_idx: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:bot_shop:%d:%d" % [state.seed_value, floor_idx, node_idx])
	if strategy == "random":
		if state.shop_can_purify() and rng.randf() < 0.5:
			state.commit_shop_purify(0)
		for idx in state.shop_slots().size():
			if state.can_buy_shop_slot(idx) and rng.randf() < 0.5:
				state.commit_shop_purchase(idx, true)
		state.commit_node_leave()
		return

	# greedy / tag_optimal: 先净化严重负面，再买高收益契约/赐福/急需回血
	if state.shop_can_purify():
		var best_neg := -1
		var best_pen := 0.0
		for i in state.negative_marks.size():
			var neg: Dictionary = state.negative_marks[i]
			var pen := _negative_severity(state.weapon_id, neg)
			if pen > best_pen:
				best_pen = pen
				best_neg = i
		if best_neg >= 0 and (best_pen >= 0.15 or state.currency >= state.current_shop_purify_price() + 45):
			state.commit_shop_purify(best_neg)

	var slots := state.shop_slots()
	for _pass in 2:
		var best_idx := -1
		var best_val := 0.0
		for idx in slots.size():
			if not state.can_buy_shop_slot(idx):
				continue
			var entry: Dictionary = slots[idx]
			var val := _score_shop_entry(state, data, entry, strategy)
			if val > best_val:
				best_val = val
				best_idx = idx
		if best_idx >= 0:
			state.commit_shop_purchase(best_idx, true)
		else:
			break
	state.commit_node_leave()


static func _bot_rest(state: RunState, data: SimData, strategy: String, floor_idx: int, node_idx: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:bot_rest:%d:%d" % [state.seed_value, floor_idx, node_idx])
	var max_hp := state.effective_max_health()
	var heal_threshold := 0.70 if strategy == "random" else (0.55 if strategy == "greedy" else 0.45)

	if state.health < roundi(float(max_hp) * heal_threshold):
		state.commit_rest_heal()
	if state.is_node_option_pending():
		var opts := state.rest_enhance_options()
		if not opts.is_empty():
			var chosen := 0
			if strategy == "random":
				chosen = rng.randi_range(0, opts.size() - 1)
			else:
				var best_sc := -INF
				for i in opts.size():
					var sc := _score_contract(state, data, opts[i]["contract"], strategy)
					if sc > best_sc:
						best_sc = sc
						chosen = i
			state.commit_rest_enhance(opts[chosen]["index"])
	if state.is_node_option_pending():
		state.commit_node_leave()


static func _bot_event(state: RunState, strategy: String, floor_idx: int, node_idx: int) -> void:
	var free_idx := state.event_free_choice_index()
	if strategy == "random":
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%d:bot_event:%d:%d" % [state.seed_value, floor_idx, node_idx])
		var choices := state.event_choices()
		var safe: Array[int] = []
		for i in choices.size():
			if state.event_choice_block_reason(choices[i]).is_empty() and not state.event_choice_is_lethal(choices[i]):
				safe.append(i)
		if not safe.is_empty():
			state.submit_event_choice(safe[rng.randi_range(0, safe.size() - 1)])
			return
	if free_idx >= 0:
		state.submit_event_choice(free_idx)


static func _choose_reselect_candidates(
	state: RunState, preview: Dictionary, strategy: String, seed_value: int, fork_floor: int
) -> Dictionary:
	var candidates: Array = preview.get("candidates", [])
	var points_left := int(preview.get("points", 0))
	if candidates.is_empty() or points_left <= 0:
		return {"ids": [], "confirmed": []}

	if strategy == "random":
		var rng := RandomNumberGenerator.new()
		rng.seed = hash("%d:bot_reselect:%d" % [seed_value, fork_floor])
		var order: Array = range(candidates.size())
		for i in order.size():
			var j := rng.randi_range(i, order.size() - 1)
			var tmp: int = order[i]
			order[i] = order[j]
			order[j] = tmp
		var ids: Array[String] = []
		var confirmed: Array[String] = []
		for idx: int in order:
			var id: String = candidates[idx]["contract"]["id"]
			var prop := ids.duplicate()
			prop.append(id)
			var conf := confirmed.duplicate()
			conf.append(id)
			if not WeaponCarryover.select(preview, prop, conf).is_empty():
				ids = prop
				confirmed = conf
		return {"ids": ids, "confirmed": confirmed}

	# greedy / tag_optimal：先轻量预筛出得分最高的可行子集，再只调一次 WeaponCarryover.select() 验证。
	var best_ids: Array[String] = []
	var best_conf: Array[String] = []
	var best_score := 0.0
	var count := candidates.size()
	var held_positive: Array = preview.get("positive_marks", [])
	var cand_prices: Array[int] = []
	var cand_groups: Array[String] = []
	var cand_scores: Array[float] = []
	var cand_unchanged: Array[bool] = []
	var cand_ids: Array[String] = []
	for cand: Dictionary in candidates:
		var contract: Dictionary = cand["contract"]
		cand_ids.append(str(contract["id"]))
		cand_prices.append(int(cand["price"]))
		cand_groups.append(str(contract.get("exclusive_group", "")))
		cand_unchanged.append(ShopInventory.contract_is_value_unchanged(contract, held_positive))
		var sc := _score_mark_value(contract["mark"], strategy, str(preview.get("weapon_id", "")), held_positive)
		var neg: Variant = contract.get("negative_mark")
		if neg is Dictionary:
			sc -= _negative_severity(str(contract["mark"].get("kind", "")), neg) * 1.5
		cand_scores.append(sc)

	for mask in range(1, 1 << count):
		var cost := 0
		var score := 0.0
		var groups := {}
		var ok := true
		for i in count:
			if (mask & (1 << i)) == 0:
				continue
			if cand_unchanged[i]:
				ok = false
				break
			cost += cand_prices[i]
			if cost > points_left:
				ok = false
				break
			var grp := cand_groups[i]
			if not grp.is_empty():
				if groups.has(grp):
					ok = false
					break
				groups[grp] = true
			score += cand_scores[i]
		if not ok or score <= best_score:
			continue
		var prop: Array[String] = []
		var conf: Array[String] = []
		var sim_pos: Array = preview.get("positive_marks", []).duplicate(true)
		var sim_neg: Array = preview.get("negative_marks", []).duplicate(true)
		var has_conflict := false
		for i in count:
			if (mask & (1 << i)) != 0:
				var c: Dictionary = candidates[i]["contract"]
				if not ContractSelection.bow_conflicts(c, sim_pos, sim_neg).is_empty():
					has_conflict = true
					break
				prop.append(cand_ids[i])
				conf.append(cand_ids[i])
				sim_pos.append(c["mark"])
				if c.get("negative_mark") is Dictionary:
					sim_neg.append(c["negative_mark"])
		if has_conflict:
			continue
		if not WeaponCarryover.select(preview, prop, conf).is_empty():
			best_score = score
			best_ids = prop
			best_conf = conf
	return {"ids": best_ids, "confirmed": best_conf}


static func _score_draft_delta(
	state: RunState, preview: Dictionary, draft: Dictionary, strategy: String
) -> float:
	var total := 0.0
	var before_ids := {}
	for m: Dictionary in preview["positive_marks"]:
		before_ids[m.get("source_contract_id", m["id"])] = true
	for m: Dictionary in draft["positive_marks"]:
		var key := str(m.get("source_contract_id", m["id"]))
		if not before_ids.has(key):
			total += _score_mark_value(m, strategy, state.weapon_id, preview["positive_marks"])
	for m: Dictionary in draft["negative_marks"]:
		total -= _negative_severity(str(m.get("kind", "")), m) * 1.5
	return total


static func _score_mark_value(
	mark: Dictionary, strategy: String, weapon_id := "", held_positive: Array = []
) -> float:
	var effect := str(mark.get("effect", ""))
	var amount := float(mark.get("amount", 0.0))
	var w := weapon_id if not weapon_id.is_empty() else str(mark.get("kind", ""))
	match effect:
		"player.attack_damage": return amount * 12.0
		"player.crit_chance": return amount * 8.0
		"player.attack_anticipation_ticks", "player.attack_recovery_ticks":
			return absf(amount) * 5.0 if w == "longsword" else 0.05
		"player.attack_box":
			return amount * 3.5 if w in ["longsword", "dual_blades"] else 0.05
		"player.max_health": return amount * 3.0
		"player.max_speed", "player.attack_move_speed": return amount * 2.5
	if effect.begins_with("mechanic."):
		var mech := effect.trim_prefix("mechanic.")
		var base := 2.0
		if strategy == "tag_optimal":
			if mech in ["heavy_slash", "blade_wave", "backstab", "aerial_followup", "combo_haste", "heavy_shot", "repeat_shot", "sky_shot", "scatter_shot", "super_beam", "sweeping_ray", "accelerando", "ice_lance"]:
				base = 3.2
			elif mech in ["bleeding_slash"]:
				base = 1.1
		if w == "staff":
			var has_ray_or_beam := false
			var has_ice := false
			for hm: Dictionary in held_positive:
				var he := str(hm.get("effect", ""))
				if he in ["mechanic.sweeping_ray", "mechanic.super_beam", "mechanic.accelerando"]:
					has_ray_or_beam = true
				elif he == "mechanic.ice_lance":
					has_ice = true
			if mech == "time_distortion":
				return 0.2
			if has_ray_or_beam and mech in ["petrification", "ice_lance"]:
				return 0.2
			if has_ice and mech in ["sweeping_ray", "super_beam", "accelerando"]:
				return 0.2
		return base
	return 1.0


static func _score_contract(state: RunState, _data: SimData, contract: Dictionary, strategy: String) -> float:
	if ShopInventory.contract_is_value_unchanged(contract, state.positive_marks):
		return -10.0
	var score := _score_mark_value(contract["mark"], strategy, state.weapon_id, state.positive_marks)
	var neg: Variant = contract.get("negative_mark")
	if neg is Dictionary:
		score -= _negative_severity(state.weapon_id, neg) * 1.4
	if not ContractSelection.bow_conflicts(contract, state.positive_marks, state.negative_marks).is_empty():
		score -= 4.0
	if not ContractSelection.replacements(contract, state.positive_marks).is_empty():
		score -= 0.8
	return score


static func _score_shop_entry(state: RunState, data: SimData, entry: Dictionary, strategy: String) -> float:
	match str(entry.get("category", "")):
		ShopInventory.CATEGORY_CONTRACT:
			return _score_contract(state, data, entry["contract"], strategy)
		ShopInventory.CATEGORY_BENEDICTION:
			return 2.8
		ShopInventory.CATEGORY_SUPPLEMENT:
			var item: Dictionary = entry["item"]
			if item["effect"]["type"] == "heal":
				return 3.5 if state.health < state.effective_max_health() * 0.6 else 0.2
			return 1.2
	return 0.0


static func _negative_severity(weapon_id: String, neg: Dictionary) -> float:
	var effect := str(neg.get("effect", ""))
	if effect.begins_with("mechanic."):
		var mech := effect.trim_prefix("mechanic.")
		if mech == "rapid_shot" and weapon_id == "bow":
			return 2.2
		if mech in ["bloodfire", "hailstorm"]:
			return 0.9
		if mech in ["bleeding_slash", "guard_barrier"]:
			return 0.75
		if mech in ["electrodynamics", "accelerando", "sweeping_ray", "super_beam", "time_distortion"]:
			return 0.45
		return 0.35
	return absf(float(neg.get("amount", 0.0))) * 4.5


static func _other_weapons(weapon: String) -> Array[String]:
	var out: Array[String] = []
	for w: String in WEAPONS:
		if w != weapon:
			out.append(w)
	return out


static func _aggregate_post_samples(
	weapon: String, strategy: String, decision: String, fork_floor: int,
	samples: Array, baseline_samples: Array, prefix_attempts: int, prefix_deaths: int
) -> Dictionary:
	var dps_vals: Array[float] = []
	var kill_times: Array[float] = []
	var killed_times: Array[float] = []
	var death_count := 0
	var non_kill_count := 0
	var barrier_sum := 0
	var heal_sum := 0

	for s: Dictionary in samples:
		dps_vals.append(float(s["effective_dps"]))
		if bool(s["died"]):
			death_count += 1
		if not bool(s["boss_killed"]):
			non_kill_count += 1
		barrier_sum += int(s["barrier_absorbed"])
		heal_sum += int(s["healing_done"])
		for b: Dictionary in s["boss_samples"]:
			kill_times.append(float(b["seconds"]))
			if bool(b["killed"]):
				killed_times.append(float(b["raw_seconds"]))

	var ratio_stats := _paired_ratio_stats(samples, baseline_samples)
	var n := samples.size()
	return {
		"weapon": weapon,
		"strategy": strategy,
		"decision": decision,
		"fork_floor": fork_floor,
		"samples": n,
		"prefix_attempts": prefix_attempts,
		"prefix_deaths": prefix_deaths,
		"prefix_survival_rate": float(n) / maxf(1.0, float(prefix_attempts)),
		"death_count": death_count,
		"non_kill_count": non_kill_count,
		"non_kill_rate": float(non_kill_count) / maxf(1.0, float(n)),
		"mean_effective_dps": _mean(dps_vals),
		"mean_kill_seconds": _mean(kill_times),
		"median_kill_seconds": _percentile(kill_times, 0.50),
		"p90_kill_seconds": _percentile(kill_times, 0.90),
		"killed_median_seconds": _percentile(killed_times, 0.50),
		"mean_barrier_absorbed": float(barrier_sum) / maxf(1.0, float(n)),
		"mean_healing_done": float(heal_sum) / maxf(1.0, float(n)),
		"ratio_vs_no_swap": ratio_stats["mean_ratio"],
		"paired_ratio_p10": ratio_stats["p10"],
		"paired_ratio_p50": ratio_stats["p50"],
		"paired_ratio_p90": ratio_stats["p90"],
	}


static func _paired_ratio_stats(samples: Array, baseline: Array) -> Dictionary:
	var n := mini(samples.size(), baseline.size())
	if n == 0:
		return {"mean_ratio": 0.0, "p10": 0.0, "p50": 0.0, "p90": 0.0, "samples": 0}
	var sum_a := 0.0
	var sum_b := 0.0
	var ratios: Array[float] = []
	for i in n:
		var a := float(samples[i]["effective_dps"])
		var b := float(baseline[i]["effective_dps"])
		sum_a += a
		sum_b += b
		if b > 0.0:
			ratios.append(a / b)
	return {
		"mean_ratio": sum_a / sum_b if sum_b > 0.0 else 0.0,
		"p10": _percentile(ratios, 0.10),
		"p50": _percentile(ratios, 0.50),
		"p90": _percentile(ratios, 0.90),
		"samples": n,
	}


static func _summarize_boss_samples(samples: Array) -> Dictionary:
	var times: Array[float] = []
	var killed := 0
	for s: Dictionary in samples:
		times.append(float(s["seconds"]))
		if bool(s["killed"]):
			killed += 1
	var n := samples.size()
	return {
		"samples": n,
		"killed": killed,
		"non_kill_count": n - killed,
		"non_kill_rate": float(n - killed) / maxf(1.0, float(n)),
		"mean_seconds": _mean(times),
		"median_seconds": _percentile(times, 0.50),
		"p90_seconds": _percentile(times, 0.90),
	}


static func _evaluate_assertions(
	paired_matrix: Dictionary, arbitrage_matrix: Dictionary,
	boss_comparison: Dictionary, runs_per_cell: int, formal: bool,
) -> Dictionary:
	# 0) 完整性：少样本/空值/提交失败/缺冲突守卫一律失败；formal 以下不构成验收。
	# 分目标样本下限随档位缩放：正式 500 时每个方向 ≥ floor(500/3)-1；筛查档只要求 ≥1。
	var required_direction_samples := maxi(1, int(float(runs_per_cell) / 3.0) - 1)
	# Boss 同种子共同击杀样本下限：正式 500 时 ≥ 50，筛查档按比例缩小。
	var required_common_seeds := maxi(1, int(float(runs_per_cell) / 10.0))
	var integrity_failures: Array = []
	for cell: Dictionary in paired_matrix["cells"]:
		var cell_samples := int(cell.get("samples", 0))
		if cell_samples < runs_per_cell:
			integrity_failures.append({
				"kind": "under_sampled_cell", "weapon": cell["weapon"],
				"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
				"decision": cell["decision"], "samples": cell_samples, "required": runs_per_cell,
			})
		var invalid := int(cell.get("invalid_pairs", 0))
		if invalid > 0:
			integrity_failures.append({
				"kind": "invalid_pairs", "weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "decision": cell["decision"], "invalid": invalid,
			})
	for pair_res: Dictionary in arbitrage_matrix["pairs"]:
		var pair_samples := int(pair_res.get("samples", 0))
		if pair_samples < runs_per_cell:
			integrity_failures.append({
				"kind": "under_sampled_arbitrage", "pair": pair_res["pair"],
				"strategy": pair_res["strategy"], "samples": pair_samples, "required": runs_per_cell,
			})
	var guard: Dictionary = arbitrage_matrix.get("conflict_guard", {})
	if not bool(guard.get("checked", false)) or not bool(guard.get("unconfirmed_rejected", false)) \
			or not bool(guard.get("confirmed_accepted", false)):
		integrity_failures.append({"kind": "bow_conflict_guard", "guard": guard})

	# 1) 换/不换：混合均值 + 分目标方向 + 安全缓冲。
	var swap_failures: Array = []
	var direction_failures: Array = []
	var safety_failures: Array = []
	for cell: Dictionary in paired_matrix["cells"]:
		if cell["decision"] != "swap":
			continue
		var ratio := float(cell["ratio_vs_no_swap"])
		if ratio < RATIO_MIN or ratio > RATIO_MAX:
			swap_failures.append({
				"weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "ratio": ratio,
			})
		if ratio < SAFETY_RATIO_MIN or ratio > SAFETY_RATIO_MAX:
			safety_failures.append({
				"kind": "mixed", "weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "ratio": ratio,
			})
		var directions: Dictionary = cell.get("directions", {})
		for target: String in directions.keys():
			var direction: Dictionary = directions[target]
			var direction_ratio := float(direction.get("mean_ratio", 0.0))
			var direction_samples := int(direction.get("samples", 0))
			if direction_samples < required_direction_samples:
				integrity_failures.append({
					"kind": "under_sampled_direction", "weapon": cell["weapon"],
					"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
					"target": target, "samples": direction_samples,
					"required": required_direction_samples,
				})
				continue
			if direction_ratio < RATIO_MIN or direction_ratio > RATIO_MAX:
				direction_failures.append({
					"weapon": cell["weapon"], "strategy": cell["strategy"],
					"fork_floor": cell["fork_floor"], "target": target,
					"ratio": direction_ratio, "samples": direction_samples,
				})
			if direction_ratio < SAFETY_RATIO_MIN or direction_ratio > SAFETY_RATIO_MAX:
				safety_failures.append({
					"kind": "direction", "weapon": cell["weapon"], "strategy": cell["strategy"],
					"fork_floor": cell["fork_floor"], "target": target,
					"ratio": direction_ratio, "samples": direction_samples,
				})

	# 2) Boss：同种子同策略同层同投入对照；Boss 前死亡/未击杀/中断单列。
	var floor_checks := {}
	var boss_failures: Array = []
	for floor_idx: int in ASSERTED_BOSS_FLOORS:
		var interval: Dictionary = FLOOR_TARGET_INTERVALS[floor_idx]
		var min_s := float(interval["min"])
		var max_s := float(interval["max"])
		var per_strategy := {}
		var floor_ok := true
		for strategy: String in STRATEGIES:
			var comparison: Dictionary = boss_comparison.get(strategy, {}).get(floor_idx, {})
			var common := int(comparison.get("common_killed_seeds", 0))
			var medians: Dictionary = comparison.get("killed_medians", {})
			var samples: Dictionary = comparison.get("killed_samples", {})
			var strategy_ok := common >= required_common_seeds
			if not strategy_ok:
				floor_ok = false
				boss_failures.append({
					"floor": floor_idx, "strategy": strategy,
					"reason": "insufficient_common_killed_seeds",
					"common_killed_seeds": common, "required": required_common_seeds,
				})
			for weapon: String in WEAPONS:
				var median := float(medians.get(weapon, -1.0))
				if median < 0.0 or median < min_s or median > max_s:
					strategy_ok = false
					floor_ok = false
					boss_failures.append({
						"floor": floor_idx, "strategy": strategy, "weapon": weapon,
						"median": median, "interval": [min_s, max_s],
						"samples": int(samples.get(weapon, 0)),
					})
			per_strategy[strategy] = {
				"passed": strategy_ok, "common_killed_seeds": common,
				"killed_medians": medians, "killed_samples": samples,
				"per_weapon": comparison.get("per_weapon", {}),
			}
		var spread := (max_s / min_s) if min_s > 0.0 else INF
		if spread > BOSS_INTERVAL_MAX_WIDTH_RATIO:
			floor_ok = false
			boss_failures.append({"floor": floor_idx, "reason": "interval_too_wide", "spread": spread})
		floor_checks[floor_idx] = {
			"target_interval": [min_s, max_s], "source": interval.get("source", ""),
			"per_strategy": per_strategy, "width_ratio": spread, "passed": floor_ok,
		}
	# 第 2/3 层 Boss 内容尚未实装：只报告代理诊断，不参与硬断言。
	var proxy_floors := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		if floor_idx in ASSERTED_BOSS_FLOORS:
			continue
		var proxy := {}
		for weapon: String in WEAPONS:
			proxy[weapon] = paired_matrix["floor_boss_metrics"][floor_idx][weapon]
		proxy_floors[floor_idx] = {
			"asserted": false, "source": FLOOR_TARGET_INTERVALS[floor_idx].get("source", ""),
			"per_weapon": proxy,
		}

	# 3) 套利：三种策略全覆盖；界面数 ≤1 由生产接缝回归覆盖，不再用提交布尔映射。
	var arb_failures: Array = []
	for pair_res: Dictionary in arbitrage_matrix["pairs"]:
		if not bool(pair_res["passed"]):
			arb_failures.append({
				"pair": pair_res["pair"], "strategy": pair_res["strategy"],
				"ratio_vs_upper": float(pair_res.get("ratio_vs_upper", 0.0)),
				"samples": int(pair_res.get("samples", 0)),
				"invariant_failures": int(pair_res.get("invariant_failures", 0)),
			})

	var a0 := integrity_failures.is_empty()
	var a1 := swap_failures.is_empty()
	var a1d := direction_failures.is_empty()
	var a1s := safety_failures.is_empty()
	var a2 := boss_failures.is_empty()
	var a3 := arb_failures.is_empty()
	return {
		"assertion_0_integrity": {"passed": a0, "failures": integrity_failures},
		"assertion_1_swap_ratio_090_110": {"passed": a1, "failures": swap_failures},
		"assertion_1_direction_band": {
			"passed": a1d, "failures": direction_failures,
			"min_samples": required_direction_samples,
		},
		"assertion_1_safety_buffer_093_107": {
			"passed": a1s, "failures": safety_failures,
			"interval": [SAFETY_RATIO_MIN, SAFETY_RATIO_MAX],
		},
		"assertion_2_boss_same_seed_interval": {
			"passed": a2, "floors": floor_checks, "failures": boss_failures,
			"asserted_floors": ASSERTED_BOSS_FLOORS, "proxy_floors": proxy_floors,
			"note": "同种子/同策略/同层/同节点数对照；Boss 前死亡、未击杀、中断均在 boss_comparison.per_weapon 单列",
		},
		"assertion_3_arbitrage_only": {
			"passed": a3, "failures": arb_failures,
			"note": "界面数 ≤1 由 tests/test_weapon_reselect.gd 的生产接缝回归覆盖",
		},
		"all_passed": a0 and a1 and a1d and a1s and a2 and a3,
	}


static func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for v in values:
		total += v
	return total / float(values.size())


static func _percentile(values: Array[float], q: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	var idx := clampi(roundi(q * float(sorted.size() - 1)), 0, sorted.size() - 1)
	return sorted[idx]


static func _write_reports(output_dir: String, report: Dictionary) -> void:
	var abs_dir := ProjectSettings.globalize_path("res://" + output_dir) if not output_dir.begins_with("res://") and not output_dir.contains(":") else ProjectSettings.globalize_path(output_dir)
	DirAccess.make_dir_recursive_absolute(abs_dir)

	var json_path := abs_dir.path_join("balance_report.json")
	var jf := FileAccess.open(json_path, FileAccess.WRITE)
	if jf != null:
		jf.store_string(JSON.stringify(report, "\t"))
		jf.close()

	var md_path := abs_dir.path_join("balance_summary.md")
	var mf := FileAccess.open(md_path, FileAccess.WRITE)
	if mf != null:
		mf.store_string(_format_markdown_summary(report))
		mf.close()


static func _format_markdown_summary(report: Dictionary) -> String:
	var meta: Dictionary = report["meta"]
	var assertions: Dictionary = report["assertions"]
	var a0: Dictionary = assertions["assertion_0_integrity"]
	var a1: Dictionary = assertions["assertion_1_swap_ratio_090_110"]
	var a1d: Dictionary = assertions["assertion_1_direction_band"]
	var a1s: Dictionary = assertions["assertion_1_safety_buffer_093_107"]
	var a2: Dictionary = assertions["assertion_2_boss_same_seed_interval"]
	var a3: Dictionary = assertions["assertion_3_arbitrage_only"]
	var lines: Array[String] = [
		"# 阶段 4 蒙特卡洛平衡模拟报告",
		"",
		"- 层级：`%s`（formal_acceptance=%s）" % [meta["tier"], str(meta["formal_acceptance"])],
		"- main 基线：`%s`" % meta["main_baseline_sha"],
		"- 候选 SHA：`%s`（dirty=%s）" % [meta["candidate_sha"], str(meta["dirty"])],
		"- 模型指纹：`%s`" % meta["model_fingerprint"],
		"- 数据哈希：`%s`" % meta["data_hash"],
		"- 每单元样本数：`%d`（基础矩阵总计 `%d` 局，套利矩阵总计 `%d` 局）" % [
			meta["runs_per_cell"], meta["total_paired_runs"], meta["total_arbitrage_runs"],
		],
		"- 耗时：`%d ms`" % meta["elapsed_ms"],
		"- 总结论：**%s**" % report["verdict"],
		"",
		"## 断言",
		"- 完整性（每单元 ≥`%d` 有效配对、无无效提交、弓冲突守卫）：**%s**（失败 `%d`）" % [
			meta["runs_per_cell"], "PASS" if a0["passed"] else "FAIL", a0["failures"].size(),
		],
		"- 断言 1 混合（`0.90–1.10`）：**%s**（越界 `%d`）" % [
			"PASS" if a1["passed"] else "FAIL", a1["failures"].size(),
		],
		"- 断言 1 分目标（`0.90–1.10`）：**%s**（越界 `%d`）" % [
			"PASS" if a1d["passed"] else "FAIL", a1d["failures"].size(),
		],
		"- 安全缓冲（`0.93–1.07`，混合+分目标）：**%s**（越界 `%d`）" % [
			"PASS" if a1s["passed"] else "FAIL", a1s["failures"].size(),
		],
		"- 断言 2 Boss 同种子区间：**%s**（失败 `%d`）" % [
			"PASS" if a2["passed"] else "FAIL", a2["failures"].size(),
		],
		"- 断言 3 套利（三策略、无界面数伪计数）：**%s**（失败 `%d`；界面数 ≤1 由生产接缝回归覆盖）" % [
			"PASS" if a3["passed"] else "FAIL", a3["failures"].size(),
		],
		"",
		"## Boss 同种子同投入对照",
		"",
		"| 层 | 策略 | 武器 | 共同击杀种子 | 中位(s) | 目标区间 | Boss前死亡 | 未击杀 | 中断 |",
		"|---|---|---|---|---|---|---|---|---|",
	]
	for floor_idx: int in a2["asserted_floors"]:
		var floor_check: Dictionary = a2["floors"][floor_idx]
		var interval: Array = floor_check["target_interval"]
		var interval_str := "[%.1f, %.1f]" % [interval[0], interval[1]]
		for strategy: String in STRATEGIES:
			var strategy_check: Dictionary = floor_check["per_strategy"][strategy]
			for weapon: String in WEAPONS:
				var trajectory: Dictionary = strategy_check["per_weapon"].get(weapon, {})
				var median := float(strategy_check["killed_medians"].get(weapon, -1.0))
				lines.append("| %d | %s | %s | %d | %.2f | %s | %d | %d | %d |" % [
					floor_idx + 1, strategy, weapon, int(strategy_check["common_killed_seeds"]),
					median, interval_str, int(trajectory.get("pre_boss_death", 0)),
					int(trajectory.get("boss_not_killed", 0)), int(trajectory.get("interrupted", 0)),
				])
	lines.append_array(["", "## 分目标换/不换比值（`0.90–1.10`）", "",
		"| 武器 | 策略 | 分叉层 | 目标 | 比值 | 样本 | 结论 |", "|---|---|---|---|---|---|---|"])
	for cell: Dictionary in report["cells"]:
		if cell["decision"] != "swap":
			continue
		var directions: Dictionary = cell.get("directions", {})
		for target: String in directions.keys():
			var direction: Dictionary = directions[target]
			var ratio := float(direction.get("mean_ratio", 0.0))
			lines.append("| %s | %s | %d | %s | %.4f | %d | %s |" % [
				cell["weapon"], cell["strategy"], int(cell["fork_floor"]) + 1, target,
				ratio, int(direction.get("samples", 0)),
				"PASS" if ratio >= RATIO_MIN and ratio <= RATIO_MAX else "FAIL",
			])
	lines.append_array([
		"", "## 48 单元配对矩阵摘要", "",
		"| 武器 | 策略 | 分叉层 | 决策 | 有效配对 | 偏离请求 | 无效提交 | 有效DPS | 中位时长 | P90 | 未击杀率 | 死亡数 | 换/不换比值 |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|---|",
	])
	for cell: Dictionary in report["cells"]:
		lines.append("| %s | %s | %d | %s | %d | %d | %d | %.2f | %.2f | %.2f | %.2f%% | %d | %.4f |" % [
			cell["weapon"], cell["strategy"], int(cell["fork_floor"]) + 1, cell["decision"],
			int(cell.get("valid_pairs", 0)), int(cell.get("shortfall", 0)),
			int(cell.get("invalid_pairs", 0)), cell["mean_effective_dps"],
			cell["median_kill_seconds"], cell["p90_kill_seconds"],
			float(cell["non_kill_rate"]) * 100.0, cell["death_count"], cell["ratio_vs_no_swap"],
		])
	lines.append_array([
		"", "## A->B->A 套利对抗（三策略）", "",
		"| 策略 | 路径 | 样本 | A->A->A | A->B->B | A->A->B | A->B->A | 比上限 | 结论 |",
		"|---|---|---|---|---|---|---|---|---|",
	])
	for pair_res: Dictionary in report["arbitrage_pairs"]:
		lines.append("| %s | %s | %d | %.2f | %.2f | %.2f | %.2f | %.4f | %s |" % [
			pair_res["strategy"], pair_res["pair"], pair_res["samples"],
			pair_res["mean_dps_aaa"], pair_res["mean_dps_abb"], pair_res["mean_dps_aab"],
			pair_res["mean_dps_aba"], pair_res["ratio_vs_upper"],
			"PASS" if pair_res["passed"] else "FAIL",
		])
	if not a0["failures"].is_empty():
		lines.append_array(["", "## 完整性问题（前 40 条）", ""])
		for failure: Dictionary in a0["failures"].slice(0, 40):
			lines.append("- `%s`" % JSON.stringify(failure))
	return "\n".join(lines) + "\n"


static func _print_console_summary(report: Dictionary, output_dir: String) -> void:
	var meta: Dictionary = report["meta"]
	var assertions: Dictionary = report["assertions"]
	print("BALANCE_TIER=%s formal=%s runs_per_cell=%d cells=%d pairs=%d elapsed_ms=%d" % [
		meta["tier"], str(meta["formal_acceptance"]), int(meta["runs_per_cell"]),
		report["cells"].size(), report["arbitrage_pairs"].size(), int(meta["elapsed_ms"]),
	])
	print("BALANCE_VERDICT=%s gate_passed=%s candidate=%s dirty=%s" % [
		report["verdict"], str(report["gate_passed"]), str(meta["candidate_sha"]).substr(0, 12),
		str(meta["dirty"]),
	])
	print("BALANCE_ASSERT a0_integrity=%s a1_mixed=%s a1_direction=%s a1_safety=%s a2_boss=%s a3_arbitrage=%s" % [
		str(assertions["assertion_0_integrity"]["passed"]),
		str(assertions["assertion_1_swap_ratio_090_110"]["passed"]),
		str(assertions["assertion_1_direction_band"]["passed"]),
		str(assertions["assertion_1_safety_buffer_093_107"]["passed"]),
		str(assertions["assertion_2_boss_same_seed_interval"]["passed"]),
		str(assertions["assertion_3_arbitrage_only"]["passed"]),
	])
	var boss_floor: Dictionary = assertions["assertion_2_boss_same_seed_interval"]["floors"].get(0, {})
	var first_strategy: Dictionary = boss_floor.get("per_strategy", {}).get(STRATEGIES[0], {})
	print("BALANCE_BOSS floor1_common_killed=%d medians=%s" % [
		int(first_strategy.get("common_killed_seeds", 0)),
		JSON.stringify(first_strategy.get("killed_medians", {})),
	])
	print("BALANCE_REPORT dir=%s" % output_dir)
