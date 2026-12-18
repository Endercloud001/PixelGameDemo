extends RefCounted


static func plan(seed_value: int, node_index: int, node_type: String) -> Dictionary:
	var wave := EnemyWaveCatalog.wave_for(seed_value, 1, node_index, node_type, "robot")
	if node_type == RouteGenerator.TYPE_BOSS:
		return {"configure": configure_host}
	return wave


static func configure_host(room: BattleRoom) -> void:
	room.configure_robot_boss()
