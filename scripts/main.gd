extends Control

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")

const CHART_PATH := "res://assets/charts/prototype.json"
const PLAY_BUTTON := Rect2(760, 776, 400, 88)
const RETRY_BUTTON := Rect2(650, 846, 280, 78)
const MENU_BUTTON := Rect2(990, 846, 280, 78)

const COLOR_BG_TOP := Color("#10051c")
const COLOR_BG_BOTTOM := Color("#38112f")
const COLOR_PINK := Color("#ff4fa3")
const COLOR_PINK_LIGHT := Color("#ffd0e8")
const COLOR_GOLD := Color("#ffd166")
const COLOR_CYAN := Color("#75e6ff")
const COLOR_INK := Color("#170b25")
const COLOR_MISS := Color("#ff667d")
const COLOR_GOOD := Color("#fff0b8")

enum ScreenState { MENU, PLAYING, PAUSED, RESULT }

var _screen := ScreenState.MENU
var _chart: Dictionary = {}
var _session: RefCounted = null
var _audio: AudioStreamPlayer
var _error_message := ""
var _song_time_ms := 0.0
var _cursor := Vector2.ZERO
var _mouse_down := false
var _space_down := false
var _mouse_edge := false
var _space_edge := false
var _anim_time := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_load_chart()
	queue_redraw()


func _load_chart() -> void:
	var result: Dictionary = Loader.load_file(CHART_PATH)
	if not result["ok"]:
		_error_message = String(result["error"])
		return
	_chart = result["chart"]
	var stream := load(String(_chart["audio"])) as AudioStream
	if stream == null:
		_error_message = "Audio stream could not be loaded: %s" % _chart["audio"]
		return
	_audio.stream = stream


func _start_game() -> void:
	if _chart.is_empty() or _audio.stream == null:
		return
	_session = SessionScript.new(_chart)
	_song_time_ms = 0.0
	_mouse_down = false
	_space_down = false
	_mouse_edge = false
	_space_edge = false
	_screen = ScreenState.PLAYING
	_audio.stop()
	_audio.play(0.0)


func _finish_game() -> void:
	_audio.stop()
	_mouse_down = false
	_space_down = false
	_mouse_edge = false
	_space_edge = false
	_screen = ScreenState.RESULT


func _go_to_menu() -> void:
	_audio.stop()
	_session = null
	_screen = ScreenState.MENU


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_cursor = event.position
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_cursor = event.position
		_mouse_down = event.pressed
		if event.pressed:
			_mouse_edge = true
			if _screen == ScreenState.MENU and PLAY_BUTTON.has_point(_cursor):
				_start_game()
				return
			if _screen == ScreenState.RESULT:
				if RETRY_BUTTON.has_point(_cursor):
					_start_game()
				elif MENU_BUTTON.has_point(_cursor):
					_go_to_menu()
				return
		return
	if not (event is InputEventKey) or event.echo:
		return

	var key := event as InputEventKey
	if key.keycode == KEY_SPACE:
		_space_down = key.pressed
		if key.pressed:
			_space_edge = true
			if _screen == ScreenState.MENU:
				_start_game()
				return
			if _screen == ScreenState.PAUSED:
				_screen = ScreenState.PLAYING
				_audio.stream_paused = false
				_space_edge = false
				return
			if _screen == ScreenState.RESULT:
				_start_game()
				return
	elif key.pressed:
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
			if _screen == ScreenState.MENU or _screen == ScreenState.RESULT:
				_start_game()
			elif _screen == ScreenState.PAUSED:
				_screen = ScreenState.PLAYING
				_audio.stream_paused = false
		elif key.keycode == KEY_ESCAPE or key.keycode == KEY_P:
			if _screen == ScreenState.PLAYING:
				_screen = ScreenState.PAUSED
				_audio.stream_paused = true
				_mouse_edge = false
				_space_edge = false
			elif _screen == ScreenState.PAUSED:
				if key.keycode == KEY_ESCAPE:
					_screen = ScreenState.PLAYING
					_audio.stream_paused = false
				else:
					_go_to_menu()
			elif _screen == ScreenState.RESULT and key.keycode == KEY_ESCAPE:
				_go_to_menu()
		elif _screen == ScreenState.PAUSED and key.keycode == KEY_R:
			_start_game()
		elif _screen == ScreenState.PAUSED and key.keycode == KEY_Q:
			_go_to_menu()
		elif _screen == ScreenState.RESULT and key.keycode == KEY_R:
			_start_game()


func _process(delta: float) -> void:
	_anim_time += delta
	_cursor = get_global_mouse_position()

	if _screen == ScreenState.PLAYING and _session != null:
		var playback_ms := _audio.get_playback_position() * 1000.0
		playback_ms += AudioServer.get_time_since_last_mix() * 1000.0
		playback_ms -= AudioServer.get_output_latency() * 1000.0
		_song_time_ms = maxf(0.0, playback_ms + float(_chart.get("offset_ms", 0.0)))
		_session.advance(
			_song_time_ms,
			_cursor,
			_mouse_down,
			_space_down,
			_space_edge,
			_mouse_edge,
			delta * 1000.0
		)
		_space_edge = false
		_mouse_edge = false
		if _session.finished or (not _audio.playing and _song_time_ms > _session.chart_end_ms + 500.0):
			_finish_game()
	else:
		_space_edge = false
		_mouse_edge = false

	queue_redraw()


func _draw() -> void:
	_draw_backdrop()
	if _screen == ScreenState.MENU:
		_draw_menu()
	elif _screen == ScreenState.PLAYING or _screen == ScreenState.PAUSED:
		_draw_playfield()
		_draw_hud()
		if _screen == ScreenState.PAUSED:
			_draw_pause_overlay()
	elif _screen == ScreenState.RESULT:
		_draw_playfield()
		_draw_hud()
		_draw_result_overlay()


func _draw_backdrop() -> void:
	var bands := 18
	for band in bands:
		var amount := float(band) / float(bands - 1)
		var color := COLOR_BG_TOP.lerp(COLOR_BG_BOTTOM, amount)
		draw_rect(Rect2(0.0, amount * 1080.0, 1920.0, 1080.0 / float(bands) + 1.0), color)

	var beat_length := 60000.0 / maxf(float(_chart.get("bpm", 120.0)), 1.0)
	var beat_phase := fmod(_song_time_ms, beat_length) / beat_length
	var beat_pulse := exp(-beat_phase * 5.0) if _screen == ScreenState.PLAYING else 0.25 + 0.1 * sin(_anim_time * 1.8)

	draw_circle(Vector2(1390.0, 380.0), 500.0, Color(1.0, 0.13, 0.55, 0.045 + 0.025 * beat_pulse))
	draw_circle(Vector2(1390.0, 380.0), 330.0, Color(1.0, 0.23, 0.63, 0.06 + 0.035 * beat_pulse))
	draw_circle(Vector2(365.0, 300.0), 250.0, Color(0.44, 0.54, 1.0, 0.045))

	for stripe in 9:
		var x := 1010.0 + stripe * 117.0
		draw_line(
			Vector2(x, 0.0),
			Vector2(x - 520.0, 930.0),
			Color(1.0, 0.45, 0.78, 0.035),
			16.0
		)

	# Stylized studio silhouette.
	draw_rect(Rect2(0.0, 470.0, 175.0, 470.0), Color("#12091d"))
	draw_rect(Rect2(1745.0, 465.0, 175.0, 475.0), Color("#12091d"))
	for speaker_y in [590.0, 790.0]:
		draw_circle(Vector2(88.0, speaker_y), 57.0, Color("#2b1537"))
		draw_circle(Vector2(88.0, speaker_y), 25.0, Color("#ff4fa3").darkened(0.35))
		draw_circle(Vector2(1832.0, speaker_y - 20.0), 57.0, Color("#2b1537"))
		draw_circle(Vector2(1832.0, speaker_y - 20.0), 25.0, Color("#ffd166").darkened(0.42))

	draw_rect(Rect2(0.0, 954.0, 1920.0, 126.0), Color("#0d0616"))
	draw_line(Vector2(0.0, 955.0), Vector2(1920.0, 955.0), Color(1.0, 0.27, 0.65, 0.42), 3.0)
	for slot in 12:
		var slot_x := 230.0 + slot * 130.0
		draw_line(Vector2(slot_x, 982.0), Vector2(slot_x, 1058.0), Color(1.0, 0.3, 0.66, 0.11), 6.0)
		draw_circle(Vector2(slot_x + 28.0, 1020.0), 5.0, Color(1.0, 0.82, 0.55, 0.35))

	draw_circle(Vector2(1810.0, 80.0), 54.0, Color(1.0, 0.38, 0.72, 0.13 + 0.05 * beat_pulse))
	draw_circle(Vector2(1810.0, 80.0), 25.0, Color(1.0, 0.52, 0.78, 0.3))
	draw_arc(Vector2(142.0, 112.0), 46.0, 0.0, TAU, 40, Color(1.0, 0.82, 0.65, 0.22), 4.0)


func _draw_menu() -> void:
	_draw_faint_grid()
	_draw_demo_note(Vector2i(4, 3), "space", 0.72)
	_draw_demo_note(Vector2i(8, 5), "mouse", 0.92)
	_draw_demo_note(Vector2i(11, 4), "mouse", 0.68)

	_draw_centered_text("bEAT-!T", 310.0, 154, Color(1.0, 0.08, 0.49, 0.35), Vector2(0.0, 8.0))
	_draw_centered_text("bEAT-!T", 302.0, 154, COLOR_PINK_LIGHT)
	_draw_centered_text("NEON RHYTHM PROTOTYPE", 364.0, 30, COLOR_GOLD)
	_draw_centered_text("SPACE  +  MOUSE  //  16 x 9 GRID", 420.0, 22, Color(1.0, 0.87, 0.94, 0.72))

	_draw_panel(Rect2(470.0, 592.0, 980.0, 346.0), Color(0.055, 0.025, 0.09, 0.82), Color(1.0, 0.31, 0.68, 0.4), 32)
	_draw_centered_text("FEINT - SNAKE EYES  /  PROTOTYPE HARNESS", 648.0, 26, COLOR_PINK_LIGHT)
	_draw_centered_text("PINK HEARTS: SPACE    GOLD NOTES + DRAG: MOUSE + LMB", 694.0, 21, Color(1.0, 0.86, 0.93, 0.74))

	_draw_panel(PLAY_BUTTON, COLOR_PINK.darkened(0.08), COLOR_PINK_LIGHT, 28)
	_draw_text_in_rect(PLAY_BUTTON, "PLAY", 42, Color.WHITE)
	_draw_centered_text("CLICK PLAY OR PRESS ENTER", 916.0, 19, Color(1.0, 0.84, 0.93, 0.62))

	if not _error_message.is_empty():
		_draw_centered_text("ERROR: " + _error_message, 544.0, 24, COLOR_MISS)


func _draw_faint_grid() -> void:
	draw_rect(Rules.PLAYFIELD_RECT, Color(0.035, 0.012, 0.07, 0.36), true)
	draw_rect(Rules.PLAYFIELD_RECT, Color(1.0, 0.41, 0.73, 0.12), false, 2.0)
	for row in Rules.GRID_ROWS:
		for column in Rules.GRID_COLUMNS:
			draw_circle(Rules.cell_center(Vector2i(column, row)), 2.0, Color(1.0, 0.78, 0.91, 0.09))


func _draw_demo_note(cell: Vector2i, family: String, appear: float) -> void:
	var center := Rules.cell_center(cell)
	var color := COLOR_PINK if family == "space" else COLOR_GOLD
	var progress := clampf(appear, 0.0, 1.0)
	var ring_radius := lerpf(82.0, 31.0, progress)
	draw_circle(center, 42.0, Color(color, 0.10))
	draw_arc(center, ring_radius, 0.0, TAU, 56, Color(color, 0.8), 5.0, true)
	_draw_note_icon(center, family, color, 25.0)


func _draw_playfield() -> void:
	_draw_faint_grid()
	if _session == null:
		return
	for note: Dictionary in _session.notes:
		_draw_note(note)


func _draw_note(note: Dictionary) -> void:
	var state := String(note["state"])
	var resolved_at := float(note["resolved_at_ms"])
	if state == "hit" or state == "miss":
		if resolved_at >= 0.0 and _song_time_ms - resolved_at < 260.0:
			_draw_resolution_flash(note, resolved_at)
		return

	var note_type := String(note["type"])
	var target_ms := float(note["time_ms"])
	var approach := float(_chart.get("approach_ms", 1100.0))
	if state == "pending" and _song_time_ms < target_ms - approach:
		return

	if note_type == "drag":
		_draw_drag_note(note, approach)
		return

	var center := Rules.cell_center(note["cell"] as Vector2i)
	var is_space := note_type.begins_with("space")
	var family := "space" if is_space else "mouse"
	var color := COLOR_PINK if is_space else COLOR_GOLD
	var is_hold := note_type.ends_with("_hold")
	var pulse := 0.5 + 0.5 * sin(_anim_time * 7.0)

	draw_circle(center, 47.0, Color(color, 0.075))
	draw_circle(center, 35.0, Color(color, 0.11 + 0.03 * pulse))
	_draw_note_icon(center, family, color, 25.0 if is_hold else 23.0)
	_draw_note_key_hint(center, "SPACE" if is_space else "LMB", color)

	if state == "pending":
		var progress := clampf(1.0 - (target_ms - _song_time_ms) / approach, 0.0, 1.0)
		var ring_radius := lerpf(84.0, 30.0, progress)
		draw_arc(center, ring_radius, 0.0, TAU, 64, Color(color.lightened(0.22), 0.92), 5.0, true)
	elif state == "holding" and is_hold:
		var end_ms := float(note["end_ms"])
		var hold_progress := clampf((_song_time_ms - target_ms) / maxf(end_ms - target_ms, 1.0), 0.0, 1.0)
		var hold_color := color.lightened(0.24)
		draw_line(center + Vector2(0.0, 34.0), center + Vector2(0.0, 148.0), Color(color, 0.16), 14.0, true)
		draw_line(center + Vector2(0.0, 34.0), center + Vector2(0.0, 34.0 + 114.0 * hold_progress), Color(color, 0.72), 7.0, true)
		draw_arc(center, 37.0, -PI * 0.5, -PI * 0.5 + TAU * hold_progress, 48, hold_color, 7.0, true)


func _draw_drag_note(note: Dictionary, approach: float) -> void:
	var points: Array = note["points"]
	var point_states: Array = note["point_states"]
	var active_point := int(note["active_point"])
	var state := String(note["state"])
	var current_index := active_point if state == "holding_drag" else 0
	if current_index >= points.size():
		return

	var polyline := PackedVector2Array()
	for point: Dictionary in points:
		polyline.append(Rules.cell_center(point["cell"] as Vector2i))
	if polyline.size() >= 2:
		draw_polyline(polyline, Color(COLOR_GOLD, 0.24), 18.0, true)
		draw_polyline(polyline, Color(COLOR_GOLD.lightened(0.25), 0.78), 6.0, true)
		draw_circle(polyline[0], 5.0, COLOR_PINK_LIGHT)
		draw_circle(polyline[polyline.size() - 1], 5.0, COLOR_PINK_LIGHT)

	for point_index in points.size():
		var point: Dictionary = points[point_index]
		var point_center := Rules.cell_center(point["cell"] as Vector2i)
		var point_state := String(point_states[point_index])
		var node_color := COLOR_GOLD
		if point_state == "perfect":
			node_color = COLOR_CYAN
		elif point_state == "good":
			node_color = COLOR_GOOD
		elif point_state == "miss":
			node_color = COLOR_MISS
		var node_radius := 13.0 if point_state == "pending" else 15.0
		draw_circle(point_center, 26.0, Color(node_color, 0.10))
		_draw_star(point_center, node_radius, 8.0, 0.42, node_color)
		if point_index == current_index and state != "hit" and state != "miss":
			var target_ms := float(point["time_ms"])
			var progress := clampf(1.0 - (target_ms - _song_time_ms) / approach, 0.0, 1.0)
			var ring_radius := lerpf(84.0, 27.0, progress)
			draw_arc(point_center, ring_radius, 0.0, TAU, 64, Color(COLOR_GOLD.lightened(0.3), 0.95), 5.0, true)
			if state == "holding_drag":
				_draw_text(point_center + Vector2(-74.0, -42.0), "DRAG", 17, COLOR_GOLD)


func _draw_note_key_hint(center: Vector2, label: String, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14).x
	draw_string(font, center + Vector2(-width * 0.5, 61.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14, Color(color, 0.72))


func _draw_resolution_flash(note: Dictionary, resolved_at: float) -> void:
	var age := clampf((_song_time_ms - resolved_at) / 260.0, 0.0, 1.0)
	var center := Rules.cell_center(note["cell"] as Vector2i)
	var grade := String(note["grade"])
	var color := COLOR_CYAN
	if grade == "good":
		color = COLOR_GOOD
	elif grade == "miss":
		color = COLOR_MISS
	var radius := lerpf(30.0, 105.0, age)
	draw_arc(center, radius, 0.0, TAU, 56, Color(color, (1.0 - age) * 0.9), 7.0 * (1.0 - age) + 2.0, true)
	draw_circle(center, 34.0 * (1.0 - age), Color(color, (1.0 - age) * 0.28))


func _draw_hud() -> void:
	if _session == null:
		return
	_draw_text(Vector2(58.0, 62.0), "FEINT - SNAKE EYES", 30, COLOR_PINK_LIGHT)
	_draw_text(Vector2(59.0, 96.0), "PROTOTYPE CHART  /  120 BPM", 18, Color(1.0, 0.82, 0.91, 0.62))

	_draw_text(Vector2(1272.0, 57.0), "SCORE", 17, Color(1.0, 0.82, 0.92, 0.65))
	_draw_text(Vector2(1272.0, 99.0), "%07d" % _session.score, 42, Color.WHITE)

	_draw_text(Vector2(1538.0, 57.0), "COMBO", 17, Color(1.0, 0.82, 0.92, 0.65))
	_draw_text(Vector2(1538.0, 99.0), "%03d" % _session.combo, 42, COLOR_GOLD)

	_draw_text(Vector2(1734.0, 57.0), "ACCURACY", 17, Color(1.0, 0.82, 0.92, 0.65))
	_draw_text(Vector2(1734.0, 99.0), "%.2f%%" % _session.accuracy(), 34, COLOR_CYAN)

	var progress := clampf(_song_time_ms / maxf(_session.chart_end_ms, 1.0), 0.0, 1.0)
	draw_rect(Rect2(520.0, 1002.0, 880.0, 8.0), Color(1.0, 0.84, 0.92, 0.13), true)
	draw_rect(Rect2(520.0, 1002.0, 880.0 * progress, 8.0), COLOR_PINK, true)
	draw_circle(Vector2(520.0 + 880.0 * progress, 1006.0), 10.0, COLOR_PINK_LIGHT)
	_draw_centered_text("ESC / P  PAUSE", 1048.0, 18, Color(1.0, 0.85, 0.93, 0.58))


func _draw_pause_overlay() -> void:
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.025, 0.01, 0.05, 0.76), true)
	_draw_panel(Rect2(545.0, 264.0, 830.0, 520.0), Color("#1b0b2b"), Color(1.0, 0.34, 0.69, 0.72), 34)
	_draw_centered_text("PAUSED", 398.0, 72, COLOR_PINK_LIGHT)
	_draw_centered_text("ESC  RESUME     R  RESTART     Q  MENU", 492.0, 27, COLOR_GOLD)
	_draw_centered_text("Keep your hands ready for the next approach ring.", 562.0, 21, Color(1.0, 0.86, 0.93, 0.68))
	_draw_centered_text("Current score: %07d" % _session.score, 648.0, 26, Color.WHITE)
	_draw_centered_text("COMBO %d    /    %0.2f%%" % [_session.combo, _session.accuracy()], 694.0, 22, COLOR_CYAN)


func _draw_result_overlay() -> void:
	if _session == null:
		return
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.02, 0.008, 0.04, 0.80), true)
	_draw_panel(Rect2(360.0, 128.0, 1200.0, 824.0), Color(0.08, 0.028, 0.13, 0.96), Color(1.0, 0.34, 0.7, 0.72), 42)
	_draw_centered_text("TRACK COMPLETE", 222.0, 36, COLOR_PINK_LIGHT)
	_draw_centered_text(_session.rank(), 452.0, 190, COLOR_GOLD, Vector2(0.0, 10.0))
	_draw_centered_text(_session.rank(), 442.0, 190, Color("#fff2bb"))
	_draw_centered_text("RANK", 506.0, 24, Color(1.0, 0.84, 0.92, 0.65))

	_draw_centered_text("%07d" % _session.score, 614.0, 66, Color.WHITE)
	_draw_centered_text("SCORE", 648.0, 20, Color(1.0, 0.84, 0.92, 0.62))
	_draw_centered_text("%.2f%% ACCURACY     MAX COMBO %d" % [_session.accuracy(), _session.max_combo], 706.0, 27, COLOR_CYAN)
	_draw_centered_text(
		"PERFECT %d    GOOD %d    MISS %d" % [_session.perfect_count, _session.good_count, _session.miss_count],
		754.0,
		24,
		Color(1.0, 0.88, 0.94, 0.82)
	)

	_draw_panel(RETRY_BUTTON, COLOR_PINK.darkened(0.08), COLOR_PINK_LIGHT, 24)
	_draw_text_in_rect(RETRY_BUTTON, "RETRY", 30, Color.WHITE)
	_draw_panel(MENU_BUTTON, Color("#321841"), COLOR_GOLD.darkened(0.15), 24)
	_draw_text_in_rect(MENU_BUTTON, "MENU", 30, COLOR_GOLD)
	_draw_centered_text("ENTER / R  RETRY     ESC  MENU", 948.0, 18, Color(1.0, 0.85, 0.93, 0.56))


func _draw_note_icon(center: Vector2, family: String, color: Color, radius: float) -> void:
	if family == "space":
		_draw_heart(center, radius, color)
	else:
		_draw_star(center, radius, radius * 0.65, 0.0, color)
		_draw_star(center, radius * 0.55, radius * 0.32, PI * 0.25, Color.WHITE.darkened(0.02), 0.75)


func _draw_heart(center: Vector2, radius: float, color: Color) -> void:
	var points := PackedVector2Array()
	var count := 36
	for index in count:
		var t := TAU * float(index) / float(count)
		var x := 16.0 * pow(sin(t), 3.0)
		var y := 13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t)
		points.append(center + Vector2(x, -y) * (radius / 17.0))
	draw_colored_polygon(points, color)
	var outline := points.duplicate()
	outline.append(points[0])
	draw_polyline(outline, color.lightened(0.35), 2.5, true)


func _draw_star(center: Vector2, outer_radius: float, inner_radius: float, rotation: float, color: Color, alpha: float = 1.0) -> void:
	var points := PackedVector2Array()
	for index in 8:
		var angle := rotation + float(index) * PI * 0.25
		var radius := outer_radius if index % 2 == 0 else inner_radius
		points.append(center + Vector2(cos(angle), sin(angle)) * radius)
	draw_colored_polygon(points, Color(color, alpha))


func _draw_panel(rect: Rect2, background: Color, border: Color, radius: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)


func _draw_text(position: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_centered_text(text: String, baseline_y: float, size: int, color: Color, offset: Vector2 = Vector2.ZERO) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(font, Vector2((1920.0 - width) * 0.5, baseline_y) + offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_text_in_rect(rect: Rect2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	var baseline := rect.position.y + rect.size.y * 0.5 + float(size) * 0.34
	draw_string(font, Vector2(rect.position.x + (rect.size.x - width) * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
