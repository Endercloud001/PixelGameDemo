extends RefCounted


static func create(node_type: String = "boss", seed_value: int = 151, node_index: int = 7) -> BattleRoom:
	var room := preload("res://scenes/rooms/room_01_scale2x.tscn").instantiate() as BattleRoom
	room.set_node_mode(true)
	room.configure_battle(BattleCatalog.new().plan(seed_value, 1, node_index, node_type, "fantasy_beast"))
	return room
