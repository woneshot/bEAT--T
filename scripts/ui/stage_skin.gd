extends RefCounted

## Immediate gameplay graphics in Main's logical 1920 × 1080 space.
const INK := Color("#081626")
const LIGHT := Color("#f2f9ff")
const BLUE := Color("#60c9ff")
const GOLD := Color("#ffa148")
const CHANNELS := [Color("#47b9ff"), Color("#61d4ef")]

var _canvas: CanvasItem
var _face := SystemFont.new()
var _digits := SystemFont.new()


func _init(canvas: CanvasItem) -> void:
	_canvas = canvas
	_face.font_names = PackedStringArray(["Tahoma", "Arial", "DejaVu Sans"])
	_face.font_weight = 700
	_digits.font_names = PackedStringArray(["Consolas", "DejaVu Sans Mono"])
	_digits.font_weight = 700


func _label(x: float, y: float, text: String, size: int, color: Color, width: float, numeric := false) -> void:
	var font := _digits if numeric else _face
	var length := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	if length > width:
		size = maxi(17, floori(size * width / length))
		if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
			text = text.left(50)
			while not text.is_empty() and font.get_string_size(text + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
				text = text.left(text.length() - 1)
			text += "…"
	_canvas.draw_string(font, Vector2(x - width / 2, y), text, HORIZONTAL_ALIGNMENT_CENTER, width, size, color)


func _strip(rect: Rect2, top: Color, bottom: Color) -> void:
	_canvas.draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
		rect.end, Vector2(rect.position.x, rect.end.y)]), PackedColorArray([top, top, bottom, bottom]))


func draw_stage() -> void:
	var disc := Vector2(340, 35)
	_canvas.draw_circle(disc, 14, INK, true, -1, true)
	_canvas.draw_circle(disc, 12, LIGHT, true, -1, true)
	for i in 4:
		_canvas.draw_arc(disc, 8, i * PI / 2, i * PI / 2 + 0.93, 10, BLUE if i % 2 else Color("#8c9ebc"), 7, true)
	_canvas.draw_circle(disc, 4, INK, true, -1, true)
	_label(522, 43, "bEAT-!T Studio   —   Active Scan", 21, Color.WHITE, 326)
	_label(1503, 42, "Esc  /  P     Пауза", 18, LIGHT, 167)
	_canvas.draw_rect(Rect2(789, 883, 342, 76), LIGHT)
	_canvas.draw_rect(Rect2(790, 884, 340, 74), INK)
	_strip(Rect2(793, 887, 334, 68), Color("#132c46"), INK)


func draw_header(title: String, details: String, score: int, accuracy: float, combo: int, bounce: float) -> void:
	_label(547, 103, title, 30, LIGHT, 390)
	_label(547, 133, details, 20, BLUE, 390, true)
	_label(1262, 93, "СЧЁТ", 17, BLUE, 180)
	_label(1262, 135, "%07d" % score, 42, LIGHT, 184, true)
	_label(1429, 93, "ТОЧНОСТЬ", 17, BLUE, 130)
	_label(1429, 130, "%.2f%%" % accuracy, 29, LIGHT, 129, true)
	_label(1540, 93, "РАНГ", 17, BLUE, 76)
	_label(1548, 134, GameRules.rank_for_accuracy(accuracy), 37, GOLD, 57)
	for i in 12:
		var lit := accuracy >= (i + 1) * 100.0 / 12.0
		_canvas.draw_rect(Rect2(1508, 136 - 3.3 * i, 10, 2.4), BLUE if lit else Color("#344962"))
	_label(960, 915, "COMBO   %d" % combo, 26 + roundi(bounce * 3), LIGHT, 310, true)


func draw_queue(action: String, following: Array[String], special: bool) -> void:
	_label(960, 104, action, 33, GOLD if special else LIGHT, 382)
	_label(960, 134, " / ".join(following), 22, BLUE, 386, true)


func draw_judgment(grade: String, hint: String, color: Color, age: float) -> void:
	var fade := clampf((0.38 - age) / 0.14, 0, 1)
	_label(960, 946, grade + hint, 27, Color(color, fade), 320, true)


func _clock(t: float) -> String:
	return "%02d:%02d" % [floori(t / 60.0), int(t) % 60]


func draw_transport(seconds: float, length: float, offset: int, seed: String) -> void:
	var progress := clampf(seconds / maxf(length, 0.1), 0, 1)
	for x in [395, 1525]:
		_canvas.draw_rect(Rect2(x - 50, 998, 100, 34), INK)
		_label(x, 1024, _clock(seconds if x == 395 else length), 28, GOLD if x == 395 else LIGHT, 94, true)
	_canvas.draw_rect(Rect2(462, 1009, 996, 13), INK)
	_canvas.draw_rect(Rect2(464, 1011, 992 * progress, 9), BLUE)
	_canvas.draw_rect(Rect2(459 + 992 * progress, 1005, 10, 21), INK)
	_canvas.draw_rect(Rect2(461 + 992 * progress, 1007, 6, 17), GOLD)
	_label(960, 1053, "%s      /      OFFSET  %+d ms" % [seed, offset], 19, INK, 640, true)


func draw_pad(lane: int, key: String, tag: String, glow: float, pressed: bool, lock_left: float = -1.0) -> void:
	var accent: Color = GOLD if tag in ["HOLD", "SWITCH", "LOCK"] else CHANNELS[lane]
	_canvas.draw_set_transform(Vector2(630 + 660 * lane, 927))
	_canvas.draw_rect(Rect2(-154, -40, 308, 84), INK)
	_canvas.draw_rect(Rect2(-153, -39, 306, 82), Color("#4c6177"))
	_canvas.draw_set_transform(Vector2(630 + 660 * lane, 927 + (5 if pressed else 0)))
	_strip(Rect2(-150, -37, 300, 73), LIGHT, Color("#64768e"))
	_strip(Rect2(-147, -34, 294, 65), Color.WHITE, Color("#abbad0").lerp(accent, glow))
	_strip(Rect2(-144, 0, 288, 29), Color("#a4b3c9").lerp(accent, glow), LIGHT)
	_canvas.draw_rect(Rect2(-132, -21, 82, 40), INK)
	for i in 8:
		_canvas.draw_rect(Rect2(-126 + i * 9, -15, 7, 28), accent if i < glow * 8 else Color("#23405c"))
	_label(0, 15, key, 46, INK, 60)
	_label(91, 5, tag, 19, INK, 97)
	if lock_left >= 0.0:
		_canvas.draw_rect(Rect2(-144, 22, 288, 7), INK)
		_canvas.draw_rect(Rect2(-144, 23, 288 * lock_left, 5), GOLD)
	_canvas.draw_set_transform(Vector2.ZERO)


func draw_scan(field: Rect2, y: float, down: bool) -> void:
	var a := Vector2(field.position.x - 22, y)
	var b := Vector2(field.end.x + 22, y)
	var accent := BLUE if down else Color("#57ffcb")
	var d := 1.0 if down else -1.0
	for i in 6:
		var trail := Vector2(0, -d * (i * 4 + 3))
		_canvas.draw_line(a + trail, b + trail, Color(accent, 0.19 - i * 0.033), 4.0)
	_canvas.draw_line(a, b, Color(accent, 0.66), 7, true)
	_canvas.draw_line(a, b, Color.WHITE, 3, true)
	for p: Vector2 in [a, b]:
		_canvas.draw_rect(Rect2(p - Vector2(17, 19), Vector2(34, 38)), INK)
		_strip(Rect2(p - Vector2(15, 17), Vector2(30, 34)), LIGHT, Color("#7287a1"))
		_canvas.draw_rect(Rect2(p - Vector2(12, 13), Vector2(24, 26)), INK)
		_canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-10, -d*6),
			p + Vector2(10, -d*6), p + Vector2(0, d*9)]), accent)


func draw_gem(pos: Vector2, radius: float, base: Color, light: Color, alpha: float, vivid: float, delta_ms: float) -> void:
	var core := radius * GameRules.PERFECT_WINDOW_MS / GameRules.HIT_WINDOW_MS
	var band := radius * GameRules.GOOD_WINDOW_MS / GameRules.HIT_WINDOW_MS
	var grade := GameRules.judge_delta(delta_ms)
	var flash := 1.0 if grade == "perfect" else 0.0
	_canvas.draw_circle(pos, radius * 1.29, Color(base, alpha * vivid * (0.09 + flash * 0.29)), true, -1, true)
	_canvas.draw_circle(pos, radius * 1.1, Color(INK, alpha), true, -1, true)
	_canvas.draw_circle(pos, radius, Color(light, alpha), true, -1, true)
	_canvas.draw_circle(pos, radius * 0.96, Color(INK.lerp(base, 0.25), alpha), true, -1, true)
	_canvas.draw_arc(pos, radius * 0.98, -2.85, -0.69, 28, Color(Color.WHITE, alpha), radius * 0.075, true)
	_canvas.draw_arc(pos, radius * 0.98, 0.27, 2.48, 28, Color(base, alpha), radius * 0.075, true)
	_canvas.draw_circle(pos, band, Color(base.lightened(0.26 * flash), alpha), true, -1, true)
	_canvas.draw_circle(pos, core, Color(light.lerp(Color.WHITE, 0.32 + flash * 0.55), alpha), true, -1, true)
	_canvas.draw_arc(pos, band * 0.89, -2.56, -1.19, 18, Color(LIGHT, alpha * 0.75), radius * 0.07, true)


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
			Color(LIGHT, alpha * 0.09), 19.0)


func draw_armed_hold(pos: Vector2, radius: float, alpha: float) -> void:
	var r := radius * 0.24
	_canvas.draw_arc(pos + Vector2.UP * r * 0.3, r * 0.68, PI, TAU, 15, Color(INK, alpha), r * 0.36, true)
	_canvas.draw_rect(Rect2(pos - Vector2(r, r * 0.3), Vector2(2 * r, 1.35 * r)), Color(INK, alpha))


func draw_hit(pos: Vector2, color: Color, age: float) -> void:
	var energy := (1.0 - age) * (1.0 - age)
	_canvas.draw_circle(pos, 37 * energy, Color(LIGHT, 0.8 * energy), true, -1, true)
	for i in 8:
		var ray := Vector2.from_angle(i * PI / 4 + PI / 8)
		var start := pos + ray * (40 + 37 * age)
		_canvas.draw_line(start, start + ray * (19 * energy), Color(color, energy), 4, true)


func draw_countdown(remaining: float, motion: bool) -> void:
	var center := Vector2(960, 516)
	var phase := ceilf(remaining) - remaining if motion else 1.0
	_canvas.draw_rect(Rect2(360, 166, 1200, 700), Color(INK, 0.76))
	_canvas.draw_circle(center, 126, INK, true, -1, true)
	_canvas.draw_circle(center, 126, LIGHT, false, 4, true)
	_canvas.draw_arc(center, 118, -PI / 2, TAU * phase - PI / 2, 100, GOLD, 6, true)
	_label(960, 566, str(ceili(remaining)), 158, LIGHT, 180, true)
	for side in [-1, 1]:
		var x: float = center.x + side * 300
		_label(x, 545, "F" if side < 0 else "J", 91, BLUE, 150)
		_label(x, 596, "СЛЕВА" if side < 0 else "СПРАВА", 22, LIGHT, 180)
	_label(960, 727, "Нажимайте, когда линия проходит через центр ноты", 26, LIGHT, 940)
