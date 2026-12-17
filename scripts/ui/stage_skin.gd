extends RefCounted

## Drawn by Main in the 1920 x 1080 play space. No input or scoring state.
const STAGE := preload("res://assets/stage/stage.png")
const DISC := preload("res://assets/stage/disc.png")
const INK := Color("#100716")
const PINK := Color("#ff438f")
const CREAM := Color("#fff3e1")
const BLUSH := Color("#ffb8d9")
const GOLD := Color("#ffdc88")
const CHANNELS := [Color("#ff4196"), Color("#b58aff")]
const CENTER := Vector2(128, 449)

var _canvas: CanvasItem
var _heavy := FontVariation.new()
var _italic := FontVariation.new()


func _init(canvas: CanvasItem) -> void:
	_canvas = canvas
	for face: FontVariation in [_heavy, _italic]:
		face.base_font = ThemeDB.fallback_font
		face.variation_embolden = 1.0
	_italic.variation_transform = Transform2D(Vector2(1, 0.21), Vector2(0, 1), Vector2.ZERO)


func _label(pos: Vector2, text: String, size: int, color: Color, width: float, italic := false, stroke := 0) -> void:
	var font := _italic if italic else _heavy
	var length := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if length > width:
		size = maxi(15, floori(size * width / length))
		length = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		if length > width:
			var limit := mini(60, text.length())
			while limit > 0 and font.get_string_size(text.left(limit) + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
				limit -= 1
			text = text.left(limit) + "…"
			length = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var origin := pos - Vector2(roundf(length * 0.5), 0)
	if stroke > 0:
		_canvas.draw_string_outline(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, stroke, INK)
	_canvas.draw_string(font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _flare(pos: Vector2, radius: float, color: Color) -> void:
	var pts := PackedVector2Array()
	for i in 8:
		pts.append(pos + Vector2.from_angle(i * PI / 4) * radius * (0.18 if i % 2 else 1.0))
	_canvas.draw_colored_polygon(pts, color)


func draw_stage(seconds: float, motion: bool, pulse: float) -> void:
	_canvas.draw_texture(STAGE, Vector2.ZERO)
	_canvas.draw_set_transform(CENTER, seconds * 1.15 if motion else 0.0)
	_canvas.draw_texture_rect(DISC, Rect2(-160, -160, 320, 320), false)
	_canvas.draw_set_transform(Vector2.ZERO)
	if motion:
		_flare(Vector2(244, 350), 12 + 19 * pulse, CREAM)
		_flare(Vector2(161, 922), 7 + 14 * pulse, CREAM)
		_flare(Vector2(1700, 828), 10 + 19 * pulse, CREAM)


func draw_header(title: String, details: String, score: int, accuracy: float, combo: int, bounce: float) -> void:
	_label(Vector2(532, 44), "N O W   P L A Y I N G", 16, PINK, 355, true)
	_label(Vector2(532, 89), title, 34, CREAM, 356, true)
	_label(Vector2(532, 126), details, 17, BLUSH, 360)
	_label(Vector2(1384, 52), "S C O R E", 19, PINK, 250, true)
	_label(Vector2(1384, 115), "%07d" % score, 61, CREAM, 265, true)
	_label(Vector2(1737, 52), "A C C U R A C Y", 19, PINK, 230, true)
	_label(Vector2(1737, 115), "%.2f%%" % accuracy, 55, GOLD, 240, true)
	_canvas.draw_line(Vector2(1561, 40), Vector2(1542, 119), Color("#83415e"), 2, true)
	_canvas.draw_set_transform(Vector2(1754, 465), -0.16, Vector2.ONE * (1.0 + 0.065 * bounce))
	var digits := str(combo)
	_label(Vector2(0, 25), digits, 113, PINK, 210, true, 10)
	_label(Vector2(0, 19), digits, 113, CREAM, 210, true)
	_label(Vector2(0, 71), "COMBO", 39, PINK, 198, true, 6)
	_canvas.draw_set_transform(Vector2.ZERO)


func draw_queue(action: String, following: Array[String], special: bool) -> void:
	_label(Vector2(960, 51), action, 35, GOLD if special else Color.WHITE, 455, true)
	_label(Vector2(960, 84), "    /    ".join(following), 21, BLUSH, 451)


func draw_judgment(grade: String, hint: String, color: Color, age: float) -> void:
	var fade := clampf((0.38 - age) / 0.14, 0, 1)
	var size := 37 + roundi(6 * clampf(1.0 - age / 0.12, 0, 1))
	var ink := Color(color, fade)
	_label(Vector2(960, 134), grade + hint, size, ink, 450, true)
	if hint.is_empty():
		for side in [-1, 1]:
			_flare(Vector2(960 + side * 139, 120), 12 * fade + 0.1, ink)


func _clock(t: float) -> String:
	return "%02d:%02d" % [floori(t / 60.0), int(t) % 60]


func draw_transport(seconds: float, length: float, offset: int, seed: String) -> void:
	var progress := clampf(seconds / maxf(length, 0.1), 0, 1)
	_canvas.draw_rect(Rect2(450, 1010, 1020, 7), Color("#5b354d"))
	_canvas.draw_rect(Rect2(450, 1010, 1020 * progress, 7), PINK)
	_flare(Vector2(450 + 1020 * progress, 1013), 16, CREAM)
	_label(Vector2(398, 1021), _clock(seconds), 20, CREAM, 88)
	_label(Vector2(1522, 1021), _clock(length), 20, CREAM, 88)
	_label(Vector2(960, 1054), "%s      /      OFFSET  %+d ms      /      ESC   PAUSE" % [seed, offset], 16, Color("#d5aabe"), 930)


func draw_pad(lane: int, key: String, tag: String, glow: float, pressed: bool) -> void:
	var color: Color = GOLD if tag in ["HOLD", "SWITCH"] else CHANNELS[lane]
	var center := Vector2(660 + 600 * lane, 932 + (4 if pressed else 0))
	_canvas.draw_set_transform(center)
	var outline := PackedVector2Array([Vector2(-179, -38), Vector2(179, -38),
		Vector2(143, 38), Vector2(-143, 38), Vector2(-179, -38)])
	_canvas.draw_colored_polygon(outline, INK.lerp(color, 0.13 + glow * 0.53))
	_canvas.draw_polyline(outline, color.lightened(glow * 0.65), 4, true)
	_canvas.draw_line(Vector2(-166,-30), Vector2(166,-30), Color(color, 0.62), 2, true)
	_canvas.draw_line(Vector2(-140,31), Vector2(140,31), Color(color, 0.56), 2, true)
	_label(Vector2(0, 18), key, 53, Color.WHITE, 80, true, 4)
	_label(Vector2(-98, 7), "LEFT" if lane == 0 else "RIGHT", 17, CREAM, 84, true)
	_label(Vector2(98, 7), tag, 17, CREAM, 84, true)
	_canvas.draw_set_transform(Vector2.ZERO)


func draw_scan(field: Rect2, y: float, down: bool) -> void:
	var a := Vector2(field.position.x - 19, y)
	var b := Vector2(field.end.x + 19, y)
	_canvas.draw_line(a, b, Color(PINK, 0.11), 22)
	_canvas.draw_line(a, b, Color(PINK, 0.40), 9)
	_canvas.draw_line(a, b, Color.WHITE, 3.5)
	for pos: Vector2 in [a, b]:
		_canvas.draw_circle(pos, 16, INK, true, -1, true)
		_canvas.draw_circle(pos, 13, PINK, true, -1, true)
		_flare(pos, 13, Color.WHITE)
		var d := 1.0 if down else -1.0
		_canvas.draw_colored_polygon(PackedVector2Array([pos + Vector2(-11, d*19),
			pos + Vector2(11, d*19), pos + Vector2(0, d*33)]), CREAM)


func draw_gem(pos: Vector2, radius: float, base: Color, light: Color, alpha: float, vivid: float) -> void:
	# Eight facets around a clear center keep the direction mark legible.
	var rim := PackedVector2Array()
	var colors := PackedColorArray()
	for i in 8:
		rim.append(pos + Vector2.from_angle(i * PI / 4.0) * radius * 0.75)
		var reflection := 0.88 if i % 2 == 0 else 0.18
		colors.append(Color(base.lerp(light, reflection), alpha * (0.48 + 0.52 * vivid)))
	_canvas.draw_polygon(rim, colors)
	_canvas.draw_circle(pos, radius * 0.48, Color(light, alpha * vivid * 0.93), true, -1, true)


func draw_armed_hold(pos: Vector2, radius: float, alpha: float) -> void:
	var ink := Color(INK, alpha)
	for side in [-1, 1]:
		_canvas.draw_circle(pos + Vector2(0.17 * side, -0.1) * radius, 0.21 * radius, ink, true, -1, true)
	_canvas.draw_colored_polygon(PackedVector2Array([
		pos + Vector2(-0.32, 0.045) * radius, pos + Vector2(0, -0.14) * radius,
		pos + Vector2(0.32, 0.045) * radius, pos + Vector2(0, 0.37) * radius]), ink)


func draw_hit(pos: Vector2, color: Color, age: float) -> void:
	if age >= 0.95:
		return
	for i in 4:
		var p := pos + Vector2.from_angle(i * PI / 2 + 0.7) * (36 + 39 * age)
		_flare(p, (1.0 - age) * (16 if i % 2 == 0 else 10), Color(color.lightened(0.6), 1.0 - age))


func draw_countdown(remaining: float, motion: bool) -> void:
	_canvas.draw_rect(Rect2(0, 0, 1920, 1080), Color(INK, 0.57))
	var center := Vector2(960, 516)
	var phase := ceilf(remaining) - remaining
	_canvas.draw_circle(center, 164, INK, true, -1, true)
	_canvas.draw_circle(center, 164, PINK, false, 6, true)
	_canvas.draw_arc(center, 177, -PI / 2, TAU * phase - PI / 2, 100, GOLD, 6, true)
	_label(center + Vector2(0, -83), "GET READY", 28, BLUSH, 220, true)
	_label(center + Vector2(-9, 63), str(ceili(remaining)), 174, CREAM, 175, true)
	_label(center + Vector2(0, 116), "F   /   J", 25, BLUSH, 155, true)
	for sign_x in [-1, 1]:
		var x: float = center.x + sign_x * 300
		_label(Vector2(x, 550), "F" if sign_x < 0 else "J", 106, Color.WHITE, 120, true)
		_label(Vector2(x, 594), "LEFT" if sign_x < 0 else "RIGHT", 24, BLUSH, 155, true)
		_flare(Vector2(x, 412), 16 + (1 - phase) * 17 if motion else 16, GOLD)
	_label(Vector2(960, 769), "ESC   /   P      PAUSE", 20, CREAM, 300)
