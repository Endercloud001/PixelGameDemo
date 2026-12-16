class_name RunContent
extends RefCounted

const LEGACY := "stage5_compat"
const CURRENT := "stage6"


# 冻结阶段 5 的成员和适用层，后续目录可独立调整解锁节点与楼层。
const LEGACY_CONTRACTS := [
	"move_speed_common", "move_speed_rare", "move_speed_epic",
	"jump_velocity_common", "jump_velocity_rare", "jump_velocity_epic",
	"sword_gait_common", "sword_gait_rare", "sword_gait_epic",
	"float_fall_common", "float_fall_rare", "float_fall_epic",
	"jump_burst_common", "jump_burst_rare", "jump_burst_epic",
	"coyote_grace_common", "coyote_grace_rare", "coyote_grace_epic",
	"attack_damage_common", "attack_damage_rare", "attack_damage_epic",
	"attack_anticipation_common", "attack_anticipation_rare", "attack_anticipation_epic",
	"attack_recovery_common", "attack_recovery_rare", "attack_recovery_epic",
	"attack_range_common", "attack_range_rare", "attack_range_epic",
	"crit_chance_common", "crit_chance_rare", "crit_chance_epic",
	"invulnerability_common", "invulnerability_rare", "invulnerability_epic",
	"max_health_common", "max_health_rare", "max_health_epic",
	"landing_grace_common", "landing_grace_rare", "landing_grace_epic",
	"gale_stride_common", "gale_stride_rare", "gale_stride_epic",
	"steady_aim_common", "steady_aim_rare", "steady_aim_epic",
	"dual_blades_attack_move_speed_common", "bow_attack_move_speed_common", "staff_attack_move_speed_common",
	"dual_blades_attack_move_speed_rare", "bow_attack_move_speed_rare", "staff_attack_move_speed_rare",
	"dual_blades_attack_move_speed_epic", "bow_attack_move_speed_epic", "staff_attack_move_speed_epic",
	"dual_blades_attack_damage_common", "bow_attack_damage_common", "staff_attack_damage_common",
	"dual_blades_attack_damage_rare", "bow_attack_damage_rare", "staff_attack_damage_rare",
	"dual_blades_attack_damage_epic", "bow_attack_damage_epic", "staff_attack_damage_epic",
	"dual_blades_attack_anticipation_common", "bow_attack_anticipation_common", "staff_attack_anticipation_common",
	"dual_blades_attack_anticipation_rare", "bow_attack_anticipation_rare", "staff_attack_anticipation_rare",
	"dual_blades_attack_anticipation_epic", "bow_attack_anticipation_epic", "staff_attack_anticipation_epic",
	"dual_blades_attack_recovery_common", "bow_attack_recovery_common", "staff_attack_recovery_common",
	"dual_blades_attack_recovery_rare", "bow_attack_recovery_rare", "staff_attack_recovery_rare",
	"dual_blades_attack_recovery_epic", "bow_attack_recovery_epic", "staff_attack_recovery_epic",
	"dual_blades_attack_range_common", "bow_attack_range_common", "staff_attack_range_common",
	"dual_blades_attack_range_rare", "bow_attack_range_rare", "staff_attack_range_rare",
	"dual_blades_attack_range_epic", "bow_attack_range_epic", "staff_attack_range_epic",
	"dual_blades_crit_chance_common", "bow_crit_chance_common", "staff_crit_chance_common",
	"dual_blades_crit_chance_rare", "bow_crit_chance_rare", "staff_crit_chance_rare",
	"dual_blades_crit_chance_epic", "bow_crit_chance_epic", "staff_crit_chance_epic",
	"longsword_heavy_slash", "longsword_blade_wave", "longsword_guard_barrier",
	"longsword_bleeding_slash", "dual_blades_combo_haste", "dual_blades_backstab",
	"dual_blades_aerial_followup", "dual_blades_shadow_leech", "longsword_cleave_arc",
	"longsword_execution", "dual_blades_whirl_blades", "dual_blades_overdrive",
	"bow_rapid_shot", "bow_scatter_shot", "bow_heavy_shot",
	"bow_repeat_shot", "bow_sky_shot", "bow_bloom_shot",
	"staff_accelerando", "staff_sweeping_ray", "staff_super_beam",
	"staff_electrodynamics", "staff_bloodfire", "staff_time_distortion",
	"staff_petrification", "staff_cold_current", "staff_ice_lance",
	"staff_hailstorm", "bow_blast_shot", "bow_hunter_mark",
	"staff_frost_nova", "staff_siphon_orb",
]
const LEGACY_EVENTS := {
	"blood_scale": [1, 3],
	"rain_well": [1, 3],
	"closed_counter": [1, 3],
	"lost_knife": [1, 3],
	"second_stamp": [1, 3],
	"back_alley": [1, 3],
	"pawn_step": [1, 3],
	"odd_cup": [1, 3],
	"paper_bird": [1, 3],
	"night_watch": [1, 3],
	"warm_stone": [1, 3],
	"empty_drawer": [1, 3],
	"rust_nest": [2, 2],
	"gear_choir": [2, 2],
	"hollow_crown": [3, 3],
	"last_light": [3, 3],
	"stack_sort_stall": [2, 3],
	"klotski_box": [2, 3],
	"card_rack": [2, 3],
	"dealer_corner": [2, 3],
	"buried_wire": [3, 3],
}


static func unlocked(snapshot: Dictionary, node: int) -> bool:
	if snapshot.get("content_mode") != CURRENT:
		return false
	# JSON 回读时节点为浮点数，Array.has 按类型匹配。
	for id in snapshot.unlocked_gameplay_nodes:
		if int(id) == node:
			return true
	return false


static func valid_unlock(node: Variant) -> bool:
	return (node is int or node is float) and node == int(node) and node >= 0 and node <= 21


static func includes(entry: Dictionary, snapshot: Dictionary) -> bool:
	var node := int(entry.get("unlock_node", 0))
	return node == 0 or unlocked(snapshot, node)


static func opening(nodes: Array = []) -> Dictionary:
	return {"content_mode": CURRENT, "unlocked_gameplay_nodes": nodes.duplicate()}


static func legacy() -> Dictionary:
	return {"content_mode": LEGACY, "unlocked_gameplay_nodes": []}


static func valid(snapshot: Variant) -> bool:
	if not snapshot is Dictionary or snapshot.get("content_mode") not in [LEGACY, CURRENT]:
		return false
	var nodes: Variant = snapshot.get("unlocked_gameplay_nodes")
	if not nodes is Array or (snapshot.content_mode == LEGACY and not nodes.is_empty()):
		return false
	var seen := {}
	for id in nodes:
		if not (id is int or id is float) or id != int(id) or id < 1 or id > 21 \
				or int(id) in [13, 14, 15] or seen.has(int(id)):
			return false
		seen[int(id)] = true
	return true
