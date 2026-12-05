class_name HitboxResolver
extends RefCounted

## 纯判定框解算：基准框 + 每边有符号偏移 + 朝向镜像 → 世界整数像素矩形。
##
## 不依赖 Node、物理 Shape 或 Area2D；战斗判定只认这里算出的矩形。
## 顺序固定为「先按朝右的局部侧边调整，再以锚点为轴镜像，最后转到世界整数像素」，
## 因此不对称偏移在左右朝向下都能贴住正确的局部侧边。


## 解算一张实际判定框。
##
## base_box：朝右时的局部基准矩形（以角色原点为原点）。
## anchor：世界锚点。解算前统一取整；镜像绕锚点轴进行，锚点本身不移动。
## facing：>= 0 为朝右，< 0 为朝左。
## offsets：每边有符号整数偏移。先作用于局部侧边，再镜像。
static func resolve(base_box: Rect2, anchor: Vector2, facing: int, offsets: HitboxOffsets) -> Rect2:
	var offset: HitboxOffsets = offsets
	if offset == null:
		offset = HitboxOffsets.none()

	# 1. 先按局部侧边调整：左右上下都以「向外为正」。
	var local_left := roundi(base_box.position.x - offset.left)
	var local_top := roundi(base_box.position.y - offset.top)
	var local_right := roundi(base_box.end.x + offset.right)
	var local_bottom := roundi(base_box.end.y + offset.bottom)

	# 过度收缩时退化为空框，而不是带负宽高的矩形。
	local_right = maxi(local_right, local_left)
	local_bottom = maxi(local_bottom, local_top)

	# 2. 锚点统一取整；镜像不移动锚点。
	var anchor_x := roundi(anchor.x)
	var anchor_y := roundi(anchor.y)
	var world_left: int
	var world_right: int
	if facing < 0:
		world_left = anchor_x - local_right
		world_right = anchor_x - local_left
	else:
		world_left = anchor_x + local_left
		world_right = anchor_x + local_right

	return Rect2(
		Vector2(world_left, anchor_y + local_top),
		Vector2(world_right - world_left, local_bottom - local_top)
	)


## 严格 AABB：只在两个矩形内部真正交叠时为真。
##
## 边缘刚相接（共享一条边或一个角）不算重叠；任一矩形为空也不算。
static func overlaps(a: Rect2, b: Rect2) -> bool:
	if a.size.x <= 0.0 or a.size.y <= 0.0 or b.size.x <= 0.0 or b.size.y <= 0.0:
		return false
	return a.position.x < b.position.x + b.size.x \
		and b.position.x < a.position.x + a.size.x \
		and a.position.y < b.position.y + b.size.y \
		and b.position.y < a.position.y + a.size.y
