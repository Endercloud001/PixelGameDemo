extends RefCounted

## 第 1 层普通怪实例配置。首层普通战仍复用 `Enemy.KIND_CHASER` 的追击骨架，
## 蕨芽甲虫通过 `attack` 配置启用「压低前足 → 短扑咬」行为，并由
## `sprite_meta` 提供待机、移动、压低前足与扑咬四组动作。
const PROFILES := {
	"fern_beetle": {
		"id": "fern_beetle",
		"sprite_meta": "res://assets/sprites/enemies/regular_enemy/fern_beetle/fern_beetle_meta.json",
		"body_size": Vector2(30.0, 26.0),
		"move_speed": 42.0,
		"stop_distance": 34.0,
		"attack": {
			"opening_cooldown_ticks": 24,
			"windup_ticks": 18,
			"charge_speed": 190.0,
			"charge_max_ticks": 8,
			"stun_ticks": 14,
			"charge_cooldown_ticks": 40,
		},
		"attack_box": Rect2(8.0, -14.0, 28.0, 28.0),
	},
}


static func profile(id: String) -> Dictionary:
	var entry: Variant = PROFILES.get(id)
	return entry.duplicate(true) if entry is Dictionary else {}
