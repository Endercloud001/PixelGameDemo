extends RefCounted


static func plan(seed_value: int, node_index: int, node_type: String) -> Dictionary:
	var wave := EnemyWaveCatalog.wave_for(seed_value, 1, node_index, node_type, "fantasy_beast")
	if node_type == RouteGenerator.TYPE_BOSS:
		wave["rig_id"] = "chimera_boss"
	return wave
