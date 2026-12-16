class_name TitleLandscape
extends Node2D

var background := "camp":
	set(value):
		background = value
		queue_redraw()
var _elapsed := 0.0
var _frame := 0


func _ready() -> void:
	scale = Vector2(2, 2)


func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_elapsed = fmod(_elapsed + delta, 12.0)
	var next := int(_elapsed * 10)
	if next != _frame:
		_frame = next
		queue_redraw()


func _draw() -> void:
	match background:
		"camp": _camp()
		"ancient_forest": _forest()
		"baroque_hall": _hall()
		"forest_lab": _lab()
		"twilight_city": _city()
	# Recessed frame around the landscape.
	draw_rect(Rect2(4, 4, 312, 172), Color("b3966e"), false, 1)
	for x in [4, 312]:
		for y in [4, 172]:
			_block(x, y, 4, 4, "ffe1a1")


func _block(x: int, y: int, w: int, h: int, color: String) -> void:
	draw_rect(Rect2(x, y, w, h), Color(color))


func _sky(colors: Array) -> void:
	for i in colors.size():
		_block(0, 30 * i, 320, 30, colors[i])
	for i in 40:
		_block(i * 67 % 320, i * 31 % 76, 1, 1, "ffecc5")


func _camp() -> void:
	_sky(["182038", "2e3152", "604362", "bc6862", "302840", "1c1a2e"])
	for i in 18:
		var x := i * 19
		var y := 70 + (i * 23) % 38
		_block(x, y, 3, 126 - y, "232439")
		for j in 6:
			_block(x - j * 2, y + j * 5, 4 + j * 4, 6, "232439")
	for i in 4:
		_block(185 + i * 9, 135 - i * 2, 92 - i * 18, 3, "904647")
	_block(213, 123, 36, 5, "502c37")
	for i in 9:
		var height: int = 6 + int(abs(sin((_frame + i * 3) * PI / 12)) * 12) + 9 - abs(i - 4) * 2
		_block(218 + i * 3, 123 - height, 3, height, "fa703d")
		_block(218 + i * 3, 123 - height / 2, 3, height / 2, "ffde75")
	for i in 12:
		var t := (_frame + i * 13) % 60
		_block(220 + i * 17 % 23 + roundi(sin(t * 0.2) * 4), 107 - t, 2, 2, "ffb052")


func _fern(x: int, y: int, color: String) -> void:
	_block(x, y, 2, 66, color)
	for i in 8:
		for side in [-1, 1]:
			for j in 3:
				_block(x + side * (i + 2) * j - i / 2, y + i * 6 - j * 3, i + 3, 4, color)


func _forest() -> void:
	_sky(["103039", "185056", "287561", "649365", "30574a", "132e38"])
	for i in 9:
		_block(i * 41, 0, 8 + i % 7, 180, "174245")
		_fern(i * 41, 20 + i * 29 % 60, "1e5745")
	for i in 7:
		_fern(12 + i * 50, 114 + i * 19 % 28, "102e31")
	for i in 30:
		_block((i * 79 + _frame) % 120 + (i % 3) * 100, 32 + (i * 43 + _frame) % 120, 2, 2, "edffa2")


func _hall() -> void:
	_block(0, 0, 320, 180, "352036")
	for x in [50, 160, 270]:
		for j in 8:
			_block(x - 6 - j * 4, 16 + j * 4, 12 + j * 8, 115 - j * 4, "a7634b")
		for j in 8:
			_block(x - 4 - j * 4, 20 + j * 4, 8 + j * 8, 106 - j * 4, "f5bd76")
		for dx in [-18, 0, 18]:
			_block(x + dx - 1, 21 + abs(dx), 3, 106 - abs(dx), "713942")
		_block(x - 32, 61, 64, 3, "713942")
		_block(x - 40, 130, 80, 4, "d89855")
		for j in 8:
			_block(x - 35 + j * 9, 136 + (_frame + j * 13) % 40, 8, 2, "ffce8180")


func _lab() -> void:
	_block(0, 0, 320, 180, "101f33")
	for i in 7:
		var x := 8 + i * 48
		_block(x, 16, 31, 140, "214c55")
		for y in [24, 90]:
			_fern(x + 15, y, "408567")
			_block(x, y - 5, 31, 4, "101f33")
		_block(x + 32, 0, 11, 180, "456176")
		_block(x + 34, 0, 2, 180, "87aeb3")
		for y in [13, 76, 150]:
			_block(x + 29, y, 17, 11, "233444")
			_block(x + 33, y + 3, 7, 4, "76ffd7" if (_frame / 5 + i + y) % 3 else "326265")
	for y in [7, 161]:
		_block(0, y, 320, 7, "54657a")


func _city() -> void:
	_sky(["302453", "60416b", "a4536e", "eb8268", "ffb470", "34233d"])
	for i in 12:
		var x := i * 28
		var y := 62 + i * 37 % 58
		_block(x, y, 26, 180 - y, "372741")
		for j in 3:
			_block(x + j * 10, y - 6, 6, 6, "372741")
		for j in 9:
			if ((_frame / 10 + i * 5 + j * 7) % 12) < 7:
				_block(x + 4 + j % 3 * 7, y + 8 + j / 3 * 11, 3, 6, "ffd585")
	_block(0, 145, 320, 35, "1e1b34")
	for x in range(0, 320, 14):
		_block(x, 139, 8, 6, "1e1b34")
