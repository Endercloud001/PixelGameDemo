class_name HitboxOffsets
extends RefCounted

## 判定框每边的有符号整数偏移（px）。正值向外扩张，负值向内收缩。
##
## 左右上下都以「朝右时的局部基准框」为参照：left 作用于左边缘、right 作用于右边缘，
## 镜像发生在这之后，因此不对称偏移在左右朝向下依然贴着对应的局部侧边。

var left: int = 0
var top: int = 0
var right: int = 0
var bottom: int = 0


func _init(left_offset: int = 0, top_offset: int = 0, right_offset: int = 0, bottom_offset: int = 0) -> void:
	left = left_offset
	top = top_offset
	right = right_offset
	bottom = bottom_offset


## 四边相同的偏移，用于「每边收 1 px」「每边扩 2 px」这类对称配置。
static func uniform(pixels: int) -> HitboxOffsets:
	return HitboxOffsets.new(pixels, pixels, pixels, pixels)


static func none() -> HitboxOffsets:
	return HitboxOffsets.new()
