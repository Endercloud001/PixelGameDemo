extends RefCounted


static func plan(seed_value: int, node_index: int, node_type: String) -> Dictionary:
	var wave := EnemyWaveCatalog.wave_for(seed_value, 2, node_index, node_type, "")
	return wave
