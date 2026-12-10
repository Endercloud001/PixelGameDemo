class_name PlayerProjectile
extends RefCounted

const MAX_LIFETIME_TICKS := 180
const MAX_BOUNCES_PER_TICK := 2
const WALL_CLEARANCE := 0.01

var position: Vector2
var velocity: Vector2
var damage: int
var scaled_damage: float
var attack_id: int
var base_damage: float
var source_kind: String
var hit_effects: Dictionary
var penetration: int
var bounces: int
var lifetime_ticks: int
var color: Color
var radius: int
var visual_style: String = "default"
var max_distance: float = 0.0
var traveled_distance: float = 0.0
var gravity: float = 0.0
var charge_ratio: float = 1.0
var _hit_spawns: Array[int] = []


func launch(spec: Dictionary, id: int, damage_multiplier: float) -> void:
	position = spec["origin"]
	velocity = spec["velocity"]
	scaled_damage = float(spec["damage"]) * damage_multiplier
	damage = maxi(1, roundi(scaled_damage))
	attack_id = id
	base_damage = spec.get("base_damage", maxf(1.0, float(spec["damage"])))
	source_kind = spec.get("source_kind", "primary")
	hit_effects = spec.get("hit_effects", {})
	penetration = maxi(0, int(spec.get("penetration", 0)))
	bounces = maxi(0, int(spec.get("bounces", 0)))
	lifetime_ticks = clampi(int(spec.get("lifetime_ticks", 90)), 1, MAX_LIFETIME_TICKS)
	color = spec.get("color", Color(0.67, 0.91, 1.0))
	radius = spec.get("radius", 0)
	visual_style = str(spec.get("visual_style", "default"))
	max_distance = float(spec.get("max_distance", 0.0))
	traveled_distance = 0.0
	gravity = float(spec.get("gravity", 0.0))
	charge_ratio = clampf(float(spec.get("charge_ratio", 1.0)), 0.0, 1.0)
	_hit_spawns.clear()


## 返回下一 tick 是否仍在飞。每一段先取墙与受击框交点中最早的一处。
func advance(delta: float, enemies: Array[Enemy], wall_ray: Callable, hit_enemy: Callable) -> bool:
	if gravity != 0.0:
		velocity.y += gravity * delta
	var remaining := delta
	var reflections := 0
	while remaining > 0.0 and not velocity.is_zero_approx():
		var end := position + velocity * remaining
		var wall: Dictionary = wall_ray.call(position, end)
		var wall_fraction := INF
		if not wall.is_empty():
			wall_fraction = position.distance_to(wall["position"]) / position.distance_to(end)

		var target: Enemy
		var target_fraction := wall_fraction
		for enemy in enemies:
			if not is_instance_valid(enemy) or not enemy.is_targetable() or _hit_spawns.has(enemy.get_spawn_id()):
				continue
			var fraction := INF
			for box: Rect2 in enemy.get_hurt_boxes():
				fraction = minf(fraction, entry_fraction(position, end, box.grow(radius)))
			if radius > 0 and fraction < wall_fraction and not is_inf(fraction):
				if not wall_ray.call(position.lerp(end, fraction), enemy.get_visual_anchor()).is_empty():
					continue
			if fraction < target_fraction or (target != null and fraction == target_fraction and enemy.spawn_serial < target.spawn_serial):
				target = enemy
				target_fraction = fraction

		if target != null:
			var source := position
			var next_pos := position.lerp(end, target_fraction)
			traveled_distance += position.distance_to(next_pos)
			position = next_pos
			remaining *= 1.0 - target_fraction
			_hit_spawns.append(target.get_spawn_id())
			if hit_enemy.call(target, self, source):
				if penetration == 0:
					return false
				penetration -= 1
		elif not wall.is_empty():
			var normal: Vector2 = wall["normal"]
			if bounces == 0 or normal.is_zero_approx():
				return false
			bounces -= 1
			reflections += 1
			var bounce_pos: Vector2 = wall["position"] + normal * WALL_CLEARANCE
			traveled_distance += position.distance_to(wall["position"])
			position = bounce_pos
			velocity = velocity.bounce(normal)
			remaining *= 1.0 - wall_fraction
			if reflections >= MAX_BOUNCES_PER_TICK:
				break
		else:
			traveled_distance += position.distance_to(end)
			position = end
			break
	if max_distance > 0.0 and traveled_distance >= max_distance:
		return false
	lifetime_ticks -= 1
	return lifetime_ticks > 0


## 线段与轴对齐矩形的进入比例。起点在矩形内时交点为 0。
static func entry_fraction(from: Vector2, to: Vector2, box: Rect2) -> float:
	var offset := to - from
	var enter := 0.0
	var exit := 1.0
	for axis in 2:
		if is_zero_approx(offset[axis]):
			if from[axis] < box.position[axis] or from[axis] > box.end[axis]:
				return INF
			continue
		var a := (box.position[axis] - from[axis]) / offset[axis]
		var b := (box.end[axis] - from[axis]) / offset[axis]
		enter = maxf(enter, minf(a, b))
		exit = minf(exit, maxf(a, b))
		if enter > exit:
			return INF
	return enter
