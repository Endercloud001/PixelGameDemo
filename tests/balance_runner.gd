extends SceneTree

## 无头纯 GDScript 蒙特卡洛平衡筛查工具（含阶段 5 / Issue #88 战斗代理）。
##
## 正式复查按报告中的分方向估计、套利、货币与分母逐项验收。
## 用法：
##   godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=3 --compact
##   godot --headless --path . --script res://tests/balance_runner.gd -- --runs-per-cell=60 --output=reports/balance-screening/
## 退出码：0 = 诊断完成且参考带内；1 = 诊断完成但发现参考带越界；2 = 工具/证据错误。

const WEAPONS: Array[String] = ["longsword", "dual_blades", "bow", "staff"]
const STRATEGIES: Array[String] = ["random", "greedy", "tag_optimal"]
const FORK_FLOORS: Array[int] = [0, 1]

## #88 换武器强度参考带；关单还需逐项核验分母、套利与货币。
const REFERENCE_RATIO_MIN := 0.90
const REFERENCE_RATIO_MAX := 1.10
## 调参前置缓冲（仅报告，供后续数值收口时避免贴边）。
const PREBUFFER_RATIO_MIN := 0.93
const PREBUFFER_RATIO_MAX := 1.07
const MAX_BOSS_SECONDS := 120.0
const BOSS_INTERVAL_MAX_WIDTH_RATIO := 1.65
const TICK_RATE := 60.0
const CRIT_MULT := Player.CRIT_DAMAGE_MULTIPLIER
const OVERFLOW_COEFF := 0.6
const FULL_POOL_BONUS := 0.35
const RobotBossEncounter := preload("res://scripts/rooms/robot_boss_encounter.gd")

## 固定种子队列档位：quick（≤5）秒级回归；screening（<500）；large-screening（≥500）。
## 队列是固定种子数，不按成功数补抽；死亡/未击杀/中断保留为分母。
const QUICK_QUEUE_MAX := 5
const LARGE_QUEUE_SIZE := 500
## 合理上界：超过即拒绝（防止误传超大值拖死本机/CI）。
const MAX_QUEUE_SIZE := 2000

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

## 同源指纹：决定筛查结论的生产依赖；缺失文件必须显式失败（EVIDENCE_ERROR）。
const MODEL_FILES: Array[String] = [
	"res://tests/balance_runner.gd",
	"res://scripts/combat/weapon_actions.gd",
	"res://scripts/combat/room_combat.gd",
	"res://scripts/combat/hit_stop_table.gd",
	"res://scripts/build/run_build.gd",
	"res://scripts/build/contract_draft.gd",
	"res://scripts/actors/player.gd",
	"res://scripts/actors/enemy.gd",
	"res://scripts/actors/enemy_profile.gd",
	"res://scripts/actors/enemy_wave_catalog.gd",
	"res://scripts/rooms/robot_boss_encounter.gd",
	"res://scripts/rooms/room.gd",
	"res://scripts/run/run_state.gd",
	"res://scripts/run/route_generator.gd",
	"res://scripts/run/run_controller.gd",
	"res://scripts/run/shop_inventory.gd",
	"res://scripts/build/weapon_carryover.gd",
	"res://scripts/build/contract_selection.gd",
	"res://scripts/data/economy_rules.gd",
	"res://scripts/data/shop_rules.gd",
	"res://scripts/data/shop_items.gd",
	"res://scripts/data/event_catalog.gd",
]

## 已知模型近似：只标注、不改变生产玩法；完整证据见 reports/。
const MODEL_LIMITATIONS: Array[Dictionary] = [
	{
		"id": "time_distortion_short_tap_proxy",
		"note": "生产延异视阈只影响敌弹；DPS 代理按真实可执行短按输出（短按倍率/节奏），关闭基础长按加成，不模拟敌弹",
	},
	{
		"id": "floor_2_3_boss_proxy",
		"note": "第 2/3 层读取生产家族与 Boss 波次，机器人按三批依次结算并继承玩家生命、锁血和屏障。用首个存活敌人的攻击节奏代表当批威胁，换批重置攻击计时；忽略退场动画、Boss 多攻击并行与走位",
	},
	{
		"id": "stage_5_targeting_proxy",
		"note": "横扫与爆裂按同波次次要存活目标近似半径内目标，无几何/墙体/弹道池仿真。换武器比较沿用固定单 Boss 木桩，路线实战另计",
	},
]

## Boss 时长只作诊断参考。后两层按目录血量和代理的基础武器周期给出宽参考区间。
const BOSS_REFERENCE_INTERVALS := {
	0: {"min": 55.0, "max": 90.0, "source": "spec-candidate (floor-1)"},
	1: {"min": 4.0, "max": 16.0, "source": "proxy-diagnostic (fantasy beast / three robot batches)"},
	2: {"min": 4.0, "max": 16.0, "source": "proxy-diagnostic (humanoid)"},
}
const BOSS_PROXY_FLOORS: Array[int] = [1, 2]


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
	## 生产依赖 path -> SHA-256（缺失为 "missing"）。
	var dependencies: Dictionary = {}
	var missing_dependencies: Array = []
	var missing_data: Array = []
	var model_fingerprint: String = ""
	var valid: bool = false


func _initialize() -> void:
	var args := _parse_cli_args()
	if not bool(args["ok"]):
		print("BALANCE_CLI_ERROR reason=%s" % str(args["error"]))
		quit(2)
		return
	var report := run_simulation(
		int(args["runs_per_cell"]), str(args["output"]), true,
		bool(args["compact"]), str(args["baseline_sha"])
	)
	var status := str(report.get("status", "EVIDENCE_ERROR"))
	if status == "DIAGNOSTIC_IN_BAND" or status == "DIAGNOSTIC_NO_ESTIMATE":
		quit(0)
	elif status == "DIAGNOSTIC_OUT_OF_BAND":
		quit(1)
	else:
		quit(2)


static func _parse_cli_args() -> Dictionary:
	var runs_per_cell := LARGE_QUEUE_SIZE
	var output := ""
	var compact := false
	var baseline_sha := ""
	var error := ""
	var raw_args := PackedStringArray()
	raw_args.append_array(OS.get_cmdline_user_args())
	raw_args.append_array(OS.get_cmdline_args())
	for arg: String in raw_args:
		if arg == "--runs-per-cell":
			if error.is_empty():
				error = "runs_per_cell_missing_value"
		elif arg.begins_with("--runs-per-cell="):
			var parsed := _parse_queue_size(arg.trim_prefix("--runs-per-cell="))
			if not bool(parsed["ok"]):
				if error.is_empty():
					error = str(parsed["error"])
			else:
				runs_per_cell = int(parsed["value"])
		elif arg.begins_with("--output="):
			output = arg.trim_prefix("--output=").strip_edges()
		elif arg == "--compact":
			compact = true
		elif arg.begins_with("--baseline-sha="):
			baseline_sha = arg.trim_prefix("--baseline-sha=").strip_edges().to_lower()
			if not _valid_sha(baseline_sha):
				if error.is_empty():
					error = "baseline_sha_invalid"
	if not error.is_empty():
		return {
			"ok": false, "error": error, "runs_per_cell": runs_per_cell,
			"output": output, "compact": compact, "baseline_sha": baseline_sha,
		}
	if output.is_empty():
		output = "reports/balance-%s/" % _utc_timestamp()
	if not output.ends_with("/"):
		output += "/"
	return {
		"ok": true, "error": "", "runs_per_cell": runs_per_cell,
		"output": output, "compact": compact, "baseline_sha": baseline_sha,
	}


static func _parse_queue_size(text: String) -> Dictionary:
	var value := text.strip_edges()
	if not value.is_valid_int():
		return {"ok": false, "error": "runs_per_cell_not_integer", "value": 0}
	var parsed := int(value)
	if parsed < 1:
		return {"ok": false, "error": "runs_per_cell_below_one", "value": parsed}
	if parsed > MAX_QUEUE_SIZE:
		return {"ok": false, "error": "runs_per_cell_above_max", "value": parsed}
	return {"ok": true, "error": "", "value": parsed}


static func _utc_timestamp() -> String:
	var dt := Time.get_datetime_dict_from_system(true)
	return "%04d%02d%02dT%02d%02d%02dZ" % [
		dt["year"], dt["month"], dt["day"], dt["hour"], dt["minute"], dt["second"]
	]


static func load_sim_data() -> SimData:
	var data := SimData.new()
	# 缺失输入必须可检测：先记录数据/生产依赖缺失清单，再走生产严格校验加载。
	for path: String in DATA_FILES:
		if not FileAccess.file_exists(path):
			data.missing_data.append(path)
	data.dependencies = _model_dependencies()
	for path: String in data.dependencies.keys():
		if str(data.dependencies[path]) == "missing":
			data.missing_dependencies.append(path)
	data.model_fingerprint = _fingerprint_from_dependencies(data.dependencies)
	if not data.missing_data.is_empty() or not data.missing_dependencies.is_empty():
		return data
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
	data.valid = true
	return data


static func _sha256_text(text: String) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(text.to_utf8_buffer())
	return ctx.finish().hex_encode()


static func _model_dependencies() -> Dictionary:
	var dependencies := {}
	for path: String in MODEL_FILES:
		if FileAccess.file_exists(path):
			dependencies[path] = _sha256_text(FileAccess.get_file_as_string(path))
		else:
			dependencies[path] = "missing"
	return dependencies


static func _fingerprint_from_dependencies(dependencies: Dictionary) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var paths := dependencies.keys()
	paths.sort()
	for path: String in paths:
		ctx.update(path.to_utf8_buffer())
		ctx.update(str(dependencies[path]).to_utf8_buffer())
		ctx.update("\n".to_utf8_buffer())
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


static func _valid_sha(text: String) -> bool:
	var value := text.strip_edges().to_lower()
	return value.length() == 40 and value.is_valid_hex_number()


static func _sha_from_output(lines: Array) -> String:
	# CI 的 git 可能把警告写进输出；逐行找 40 位 SHA，而不是只取第一行。
	for line: Variant in lines:
		var token := str(line).strip_edges().to_lower()
		if _valid_sha(token):
			return token
	return "unknown"


static func _git_ref_sha(ref: String) -> String:
	var output := []
	var code := OS.execute("git", ["rev-parse", "--verify", "%s^{commit}" % ref], output, true)
	var sha := _sha_from_output(output) if code == 0 else "unknown"
	if _valid_sha(sha):
		return sha
	# 兼容 detached/受限 CI：普通 rev-parse 仍可能给出可验证 SHA。
	output = []
	code = OS.execute("git", ["rev-parse", ref], output, true)
	if code == 0:
		sha = _sha_from_output(output)
		if _valid_sha(sha):
			return sha
	return "unknown"


static func _git_head_sha() -> String:
	var sha := _git_ref_sha("HEAD")
	if _valid_sha(sha):
		return sha
	# CI 检出可能没有可供 Godot 子进程使用的 .git；GITHUB_SHA 是同一提交的可验证回退。
	var env_sha := OS.get_environment("GITHUB_SHA").strip_edges().to_lower()
	if _valid_sha(env_sha):
		return env_sha
	return "unknown"


static func _commit_exists(sha: String) -> bool:
	if not _valid_sha(sha):
		return false
	var output := []
	return OS.execute("git", ["cat-file", "-e", "%s^{commit}" % sha], output, false) == 0


## 基线优先用可证明的 Git 引用；允许显式传 --baseline-sha 并验证；
## 本地无 main/origin-main 时返回 unresolved（CI 干净检出仍可运行，只是证据缺基线）。
static func _resolve_baseline(explicit_sha: String) -> Dictionary:
	if not explicit_sha.is_empty():
		if not _valid_sha(explicit_sha) or not _commit_exists(explicit_sha):
			return {"sha": explicit_sha, "source": "explicit", "valid": false}
		return {"sha": explicit_sha, "source": "explicit", "valid": true}
	for ref: String in ["origin/main", "main"]:
		var sha := _git_ref_sha(ref)
		if _valid_sha(sha):
			return {"sha": sha, "source": ref, "valid": true}
	return {"sha": "unknown", "source": "unresolved", "valid": true}


static func _git_dirty() -> bool:
	var output := []
	var code := OS.execute("git", ["status", "--porcelain"], output, false)
	if code != 0:
		return true
	for line: String in output:
		if not line.strip_edges().is_empty():
			return true
	return false


static func _seed_plan(queue_size: int) -> Dictionary:
	var paired: Array = []
	for strategy: String in STRATEGIES:
		for fork_floor: int in FORK_FLOORS:
			var start := 30000 + STRATEGIES.find(strategy) * 100000 + fork_floor * 50000
			paired.append({
				"strategy": strategy, "fork_floor": fork_floor,
				"start": start, "end": start + queue_size - 1,
			})
	var arbitrage: Array = []
	for strategy: String in STRATEGIES:
		for weapon_a: String in WEAPONS:
			for weapon_b: String in _other_weapons(weapon_a):
				var start := 8000000 + STRATEGIES.find(strategy) * 1000000 \
					+ WEAPONS.find(weapon_a) * 100000 + WEAPONS.find(weapon_b) * 10000
				arbitrage.append({
					"strategy": strategy, "weapon_a": weapon_a, "weapon_b": weapon_b,
					"start": start, "end": start + queue_size - 1,
				})
	return {
		"queue_size": queue_size,
		"paired_rule": "base=30000+strategy_index*100000+fork*50000；seeds=base..base+queue_size-1",
		"arbitrage_rule": "base=8000000+strategy_index*1000000+weapon_a_index*100000+weapon_b_index*10000；seeds=base..base+queue_size-1",
		"paired": paired,
		"arbitrage": arbitrage,
	}


## 供 CLI 与 gdUnit4 回归测试共用的纯模拟入口。
## 本工具只做诊断；queue_size 是固定种子队列大小，不是验收样本数。
static func run_simulation(
	queue_size: int = LARGE_QUEUE_SIZE, output_dir: String = "",
	write_files: bool = false, compact := false, baseline_sha := "",
) -> Dictionary:
	var start_msec := Time.get_ticks_msec()
	var tier := _tier_for(queue_size)
	var baseline := _resolve_baseline(baseline_sha)
	var candidate := _git_head_sha()
	var early_failures: Array = []
	if queue_size < 1 or queue_size > MAX_QUEUE_SIZE:
		early_failures.append({
			"kind": "queue_size_out_of_bounds", "queue_size": queue_size,
			"min": 1, "max": MAX_QUEUE_SIZE,
		})
	if not bool(baseline["valid"]):
		early_failures.append({
			"kind": "baseline_sha_invalid", "baseline_sha": str(baseline.get("sha", "")),
		})
	if not _valid_sha(candidate):
		early_failures.append({"kind": "candidate_sha_invalid", "candidate_sha": candidate})
	var data := load_sim_data()
	if not data.valid:
		early_failures.append({"kind": "invalid_data", "detail": "生产严格校验加载失败"})
	if not early_failures.is_empty():
		var failed := _evidence_error_report(
			data, queue_size, tier, start_msec, baseline, candidate, early_failures
		)
		if write_files and not output_dir.is_empty():
			var wrote := _write_reports(output_dir, failed)
			_print_console_summary(failed, output_dir, compact, wrote)
		return failed

	var carryover := WeaponCarryover.new(data.catalog, data.counterparts, data.carryover_rules)
	RunState._carryover = carryover
	var paired_matrix := _run_paired_matrix(data, carryover, queue_size)
	var arbitrage_matrix := _run_arbitrage_matrix(data, carryover, queue_size)
	var diagnostics := _evaluate_diagnostics(paired_matrix, arbitrage_matrix, queue_size)

	var elapsed_ms := Time.get_ticks_msec() - start_msec
	var report := {
		"meta": {
			"godot_version": Engine.get_version_info().get("string", "unknown"),
			"main_baseline_sha": str(baseline["sha"]),
			"baseline_source": str(baseline["source"]),
			"baseline_resolved": str(baseline["source"]) != "unresolved",
			"candidate_sha": candidate,
			"dirty": _git_dirty(),
			"model_fingerprint": data.model_fingerprint,
			"dependencies": data.dependencies,
			"data_hash": data.data_hash,
			"queue_size": queue_size,
			"tier": tier,
			"no_formal_acceptance": true,
			"total_paired_runs": paired_matrix["total_runs"],
			"total_arbitrage_runs": arbitrage_matrix["total_runs"],
			"elapsed_ms": elapsed_ms,
			"timestamp_utc": _utc_timestamp(),
		},
		"status": diagnostics["status"],
		"evidence": diagnostics["evidence"],
		"diagnostics": diagnostics,
		"seed_plan": _seed_plan(queue_size),
		"model_limitations": MODEL_LIMITATIONS,
		"paired_summary": paired_matrix["summary"],
		"cells": paired_matrix["cells"],
		"floor_boss_metrics": paired_matrix["floor_boss_metrics"],
		"boss_comparison": paired_matrix["boss_comparison"],
		"arbitrage_pairs": arbitrage_matrix["pairs"],
		"arbitrage_summary": arbitrage_matrix["summary"],
		"production_regressions": _production_regressions(),
	}

	if write_files and not output_dir.is_empty():
		if not _write_reports(output_dir, report):
			report["status"] = "EVIDENCE_ERROR"
			report["evidence"]["complete"] = false
			report["evidence"]["failures"].append({
				"kind": "report_write_failed", "output_dir": output_dir,
			})
			_print_console_summary(report, output_dir, compact, false)
			return report
		_print_console_summary(report, output_dir, compact, true)

	return report


static func _tier_for(queue_size: int) -> String:
	if queue_size <= QUICK_QUEUE_MAX:
		return "quick"
	if queue_size < LARGE_QUEUE_SIZE:
		return "screening"
	return "large-screening"


static func _evidence_error_report(
	data: SimData, queue_size: int, tier: String, start_msec: int,
	baseline: Dictionary, candidate: String, extra_failures: Array,
) -> Dictionary:
	var failures: Array = extra_failures.duplicate(true)
	for path: String in data.missing_data:
		failures.append({"kind": "missing_data", "path": path})
	for path: String in data.missing_dependencies:
		failures.append({"kind": "missing_dependency", "path": path})
	if failures.is_empty():
		failures.append({"kind": "invalid_data", "detail": "生产严格校验加载失败"})
	return {
		"meta": {
			"godot_version": Engine.get_version_info().get("string", "unknown"),
			"main_baseline_sha": str(baseline.get("sha", "unknown")),
			"baseline_source": str(baseline.get("source", "unresolved")),
			"baseline_resolved": str(baseline.get("source", "unresolved")) != "unresolved",
			"candidate_sha": candidate,
			"dirty": _git_dirty(),
			"model_fingerprint": data.model_fingerprint,
			"dependencies": data.dependencies,
			"data_hash": data.data_hash,
			"queue_size": queue_size,
			"tier": tier,
			"no_formal_acceptance": true,
			"total_paired_runs": 0,
			"total_arbitrage_runs": 0,
			"elapsed_ms": Time.get_ticks_msec() - start_msec,
			"timestamp_utc": _utc_timestamp(),
		},
		"status": "EVIDENCE_ERROR",
		"evidence": {
			"complete": false, "failures": failures,
			"missing_data": data.missing_data, "missing_dependencies": data.missing_dependencies,
		},
		"diagnostics": {"evidence_failures": failures},
		"seed_plan": _seed_plan(queue_size),
		"model_limitations": MODEL_LIMITATIONS,
		"cells": [], "arbitrage_pairs": [], "floor_boss_metrics": {}, "boss_comparison": {},
		"paired_summary": {}, "arbitrage_summary": {},
		"production_regressions": _production_regressions(),
	}


## 界面/弓冲突只以生产路径回归取证；工具本身不伪造界面计数或人造价格。
static func _production_regressions() -> Array:
	return [
		{
			"id": "run_controller_swap",
			"path": "tests/test_weapon_reselect.gd",
			"test": "test_run_controller_swap_advances_map_saves_weapon_and_rejects_duplicate_event",
			"note": "真实 RunController：换武器、可见单屏、存档武器、地图前进、重复事件拒绝",
		},
		{
			"id": "rest_cache_isolation",
			"path": "tests/test_weapon_reselect.gd",
			"test": "test_cached_rest_enhance_options_are_isolated_copies",
			"note": "只读缓存返回深拷贝，跨 RunState 不泄漏共享合同字典",
		},
		{
			"id": "reselect_single_screen",
			"path": "tests/test_weapon_reselect.gd",
			"test": "test_reselect_is_single_screen_and_duplicate_submit_is_rejected",
			"note": "真实 WeaponReselectView + RunState：唯一界面与二次提交拒绝",
		},
		{
			"id": "bow_conflict_shop",
			"path": "tests/test_weapon_reselect.gd",
			"test": "test_shop_conflict_cancel_preserves_money_then_confirm_buys_the_perfect_shot",
			"note": "真实目录定价与生产冲突路径",
		},
		{
			"id": "bow_conflict_reward",
			"path": "tests/test_weapon_reselect.gd",
			"test": "test_bow_reward_cancel_keeps_offer_then_confirm_grants_rapid_shot",
			"note": "弓快速射击冲突二次确认",
		},
	]


static func _run_paired_matrix(data: SimData, carryover: WeaponCarryover, queue_size: int) -> Dictionary:
	var cells: Array = []
	var floor_boss_samples := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		floor_boss_samples[floor_idx] = {}
		for weapon in WEAPONS:
			floor_boss_samples[floor_idx][weapon] = []

	# 同一（策略, 分叉层）共享固定种子队列：同种子下四武器只差武器本身，供 Boss 同投入对照。
	var cell_state := {}
	for weapon: String in WEAPONS:
		for strategy: String in STRATEGIES:
			for fork_floor: int in FORK_FLOORS:
				var buckets := {}
				for other: String in _other_weapons(weapon):
					buckets[other] = {"keep": [], "swap": []}
				cell_state[_cell_key(weapon, strategy, fork_floor)] = {
					"weapon": weapon, "strategy": strategy, "fork": fork_floor,
					"keep_actual": [], "keep": [], "swap": [], "buckets": buckets,
					"attempts": 0, "deaths": 0, "invalid": 0, "valid": 0,
					"keep_executed": 0, "keep_only": 0,
					"prefix_transaction_errors": 0, "keep_commit_errors": 0,
					"keep_post_transaction_errors": 0, "swap_post_transaction_errors": 0,
					"swap_failures": 0, "transaction_errors": 0,
					"boss_reached": 0, "boss_not_killed": 0, "pre_boss_death": 0,
					"currency_anomalies": 0,
				}

	var total_runs := 0
	var boss_traj := {}

	for strategy: String in STRATEGIES:
		for fork_floor: int in FORK_FLOORS:
			var seed_base := 30000 + STRATEGIES.find(strategy) * 100000 + fork_floor * 50000
			# 固定队列：每个设计点只跑 queue_size 个种子，成功与否都计入分母，不补抽。
			for index in queue_size:
				var seed := seed_base + index
				var route := RouteGenerator.generate(seed)
				for weapon: String in WEAPONS:
					var cell: Dictionary = cell_state[_cell_key(weapon, strategy, fork_floor)]
					cell["attempts"] = int(cell["attempts"]) + 1
					var state := RunState.new(seed, route, weapon)
					var prefix_res := _simulate_floors_until_reselect(state, data, strategy, 0, fork_floor)
					# 前缀换武器事务失败不是死亡：单列 transaction error，且不进入 Boss 分母。
					if bool(prefix_res.get("transaction_error", false)):
						cell["prefix_transaction_errors"] = int(cell["prefix_transaction_errors"]) + 1
						cell["transaction_errors"] = int(cell["transaction_errors"]) + 1
						continue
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
					var target_weapon: String = others[int(cell["valid"]) % others.size()]

					# 分支 1：不换武器（A -> A）；先执行的 keep 结果即使后续 swap 失败也保留。
					var keep_state := RunState.from_snapshot(snap, route)
					if not keep_state.commit_weapon_reselect(""):
						cell["invalid"] = int(cell["invalid"]) + 1
						cell["keep_commit_errors"] = int(cell["keep_commit_errors"]) + 1
						continue
					var keep_post := _simulate_single_floor(keep_state, data, strategy, fork_floor + 1)
					if bool(keep_post.get("transaction_error", false)):
						cell["transaction_errors"] = int(cell["transaction_errors"]) + 1
						cell["keep_post_transaction_errors"] = int(cell["keep_post_transaction_errors"]) + 1
						continue
					cell["keep_executed"] = int(cell["keep_executed"]) + 1
					cell["keep_actual"].append(keep_post)
					if fork_floor == 0 or fork_floor == 1:
						for sample: Dictionary in keep_post["boss_samples"]:
							floor_boss_samples[sample["floor"]][weapon].append(sample)

					# 分支 2：换武器（A -> target_weapon）；失败只影响对照，不回滚已执行的 keep。
					var swap_state := RunState.from_snapshot(snap, route)
					var preview := carryover.preview(snap, target_weapon)
					if preview.is_empty():
						cell["invalid"] = int(cell["invalid"]) + 1
						cell["swap_failures"] = int(cell["swap_failures"]) + 1
						cell["keep_only"] = int(cell["keep_only"]) + 1
						continue
					var pick := _choose_reselect_candidates(swap_state, preview, strategy, seed, fork_floor)
					var currency_before := swap_state.currency
					if not swap_state.commit_weapon_reselect(target_weapon, pick["ids"], pick["confirmed"]):
						cell["invalid"] = int(cell["invalid"]) + 1
						cell["swap_failures"] = int(cell["swap_failures"]) + 1
						cell["keep_only"] = int(cell["keep_only"]) + 1
						continue
					if swap_state.currency != currency_before:
						cell["currency_anomalies"] += 1
					var swap_post := _simulate_single_floor(swap_state, data, strategy, fork_floor + 1)
					if bool(swap_post.get("transaction_error", false)):
						cell["transaction_errors"] = int(cell["transaction_errors"]) + 1
						cell["swap_post_transaction_errors"] = int(cell["swap_post_transaction_errors"]) + 1
						cell["keep_only"] = int(cell["keep_only"]) + 1
						continue

					cell["keep"].append(keep_post)
					cell["swap"].append(swap_post)
					var bucket: Dictionary = cell["buckets"][target_weapon]
					bucket["keep"].append(keep_post)
					bucket["swap"].append(swap_post)
					cell["valid"] = int(cell["valid"]) + 1
					total_runs += 2

	for weapon: String in WEAPONS:
		for strategy: String in STRATEGIES:
			for fork_floor: int in FORK_FLOORS:
				var cell: Dictionary = cell_state[_cell_key(weapon, strategy, fork_floor)]
				var keep_actual: Array = cell["keep_actual"]
				var keep_samples: Array = cell["keep"]
				var swap_samples: Array = cell["swap"]
				var cell_keep := _aggregate_post_samples(
					weapon, strategy, "no_swap", fork_floor, keep_actual, keep_actual,
					int(cell["attempts"]), int(cell["deaths"])
				)
				var cell_swap := _aggregate_post_samples(
					weapon, strategy, "swap", fork_floor, swap_samples, keep_samples,
					int(cell["attempts"]), int(cell["deaths"])
				)
				var keep_executed := int(cell["keep_executed"])
				var keep_only := int(cell["keep_only"])
				var comparison_failed := int(cell["swap_failures"]) \
					+ int(cell["swap_post_transaction_errors"])
				for decision_cell: Dictionary in [cell_keep, cell_swap]:
					decision_cell["queue_size"] = queue_size
					decision_cell["attempts"] = int(cell["attempts"])
					decision_cell["invalid_pairs"] = int(cell["invalid"])
					decision_cell["transaction_errors"] = int(cell["transaction_errors"])
					decision_cell["prefix_deaths"] = int(cell["deaths"])
					decision_cell["pre_boss_deaths"] = int(cell["pre_boss_death"])
					decision_cell["boss_reached"] = int(cell["boss_reached"])
					decision_cell["boss_not_killed"] = int(cell["boss_not_killed"])
					decision_cell["keep_executed"] = keep_executed
					decision_cell["keep_only"] = keep_only
					decision_cell["comparison_failed"] = comparison_failed
					decision_cell["prefix_transaction_errors"] = int(cell["prefix_transaction_errors"])
					decision_cell["keep_commit_errors"] = int(cell["keep_commit_errors"])
					decision_cell["keep_post_transaction_errors"] = int(cell["keep_post_transaction_errors"])
					decision_cell["swap_post_transaction_errors"] = int(cell["swap_post_transaction_errors"])
					decision_cell["swap_failures"] = int(cell["swap_failures"])
				cell_keep["paired_valid"] = int(cell["valid"])
				cell_swap["currency_anomalies"] = int(cell["currency_anomalies"])
				cell_keep["valid_pairs"] = keep_executed
				cell_keep["keep_not_executed"] = int(cell["attempts"]) - keep_executed
				cell_keep["shortfall"] = maxi(0, queue_size - keep_executed)
				cell_keep["denominator_mode"] = "keep_actual"
				cell_swap["valid_pairs"] = int(cell["valid"])
				cell_swap["shortfall"] = maxi(0, queue_size - int(cell["valid"]))
				cell_swap["denominator_mode"] = "paired"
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

	# 第 3 层（index 2）Boss 参考：固定队列所有前缀死亡/事务中断/keep 实际执行/对照失败与分母。
	var floor_denominators := {}
	var q_attempts := 0
	var reached_floor := 0
	var prefix_deaths := 0
	var prefix_transaction_errors := 0
	var keep_commit_errors := 0
	var keep_post_transaction_errors := 0
	var keep_only := 0
	var comparison_failed := 0
	for cell: Dictionary in cells:
		if int(cell["fork_floor"]) != 1 or cell["decision"] != "no_swap":
			continue
		q_attempts += queue_size
		reached_floor += int(cell["keep_executed"])
		prefix_deaths += int(cell["prefix_deaths"])
		prefix_transaction_errors += int(cell["prefix_transaction_errors"])
		keep_commit_errors += int(cell["keep_commit_errors"])
		keep_post_transaction_errors += int(cell["keep_post_transaction_errors"])
		keep_only += int(cell["keep_only"])
		comparison_failed += int(cell["comparison_failed"])
	var boss_samples := 0
	var boss_killed := 0
	var boss_non_kill := 0
	for weapon: String in WEAPONS:
		var metric: Dictionary = floor_metrics[2][weapon]
		boss_samples += int(metric.get("samples", 0))
		boss_killed += int(metric.get("killed", 0))
		boss_non_kill += int(metric.get("non_kill_count", 0))
	floor_denominators[2] = {
		"floor": 2,
		"queue_size": queue_size,
		"cells": 12,
		"queue_attempts": q_attempts,
		"reached_floor": reached_floor + keep_post_transaction_errors,
		"prefix_deaths": prefix_deaths,
		"prefix_transaction_errors": prefix_transaction_errors,
		"keep_commit_errors": keep_commit_errors,
		"keep_post_transaction_errors": keep_post_transaction_errors,
		"transaction_errors": prefix_transaction_errors + keep_post_transaction_errors,
		"keep_only": keep_only,
		"comparison_failed": comparison_failed,
		"invalid_pairs": keep_commit_errors + comparison_failed,
		"denominator_consistent": prefix_deaths + prefix_transaction_errors \
			+ keep_commit_errors + keep_post_transaction_errors + reached_floor == q_attempts,
		"boss_reached": boss_samples,
		"boss_not_killed": boss_non_kill,
		"completed": boss_killed,
		"died_before_boss": maxi(0, reached_floor - boss_samples),
		"interrupted": keep_post_transaction_errors,
		"note": "第 3 层来自 fork-1 keep 实际分支；keep 已执行即使 swap 对照失败也保留；事务错误/无效不算死亡",
	}

	return {
		"cells": cells,
		"floor_boss_metrics": floor_metrics,
		"floor_denominators": floor_denominators,
		"boss_comparison": _build_boss_comparison(boss_traj, queue_size),
		"total_runs": total_runs,
		"summary": {
			"cell_count": cells.size(),
			"total_runs": total_runs,
			"queue_size": queue_size,
			"total_valid_pairs": _sum_cell_field(cells, "valid_pairs"),
			"invalid_pairs": _sum_cell_field(cells, "invalid_pairs"),
			"transaction_errors": _sum_cell_field(cells, "transaction_errors"),
			"cells_with_fewer_valid_pairs": _count_shortfalls(cells),
		},
	}





static func _run_arbitrage_matrix(data: SimData, carryover: WeaponCarryover, queue_size: int) -> Dictionary:
	var pairs: Array = []
	var total_runs := 0

	for strategy: String in STRATEGIES:
		for weapon_a: String in WEAPONS:
			for weapon_b: String in _other_weapons(weapon_a):
				var keep_dps: Array[float] = []
				var single_f1_dps: Array[float] = []
				var single_f2_dps: Array[float] = []
				var roundtrip_dps: Array[float] = []
				var endpoints := {}
				for branch: String in ["aaa", "abb", "aab", "aba"]:
					endpoints[branch] = {
						"reached_reselect": 0, "died": 0, "boss_killed": 0,
						"completed": 0, "not_executed": 0, "transaction_errors": 0,
					}
				var invariant_failures := 0
				var attempts := 0
				var not_reached_first := 0
				var prefix_transaction_errors := 0
				var floor_transaction_errors := 0
				var preview_invalid := 0
				var commit_invalid := 0
				var not_reached_second_aa := 0
				var not_reached_second_ab := 0
				var not_reached_second_both := 0
				var valid_sets := 0
				var seed_base := 8000000 + STRATEGIES.find(strategy) * 1000000 \
					+ WEAPONS.find(weapon_a) * 100000 + WEAPONS.find(weapon_b) * 10000

				# 固定种子队列：只跑 queue_size 个种子，不按成功数补抽；所有中断都计入分母。
				for index in queue_size:
					var seed := seed_base + index
					attempts += 1
					var route := RouteGenerator.generate(seed)

					# 轨迹 1/2/3/4 共享第 1 层前缀（A）
					var s0 := RunState.new(seed, route, weapon_a)
					var f0 := _simulate_floors_until_reselect(s0, data, strategy, 0, 0)
					if bool(f0.get("transaction_error", false)):
						prefix_transaction_errors += 1
						continue
					if not f0["reached_reselect"]:
						not_reached_first += 1
						continue
					var snap_f1 := s0.snapshot()

					# 在第 1 层 Boss 后分出两条前缀：A->A 与 A->B
					var s_aa := RunState.from_snapshot(snap_f1, route)
					if not s_aa.commit_weapon_reselect(""):
						commit_invalid += 1
						continue
					var f1_aa := _simulate_single_floor(s_aa, data, strategy, 1)
					if bool(f1_aa.get("transaction_error", false)):
						floor_transaction_errors += 1
						continue

					var s_ab := RunState.from_snapshot(snap_f1, route)
					var prev_ab := carryover.preview(snap_f1, weapon_b)
					if prev_ab.is_empty():
						preview_invalid += 1
						continue
					var pick_ab := _choose_reselect_candidates(s_ab, prev_ab, strategy, seed, 0)
					var currency_before := s_ab.currency
					if not s_ab.commit_weapon_reselect(weapon_b, pick_ab["ids"], pick_ab["confirmed"]):
						commit_invalid += 1
						continue
					if s_ab.currency != currency_before:
						invariant_failures += 1
					var f1_ab := _simulate_single_floor(s_ab, data, strategy, 1)
					if bool(f1_ab.get("transaction_error", false)):
						floor_transaction_errors += 1
						continue

					if not f1_aa["reached_reselect"] and not f1_ab["reached_reselect"]:
						not_reached_second_both += 1
						continue
					if not f1_aa["reached_reselect"]:
						not_reached_second_aa += 1
						continue
					if not f1_ab["reached_reselect"]:
						not_reached_second_ab += 1
						continue

					var snap_aa := s_aa.snapshot()
					var snap_ab := s_ab.snapshot()
					# 1) A -> A -> A（先执行；失败时保留后续未执行标记）
					var t_aaa := RunState.from_snapshot(snap_aa, route)
					if not t_aaa.commit_weapon_reselect(""):
						commit_invalid += 1
						for branch: String in ["aaa", "abb", "aab", "aba"]:
							endpoints[branch]["not_executed"] += 1
						continue
					var res_aaa := _simulate_single_floor(t_aaa, data, strategy, 2)
					if not _record_arbitrage_endpoint(endpoints, "aaa", ["abb", "aab", "aba"], res_aaa):
						floor_transaction_errors += 1
						continue

					# 2) A -> B -> B
					var t_abb := RunState.from_snapshot(snap_ab, route)
					if not t_abb.commit_weapon_reselect(""):
						commit_invalid += 1
						for branch: String in ["abb", "aab", "aba"]:
							endpoints[branch]["not_executed"] += 1
						continue
					var res_abb := _simulate_single_floor(t_abb, data, strategy, 2)
					if not _record_arbitrage_endpoint(endpoints, "abb", ["aab", "aba"], res_abb):
						floor_transaction_errors += 1
						continue

					# 3) A -> A -> B
					var t_aab := RunState.from_snapshot(snap_aa, route)
					var prev_aab := carryover.preview(snap_aa, weapon_b)
					if prev_aab.is_empty():
						preview_invalid += 1
						endpoints["aab"]["not_executed"] += 1
						endpoints["aba"]["not_executed"] += 1
						continue
					var pick_aab := _choose_reselect_candidates(t_aab, prev_aab, strategy, seed, 1)
					var currency_before_aab := t_aab.currency
					if not t_aab.commit_weapon_reselect(weapon_b, pick_aab["ids"], pick_aab["confirmed"]):
						commit_invalid += 1
						endpoints["aab"]["not_executed"] += 1
						endpoints["aba"]["not_executed"] += 1
						continue
					if t_aab.currency != currency_before_aab:
						invariant_failures += 1
					var res_aab := _simulate_single_floor(t_aab, data, strategy, 2)
					if not _record_arbitrage_endpoint(endpoints, "aab", ["aba"], res_aab):
						floor_transaction_errors += 1
						continue

					# 4) A -> B -> A（反复换回）
					var t_aba := RunState.from_snapshot(snap_ab, route)
					var prev_aba := carryover.preview(snap_ab, weapon_a)
					if prev_aba.is_empty():
						preview_invalid += 1
						endpoints["aba"]["not_executed"] += 1
						continue
					var pick_aba := _choose_reselect_candidates(t_aba, prev_aba, strategy, seed, 1)
					var currency_before_aba := t_aba.currency
					if not t_aba.commit_weapon_reselect(weapon_a, pick_aba["ids"], pick_aba["confirmed"]):
						commit_invalid += 1
						endpoints["aba"]["not_executed"] += 1
						continue
					if t_aba.currency != currency_before_aba:
						invariant_failures += 1
					var res_aba := _simulate_single_floor(t_aba, data, strategy, 2)
					if not _record_arbitrage_endpoint(endpoints, "aba", [], res_aba):
						floor_transaction_errors += 1
						continue

					# 条件比值只取四个分支都完整执行的组。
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
				var computed := valid_sets > 0 and upper > 0.0
				var ratio_vs_upper: Variant = (mean_aba / upper) if computed else null
				var ratio_vs_keep: Variant = (mean_aba / mean_aaa) if computed and mean_aaa > 0.0 else null
				var transaction_errors := prefix_transaction_errors + floor_transaction_errors \
					+ preview_invalid + commit_invalid
				var denominator_sum := not_reached_first + transaction_errors \
					+ not_reached_second_aa + not_reached_second_ab + not_reached_second_both + valid_sets
				pairs.append({
					"pair": "%s->%s->%s" % [weapon_a, weapon_b, weapon_a],
					"strategy": strategy,
					"weapon_a": weapon_a,
					"weapon_b": weapon_b,
					"queue_size": queue_size,
					"attempts": attempts,
					"valid_sets": valid_sets,
					"samples": valid_sets,
					"denominators": {
						"not_reached_first_reselect": not_reached_first,
						"prefix_transaction_errors": prefix_transaction_errors,
						"floor_transaction_errors": floor_transaction_errors,
						"preview_invalid": preview_invalid,
						"commit_invalid": commit_invalid,
						"transaction_errors": transaction_errors,
						"not_reached_second_reselect_aa": not_reached_second_aa,
						"not_reached_second_reselect_ab": not_reached_second_ab,
						"not_reached_second_reselect_both": not_reached_second_both,
						"valid_sets": valid_sets,
						"sum": denominator_sum,
						"sum_matches_attempts": denominator_sum == attempts,
					},
					"condition": "两分支均到达第二次换武器（第 1 层 Boss 后重选）后的条件比值；四分支须全部完整执行",
					"conditional": {
						"computed": computed,
						"mean_dps_aaa": mean_aaa,
						"mean_dps_abb": mean_abb,
						"mean_dps_aab": mean_aab,
						"mean_dps_aba": mean_aba,
						"upper_bound": upper,
						"ratio_vs_upper": ratio_vs_upper,
						"ratio_vs_keep": ratio_vs_keep,
					},
					"endpoints": endpoints,
					"invariant_failures": invariant_failures,
					"transaction_errors": transaction_errors,
					"deaths": not_reached_first + not_reached_second_aa \
						+ not_reached_second_ab + not_reached_second_both,
					"evidence_error": transaction_errors > 0,
					"finding": (computed and float(ratio_vs_upper) > 1.0001) or invariant_failures > 0,
				})

	var findings := 0
	var pairs_without_valid := 0
	var denominator_mismatch := 0
	var transaction_errors := 0
	for pair_res: Dictionary in pairs:
		if bool(pair_res["finding"]):
			findings += 1
		if int(pair_res["valid_sets"]) == 0:
			pairs_without_valid += 1
		if not bool(pair_res["denominators"]["sum_matches_attempts"]):
			denominator_mismatch += 1
		transaction_errors += int(pair_res["denominators"].get("transaction_errors", 0))
	return {
		"pairs": pairs,
		"total_runs": total_runs,
		"summary": {
			"pair_count": pairs.size(),
			"strategy_count": STRATEGIES.size(),
			"queue_size": queue_size,
			"findings": findings,
			"pairs_without_valid_sets": pairs_without_valid,
			"denominator_mismatch": denominator_mismatch,
			"transaction_errors": transaction_errors,
		},
	}


static func _record_arbitrage_endpoint(
	endpoints: Dictionary, branch: String, pending: Array[String], result: Dictionary,
) -> bool:
	var target: Dictionary = endpoints[branch]
	if bool(result.get("transaction_error", false)):
		target["transaction_errors"] = int(target["transaction_errors"]) + 1
		for unexecuted: String in pending:
			endpoints[unexecuted]["not_executed"] += 1
		return false
	if bool(result.get("reached_reselect", false)):
		target["reached_reselect"] = int(target["reached_reselect"]) + 1
	if bool(result.get("died", false)):
		target["died"] = int(target["died"]) + 1
	if bool(result.get("boss_killed", false)):
		target["boss_killed"] = int(target["boss_killed"]) + 1
	if not bool(result.get("died", false)) and bool(result.get("boss_killed", false)):
		target["completed"] = int(target["completed"]) + 1
	return true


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


static func _build_boss_comparison(boss_traj: Dictionary, queue_size: int) -> Dictionary:
	var comparison := {}
	for strategy: String in STRATEGIES:
		comparison[strategy] = {}
		for fork_floor: int in FORK_FLOORS:
			var by_seed: Dictionary = boss_traj.get(strategy, {}).get(fork_floor, {})
			var per_weapon := {}
			var own_times := {}
			var all_times := {}
			for weapon: String in WEAPONS:
				per_weapon[weapon] = {
					"seeds": 0, "pre_boss_death": 0, "boss_not_killed": 0,
					"killed": 0, "interrupted": 0,
				}
				var own_empty: Array[float] = []
				var all_empty: Array[float] = []
				own_times[weapon] = own_empty
				all_times[weapon] = all_empty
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
					all_times[weapon].append(float(row["seconds"]))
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
						own_times[weapon].append(float(row["seconds"]))
				if all_killed:
					common_killed.append(seed)
			var common_medians := {}
			var common_samples := {}
			var own_medians := {}
			var own_samples := {}
			var all_medians := {}
			for weapon: String in WEAPONS:
				var common_times: Array[float] = []
				for seed: int in common_killed:
					common_times.append(float(by_seed[seed][weapon]["seconds"]))
				common_medians[weapon] = _percentile(common_times, 0.5) if not common_times.is_empty() else -1.0
				common_samples[weapon] = common_times.size()
				var own: Array[float] = own_times[weapon]
				own_medians[weapon] = _percentile(own, 0.5) if not own.is_empty() else -1.0
				own_samples[weapon] = own.size()
				var everything: Array[float] = all_times[weapon]
				all_medians[weapon] = _percentile(everything, 0.5) if not everything.is_empty() else -1.0
			comparison[strategy][fork_floor] = {
				"queue_size": queue_size,
				"seeds": by_seed.size(),
				"common_killed_seeds": common_killed.size(),
				"condition": "四武器同种子、同策略、同层、同节点数且均击杀并到达重选；中位数为该条件子集的分项",
				"per_weapon": per_weapon,
				"killed_medians": common_medians,
				"killed_samples": common_samples,
				"own_killed_medians": own_medians,
				"own_killed_samples": own_samples,
				"own_all_medians": all_medians,
				"proxy": fork_floor in BOSS_PROXY_FLOORS,
				"reference_interval": BOSS_REFERENCE_INTERVALS[fork_floor],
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


static func _simulate_floors_until_reselect(
	state: RunState, data: SimData, strategy: String, start_floor: int, target_fork_floor: int
) -> Dictionary:
	var all_boss_samples: Array = []
	for floor_idx in range(start_floor, target_fork_floor + 1):
		var floor_res := _simulate_single_floor(state, data, strategy, floor_idx)
		all_boss_samples.append_array(floor_res["boss_samples"])
		if bool(floor_res.get("transaction_error", false)):
			return {"reached_reselect": false, "boss_samples": all_boss_samples, "transaction_error": true}
		if not floor_res["reached_reselect"]:
			return {"reached_reselect": false, "boss_samples": all_boss_samples, "transaction_error": false}
		if floor_idx < target_fork_floor:
			if not state.commit_weapon_reselect(""):
				return {"reached_reselect": false, "boss_samples": all_boss_samples, "transaction_error": true}
	return {
		"reached_reselect": state.is_weapon_reselect_pending(),
		"boss_samples": all_boss_samples, "transaction_error": false,
	}


static func _advance_failure_classification(defeated: bool) -> String:
	return "died" if defeated else "transaction"


static func _report_failure_classification(ok: bool) -> String:
	return "ok" if ok else "transaction"


## 延异视阈的 DPS 代理：复用真实短按分支，关闭基础长按加成；不模拟敌弹。
static func _staff_uses_tap(mechs: Dictionary, snowball_ticks: int) -> bool:
	if mechs.has("time_distortion"):
		return true
	return (mechs.has("ice_lance") or (
		mechs.has("cold_current") and not mechs.has("sweeping_ray") and not mechs.has("super_beam")
	)) and (snowball_ticks > 0 or not mechs.has("accelerando"))


static func _simulate_single_floor(state, data: SimData, strategy: String, floor_idx: int) -> Dictionary:
	var boss_samples: Array = []
	var total_actual_damage := 0.0
	var total_combat_seconds := 0.0
	var total_barrier_absorbed := 0
	var total_healing_done := 0
	var died := false
	var boss_killed := false
	var transaction_error := false

	for node_idx in RouteGenerator.NODES_PER_FLOOR:
		var node := RouteGenerator.node_at(state.get_route(), floor_idx, node_idx)
		var node_type: String = node["type"]
		if not state.advance_to(floor_idx, node_idx, node_type):
			if _advance_failure_classification(state.is_run_defeated()) == "died":
				died = true
			else:
				transaction_error = true
			break
		if node_type in RunState.COMBAT_NODE_TYPES:
			state.begin_battle()
			var battle := _simulate_battle(state, data, strategy, floor_idx, node_idx, node_type)
			total_actual_damage += float(battle["actual_damage"])
			total_combat_seconds += float(battle["seconds"])
			total_barrier_absorbed += int(battle["barrier_absorbed"])
			total_healing_done += int(battle["healing_done"])
			if _report_failure_classification(
				state.report_battle_result(battle["won"], battle["end_hp"], battle["end_last_stand"])
			) == "transaction":
				# 战斗结果被事务拒绝：不是死亡，也不是有效配对。
				transaction_error = true
				break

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

	if transaction_error:
		return {
			"died": false, "boss_killed": false, "reached_reselect": false,
			"effective_dps": 0.0, "floor_dps": 0.0, "actual_damage": total_actual_damage,
			"combat_seconds": total_combat_seconds, "barrier_absorbed": total_barrier_absorbed,
			"healing_done": total_healing_done, "boss_samples": boss_samples,
			"transaction_error": true,
		}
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
		"transaction_error": false,
	}


## 对接真实游戏数值与机制规则的离散事件战斗模型。
static func _simulate_battle(
	state: RunState, data: SimData, strategy: String, floor_idx: int, node_idx: int, node_type: String
) -> Dictionary:
	var node := RouteGenerator.node_at(state.get_route(), floor_idx, node_idx)
	var variant := str(node.get("variant", ""))
	var waves := _encounter_waves(state.seed_value, floor_idx, node_idx, node_type, variant)
	var enemy_hp_each := int(RunController.ENEMY_MAX_HEALTH_BY_TYPE.get(node_type, 30))
	var contact_damage := RunController.battle_contact_damage(floor_idx, node_type)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%d:combat:%d:%d:%s" % [state.seed_value, floor_idx, node_idx, state.weapon_id])
	var result := {}
	for wave: Dictionary in waves:
		var batch := _run_encounter(state, data, strategy, wave.kinds, enemy_hp_each, contact_damage,
			rng, false, false, node_type, wave.profiles, result)
		for key in ["seconds", "actual_damage", "barrier_absorbed", "healing_done"]:
			batch[key] += result.get(key, 0)
		result = batch
		if not bool(result.won):
			break
	return result


static func _encounter_waves(
	seed_value: int, floor_idx: int, node_idx: int, node_type: String, variant: String
) -> Array[Dictionary]:
	var waves: Array[Dictionary] = []
	if floor_idx == RouteGenerator.FLOOR_2_INDEX and node_type == RouteGenerator.TYPE_BOSS \
			and variant == RouteGenerator.VARIANT_ROBOT:
		for batch: Array in RobotBossEncounter.BATCH_ROLES:
			var kinds: Array[String] = []
			var profiles: Array[Dictionary] = []
			for role: String in batch:
				kinds.append(EnemyWaveCatalog.kind_for_role(role))
				profiles.append(RobotBossEncounter.summon_profile(role))
			waves.append({"kinds": kinds, "profiles": profiles})
	else:
		waves.append({
			"kinds": RunController.battle_wave_kinds(seed_value, floor_idx, node_idx, node_type, variant),
			"profiles": RunController.battle_wave_profiles(seed_value, floor_idx, node_idx, node_type, variant),
		})
	return waves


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
	start_full_hp := false, node_type := "", profiles: Array[Dictionary] = [], previous := {}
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
	var hp := max_hp if start_full_hp else int(previous.get("end_hp", maxi(1, state.health)))
	var last_stand := EconomyRules.last_stand_per_floor() if start_full_hp else int(
		previous.get("end_last_stand", state.last_stand_charges)
	)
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
	var hit_base := maxi(1, roundi(float(base_dmg) * 0.5)) if weapon == "dual_blades" else base_dmg
	var single_cap := RunBuild.mechanic_damage_limit(hit_base, RunBuild.MAX_MECHANIC_MULTIPLIER)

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
	for idx in target_count:
		enemy_hps.append(int(profiles[idx].get("max_health", enemy_hp_each)) if not profiles.is_empty() else enemy_hp_each)
	var enemy_max_hps := enemy_hps.duplicate()

	var barrier := int(previous.get("end_barrier", 0))
	var barrier_absorbed := 0
	var healing_done := 0
	var actual_damage := 0
	var elapsed_ticks := 0
	var max_ticks := roundi((MAX_BOSS_SECONDS - float(previous.get("seconds", 0.0))) * TICK_RATE)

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
	var hunted_idx := -1
	var hunt_expires := 0
	var nova_slow_idx := -1
	var nova_slow_ticks := 0
	var nova_slow_ratio := 0.0
	var overdrive: Dictionary = mechs.get("overdrive", {})
	var overdrive_cost := int(mechs.get("-overdrive", {}).get("self_damage", 0))
	var sweep: Dictionary = mechs.get("cleave_arc", mechs.get("whirl_blades", {}))

	# 敌人攻击周期（Chaser ~95 tick, Plant ~180 tick, Elite ~140 tick, Boss ~115 tick）
	var base_enemy_interval := 115 if is_boss else (130 if is_elite else 110)
	var next_enemy_tick := 75 if is_boss else 65
	var first_hit_guard := bool(previous.get("first_hit_guard", state.has_benediction(RunState.BENEDICTION_OPENING_SURGE)))

	# 策略操控参数
	var skill_perfect := 0.77 if strategy == "random" else (0.725 if strategy == "greedy" else 0.755)
	var skill_air := 0.24 if strategy == "random" else (0.34 if strategy == "greedy" else 0.37)
	var skill_rear := 0.38 if strategy == "random" else (0.64 if strategy == "greedy" else 0.76)
	var db_cancel_prob := 0.14 if strategy == "random" else (0.03 if strategy == "greedy" else 0.01)

	while elapsed_ticks < max_ticks:
		var alive_indices := _alive_indices(enemy_hps)
		if alive_indices.is_empty():
			break
		var primary_idx := alive_indices[0]
		res_scale = float(data.duration_scales.get(kinds[primary_idx], 1.0))

		var cycle_ticks := 20
		var cycle_dmg_list: Array[int] = [] # 每项为对某存活敌人的单次 attack_id 总伤害
		var orb_hit := false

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
			scale *= float(mechs.get("-cleave_arc", {}).get("main_damage_scale", 1.0))
			scale *= _execution_scale(mechs, enemy_hps[primary_idx], enemy_max_hps[primary_idx])
			var pre_crit := mini(maxi(1, roundi(float(base_dmg) * scale)), single_cap)
			if mechs.has("blade_wave"):
				var wave_bonus := base_dmg if mechs.has("-blade_wave") else roundi(float(base_dmg) * 0.12)
				pre_crit = mini(pre_crit + wave_bonus, single_cap)
			var is_crit := rng.randf() < crit_chance
			var dmg := roundi(float(pre_crit) * CRIT_MULT) if is_crit else pre_crit
			cycle_dmg_list.append(dmg)
			# 剑气可能顺带打到第 2 个目标
			if not sweep.is_empty():
				_append_secondary_hits(cycle_dmg_list, alive_indices.size(), sweep, base_dmg, single_cap, true)
			elif alive_indices.size() > 1 and (mechs.has("blade_wave") or box_mult > 1.05):
				cycle_dmg_list.append(base_dmg if mechs.has("blade_wave") else dmg)
			if mechs.has("bleeding_slash"):
				bleed_dmg = int(mechs["bleeding_slash"]["bleed_damage"])
				bleed_ticks_left = int(mechs["bleeding_slash"]["bleed_ticks"])
				if next_bleed_tick <= elapsed_ticks:
					next_bleed_tick = elapsed_ticks + 30

		elif weapon == "dual_blades":
			var db_dmg := hit_base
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
			front_scale *= float(mechs.get("-whirl_blades", {}).get("main_damage_scale", 1.0))
			front_scale *= float(overdrive.get("damage_bonus_scale", 1.0))

			# 第一斩
			if not overdrive.is_empty() and not ignore_player_death:
				hp = maxi(0, hp - overdrive_cost)
				if hp == 0 and last_stand > 0:
					last_stand -= 1
					hp = 1
				if hp == 0:
					elapsed_ticks += cycle_ticks
					break
			var d1_pre := mini(maxi(1, roundi(float(db_dmg) * front_scale)), single_cap)
			var d1 := roundi(float(d1_pre) * CRIT_MULT) if rng.randf() < clampf(crit_chance + crit_bonus, 0.0, 1.0) else d1_pre
			cycle_dmg_list.append(d1)
			_append_secondary_hits(cycle_dmg_list, alive_indices.size(), sweep, db_dmg, single_cap, true)
			var actual_first := mini(d1, enemy_hps[primary_idx])
			var healed := _healing_gain(hp, max_hp, actual_first, overdrive)
			hp += healed
			healing_done += healed

			# 第二斩
			var double_sweep := not cancelled
			if not cancelled and not overdrive.is_empty() and not ignore_player_death:
				# 第一斩若已清场，生产不会再执行下一斩。
				var has_survivor := false
				for slot in alive_indices.size():
					if enemy_hps[alive_indices[slot]] > (cycle_dmg_list[slot] if slot < cycle_dmg_list.size() else 0):
						has_survivor = true
						break
				if has_survivor:
					hp = maxi(0, hp - overdrive_cost)
					if hp == 0 and last_stand > 0:
						last_stand -= 1
						hp = 1
				double_sweep = has_survivor and hp > 0
			if double_sweep:
				var airborne := rng.randf() < skill_air
				var s2_scale := front_scale
				if mechs.has("aerial_followup") or mechs.has("-aerial_followup"):
					s2_scale *= float(mechs.get("aerial_followup", {}).get("air_damage_scale", 1.0)) if airborne \
						else float(mechs.get("-aerial_followup", {}).get("ground_damage_scale", 1.0))
				var d2_pre := mini(maxi(1, roundi(float(db_dmg) * s2_scale)), single_cap)
				var d2 := roundi(float(d2_pre) * CRIT_MULT) if rng.randf() < clampf(crit_chance + crit_bonus, 0.0, 1.0) else d2_pre
				# 两斩各有独立 attack_id，分别限制其单目标预算。
				cycle_dmg_list[0] += d2
				var second_sweep := mini(maxi(1, roundi(float(db_dmg) * float(sweep.get("sweep_scale", 0.0)))), single_cap)
				for slot in range(1, cycle_dmg_list.size()):
					cycle_dmg_list[slot] += second_sweep
				healed = _healing_gain(hp, max_hp, mini(d2, enemy_hps[primary_idx] - actual_first), overdrive)
				hp += healed
				healing_done += healed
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
			elif cancelled:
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
				var light_damage := float(base_dmg) * light_scale
				var total_pre := light_damage
				if mechs.has("rapid_shot"):
					rapid_counter += 1
					if rapid_counter % int(mechs["rapid_shot"]["shots_per_bonus"]) == 0:
						total_pre += float(base_dmg) * light_scale * float(mechs["rapid_shot"]["bonus_damage_scale"])
				total_pre *= _hunt_scale(mechs, primary_idx == hunted_idx and elapsed_ticks < hunt_expires)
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
				per_arrow *= float(mechs.get("-blast_shot", {}).get("charge_damage_scale", 1.0))
				var blast: Dictionary = mechs.get("blast_shot", {})
				var hunt: Dictionary = mechs.get("hunter_mark", {})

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
				var rep_dmg := 0
				if mechs.has("repeat_shot"):
					var rep: Dictionary = mechs["repeat_shot"]
					rep_dmg = roundi(float(maxi(1, roundi(per_arrow * float(rep["repeat_damage_scale"]))) * int(rep["repeat_count"])) * 0.72)
				# 同一目标单次攻击（多段/溢出合计）机制总伤硬顶：每目标独立预算，暴击另乘。
				var budgets := {}
				var first_target_damage := 0
				for a_idx in arrows:
					var target_idx := a_idx if a_idx < alive_indices.size() else 0
					if not blast.is_empty() and target_idx < cycle_dmg_list.size():
						continue # 爆裂已结算的同一出生实例跳过后续弹道直击。
					if not budgets.has(target_idx):
						budgets[target_idx] = single_cap
					var enemy_idx := alive_indices[target_idx]
					var hunt_scale := _hunt_scale(mechs, enemy_idx == hunted_idx and elapsed_ticks < hunt_expires)
					var pre_crit := maxi(1, roundi(per_arrow * hunt_scale)) + rep_dmg
					var per_pre := mini(pre_crit, int(budgets[target_idx]))
					budgets[target_idx] = int(budgets[target_idx]) - per_pre
					var arrow_dmg := roundi(float(per_pre) * CRIT_MULT) if rng.randf() < crit_chance else per_pre
					if a_idx < alive_indices.size():
						cycle_dmg_list.append(arrow_dmg)
					elif not cycle_dmg_list.is_empty():
						cycle_dmg_list[0] += arrow_dmg
					if target_idx == 0:
						first_target_damage += arrow_dmg
					if shot_kind == "perfect" and not hunt.is_empty() and arrow_dmg < enemy_hps[enemy_idx]:
						hunted_idx = enemy_idx
						hunt_expires = elapsed_ticks + int(hunt["mark_ticks"])
					if a_idx == 0:
						_append_secondary_hits(cycle_dmg_list, alive_indices.size(), blast, base_dmg, single_cap)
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

			# 判断本周期策略：延异视阈强制走真实短按；其余按冰枪/寒流点按或长按优先级。
			var use_tap := _staff_uses_tap(mechs, snowball_ticks)

			if use_tap:
				var interval_scale := float(mechs.get("-electrodynamics", {}).get("interval_scale", 1.0))
				var tap_ticks := ceili(12.0 * interval_scale) + HitStopTable.DEFAULT_MEDIUM_TICKS
				cycle_ticks = roundi(float(tap_ticks) / (uptime * (0.86 if snowball_ticks > 0 else 1.0)))
				var ice: Dictionary = mechs.get("ice_lance", {})
				if not ice.is_empty() and snowball_ticks == 0 and staff_charge_hp >= int(ice["charge_hp"]):
					staff_charge_hp = 0
					snowball_ticks = int(ice["window_ticks"])
				var orb_scale := WeaponActions.STAFF_ORB_DAMAGE_SCALE * (float(ice["snowball_damage_scale"]) if snowball_ticks > 0 else 1.0)
				orb_hit = snowball_ticks == 0 and not mechs.has("electrodynamics")
				if orb_hit:
					orb_scale *= _orb_direct_scale(mechs)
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
						orb_hit = not mechs.has("electrodynamics")
						if orb_hit:
							orb_scale *= _orb_direct_scale(mechs)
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

		if orb_hit:
			var actual_first := mini(cycle_dmg_list[0], enemy_hps[primary_idx])
			var siphon: Dictionary = mechs.get("siphon_orb", {})
			var healed := _healing_gain(hp, max_hp, actual_first, siphon)
			hp += healed
			healing_done += healed
			barrier += roundi(float(actual_first) * float(siphon.get("barrier_ratio", 0.0)))
			var nova: Dictionary = mechs.get("frost_nova", {})
			_append_secondary_hits(cycle_dmg_list, alive_indices.size(), nova, base_dmg, single_cap)
			# 两怪波次只对仍存活的次要目标附加减速。首要目标的节奏不受波及。
			if cycle_dmg_list.size() > 1 and cycle_dmg_list[1] < enemy_hps[alive_indices[1]]:
				var secondary_res := float(data.duration_scales.get(kinds[alive_indices[1]], 1.0))
				nova_slow_idx = alive_indices[1]
				nova_slow_ticks = roundi(float(nova.get("slow_ticks", 0)) * secondary_res)
				nova_slow_ratio = float(nova.get("slow_ratio", 0.0))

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
		nova_slow_ticks = maxi(0, nova_slow_ticks - cycle_ticks)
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
			var threat_idx := _alive_indices(enemy_hps)[0]
			var incoming := contact_damage
			var interval := base_enemy_interval
			if not profiles.is_empty():
				var profile := profiles[threat_idx]
				var attack: Dictionary = profile.get("attack", {})
				incoming = int(profile.get("contact_damage", contact_damage))
				if kinds[threat_idx] == Enemy.KIND_PLANT:
					incoming = int(attack.get("projectile_damage", incoming))
					interval = int(attack.get("fire_cooldown_ticks", interval))
				elif kinds[threat_idx] == Enemy.KIND_ELITE:
					interval = int(attack.get("charge_cooldown_ticks", interval)) \
						+ int(attack.get("windup_ticks", 0)) + int(attack.get("stun_ticks", 0))
				elif kinds[threat_idx] == Enemy.KIND_CHIMERA_BOSS:
					var phase := "phase2_" if enemy_hps[threat_idx] * 2 <= enemy_max_hps[threat_idx] else ""
					interval = int(attack.get(phase + "charge_cooldown_ticks", interval))
			var eff_slow := maxf(perm_slow_ratio, enemy_slow_ratio)
			if threat_idx == nova_slow_idx and nova_slow_ticks > 0:
				eff_slow = maxf(eff_slow, nova_slow_ratio)
			var enemy_cadence := maxi(1, roundi(float(interval) * (1.0 + eff_slow * 0.45)))
			while next_enemy_tick <= elapsed_ticks and hp > 0:
				next_enemy_tick += enemy_cadence
				# 石化只冻结移动，不取消已起手动作/Boss 阶段行为；这里不再跳过整段敌人行为。
				# 玩家躲避率随移速、策略和远程距离提高
				var base_dodge := 0.75 if weapon in ["bow", "staff"] else (0.66 if weapon == "longsword" else 0.645)
				if weapon == "dual_blades":
					base_dodge += 0.06 # 起跳取消
				base_dodge += (speed_mult - 1.0) * 0.25 + (invuln_mult - 1.0) * 0.12
				if strategy == "random":
					base_dodge -= 0.08
				elif strategy == "tag_optimal":
					base_dodge += 0.06
				base_dodge = clampf(base_dodge, 0.30, 0.94)
				if rng.randf() >= base_dodge:
					var hit := incoming
					if supp_dr > 0.0:
						hit = maxi(1, roundi(float(hit) * (1.0 - supp_dr)))
					if first_hit_guard:
						hit = maxi(1, roundi(float(hit) * opening_guard))
						first_hit_guard = false
					hit += int(mechs.get("-bloodfire", {}).get("extra_damage", 0))
					var absorbed := mini(barrier, hit)
					barrier -= absorbed
					barrier_absorbed += absorbed
					var rem := hit - absorbed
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
		"end_barrier": barrier,
		"first_hit_guard": first_hit_guard,
		"barrier_absorbed": barrier_absorbed,
		"healing_done": healing_done,
	}


static func _execution_scale(mechs: Dictionary, hp: int, max_hp: int) -> float:
	var execution: Dictionary = mechs.get("execution", {})
	if not execution.is_empty() and float(hp) / float(maxi(1, max_hp)) <= float(execution["execute_threshold_ratio"]):
		return float(execution["execute_damage_scale"])
	return float(mechs.get("-execution", {}).get("healthy_damage_scale", 1.0))


static func _hunt_scale(mechs: Dictionary, marked: bool) -> float:
	if marked:
		return float(mechs.get("hunter_mark", {}).get("marked_damage_scale", 1.0))
	return float(mechs.get("-hunter_mark", {}).get("unmarked_damage_scale", 1.0))


static func _orb_direct_scale(mechs: Dictionary) -> float:
	return float(mechs.get("-frost_nova", {}).get("direct_damage_scale", 1.0)) \
		* float(mechs.get("-siphon_orb", {}).get("direct_damage_scale", 1.0))


static func _healing_gain(hp: int, max_hp: int, actual_loss: int, params: Dictionary) -> int:
	if hp <= 0:
		return 0
	return mini(max_hp - hp, roundi(float(actual_loss) * float(params.get("heal_ratio", 0.0))))


static func _append_secondary_hits(
	hits: Array[int], alive_count: int, params: Dictionary, base: int, cap: int, sweep := false
) -> void:
	if params.is_empty():
		return
	var scale := float(params.get("sweep_scale" if sweep else "splash_scale", 0.0))
	var radius := float(params.get("sweep_radius_pixels" if sweep else "splash_radius_pixels", 0.0))
	if scale <= 0.0 or radius <= 0.0:
		return
	# 次要目标代表主判定外、半径内的敌人。
	var limit := alive_count - 1 if sweep else int(params.get("splash_max_targets", 0))
	var damage := mini(maxi(1, roundi(float(base) * scale)), cap)
	for _slot in mini(alive_count - 1, limit):
		hits.append(damage)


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
			# 小游戏 choice 只能经会话最终确认提交，无头代理必须跳过，否则事件永远不结算。
			if not state.event_choice_minigame(choices[i]).is_empty():
				continue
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
		"ratio_computed": bool(ratio_stats["computed"]),
		"ratio_reason": str(ratio_stats["reason"]),
		"paired_ratio_p10": ratio_stats["p10"],
		"paired_ratio_p50": ratio_stats["p50"],
		"paired_ratio_p90": ratio_stats["p90"],
	}


static func _paired_ratio_stats(samples: Array, baseline: Array) -> Dictionary:
	var n := mini(samples.size(), baseline.size())
	if n == 0:
		return {
			"computed": false, "reason": "no_comparable_samples",
			"mean_ratio": null, "p10": null, "p50": null, "p90": null, "samples": 0,
		}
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
	if sum_b <= 0.0:
		return {
			"computed": false, "reason": "zero_baseline",
			"mean_ratio": null, "p10": null, "p50": null, "p90": null, "samples": n,
		}
	return {
		"computed": true, "reason": "",
		"mean_ratio": sum_a / sum_b,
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


static func _evaluate_diagnostics(
	paired_matrix: Dictionary, arbitrage_matrix: Dictionary, queue_size: int,
) -> Dictionary:
	# 0) 证据完整性：固定队列必须完整跑完、计数自洽；数据/依赖缺失在 run_simulation 已拦。
	var evidence_failures: Array = []
	for cell: Dictionary in paired_matrix["cells"]:
		var attempts := int(cell.get("attempts", 0))
		var valid := int(cell.get("valid_pairs", 0))
		var invalid := int(cell.get("invalid_pairs", 0))
		var transaction_errors := int(cell.get("transaction_errors", 0))
		var prefix_deaths := int(cell.get("prefix_deaths", 0))
		var pre_boss := int(cell.get("pre_boss_deaths", 0))
		if int(cell.get("queue_size", -1)) != queue_size or attempts != queue_size:
			evidence_failures.append({
				"kind": "queue_not_completed", "weapon": cell["weapon"],
				"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
				"decision": cell["decision"], "attempts": attempts, "queue_size": queue_size,
			})
		if int(cell.get("samples", 0)) != valid:
			evidence_failures.append({
				"kind": "sample_count_mismatch", "weapon": cell["weapon"],
				"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
				"decision": cell["decision"], "samples": int(cell.get("samples", 0)),
				"valid_pairs": valid,
			})
		if cell["decision"] == "no_swap":
			var keep_executed := int(cell.get("keep_executed", 0))
			var keep_not_executed := int(cell.get("keep_not_executed", 0))
			var keep_only := int(cell.get("keep_only", 0))
			var paired_valid := int(cell.get("paired_valid", 0))
			if keep_executed + keep_not_executed != attempts or keep_only != keep_executed - paired_valid:
				evidence_failures.append({
					"kind": "keep_denominator_mismatch", "weapon": cell["weapon"],
					"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
					"keep_executed": keep_executed, "keep_not_executed": keep_not_executed,
					"keep_only": keep_only, "paired_valid": paired_valid, "attempts": attempts,
				})
		elif valid + invalid + transaction_errors + prefix_deaths != attempts:
			evidence_failures.append({
				"kind": "denominator_mismatch", "weapon": cell["weapon"],
				"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
				"decision": cell["decision"], "valid": valid, "invalid": invalid,
				"transaction_errors": transaction_errors, "prefix_deaths": prefix_deaths,
				"pre_boss_deaths": pre_boss, "attempts": attempts,
			})
		var directions: Dictionary = cell.get("directions", {})
		var direction_samples := 0
		for target: String in directions.keys():
			direction_samples += int(directions[target].get("samples", 0))
		if cell["decision"] == "swap" and direction_samples != valid:
			evidence_failures.append({
				"kind": "direction_samples_mismatch", "weapon": cell["weapon"],
				"strategy": cell["strategy"], "fork_floor": cell["fork_floor"],
				"direction_samples": direction_samples, "valid_pairs": valid,
			})
	for pair_res: Dictionary in arbitrage_matrix["pairs"]:
		if int(pair_res.get("attempts", 0)) != queue_size:
			evidence_failures.append({
				"kind": "arbitrage_queue_not_completed", "pair": pair_res["pair"],
				"strategy": pair_res["strategy"], "attempts": int(pair_res.get("attempts", 0)),
				"queue_size": queue_size,
			})
		var pair_transaction_errors := int(pair_res.get("transaction_errors",
			pair_res.get("denominators", {}).get("transaction_errors", 0)))
		if pair_transaction_errors > 0:
			# 事务错误直接记证据错误；已完成的真实终点仍随 pair 输出。
			evidence_failures.append({
				"kind": "arbitrage_transaction_error", "pair": pair_res["pair"],
				"strategy": pair_res["strategy"], "transaction_errors": pair_transaction_errors,
				"valid_sets": int(pair_res.get("valid_sets", 0)),
				"endpoints": pair_res.get("endpoints", {}),
				"denominators": pair_res.get("denominators", {}),
			})
		if not bool(pair_res["denominators"].get("sum_matches_attempts", false)):
			evidence_failures.append({
				"kind": "arbitrage_denominator_mismatch", "pair": pair_res["pair"],
				"strategy": pair_res["strategy"], "denominators": pair_res["denominators"],
			})
	var floor_two: Dictionary = paired_matrix.get("floor_denominators", {}).get(2, {})
	if not floor_two.is_empty():
		if not bool(floor_two.get("denominator_consistent", false)):
			evidence_failures.append({
				"kind": "floor_denominator_mismatch", "floor": 2,
				"fixed_queue": floor_two,
			})
		var reached := int(floor_two.get("reached_floor", 0))
		var accounted := int(floor_two.get("died_before_boss", 0)) \
			+ int(floor_two.get("boss_not_killed", 0)) + int(floor_two.get("completed", 0)) \
			+ int(floor_two.get("interrupted", 0))
		if reached != accounted:
			evidence_failures.append({
				"kind": "floor_boss_denominator_mismatch", "floor": 2,
				"reached_floor": reached, "accounted": accounted,
				"fixed_queue": floor_two,
			})

	# 1) 参考对照：原规格 0.90–1.10（诊断信号，不是验收门槛）。
	var reference_mixed: Array = []
	var reference_directions: Array = []
	var prebuffer_mixed: Array = []
	var prebuffer_directions: Array = []
	var no_estimate_cells: Array = []
	var no_estimate_directions: Array = []
	var paired_currency_anomalies := 0
	var worst_direction: Variant = null
	var worst_deviation := -1.0
	var any_estimate := false
	for cell: Dictionary in paired_matrix["cells"]:
		if cell["decision"] != "swap":
			continue
		paired_currency_anomalies += int(cell.get("currency_anomalies", 0))
		if not bool(cell.get("ratio_computed", true)):
			no_estimate_cells.append({
				"weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "samples": int(cell.get("valid_pairs", 0)),
				"reason": str(cell.get("ratio_reason", "no_comparable_samples")),
			})
		else:
			any_estimate = true
			var ratio := float(cell["ratio_vs_no_swap"])
			var cell_ref := {
				"weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "ratio": ratio,
				"samples": int(cell.get("valid_pairs", 0)),
			}
			if ratio < REFERENCE_RATIO_MIN or ratio > REFERENCE_RATIO_MAX:
				reference_mixed.append(cell_ref)
			if ratio < PREBUFFER_RATIO_MIN or ratio > PREBUFFER_RATIO_MAX:
				prebuffer_mixed.append(cell_ref.duplicate())
		var directions: Dictionary = cell.get("directions", {})
		for target: String in directions.keys():
			if not bool(directions[target].get("computed", true)):
				no_estimate_directions.append({
					"weapon": cell["weapon"], "strategy": cell["strategy"],
					"fork_floor": cell["fork_floor"], "target": target,
					"samples": int(directions[target].get("samples", 0)),
					"reason": str(directions[target].get("reason", "no_comparable_samples")),
				})
				continue
			any_estimate = true
			var direction_ratio := float(directions[target].get("mean_ratio", 0.0))
			var direction_ref := {
				"weapon": cell["weapon"], "strategy": cell["strategy"],
				"fork_floor": cell["fork_floor"], "target": target,
				"ratio": direction_ratio, "samples": int(directions[target].get("samples", 0)),
			}
			var deviation := absf(direction_ratio - 1.0)
			if deviation > worst_deviation:
				worst_deviation = deviation
				worst_direction = direction_ref.duplicate()
				worst_direction["deviation"] = deviation
			if direction_ratio < REFERENCE_RATIO_MIN or direction_ratio > REFERENCE_RATIO_MAX:
				reference_directions.append(direction_ref)
			if direction_ratio < PREBUFFER_RATIO_MIN or direction_ratio > PREBUFFER_RATIO_MAX:
				prebuffer_directions.append(direction_ref.duplicate())

	# 2) 套利：条件比值（两分支均到达第二次换武器）与全部分母/终点。
	var arb_findings: Array = []
	var arbitrage_currency_anomalies := 0
	var no_estimate_pairs := 0
	for pair_res: Dictionary in arbitrage_matrix["pairs"]:
		arbitrage_currency_anomalies += int(pair_res.get("invariant_failures", 0))
		if not bool(pair_res["conditional"].get("computed", false)):
			no_estimate_pairs += 1
		if bool(pair_res["finding"]):
			arb_findings.append({
				"pair": pair_res["pair"], "strategy": pair_res["strategy"],
				"ratio_vs_upper": pair_res["conditional"].get("ratio_vs_upper"),
				"valid_sets": int(pair_res["valid_sets"]),
				"denominators": pair_res["denominators"],
				"invariant_failures": int(pair_res["invariant_failures"]),
			})

	# 3) Boss：只作诊断参考，按层并列；第 2/3 层为代理基准。
	var boss := {}
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		var same_seed := {}
		if floor_idx in FORK_FLOORS:
			for strategy: String in STRATEGIES:
				same_seed[strategy] = paired_matrix["boss_comparison"].get(strategy, {}).get(floor_idx, {})
		boss[floor_idx] = {
			"reference_interval": BOSS_REFERENCE_INTERVALS[floor_idx],
			"proxy": floor_idx in BOSS_PROXY_FLOORS,
			"per_weapon": paired_matrix["floor_boss_metrics"][floor_idx],
			"fixed_queue": paired_matrix.get("floor_denominators", {}).get(floor_idx, {}),
			"same_seed": same_seed,
			"note": "仅参考；Boss 前死亡/未击杀/中断分母见 fixed_queue 与 same_seed.per_weapon",
		}

	var status := "DIAGNOSTIC_IN_BAND"
	if not evidence_failures.is_empty():
		status = "EVIDENCE_ERROR"
	elif not reference_mixed.is_empty() or not reference_directions.is_empty() \
			or not arb_findings.is_empty() or paired_currency_anomalies > 0:
		status = "DIAGNOSTIC_OUT_OF_BAND"
	elif not any_estimate:
		status = "DIAGNOSTIC_NO_ESTIMATE"

	return {
		"status": status,
		"evidence": {
			"complete": evidence_failures.is_empty(),
			"failures": evidence_failures,
			"queue_size": queue_size,
			"note": "固定种子队列；失败/无效计入分母，不补抽",
		},
		"reference": {
			"ratio_interval": [REFERENCE_RATIO_MIN, REFERENCE_RATIO_MAX],
			"label": "#88 换武器强度参考带，另有分母与套利条件",
			"mixed_failures": reference_mixed,
			"direction_failures": reference_directions,
			"no_estimate_cells": no_estimate_cells,
			"no_estimate_directions": no_estimate_directions,
			"worst_direction": worst_direction,
			"counts": {
				"mixed_failures": reference_mixed.size(),
				"direction_failures": reference_directions.size(),
				"mixed_cells": 24,
				"directions": 72,
				"no_estimate_cells": no_estimate_cells.size(),
				"no_estimate_directions": no_estimate_directions.size(),
			},
		},
		"prebuffer": {
			"ratio_interval": [PREBUFFER_RATIO_MIN, PREBUFFER_RATIO_MAX],
			"label": "调参前置缓冲（仅报告，不参与状态）",
			"mixed_failures": prebuffer_mixed,
			"direction_failures": prebuffer_directions,
			"counts": {
				"mixed_failures": prebuffer_mixed.size(),
				"direction_failures": prebuffer_directions.size(),
			},
		},
		"arbitrage": {
			"findings": arb_findings,
			"no_estimate_pairs": no_estimate_pairs,
			"summary": arbitrage_matrix["summary"],
			"note": "条件比值 = 两分支均到达第二次换武器后的 A→B→A / 不换或单换上限；分母与四分支终点单列",
		},
		"currency_anomalies": {"paired": paired_currency_anomalies, "arbitrage": arbitrage_currency_anomalies},
		"boss": boss,
		"counts": {
			"cells": paired_matrix["cells"].size(),
			"arbitrage_pairs": arbitrage_matrix["pairs"].size(),
			"evidence_failures": evidence_failures.size(),
			"reference_mixed": reference_mixed.size(),
			"reference_directions": reference_directions.size(),
			"prebuffer_mixed": prebuffer_mixed.size(),
			"prebuffer_directions": prebuffer_directions.size(),
			"arbitrage_findings": arb_findings.size(),
			"no_estimate_cells": no_estimate_cells.size(),
			"no_estimate_directions": no_estimate_directions.size(),
		},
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


static func _write_reports(output_dir: String, report: Dictionary) -> bool:
	var abs_dir := ProjectSettings.globalize_path("res://" + output_dir) if not output_dir.begins_with("res://") and not output_dir.contains(":") else ProjectSettings.globalize_path(output_dir)
	var dir_error := DirAccess.make_dir_recursive_absolute(abs_dir)
	if dir_error != OK or not DirAccess.dir_exists_absolute(abs_dir):
		push_error("balance_runner: 无法创建报告目录 %s（%s）" % [abs_dir, error_string(dir_error)])
		return false

	var json_path := abs_dir.path_join("balance_report.json")
	var md_path := abs_dir.path_join("balance_summary.md")
	# 一次性写入：任一工件已存在（文件或目录）就拒绝，保留原工件；复跑请指定新目录。
	if FileAccess.file_exists(md_path) or FileAccess.file_exists(json_path) \
			or DirAccess.dir_exists_absolute(md_path) or DirAccess.dir_exists_absolute(json_path):
		push_error("balance_runner: 报告目录已有工件，拒绝覆盖（%s）；请为本次复跑指定新目录" % abs_dir)
		return false

	var suffix := ".%d.%s" % [OS.get_process_id(), Crypto.new().generate_random_bytes(4).hex_encode()]
	var tmp_md := md_path + ".tmp" + suffix
	var tmp_json := json_path + ".tmp" + suffix
	var md_text := _format_markdown_summary(report)
	var json_text := JSON.stringify(report, "\t")
	if not _write_verified(tmp_md, md_text) or not _write_verified(tmp_json, json_text):
		_cleanup_report_files([tmp_md, tmp_json])
		return false

	# 先发布 Markdown，最后发布 JSON 作为完成标记；任一步失败不留新 complete JSON。
	if DirAccess.rename_absolute(tmp_md, md_path) != OK:
		_cleanup_report_files([tmp_md, tmp_json])
		return false
	if DirAccess.rename_absolute(tmp_json, json_path) != OK:
		_cleanup_report_files([tmp_md, tmp_json])
		return false
	if not FileAccess.file_exists(md_path) or not FileAccess.file_exists(json_path):
		push_error("balance_runner: 报告发布后校验失败（%s / %s）" % [md_path, json_path])
		return false
	return true


static func _write_verified(path: String, text: String) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("balance_runner: 无法写临时报告 %s（%s）" % [path, error_string(FileAccess.get_open_error())])
		return false
	file.store_string(text)
	var write_error := file.get_error()
	file.close()
	if write_error != OK:
		push_error("balance_runner: 临时报告写入失败 %s（%s）" % [path, error_string(write_error)])
		return false
	var readback := FileAccess.get_file_as_string(path)
	if readback.length() != text.length() or _sha256_text(readback) != _sha256_text(text):
		push_error("balance_runner: 临时报告回读校验失败 %s" % path)
		return false
	return true


static func _cleanup_report_files(paths: Array) -> void:
	for path: String in paths:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


static func _format_markdown_summary(report: Dictionary) -> String:
	var meta: Dictionary = report.get("meta", {})
	var diagnostics: Dictionary = report.get("diagnostics", {})
	var lines: Array[String] = [
		"# 阶段 4 平衡筛查诊断报告（非验收）",
		"",
		"- 状态：**%s**（关单须核验完整分母、比值与货币）" % report.get("status", "EVIDENCE_ERROR"),
		"- 档位：`%s`（固定种子队列 `%d`）" % [meta.get("tier", "?"), int(meta.get("queue_size", 0))],
		"- main 基线：`%s`（来源 `%s`）" % [
			meta.get("main_baseline_sha", "?"), meta.get("baseline_source", "?"),
		],
		"- 候选 SHA：`%s`（dirty=%s）" % [meta.get("candidate_sha", "?"), str(meta.get("dirty", "?"))],
		"- 模型指纹：`%s`（依赖 `%d` 个文件）" % [
			meta.get("model_fingerprint", "?"), meta.get("dependencies", {}).size(),
		],
		"- 数据哈希：`%s`" % meta.get("data_hash", "?"),
		"- Godot：`%s`；耗时 `%d ms`" % [meta.get("godot_version", "?"), int(meta.get("elapsed_ms", 0))],
		"",
	]
	var evidence: Dictionary = report.get("evidence", {})
	lines.append("- 证据完整性：**%s**（失败 `%d`）" % [
		"COMPLETE" if bool(evidence.get("complete", false)) else "INCOMPLETE",
		evidence.get("failures", []).size(),
	])
	if not evidence.get("failures", []).is_empty():
		lines.append_array(["", "## 证据/工具错误", ""])
		for failure: Dictionary in evidence["failures"].slice(0, 40):
			lines.append("- `%s`" % JSON.stringify(failure))
		return "\n".join(lines) + "\n"

	var reference: Dictionary = diagnostics.get("reference", {})
	var prebuffer: Dictionary = diagnostics.get("prebuffer", {})
	var counts: Dictionary = diagnostics.get("counts", {})
	lines.append_array([
		"", "## 换武器强度参考带（`0.90–1.10`）", "",
		"- 混合均值越界：`%d/%d`" % [int(counts.get("reference_mixed", 0)), int(counts.get("mixed_cells", 24))],
		"- 分目标方向越界：`%d/%d`" % [int(counts.get("reference_directions", 0)), int(counts.get("directions", 72))],
		"- 显式无估计：混合 `%d`、方向 `%d`（无可比样本或零基准，不计作 0 越界）" % [
			int(counts.get("no_estimate_cells", 0)), int(counts.get("no_estimate_directions", 0)),
		],
	])
	for item: Dictionary in reference.get("no_estimate_cells", []):
		lines.append("- 无估计混合 `%s/%s/f%d`（%s，n=%d）" % [
			item["weapon"], item["strategy"], int(item["fork_floor"]) + 1,
			item["reason"], int(item["samples"]),
		])
	for item: Dictionary in reference.get("no_estimate_directions", []):
		lines.append("- 无估计方向 `%s/%s/f%d -> %s`（%s，n=%d）" % [
			item["weapon"], item["strategy"], int(item["fork_floor"]) + 1, item["target"],
			item["reason"], int(item["samples"]),
		])
	var worst: Variant = reference.get("worst_direction", null)
	if worst is Dictionary:
		lines.append("- 最差有效方向：`%s/%s/f%d -> %s` = `%.4f`（偏离 `%.4f`，n=%d）" % [
			worst["weapon"], worst["strategy"], int(worst["fork_floor"]) + 1, worst["target"],
			float(worst["ratio"]), float(worst["deviation"]), int(worst["samples"]),
		])
	for failure: Dictionary in reference.get("mixed_failures", []):
		lines.append("- 混合 `%s/%s/f%d` = `%.4f`（n=%d）" % [
			failure["weapon"], failure["strategy"], int(failure["fork_floor"]) + 1,
			float(failure["ratio"]), int(failure["samples"]),
		])
	for failure: Dictionary in reference.get("direction_failures", []):
		lines.append("- 方向 `%s/%s/f%d -> %s` = `%.4f`（n=%d）" % [
			failure["weapon"], failure["strategy"], int(failure["fork_floor"]) + 1,
			failure["target"], float(failure["ratio"]), int(failure["samples"]),
		])
	lines.append_array([
		"", "## 调参前置缓冲（`0.93–1.07`，仅报告，不参与状态）", "",
		"- 混合越界：`%d`；分目标越界：`%d`" % [
			int(prebuffer.get("counts", {}).get("mixed_failures", 0)),
			int(prebuffer.get("counts", {}).get("direction_failures", 0)),
		],
	])

	lines.append_array([
		"", "## Boss 时长（仅参考；第 2/3 层使用阶段 5 生产波次代理）", "",
		"| 层 | 参考区间 | 代理 | 武器 | 样本 | 未击杀率 | 中位(s) | P90(s) |",
		"|---|---|---|---|---|---|---|---|",
	])
	for floor_idx in RouteGenerator.FLOOR_COUNT:
		var floor_info: Dictionary = diagnostics.get("boss", {}).get(floor_idx, {})
		var interval: Dictionary = floor_info.get("reference_interval", {})
		var interval_str := "[%.1f, %.1f]" % [float(interval.get("min", 0.0)), float(interval.get("max", 0.0))]
		var proxy := "是" if bool(floor_info.get("proxy", false)) else "否"
		for weapon: String in WEAPONS:
			var metric: Dictionary = floor_info.get("per_weapon", {}).get(weapon, {})
			lines.append("| %d | %s | %s | %s | %d | %.2f%% | %.2f | %.2f |" % [
				floor_idx + 1, interval_str, proxy, weapon, int(metric.get("samples", 0)),
				float(metric.get("non_kill_rate", 0.0)) * 100.0,
				float(metric.get("median_seconds", 0.0)), float(metric.get("p90_seconds", 0.0)),
			])
	lines.append_array([
		"", "### 第 3 层固定队列分母（Boss 参考）", "",
	])
	var floor_two_fixed: Dictionary = diagnostics.get("boss", {}).get(2, {}).get("fixed_queue", {})
	if floor_two_fixed.is_empty():
		lines.append("- 无固定队列数据")
	else:
		lines.append("- 队列尝试 `%d`；keep 实际执行 `%d`；keep 对照失败 `%d`；前缀死亡 `%d`" % [
			int(floor_two_fixed.get("queue_attempts", 0)), int(floor_two_fixed.get("reached_floor", 0)),
			int(floor_two_fixed.get("keep_only", 0)), int(floor_two_fixed.get("prefix_deaths", 0)),
		])
		lines.append("- 前缀事务 `%d`；keep 提交失败 `%d`；keep 后事务 `%d`；swap 对照失败 `%d`" % [
			int(floor_two_fixed.get("prefix_transaction_errors", 0)),
			int(floor_two_fixed.get("keep_commit_errors", 0)),
			int(floor_two_fixed.get("keep_post_transaction_errors", 0)),
			int(floor_two_fixed.get("comparison_failed", 0)),
		])
		lines.append("- Boss 到达 `%d`；未击杀 `%d`；完成 `%d`；Boss 前死亡 `%d`；中断 `%d`（分母自洽=%s）" % [
			int(floor_two_fixed.get("boss_reached", 0)), int(floor_two_fixed.get("boss_not_killed", 0)),
			int(floor_two_fixed.get("completed", 0)), int(floor_two_fixed.get("died_before_boss", 0)),
			int(floor_two_fixed.get("interrupted", 0)),
			str(floor_two_fixed.get("denominator_consistent", false)),
		])
		lines.append("- 注：%s" % str(floor_two_fixed.get("note", "")))
	lines.append_array([
		"", "### 同种子同投入对照（条件子集：四武器均击杀且到达重选）", "",
		"| 层 | 策略 | 共同击杀 | 武器 | 中位(s) | Boss前死亡 | 未击杀 | 中断 |",
		"|---|---|---|---|---|---|---|---|",
	])
	for floor_idx: int in FORK_FLOORS:
		var floor_info: Dictionary = diagnostics.get("boss", {}).get(floor_idx, {})
		for strategy: String in STRATEGIES:
			var comparison: Dictionary = floor_info.get("same_seed", {}).get(strategy, {})
			for weapon: String in WEAPONS:
				var trajectory: Dictionary = comparison.get("per_weapon", {}).get(weapon, {})
				lines.append("| %d | %s | %d | %s | %.2f | %d | %d | %d |" % [
					floor_idx + 1, strategy, int(comparison.get("common_killed_seeds", 0)), weapon,
					float(comparison.get("killed_medians", {}).get(weapon, -1.0)),
					int(trajectory.get("pre_boss_death", 0)), int(trajectory.get("boss_not_killed", 0)),
					int(trajectory.get("interrupted", 0)),
				])

	lines.append_array([
		"", "## 48 单元配对矩阵（固定队列，不补抽）", "",
		"| 武器 | 策略 | 分叉层 | 决策 | 队列 | 有效配对 | 前缀死亡 | 事务错误 | 无效 | 有效DPS | 中位时长 | 换/不换比值 |",
		"|---|---|---|---|---|---|---|---|---|---|---|---|",
	])
	for cell: Dictionary in report.get("cells", []):
		var ratio_text := "n/a"
		if bool(cell.get("ratio_computed", true)):
			ratio_text = "%.4f" % float(cell["ratio_vs_no_swap"])
		else:
			ratio_text = "n/a(%s)" % str(cell.get("ratio_reason", ""))
		lines.append("| %s | %s | %d | %s | %d | %d | %d | %d | %d | %.2f | %.2f | %s |" % [
			cell["weapon"], cell["strategy"], int(cell["fork_floor"]) + 1, cell["decision"],
			int(cell.get("queue_size", 0)), int(cell.get("valid_pairs", 0)),
			int(cell.get("prefix_deaths", 0)), int(cell.get("transaction_errors", 0)),
			int(cell.get("invalid_pairs", 0)),
			float(cell["mean_effective_dps"]), float(cell["median_kill_seconds"]),
			ratio_text,
		])

	lines.append_array([
		"", "## A→B→A 套利（条件比值：两分支均到达第二次换武器）", "",
		"- 无估计组 `%d`；换武器货币异常 `%d` 次，往返分支货币异常 `%d` 次。" % [
			int(diagnostics.get("arbitrage", {}).get("no_estimate_pairs", 0)),
			int(diagnostics.get("currency_anomalies", {}).get("paired", 0)),
			int(diagnostics.get("currency_anomalies", {}).get("arbitrage", 0)),
		],
		"",
		"| 策略 | 路径 | 尝试 | 有效 | 条件比上限 | 首次未达 | 事务错误 | 二次未达A | 二次未达B | 双方未达 | 发现 |",
		"|---|---|---|---|---|---|---|---|---|---|---|",
	])
	for pair_res: Dictionary in report.get("arbitrage_pairs", []):
		var denominators: Dictionary = pair_res.get("denominators", {})
		var conditional: Dictionary = pair_res.get("conditional", {})
		var ratio_text := "n/a"
		if bool(conditional.get("computed", false)) and conditional.get("ratio_vs_upper") != null:
			ratio_text = "%.4f" % float(conditional["ratio_vs_upper"])
		lines.append("| %s | %s | %d | %d | %s | %d | %d | %d | %d | %d | %s |" % [
			pair_res["strategy"], pair_res["pair"], int(pair_res.get("attempts", 0)),
			int(pair_res.get("valid_sets", 0)), ratio_text,
			int(denominators.get("not_reached_first_reselect", 0)),
			int(denominators.get("transaction_errors", 0)),
			int(denominators.get("not_reached_second_reselect_aa", 0)),
			int(denominators.get("not_reached_second_reselect_ab", 0)),
			int(denominators.get("not_reached_second_reselect_both", 0)),
			"是" if bool(pair_res.get("finding", false)) else "否",
		])
	lines.append_array([
		"", "### 四分支终点（floor 2 后：completed / died / boss_killed / transaction_errors / not_executed）", "",
		"| 策略 | 路径 | A→A→A | A→B→B | A→A→B | A→B→A |", "|---|---|---|---|---|---|",
	])
	for pair_res: Dictionary in report.get("arbitrage_pairs", []):
		var endpoints: Dictionary = pair_res.get("endpoints", {})
		var cells: Array[String] = []
		for branch: String in ["aaa", "abb", "aab", "aba"]:
			var endpoint: Dictionary = endpoints.get(branch, {})
			cells.append("%d/%d/%d/%d/%d" % [
				int(endpoint.get("completed", 0)), int(endpoint.get("died", 0)),
				int(endpoint.get("boss_killed", 0)), int(endpoint.get("transaction_errors", 0)),
				int(endpoint.get("not_executed", 0)),
			])
		lines.append("| %s | %s | %s |" % [pair_res["strategy"], pair_res["pair"], " | ".join(cells)])

	lines.append_array([
		"", "## 生产接缝回归（由 `scripts/run_tests.ps1` 覆盖；本工具不伪造界面计数）", "",
	])
	for regression: Dictionary in report.get("production_regressions", []):
		lines.append("- `%s::%s` — %s" % [
			regression["path"], regression["test"], regression["note"],
		])
	lines.append_array(["", "## 模型近似（只标注，不改变生产玩法）", ""])
	for limitation: Dictionary in report.get("model_limitations", []):
		lines.append("- `%s`：%s" % [limitation["id"], limitation["note"]])
	return "\n".join(lines) + "\n"


static func _print_console_summary(
	report: Dictionary, output_dir: String, compact := false, wrote_reports := true,
) -> void:
	var meta: Dictionary = report.get("meta", {})
	var status := str(report.get("status", "EVIDENCE_ERROR"))
	var diagnostics: Dictionary = report.get("diagnostics", {})
	var counts: Dictionary = diagnostics.get("counts", {})
	var evidence: Dictionary = report.get("evidence", {})
	print("BALANCE_TOOL tier=%s queue=%d cells=%d pairs=%d elapsed_ms=%d" % [
		meta.get("tier", "?"), int(meta.get("queue_size", 0)),
		report.get("cells", []).size(), report.get("arbitrage_pairs", []).size(),
		int(meta.get("elapsed_ms", 0)),
	])
	print("BALANCE_STATUS=%s evidence_complete=%s failures=%d baseline=%s" % [
		status, str(evidence.get("complete", false)), evidence.get("failures", []).size(),
		str(meta.get("baseline_source", "?")),
	])
	print("BALANCE_REFERENCE interval=%s mixed_out=%d/%d directions_out=%d/%d no_estimate=%d/%d" % [
		JSON.stringify(diagnostics.get("reference", {}).get("ratio_interval", [])),
		int(counts.get("reference_mixed", 0)), int(counts.get("mixed_cells", 24)),
		int(counts.get("reference_directions", 0)), int(counts.get("directions", 72)),
		int(counts.get("no_estimate_directions", 0)), int(counts.get("no_estimate_cells", 0)),
	])
	print("BALANCE_PREBUFFER interval=%s mixed_out=%d directions_out=%d" % [
		JSON.stringify(diagnostics.get("prebuffer", {}).get("ratio_interval", [])),
		int(counts.get("prebuffer_mixed", 0)), int(counts.get("prebuffer_directions", 0)),
	])
	print("BALANCE_ARBITRAGE findings=%d/%d no_valid=%d denominator_mismatch=%d" % [
		int(counts.get("arbitrage_findings", 0)), report.get("arbitrage_pairs", []).size(),
		int(report.get("arbitrage_summary", {}).get("pairs_without_valid_sets", 0)),
		int(report.get("arbitrage_summary", {}).get("denominator_mismatch", 0)),
	])
	var boss_floor: Dictionary = diagnostics.get("boss", {}).get(0, {})
	var first_strategy: Dictionary = boss_floor.get("same_seed", {}).get(STRATEGIES[0], {})
	print("BALANCE_BOSS floor1_common_killed=%d common_medians=%s proxy_floors=%s" % [
		int(first_strategy.get("common_killed_seeds", 0)),
		JSON.stringify(first_strategy.get("killed_medians", {})),
		JSON.stringify(BOSS_PROXY_FLOORS),
	])
	var worst: Variant = diagnostics.get("reference", {}).get("worst_direction", null)
	if worst is Dictionary:
		print("BALANCE_WORST direction=%s/%s/f%d->%s ratio=%.4f deviation=%.4f n=%d" % [
			worst.get("weapon", "?"), worst.get("strategy", "?"),
			int(worst.get("fork_floor", 0)) + 1, worst.get("target", "?"),
			float(worst.get("ratio", 0.0)), float(worst.get("deviation", 0.0)),
			int(worst.get("samples", 0)),
		])
	else:
		print("BALANCE_WORST no_estimate")
	print("BALANCE_META candidate=%s dirty=%s fingerprint=%s data_hash=%s" % [
		str(meta.get("candidate_sha", "?")), str(meta.get("dirty", "?")),
		str(meta.get("model_fingerprint", "?")).substr(0, 16),
		str(meta.get("data_hash", "?")).substr(0, 16),
	])
	if wrote_reports:
		print("BALANCE_REPORT dir=%s" % output_dir)
	else:
		print("BALANCE_REPORT_WRITE_FAILED dir=%s" % output_dir)
	if compact:
		return
	# 非 compact：补充逐项越界明细（stdout 仍只作摘要，完整证据落 reports）。
	for failure: Dictionary in diagnostics.get("reference", {}).get("mixed_failures", []):
		print("BALANCE_DETAIL mixed %s/%s/f%d ratio=%.4f n=%d" % [
			failure["weapon"], failure["strategy"], int(failure["fork_floor"]) + 1,
			float(failure["ratio"]), int(failure["samples"]),
		])
	for failure: Dictionary in diagnostics.get("reference", {}).get("direction_failures", []):
		print("BALANCE_DETAIL direction %s/%s/f%d->%s ratio=%.4f n=%d" % [
			failure["weapon"], failure["strategy"], int(failure["fork_floor"]) + 1,
			failure["target"], float(failure["ratio"]), int(failure["samples"]),
		])
	for failure: Dictionary in evidence.get("failures", []):
		print("BALANCE_EVIDENCE_FAILURE %s" % JSON.stringify(failure))
