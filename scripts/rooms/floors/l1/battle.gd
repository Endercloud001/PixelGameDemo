extends RefCounted

const L1Profiles := preload("res://scripts/rooms/floors/l1/profiles.gd")


static func plan(seed_value: int, node_index: int, node_type: String) -> Dictionary:
	match node_type:
		RouteGenerator.TYPE_ELITE:
			return {"kinds": [Enemy.KIND_ELITE]}
		RouteGenerator.TYPE_BOSS:
			return {"kinds": [Enemy.KIND_CHIMERA_BOSS], "rig_id": "chimera_boss"}
	var beetle := L1Profiles.profile("fern_beetle")
	var roll := absi(hash("%d:battle:0:%d" % [seed_value, node_index]))
	match roll % 3:
		0:
			return {"kinds": [Enemy.KIND_CHASER], "profiles": [beetle]}
		1:
			return {"kinds": [Enemy.KIND_CHASER, Enemy.KIND_PLANT], "profiles": [beetle, {}]}
		_:
			return {"kinds": [Enemy.KIND_PLANT, Enemy.KIND_CHASER], "profiles": [{}, beetle]}
