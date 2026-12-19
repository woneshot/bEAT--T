extends Node2D

## Static metalwork is cached by CanvasItem. Only the wallpaper moves.
const INK := Color("#081626")
const LIGHT := Color("#f5fbff")
const EDGE := Color("#53677e")
@onready var _wall: Sprite2D = $Alloy
var _field: Rect2


func align_field(field: Rect2) -> void:
	_field = field
	var size := _wall.texture.get_size()
	_wall.scale = Vector2.ONE * maxf(1952.0 / size.x, 1100.0 / size.y)
	queue_redraw()


func present(seconds: float, motion: bool) -> void:
	var drift := Vector2(12 * sin(seconds * 0.3), 7 * sin(seconds * 0.46))
	_wall.position = Vector2(960, 540) + (drift if motion else Vector2.ZERO)


func _gradient(r: Rect2, a: Color, b: Color, horizontal := false) -> void:
	var corners := PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])
	draw_polygon(corners, PackedColorArray([a, b, b, a] if horizontal else [a, a, b, b]))


func _silver(r: Rect2) -> void:
	var stops := [0.0, 0.17, 0.31, 0.46, 0.66, 0.88, 1.0]
	var colors := ["91a3bb", "f8fcff", "b6c2d4", "e5ebf4", "a6b5ca", "eff5ff", "8b9cb2"]
	for i in range(1, stops.size()):
		_gradient(Rect2(r.position.x + r.size.x * stops[i-1], r.position.y,
			r.size.x * (stops[i] - stops[i-1]), r.size.y), Color(colors[i-1]), Color(colors[i]), true)


func _draw() -> void:
	var frame := Rect2(316, 16, 1288, 1048)
	for i in range(1, 7):
		draw_rect(Rect2(frame.position + Vector2(4, 10), frame.size).grow(i * 4), Color(INK, 0.13), false, 5)
	draw_rect(frame.grow(2), INK, false, 3)
	draw_rect(frame, LIGHT, false, 2)
	_silver(Rect2(317, 17, 1286, 149))
	_silver(Rect2(317, 866, 1286, 197))
	_silver(Rect2(317, 166, 43, 700))
	_silver(Rect2(1560, 166, 43, 700))
	_gradient(Rect2(318, 18, 1284, 15), Color("#779cdc"), Color("#315f9d"))
	_gradient(Rect2(318, 33, 1284, 20), Color("#234f8a"), Color("#103262"))
	draw_line(Vector2(318, 53), Vector2(1602, 53), LIGHT, 2)
	var lcd := Rect2(336, 65, 1248, 84)
	draw_rect(lcd.grow(2), LIGHT)
	draw_rect(lcd.grow(1), EDGE)
	_gradient(lcd, Color("#05101f"), Color("#132b45"))
	for x in [757, 1163, 1362, 1496]:
		draw_line(Vector2(x, 74), Vector2(x, 140), Color("#3b5773"), 1.5)
	for y in range(68, 149, 4):
		draw_line(Vector2(337, y), Vector2(1583, y), Color(INK, 0.17))
	# Recessed glass. The wallpaper remains visible at low contrast.
	draw_rect(_field.grow(6), LIGHT, false, 3)
	draw_rect(_field.grow(4), EDGE, false, 4)
	draw_rect(_field.grow(1), INK, false, 4)
	draw_rect(_field, Color(INK, 0.86))
	for x in range(410, 1560, 50):
		draw_line(Vector2(x, 166), Vector2(x, 866), Color(LIGHT, 0.034))
	for y in range(216, 866, 50):
		draw_line(Vector2(360, y), Vector2(1560, y), Color(LIGHT, 0.043))
	for side in [-1, 1]:
		var x: float = 960 + 622 * side
		draw_rect(Rect2(x - 7, 182, 14, 668), EDGE)
		draw_rect(Rect2(x - 5, 184, 10, 664), INK)
		for i in 41:
			var p := Vector2(x - side * 24, 218 + i * 14.9)
			draw_line(p, p - Vector2(side * (21 if i % 5 == 0 else 9), 0), Color("#759ebb"), 1.5)
		for y in [167, 865, 1040]:
			var p := Vector2(x, y)
			draw_circle(p, 7, EDGE, true, -1, true)
			draw_circle(p, 5, LIGHT, true, -1, true)
			draw_line(p - Vector2(3, -3), p + Vector2(3, -3), EDGE, 2, true)
	for y in [987, 989]:
		draw_line(Vector2(318, y), Vector2(1602, y), EDGE if y == 987 else LIGHT, 1.5)
