class_name D4CatVerlet
extends RefCounted

## 3–4 节点整数对齐 Verlet 链，给候选 B 的猫尾与围巾下摆用。
##
## 只在浮点空间积分，**输出前统一取整**，所以最终落到屏幕上的每个节点都在整数像素上
## （构想的「平旋转产生 mixel」约束不适用于位移）。

var nodes: Array[Vector2] = []
var previous: Array[Vector2] = []
var rest_offsets: Array[Vector2] = []
var segment_length := 3.0
var gravity := 240.0
var damping := 0.72
var stiffness := 0.18


func setup(root: Vector2, rests: Array, seg: float = 3.0) -> void:
	nodes.clear()
	previous.clear()
	rest_offsets.clear()
	segment_length = seg
	nodes.append(root)
	previous.append(root)
	rest_offsets.append(Vector2.ZERO)
	var cursor := root
	for rest in rests:
		var offset: Vector2 = rest
		cursor += offset
		nodes.append(cursor)
		previous.append(cursor)
		rest_offsets.append(offset)


## 推进一帧；`anchor` 是本帧根节点位置，`dt` 用固定步长保证可复现。
func step(anchor: Vector2, dt: float = 1.0 / 60.0) -> void:
	if nodes.is_empty():
		return
	nodes[0] = anchor
	previous[0] = anchor
	for index in range(1, nodes.size()):
		var velocity := (nodes[index] - previous[index]) * damping
		previous[index] = nodes[index]
		var target := nodes[index - 1] + rest_offsets[index]
		var next := nodes[index] + velocity
		next.y += gravity * dt * dt
		next = next.lerp(target, stiffness)
		nodes[index] = next
	for _iteration in 2:
		for index in range(1, nodes.size()):
			var delta := nodes[index] - nodes[index - 1]
			var length := delta.length()
			if length < 0.001:
				continue
			nodes[index] = nodes[index - 1] + delta / length * segment_length


## 取整后的节点序列（渲染用，保证每个节点都在整数像素上）。
func integer_nodes() -> Array:
	var result: Array = []
	for node in nodes:
		result.append(Vector2i(int(round(node.x)), int(round(node.y))))
	return result
