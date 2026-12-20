extends RefCounted

## Immediate gameplay graphics in Main's logical 1920 × 1080 space.
const ICONS := preload("res://assets/stage/beatdesk_icons.png")
const MUTED := Color("#354d69")
const RESUME := Rect2(652, 638, 268, 46)
const EXIT := Rect2(1000, 638, 268, 46)
const INK := Color("#081626")
const LIGHT := Color("#f2f9ff")
const BLUE := Color("#60c9ff")
const GOLD := Color("#ffa148")
const CHANNELS := [Color("#47b9ff"), Color("#61d4ef")]

var _canvas: CanvasItem
var _regular := SystemFont.new()
var _face := SystemFont.new()
var _digits := SystemFont.new()


func _init(canvas: CanvasItem) -> void:
	_canvas = canvas
	_face.font_names = PackedStringArray(["Tahoma", "Arial", "DejaVu Sans"])
	_regular.font_names = _face.font_names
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
	_canvas.draw_texture_rect_region(ICONS, Rect2(351, 86, 62, 62), Rect2(384, 0, 96, 96))
	_lcd(Rect2(765, 80, 390, 72))
	_lcd(Rect2(788, 876, 344, 68))
	for x in [1357, 1497]:
		_canvas.draw_line(Vector2(x, 88), Vector2(x, 144), Color("#a5b2c2"), 1.5)
		_canvas.draw_line(Vector2(x+2, 88), Vector2(x+2, 144), LIGHT, 1.5)


func _lcd(rect: Rect2) -> void:
	_canvas.draw_rect(rect.grow(2), LIGHT)
	_canvas.draw_rect(rect.grow(1), Color("#697789"))
	_strip(rect, Color("#040e1a"), Color("#162e46"))


func draw_header(title: String, details: String, score: int, accuracy: float, combo: int, bounce: float) -> void:
	_label(585, 112, title, 27, INK, 328)
	_label(585, 140, details, 18, Color("#354f6c"), 330, true)
	_label(1256, 102, "Счёт", 18, MUTED, 180)
	_label(1256, 140, "%07d" % score, 40, INK, 184, true)
	_label(1427, 102, "Точность", 18, MUTED, 130)
	_label(1427, 137, "%.2f%%" % accuracy, 28, INK, 130, true)
	_label(1540, 102, "Ранг", 18, MUTED, 76)
	_label(1551, 140, GameRules.rank_for_accuracy(accuracy), 34, INK, 56)
	for i in 11:
		var lit := accuracy >= (i + 1) * 100.0 / 11.0
		_canvas.draw_rect(Rect2(1510, 141 - 3.1 * i, 11, 2.5), Color("#157b87") if lit else Color("#bbc5d0"))
	_label(960, 905, "COMBO   %d" % combo, 25 + roundi(bounce * 2), LIGHT, 320, true)


func draw_queue(action: String, following: Array[String], special: bool) -> void:
	_label(960, 114, action, 29, GOLD if special else LIGHT, 366)
	_label(960, 141, " / ".join(following), 21, BLUE, 367, true)


func draw_judgment(grade: String, hint: String, color: Color, age: float) -> void:
	var fade := clampf((0.38 - age) / 0.14, 0, 1)
	_label(960, 934, grade + hint, 26, Color(color, fade), 320, true)


func _clock(t: float) -> String:
	return "%02d:%02d" % [floori(t / 60.0), int(t) % 60]


func draw_transport(seconds: float, length: float, offset: int, mode_label: String, paused: bool) -> void:
	var progress := clampf(seconds / maxf(length, 0.1), 0, 1)
	_lcd(Rect2(348, 961, 180, 27))
	_label(393, 982, _clock(seconds), 23, GOLD, 86, true)
	_label(479, 982, "/ " + _clock(length), 19, LIGHT, 92, true)
	_canvas.draw_rect(Rect2(545, 969, 540, 11), LIGHT)
	_canvas.draw_rect(Rect2(545, 969, 540, 9), MUTED)
	_canvas.draw_rect(Rect2(546, 970, 538 * progress, 7), Color("#2883c1"))
	_canvas.draw_rect(Rect2(540 + 538 * progress, 964, 12, 20), INK)
	_strip(Rect2(541.5 + 538 * progress, 965.5, 9, 17), Color.WHITE, Color("#98aac3"))
	_label(1269, 981, "%s   /   OFFSET %+d ms" % [mode_label, offset], 18, MUTED, 340, true)
	_label(1473, 981, "Esc / P", 16, MUTED, 64)
	_strip(Rect2(1510, 960, 70, 28), Color.WHITE, Color("#b4c3d6"))
	_canvas.draw_rect(Rect2(1510, 960, 70, 28), Color("#778ba2"), false, 1.5)
	_label(1545, 981, "Пуск" if paused else "Пауза", 17, INK, 68)


func draw_pad(lane: int, key: String, tag: String, glow: float, pressed: bool, lock_left: float = -1.0) -> void:
	var accent: Color = GOLD if tag in ["HOLD", "SWITCH", "LOCK"] else CHANNELS[lane]
	var x := 650 + 620 * lane
	var top := Color("#94afd0") if pressed else Color.WHITE
	var bottom := Color("#daeaff") if pressed else Color("#b9c7d9")
	var cap := Rect2(x - 40, 884, 80, 52)
	_canvas.draw_rect(cap.grow(2), MUTED)
	_strip(cap, top, bottom.lerp(accent, glow * 0.65))
	_canvas.draw_rect(cap.grow(-2), Color(LIGHT, 0.75), false, 1.5)
	_label(x, 921 + (2 if pressed else 0), key, 33, INK, 66)
	var direction := -1 if lane == 0 else 1
	_label(x + direction * 100, 916, tag, 18, MUTED, 102)
	if lock_left >= 0.0:
		_canvas.draw_rect(Rect2(x - 37, 926, 74, 6), INK)
		_canvas.draw_rect(Rect2(x - 37, 927, 74 * lock_left, 4), GOLD)
	var a := Vector2(x + direction * 48, 930)
	_canvas.draw_line(a, a + Vector2(direction * 98, 0), Color("#adbccc"), 3)
	if glow > 0.0:
		_canvas.draw_line(a, a + Vector2(direction * 98 * glow, 0), accent.darkened(0.25), 4)


func draw_scan(field: Rect2, y: float, down: bool) -> void:
	var a := Vector2(field.position.x - 12, y)
	var b := Vector2(field.end.x + 12, y)
	var accent := BLUE if down else Color("#57ffcb")
	var d := 1.0 if down else -1.0
	for i in 6:
		var trail := Vector2(0, -d * (i * 4 + 3))
		_canvas.draw_line(a + trail, b + trail, Color(accent, 0.19 - i * 0.033), 4.0)
	_canvas.draw_line(a, b, Color(accent, 0.66), 7, true)
	_canvas.draw_line(a, b, Color.WHITE, 3, true)
	for p: Vector2 in [a, b]:
		_canvas.draw_rect(Rect2(p - Vector2(12, 14), Vector2(24, 28)), INK)
		_canvas.draw_colored_polygon(PackedVector2Array([p + Vector2(-9, -d*6),
			p + Vector2(9, -d*6), p + Vector2(0, d*8)]), accent)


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


func draw_lock_track(field: Rect2, x: float, amount: float, active: bool) -> void:
	var a := 0.95 if active else 0.68 * amount
	var start := Vector2(x, field.position.y + 4)
	var end := Vector2(x, field.end.y - 4)
	_canvas.draw_line(start, end, Color("#ffb119", 0.12 * a), 35, true)
	_canvas.draw_line(start, end, Color(INK, 0.98 * a), 24, true)
	_canvas.draw_line(start, end, Color("#bc6c06", a), 18, true)
	_canvas.draw_line(start, end, Color("#ffbc18", a), 13, true)
	_canvas.draw_line(start, end, Color("#fff3b3", a), 5, true)
	for side in [-1.0, 1.0]:
		var dx := Vector2(9 * side, 0)
		_canvas.draw_line(start + dx, end + dx, Color("#fff5bc", 0.94 * a), 1.7, true)
	for point in [start, end]:
		_canvas.draw_line(point - Vector2(18, 0), point + Vector2(18, 0), Color(INK, a), 8)
		_canvas.draw_line(point - Vector2(16, 0), point + Vector2(16, 0), Color("#ffc94a", a), 4)


func draw_lock_progress(pos: Vector2, radius: float, progress: float) -> void:
	# One clockwise revolution covers the entire lock, including all turns.
	var fraction := clampf(progress, 0.0, 1.0)
	var start := -PI / 2.0
	var angle := start + TAU * fraction
	var ring := radius + 6.0
	_canvas.draw_circle(pos, ring, Color(INK, 0.98), false, 14, true)
	_canvas.draw_circle(pos, ring, Color("#463323"), false, 9, true)
	if fraction > 0.001:
		_canvas.draw_arc(pos, ring, start, angle, 80, Color("#ffbf17"), 10, true)
		_canvas.draw_arc(pos, ring + 1.2, start, angle, 80, Color("#fff7c2"), 4, true)
	_canvas.draw_circle(pos + Vector2.from_angle(angle) * ring, 5.0, Color.WHITE, true, -1, true)
	draw_armed_hold(pos, radius, 1.0)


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
	# Keep both halves unobstructed for the entire first-note approach.
	if remaining <= 1.60:
		_lcd(Rect2(877, 959, 166, 32))
		_label(960, 984, "READY  %d" % ceili(remaining), 24, GOLD, 150, true)
		return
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



func draw_inspectors(chart: Dictionary, session, offset: int) -> void:
	var gen: Dictionary = chart.get("generation", {})
	var panels := [
		["Параметры трека", [
			["Темп", "%.1f BPM" % float(chart.scan.bpm)],
			["Длительность", _clock(chart.duration_sec)],
			["Сложность", String(gen.get("difficulty", "mid")).to_upper()],
			["Скорость", String(gen.get("speed", "mid")).to_upper()],
			["Смещение", "%+d мс" % offset],
			["Всего нот", str(session.total_notes)]]],
		["Исполнение", [
			["Perfect", str(session.perfect_count)], ["Good", str(session.good_count)],
			["Hit", str(session.hit_count)], ["Miss", str(session.miss_count)],
			["Макс. комбо", str(session.max_combo)], ["Сыграно нот", str(session.judged_notes)]]]
	]
	for i in 2:
		var x := 73 if i == 0 else 1595
		_canvas.draw_rect(Rect2(x, 166, 252, 700), Color("#e7e9ec"))
		_strip(Rect2(x, 166, 252, 43), Color("#dce5f0"), Color("#b0bfd2"))
		_label(x + 126, 194, panels[i][0], 19, INK, 235)
		for j in 6:
			var row: Array = panels[i][1][j]
			var y := 209 + j * 55
			_canvas.draw_line(Vector2(x, y), Vector2(x + 252, y), Color("#b7c1ce"), 1.4)
			_canvas.draw_string(_regular, Vector2(x+10, y+34), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 17, INK)
			_canvas.draw_string(_digits, Vector2(x+130, y+34), row[1], HORIZONTAL_ALIGNMENT_RIGHT, 110, 19, MUTED)
		_canvas.draw_line(Vector2(x, 539), Vector2(x+252, 539), Color("#b7c1ce"), 1.4)


func draw_pause(closing: bool, score: int, combo: int, accuracy: float, dual: bool) -> void:
	var dialog := Rect2(583, 324, 754, 392)
	_canvas.draw_rect(Rect2(dialog.position + Vector2(4, 7), dialog.size), Color(INK, 0.45))
	_canvas.draw_rect(dialog.grow(2), MUTED)
	_canvas.draw_rect(dialog.grow(1), LIGHT)
	_canvas.draw_rect(dialog, Color("#e7e9ec"))
	_strip(Rect2(583, 324, 754, 37), Color("#547fbb"), Color("#12386c"))
	_canvas.draw_texture_rect_region(ICONS, Rect2(590, 329, 26, 26), Rect2(288, 0, 96, 96))
	_canvas.draw_string(_face, Vector2(625, 350), "bEAT-!T Studio", HORIZONTAL_ALIGNMENT_LEFT, -1, 19, LIGHT)
	_label(960, 411, "Закрыть студию?" if closing else "Пауза", 31, INK, 716)
	_label(960, 450, "Счёт %07d     Комбо %d     Точность %.2f%%" % [score, combo, accuracy], 22, MUTED, 704)
	if closing:
		_label(960, 536, "Текущая попытка будет прервана.", 23, INK, 710)
	else:
		_label(960, 496, "F слева, J справа. Связанные ноты нажимайте вместе.", 20, INK, 712)
		_label(960, 526, "Голубые ноты играйте на спуске, мятные на подъёме.", 19, INK, 712)
		_label(960, 555, "HOLD отпустите у цели. LOCK держите до конца.", 19, INK, 712)
		_label(960, 582, "При переходе отпустите одну клавишу и нажмите другую." if dual else "ROLL — чередуйте F и J.", 18, MUTED, 714)
		_label(960, 615, "R  Сначала      T  Тренировка      Backspace  Повторить 10 с", 18, MUTED, 716)
	for box in [RESUME, EXIT]:
		_strip(box, Color.WHITE, Color("#c8d3e3"))
		_canvas.draw_rect(box, MUTED, false, 1.5)
	_canvas.draw_rect(RESUME.grow(-3), Color("#7eaada"), false, 2)
	_label(786, 668, "Продолжить   Esc", 20, INK, 256)
	_label(1134, 668, "В меню   Q", 20, INK, 256)
