extends RefCounted

## Drawn by Main in the 1920 x 1080 play space. No input or scoring state.
const LOGO := preload("res://assets/stage/beat_it.png")
const LOCKET := preload("res://assets/stage/locket.png")
const DISC := preload("res://assets/stage/disc.png")
const INK := Color("#100716")
const PINK := Color("#ff438f")
const CREAM := Color("#fff3e1")
const BLUSH := Color("#ffb8d9")
const GOLD := Color("#ffdc88")
const CHANNELS := [Color("#ff4196"), Color("#b58aff")]

var _canvas: CanvasItem
var _heavy := FontVariation.new()
var _italic := FontVariation.new()
var _jewel_center := Vector2.ZERO
var _jewel_angle := 0.0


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
	var t := seconds if motion else 0.0
	_canvas.draw_texture_rect(LOGO, Rect2(6, 14, 366, 122), false, Color(0, 0, 0, 0.82))
	_canvas.draw_texture_rect(LOGO, Rect2(2, 6, 366, 122), false)
	# Foreground turntable. The platter and its highlight stay fixed as the label spins.
	var center := Vector2(80 - 14 * sin(t * 0.57), 967 - 8 * sin(t * 0.88))
	_canvas.draw_set_transform(center, -0.18, Vector2(1, 0.85))
	_canvas.draw_circle(Vector2(0, 14), 219, INK)
	for pair: Array in [[216, "#aa7887"], [212, "#fff0d7"], [209, "#4a263e"], [203, "#13091a"]]:
		_canvas.draw_circle(Vector2.ZERO, pair[0], Color(pair[1]))
	_canvas.draw_arc(Vector2.ZERO, 206, -1.21, -0.42, 60, Color(PINK, 0.76), 6, true)
	_canvas.draw_set_transform_matrix(Transform2D(-0.18, Vector2(1, 0.85), 0, center) * Transform2D(t * 1.6, Vector2.ZERO))
	_canvas.draw_texture_rect(DISC, Rect2(-205, -205, 410, 410), false)
	_canvas.draw_set_transform(Vector2.ZERO)
	_jewel_center = Vector2(1753 + 4 * sin(0.9 * t), 449 + 7 * sin(0.77 * t))
	_jewel_angle = -0.052 + 0.04 * sin(t * 0.8)
	_canvas.draw_set_transform(_jewel_center, _jewel_angle)
	var rect := Rect2(-161, -157, 322, 314)
	_canvas.draw_texture_rect(LOCKET, Rect2(rect.position + Vector2(4, 12), rect.size), false, Color(0, 0, 0, 0.62))
	_canvas.draw_texture_rect(LOCKET, rect, false)
	_flare(Vector2(-77, -97), 12 + 15 * pulse, CREAM)
	_flare(Vector2(98, 32), 7 + 10 * pulse, CREAM)
	_canvas.draw_set_transform(Vector2.ZERO)
	if motion:
		_flare(center + Vector2(142, -150), 9 + 15 * pulse, CREAM)
		_flare(Vector2(284, 82), 8 + 8 * pulse, CREAM)


func draw_header(title: String, details: String, score: int, accuracy: float, combo: int, bounce: float) -> void:
	_label(Vector2(532, 44), "N O W   P L A Y I N G", 16, PINK, 355, true)
	_label(Vector2(532, 86), title, 34, CREAM, 334, true)
	_label(Vector2(532, 126), details, 17, BLUSH, 360)
	_label(Vector2(1384, 52), "S C O R E", 19, PINK, 250, true)
	_label(Vector2(1384, 115), "%07d" % score, 61, Color("#842a4a"), 265, true, 5)
	_label(Vector2(1384, 111), "%07d" % score, 61, CREAM, 265, true)
	_label(Vector2(1737, 52), "A C C U R A C Y", 19, PINK, 230, true)
	_label(Vector2(1737, 114), "%.2f%%" % accuracy, 55, Color("#963d2b"), 240, true, 5)
	_label(Vector2(1737, 110), "%.2f%%" % accuracy, 55, GOLD, 240, true)
	_canvas.draw_line(Vector2(1561, 40), Vector2(1542, 119), Color("#83415e"), 2, true)
	_canvas.draw_set_transform(_jewel_center, _jewel_angle, Vector2.ONE * (1.0 + 0.055 * bounce))
	var digits := str(combo)
	_label(Vector2(-4, 0), digits, 71, PINK, 160, true, 5)
	_label(Vector2(-4, -5), digits, 71, CREAM, 160, true)
	_label(Vector2(0, 23), "COMBO", 23, BLUSH, 113, true)
	_canvas.draw_set_transform(Vector2.ZERO)


func draw_queue(action: String, following: Array[String], special: bool) -> void:
	_label(Vector2(960, 46), action, 35, GOLD if special else Color.WHITE, 398, true)
	_label(Vector2(960, 77), "    /    ".join(following), 21, BLUSH, 430)


func draw_judgment(grade: String, hint: String, color: Color, age: float) -> void:
	var fade := clampf((0.38 - age) / 0.14, 0, 1)
	var size := 37 + roundi(6 * clampf(1.0 - age / 0.12, 0, 1))
	var ink := Color(color, fade)
	_label(Vector2(960, 124), grade + hint, size, ink, 440, true)
	if hint.is_empty():
		for side in [-1, 1]:
			_flare(Vector2(960 + side * 139, 110), 12 * fade + 0.1, ink)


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


func _bevel(y1: float, y2: float, w1: float, w2: float, top: Color, bottom: Color) -> void:
	_canvas.draw_polygon(PackedVector2Array([Vector2(-w1, y1), Vector2(w1, y1),
		Vector2(w2, y2), Vector2(-w2, y2)]), PackedColorArray([top, top, bottom, bottom]))


func draw_pad(lane: int, key: String, tag: String, glow: float, pressed: bool, lock_left: float = -1.0) -> void:
	var color: Color = GOLD if tag in ["HOLD", "SWITCH", "LOCK"] else CHANNELS[lane]
	var center := Vector2(660 + 600 * lane, 935)
	_canvas.draw_set_transform(center)
	_bevel(-43, 58, 198, 148, Color.BLACK, Color(Color.BLACK, 0.7))
	_bevel(31, 51, 152, 144, INK, color.darkened(0.45))
	_bevel(45, 47, 146, 145, color, color.darkened(0.28))
	_canvas.draw_set_transform(center + Vector2(0, 7 if pressed else 0))
	var lit := color.lightened(0.54 + glow * 0.38)
	_bevel(-40, -33, 189, 185, CREAM, Color("#75616c"))
	_bevel(-33, 37, 185, 150, Color("#463544"), Color("#ffede8"))
	_bevel(37, 41, 150, 148, Color("#644351"), Color("#16121a"))
	_bevel(-35, 33, 179, 146, color, lit)
	_bevel(-32, 30, 171, 141, INK, color.darkened(0.49))
	var enamel := INK.lerp(color, 0.13 + glow * 0.53)
	_bevel(-28, -2, 165, 152, enamel.lerp(lit, 0.36), enamel)
	_bevel(-2, 27, 152, 138, enamel.darkened(0.62), enamel)
	_bevel(-28, -26, 165, 164, lit, color.darkened(0.22))
	for side in [-1, 1]:
		for i in 4:
			var x: float = (179 + i * 13) * side
			_canvas.draw_line(Vector2(x + 8 * side, -13), Vector2(x - 8 * side, 18),
				Color(lit, (0.35 + 0.65 * glow) * (1.0 - i * 0.18)), 6, true)
	if lock_left >= 0.0:
		var width := 272.0 * lock_left
		_canvas.draw_rect(Rect2(-136, 21, 272, 5), INK)
		_canvas.draw_rect(Rect2(-136, 21, width, 5), GOLD)
		_canvas.draw_circle(Vector2(width - 136, 23), 4, CREAM, true, -1, true)
	_label(Vector2(0, 16), key, 50, Color.WHITE, 80, true, 4)
	_label(Vector2(-96, 6), "LEFT" if lane == 0 else "RIGHT", 17, CREAM, 84, true)
	_label(Vector2(96, 6), tag, 17, CREAM, 84, true)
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


func draw_gem(pos: Vector2, radius: float, base: Color, light: Color, alpha: float, vivid: float, delta_ms: float) -> void:
	# Normalized timing radius stays legible even on a one-beat scan.
	var core := radius * GameRules.PERFECT_WINDOW_MS / GameRules.HIT_WINDOW_MS
	var band := radius * GameRules.GOOD_WINDOW_MS / GameRules.HIT_WINDOW_MS
	var grade := GameRules.judge_delta(delta_ms)
	var pearl := light.lerp(Color.WHITE, 0.64 if grade == "perfect" else 0.20)
	var enamel := base.darkened(0.04 if grade == "good" else 0.29)
	var edge := Color.WHITE if grade == "hit" else light.lerp(Color.WHITE, 0.66)
	var glow := 0.30 if grade == "perfect" else 0.08
	_canvas.draw_circle(pos, radius * 1.33, Color(base, alpha * vivid * glow), true, -1, true)
	_canvas.draw_circle(pos, radius * 1.12, Color(INK, alpha * 0.94), true, -1, true)
	_canvas.draw_circle(pos, radius, Color(edge, alpha), true, -1, true)
	_canvas.draw_circle(pos, band, Color(enamel, alpha), true, -1, true)
	_canvas.draw_circle(pos, core, Color(pearl, alpha), true, -1, true)
	_canvas.draw_arc(pos, core - 1.5, -2.8, -0.9, 20, Color(Color.WHITE, alpha * vivid * 0.85), 2.5, true)


func draw_lock_rail(x: float, top: float, bottom: float, alpha: float, time: float, active: bool) -> void:
	var a := Vector2(x, top)
	var b := Vector2(x, bottom)
	if bottom - top < 0.5:
		return
	# Polished amber with a continuous highlight along the left bevel.
	_canvas.draw_line(a, b, Color("#ff9226", alpha * (0.17 if active else 0.06)), 47, true)
	_canvas.draw_line(a, b, Color(INK, alpha), 31, true)
	var stops := [-13, -11, -9, -7, -4, 0, 5, 9, 11, 13]
	var colors := ["#9d4a18", "#ffdc74", "#fffde7", "#ffcd57", "#fa9c15", "#af4514", "#ff9428", "#fff4a4", "#693518", "#ffd983"]
	for i in range(1, stops.size()):
		var l := Vector2(stops[i - 1], 0)
		var r := Vector2(stops[i], 0)
		var c := Color(colors[i - 1], alpha)
		var d := Color(colors[i], alpha)
		_canvas.draw_polygon(PackedVector2Array([a+l, a+r, b+r, b+l]), PackedColorArray([c, d, d, c]))
	var shine := lerpf(top, bottom, 0.5 + 0.5 * sin(time * 4))
	for i in 6:
		var size := 80.0 - 12.0 * i
		_canvas.draw_line(Vector2(x, maxf(top, shine - size)), Vector2(x, minf(bottom, shine + size)),
			Color(CREAM, alpha * 0.09), 19.0)


func draw_dual_hold(head: Vector2, tail: Vector2, tone: Color, alpha: float, active: bool, released: Array, song_time: float) -> void:
	var ink := Color(INK, alpha)
	var pearl := Color(CREAM, alpha)
	var color := Color(tone, alpha)
	var light := Color(tone.lightened(0.6), alpha)
	var dx := Vector2(44, 0)
	if absf(head.y - tail.y) > 1.0:
		_canvas.draw_line(head, tail, ink, 107, true)
		_canvas.draw_line(head, tail, Color(tone, alpha * (0.48 if active else 0.26)), 98, true)
		for side in [-1, 1]:
			var offset: Vector2 = dx * side
			_canvas.draw_line(head + offset, tail + offset, color, 7, true)
			_canvas.draw_line(head + offset, tail + offset, pearl, 2, true)
		var travel := head.direction_to(tail)
		var offset := fposmod(song_time * 145, 56.0) + 40.0
		while offset < head.distance_to(tail) - 25:
			var pos := head + travel * offset
			_canvas.draw_polyline(PackedVector2Array([pos - dx * 0.44, pos + travel * 9, pos + dx * 0.44]),
				Color(light, alpha * (0.8 if active else 0.5)), 4.0, true)
			offset += 56
	# Single pale release bar and one joined two-key head.
	_canvas.draw_line(tail - dx * 2.3, tail + dx * 2.3, ink, 23, true)
	_canvas.draw_line(tail - dx * 2.19, tail + dx * 2.19, pearl, 12, true)
	_canvas.draw_line(tail - dx * 2.0, tail + dx * 2.0, color, 4, true)
	if active and absf(head.y - tail.y) < 24:
		head = tail
	_canvas.draw_line(head - dx, head + dx, ink, 58, true)
	_canvas.draw_line(head - dx, head + dx, color, 48, true)
	for lane in 2:
		var key := head + dx * (-1 if lane == 0 else 1)
		_canvas.draw_circle(key, 37, ink, true, -1, true)
		_canvas.draw_circle(key, 32, pearl, true, -1, true)
		_canvas.draw_circle(key, 28, color, true, -1, true)
		_canvas.draw_circle(key, 22, light if not released[lane] else ink, true, -1, true)
		_label(key + Vector2(0, 9), "F" if lane == 0 else "J", 26, ink if not released[lane] else pearl, 40, true)
	_label(head + Vector2(0, 7), "+", 20, ink, 22, true)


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
