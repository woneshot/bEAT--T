extends Control

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const Pipeline = preload("res://scripts/audio/track_pipeline.gd")

const FIELD_RECT := Rect2(360.0, 166.0, 1200.0, 700.0)
const HALF_WIDTH := 600.0
const KEY_PAD_SIZE := Vector2(320.0, 84.0)
const KEY_PAD_GAP := 18.0
const NOTE_X_MARGIN_RATIO := 0.20

const PLAY_BUTTON := Rect2(620.0, 812.0, 340.0, 82.0)
const LOAD_TRACK_BUTTON := Rect2(980.0, 812.0, 320.0, 82.0)
const RETRY_BUTTON := Rect2(650.0, 850.0, 280.0, 72.0)
const MENU_BUTTON := Rect2(990.0, 850.0, 280.0, 72.0)
const OFFSET_MINUS_BUTTON := Rect2(790.0, 706.0, 58.0, 44.0)
const OFFSET_PLUS_BUTTON := Rect2(1072.0, 706.0, 58.0, 44.0)

const COLOR_BG_TOP := Color("#10051c")
const COLOR_BG_BOTTOM := Color("#38112f")
const COLOR_PINK := Color("#ff4fa3")
const COLOR_PINK_LIGHT := Color("#ffd0e8")
const COLOR_GOLD := Color("#ffd166")
const COLOR_CYAN := Color("#75e6ff")
const COLOR_MISS := Color("#ff667d")
const COLOR_GOOD := Color("#fff0b8")
const COLOR_LEFT := Color("#ff4fa3")
const COLOR_RIGHT := Color("#e2a25a")
const SIDE_COLORS := [COLOR_LEFT, COLOR_RIGHT]
const SIDE_NAMES := ["LEFT", "RIGHT"]

# Note shades by half, scan direction and variant.
# Temperature 0 = cold (line travels down, even passes),
# temperature 1 = warm (line travels up, odd passes).
# Each half has two variants per temperature: soft (0) and bright (1).
const NOTE_PALETTE := [
	[
		[Color("#8b7dff"), Color("#c2b3ff")],
		[Color("#ff6a8e"), Color("#ffa3a3")],
	],
	[
		[Color("#33b8c4"), Color("#7fe0d2")],
		[Color("#ff9c3f"), Color("#ffd166")],
	],
]

enum ScreenState { MENU, PLAYING, PAUSED, RESULT }

var _screen := ScreenState.MENU
var _chart: Dictionary = {}
var _session: RefCounted = null
var _audio: AudioStreamPlayer
var _file_dialog: FileDialog
var _error_message := ""
var _is_analyzing := false
var _loaded_track_path := ""
var _song_time_sec := 0.0
var _paused_song_time_sec := 0.0
var _offset_ms := Settings.DEFAULT_AUDIO_OFFSET_MS
var _lane_down: Array[bool] = [false, false]
var _lane_flash_until: Array[float] = [0.0, 0.0]
var _anim_time := 0.0
var _finish_timer := 0.0


func _ready() -> void:
	_configure_startup_window()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offset_ms = Settings.load_audio_offset_ms()
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_setup_file_dialog()
	_is_analyzing = true
	call_deferred("_load_default_track")
	queue_redraw()


func _configure_startup_window() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var args := OS.get_cmdline_args()
	if args.has("--write-movie") or OS.get_cmdline_user_args().has("--windowed"):
		return
	var window := get_window()
	if window != null:
		window.mode = Window.MODE_FULLSCREEN


func _toggle_fullscreen() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var window := get_window()
	if window == null:
		return
	if window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN:
		window.mode = Window.MODE_WINDOWED
	else:
		window.mode = Window.MODE_FULLSCREEN


func _setup_file_dialog() -> void:
	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray([
		"*.mp3 ; MP3 audio",
		"*.wav ; WAV audio",
		"*.ogg ; OGG audio",
	])
	_file_dialog.title = "Choose music track (MP3 / WAV / OGG)"
	_file_dialog.file_selected.connect(_on_track_file_selected)
	add_child(_file_dialog)


func _open_track_dialog() -> void:
	if _is_analyzing or _file_dialog == null:
		return
	_file_dialog.popup_centered_ratio(0.75)


func _on_track_file_selected(path: String) -> void:
	_load_track_file(path, true, "", "")


func _load_default_track() -> void:
	if FileAccess.file_exists(Settings.LOCAL_SNAKE_EYES_AUDIO):
		if _load_track_file(
			Settings.LOCAL_SNAKE_EYES_AUDIO,
			true,
			Settings.SNAKE_EYES_TITLE,
			Settings.SNAKE_EYES_ARTIST
		):
			return
	if FileAccess.file_exists(Settings.DEFAULT_FALLBACK_AUDIO):
		_load_track_file(
			Settings.DEFAULT_FALLBACK_AUDIO,
			true,
			"Monkeys Spinning Monkeys",
			"Kevin MacLeod"
		)
		return
	_is_analyzing = false
	_error_message = "No playable MP3/WAV/OGG track found. Use O to load a track."
	queue_redraw()


func _load_track_file(path: String, auto_start: bool, title: String, artist: String) -> bool:
	_is_analyzing = true
	_error_message = ""
	_loaded_track_path = path
	queue_redraw()
	var overrides: Dictionary = {}
	if not title.is_empty():
		overrides["title"] = title
	if not artist.is_empty():
		overrides["artist"] = artist
	var result: Dictionary = Pipeline.process_file(path, overrides)
	_is_analyzing = false
	if not bool(result["ok"]):
		_error_message = String(result["error"])
		queue_redraw()
		return false
	_chart = result["chart"]
	_audio.stop()
	_audio.stream = result["stream"] as AudioStream
	_session = null
	_screen = ScreenState.MENU
	_error_message = ""
	queue_redraw()
	if auto_start:
		_start_game()
	return true


func _start_game() -> void:
	if _is_analyzing or _chart.is_empty() or _audio.stream == null:
		return
	_session = SessionScript.new(_chart)
	_song_time_sec = 0.0
	_paused_song_time_sec = 0.0
	_finish_timer = 0.0
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	_screen = ScreenState.PLAYING
	_audio.stop()
	_audio.stream_paused = false
	_audio.play(0.0)


func _pause_game() -> void:
	if _screen != ScreenState.PLAYING:
		return
	_paused_song_time_sec = _song_time_sec
	_audio.stream_paused = true
	_screen = ScreenState.PAUSED
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false


func _resume_game() -> void:
	if _screen != ScreenState.PAUSED:
		return
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = Input.is_action_pressed(String(Rules.LANE_ACTIONS[lane]))
	_audio.stream_paused = false
	_screen = ScreenState.PLAYING


func _finish_game() -> void:
	_audio.stop()
	_audio.stream_paused = false
	_screen = ScreenState.RESULT
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false


func _go_to_menu() -> void:
	_audio.stop()
	_audio.stream_paused = false
	_session = null
	_screen = ScreenState.MENU
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false


func _adjust_offset(delta_ms: float) -> void:
	_offset_ms = clampf(
		_offset_ms + delta_ms,
		-Settings.AUDIO_OFFSET_LIMIT_MS,
		Settings.AUDIO_OFFSET_LIMIT_MS
	)
	Settings.save_audio_offset_ms(_offset_ms)


func _raw_audio_position_sec() -> float:
	if _audio == null or _audio.stream == null:
		return 0.0
	if not _audio.playing:
		return _song_time_sec
	var position := _audio.get_playback_position()
	position += AudioServer.get_time_since_last_mix()
	position -= AudioServer.get_output_latency()
	return clampf(position, 0.0, float(_chart.get("duration_sec", 0.0)))


func _timeline_time_now() -> float:
	if _screen == ScreenState.PAUSED:
		return _paused_song_time_sec
	var raw_time := _raw_audio_position_sec()
	# Positive offset delays notes relative to the audible output.
	var chart_offset_ms := 0.0
	var scan: Dictionary = _chart.get("scan", {})
	chart_offset_ms = float(scan.get("offset_ms", 0.0))
	var total_offset_ms := chart_offset_ms + _offset_ms
	return clampf(raw_time - total_offset_ms / 1000.0, 0.0, float(_chart.get("duration_sec", 0.0)))


func _input(event: InputEvent) -> void:
	if _file_dialog != null and _file_dialog.visible:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed:
			return
		if _is_analyzing:
			return
		var mouse_position: Vector2 = event.position
		if _screen == ScreenState.MENU:
			if PLAY_BUTTON.has_point(mouse_position):
				_start_game()
			elif LOAD_TRACK_BUTTON.has_point(mouse_position):
				_open_track_dialog()
			elif OFFSET_MINUS_BUTTON.has_point(mouse_position):
				_adjust_offset(-Settings.AUDIO_OFFSET_STEP_MS)
			elif OFFSET_PLUS_BUTTON.has_point(mouse_position):
				_adjust_offset(Settings.AUDIO_OFFSET_STEP_MS)
		elif _screen == ScreenState.RESULT:
			if RETRY_BUTTON.has_point(mouse_position):
				_start_game()
			elif MENU_BUTTON.has_point(mouse_position):
				_go_to_menu()
		# Mouse input is deliberately ignored on the gameplay and pause screens.
		return

	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if key.echo:
		return
	if key.keycode == KEY_F11 and key.pressed:
		_toggle_fullscreen()
		return
	if _is_analyzing:
		return

	if _screen == ScreenState.PLAYING and _session != null:
		# Every lane action is checked independently, so simultaneous chord keys are
		# all processed without an if/elif chain and without waiting for a frame tick.
		for lane in Rules.LANE_COUNT:
			var action: String = Rules.LANE_ACTIONS[lane]
			if key.is_action_pressed(action):
				_lane_down[lane] = true
				_lane_flash_until[lane] = _anim_time + 0.16
				var press_time := _timeline_time_now()
				_session.advance(press_time, _lane_down)
				_session.press_lane(lane, press_time, _lane_down)
			elif key.is_action_released(action):
				_lane_down[lane] = false
		return

	if not key.pressed:
		return

	if _screen == ScreenState.MENU:
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER or key.keycode == KEY_SPACE:
			_start_game()
		elif key.keycode == KEY_O:
			_open_track_dialog()
		elif key.keycode == KEY_BRACKETLEFT or key.keycode == KEY_MINUS:
			_adjust_offset(-Settings.AUDIO_OFFSET_STEP_MS)
		elif key.keycode == KEY_BRACKETRIGHT or key.keycode == KEY_EQUAL:
			_adjust_offset(Settings.AUDIO_OFFSET_STEP_MS)
	elif _screen == ScreenState.PAUSED:
		if key.keycode == KEY_ESCAPE or key.keycode == KEY_P:
			_resume_game()
		elif key.keycode == KEY_R:
			_start_game()
		elif key.keycode == KEY_Q:
			_go_to_menu()
	elif _screen == ScreenState.RESULT:
		if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER or key.keycode == KEY_R:
			_start_game()
		elif key.keycode == KEY_ESCAPE or key.keycode == KEY_Q:
			_go_to_menu()
	elif _screen == ScreenState.PLAYING and (key.keycode == KEY_ESCAPE or key.keycode == KEY_P):
		_pause_game()


func _process(delta: float) -> void:
	_anim_time += delta
	if _screen == ScreenState.PLAYING and _session != null:
		if _audio.playing:
			_song_time_sec = maxf(_song_time_sec, _timeline_time_now())
			_session.advance(_song_time_sec, _lane_down)
			if _session.finished:
				_finish_timer += delta
				if _finish_timer >= 0.32:
					_finish_game()
		else:
			_song_time_sec = maxf(_song_time_sec, float(_chart["duration_sec"]))
			_session.advance(_song_time_sec + Rules.HIT_WINDOW_MS / 1000.0 + 0.05, _lane_down)
			_finish_game()
	queue_redraw()


func _draw() -> void:
	_draw_backdrop()
	if _screen == ScreenState.MENU:
		_draw_menu()
	elif _screen == ScreenState.PLAYING or _screen == ScreenState.PAUSED:
		_draw_gameplay()
		if _screen == ScreenState.PAUSED:
			_draw_pause_overlay()
	elif _screen == ScreenState.RESULT:
		_draw_gameplay()
		_draw_result_overlay()


func _draw_backdrop() -> void:
	var bands := 18
	for band in bands:
		var amount := float(band) / float(bands - 1)
		draw_rect(
			Rect2(0.0, amount * 1080.0, 1920.0, 1080.0 / float(bands) + 1.0),
			COLOR_BG_TOP.lerp(COLOR_BG_BOTTOM, amount)
		)
	draw_circle(Vector2(1380.0, 350.0), 470.0, Color(1.0, 0.12, 0.55, 0.045))
	draw_circle(Vector2(420.0, 300.0), 250.0, Color(0.45, 0.54, 1.0, 0.04))
	for stripe in 8:
		var x := 1100.0 + stripe * 120.0
		draw_line(Vector2(x, 0.0), Vector2(x - 510.0, 910.0), Color(1.0, 0.45, 0.78, 0.032), 16.0)
	draw_rect(Rect2(0.0, 0.0, 130.0, 960.0), Color(0.035, 0.015, 0.065, 0.62))
	draw_rect(Rect2(1790.0, 0.0, 130.0, 960.0), Color(0.035, 0.015, 0.065, 0.62))
	draw_rect(Rect2(0.0, 970.0, 1920.0, 110.0), Color("#0d0616"))
	draw_line(Vector2(0.0, 970.0), Vector2(1920.0, 970.0), Color(1.0, 0.27, 0.65, 0.36), 3.0)


func _draw_menu() -> void:
	_draw_centered_text("bEAT-!T", 242.0, 132, Color(1.0, 0.08, 0.49, 0.32), Vector2(0.0, 7.0))
	_draw_centered_text("bEAT-!T", 236.0, 132, COLOR_PINK_LIGHT)
	_draw_centered_text("2-KEY ACTIVE SCAN", 294.0, 34, COLOR_GOLD)
	_draw_centered_text("F LEFT HALF  /  J RIGHT HALF  /  BIDIRECTIONAL SCAN LINE  /  TAP + CHORD + HOLD", 342.0, 20, Color(1.0, 0.86, 0.93, 0.7))

	for lane in Rules.LANE_COUNT:
		var key_center := Vector2(840.0 + lane * 240.0, 414.0)
		var key_rect := Rect2(key_center - Vector2(80.0, 44.0), Vector2(160.0, 88.0))
		_draw_panel(key_rect, SIDE_COLORS[lane].darkened(0.74), SIDE_COLORS[lane].lightened(0.16), 20, 3)
		_draw_centered_at(key_center + Vector2(0.0, 17.0), String(Rules.LANE_KEYS[lane]), 50, Color.WHITE)
		_draw_centered_at(key_center + Vector2(0.0, 74.0), String(SIDE_NAMES[lane]) + " HALF", 16, Color(1.0, 0.94, 0.98, 0.7))

	_draw_panel(Rect2(410.0, 508.0, 1100.0, 416.0), Color(0.055, 0.025, 0.09, 0.86), Color(1.0, 0.31, 0.68, 0.42), 30)
	if _is_analyzing:
		_draw_centered_text("ANALYZING MUSIC...", 606.0, 34, COLOR_PINK_LIGHT)
		_draw_centered_text("DECODING AUDIO + DETECTING BEATS + BUILDING 2-KEY PATTERN", 660.0, 20, Color(1.0, 0.86, 0.93, 0.76))
		if not _loaded_track_path.is_empty():
			_draw_centered_text(_loaded_track_path.get_file().to_upper(), 708.0, 18, COLOR_CYAN)
	elif _chart.is_empty():
		_draw_centered_text("NO TRACK READY", 596.0, 32, COLOR_MISS)
		_draw_centered_text(_error_message, 648.0, 20, Color(1.0, 0.86, 0.9, 0.82))
		_draw_centered_text("LOAD AN MP3, WAV OR OGG FILE TO GENERATE A CHART AUTOMATICALLY", 700.0, 19, Color(1.0, 0.86, 0.93, 0.7))
	else:
		_draw_centered_text(String(_chart["title"]).to_upper(), 566.0, 31, COLOR_PINK_LIGHT)
		var stats: Dictionary = _chart.get("stats", {})
		var generation: Dictionary = _chart.get("generation", {})
		var summary := "%.1f BPM    %d NOTES    %d HOLDS    %d CHORDS    %d PASSES    %.0f SEC" % [
			float(_chart["scan"]["bpm"]),
			int(stats.get("note_count", 0)),
			int(stats.get("hold_count", 0)),
			int(stats.get("chord_count", 0)),
			int(stats.get("pass_count", 0)),
			float(_chart["duration_sec"]),
		]
		_draw_centered_text(summary, 608.0, 21, Color(1.0, 0.86, 0.93, 0.76))
		var source_format := String(generation.get("source_format", String(_chart.get("audio", "")).get_extension())).to_upper()
		var density_class := String(generation.get("density_class", "standard")).to_upper()
		var notes_per_sec := float(stats.get("note_count", 0)) / maxf(float(_chart["duration_sec"]), 0.1)
		_draw_centered_text(
			"AUTO %s  /  %s DENSITY  /  %.2f NOTES PER SEC" % [source_format, density_class, notes_per_sec],
			644.0,
			19,
			COLOR_GOLD
		)
		_draw_centered_text("F  LEFT HALF  /  PINK       J  RIGHT HALF  /  AMBER", 676.0, 19, COLOR_CYAN)
		_draw_centered_text("AUDIO OFFSET", 700.0, 15, Color(1.0, 0.84, 0.92, 0.62))
		_draw_panel(OFFSET_MINUS_BUTTON, Color("#341943"), COLOR_GOLD.darkened(0.15), 12)
		_draw_text_in_rect(OFFSET_MINUS_BUTTON, "-", 28, COLOR_GOLD)
		_draw_centered_text("%+d ms" % int(round(_offset_ms)), 737.0, 27, Color.WHITE)
		_draw_panel(OFFSET_PLUS_BUTTON, Color("#341943"), COLOR_GOLD.darkened(0.15), 12)
		_draw_text_in_rect(OFFSET_PLUS_BUTTON, "+", 28, COLOR_GOLD)
		_draw_centered_text("UP-SCAN NOTES = WARM SHADES     DOWN-SCAN NOTES = COOL SHADES", 778.0, 17, Color(1.0, 0.88, 0.94, 0.62))
		if not _error_message.is_empty():
			_draw_centered_text("ERROR: " + _error_message, 808.0, 18, COLOR_MISS)

	var play_ready := not _is_analyzing and not _chart.is_empty() and _audio != null and _audio.stream != null
	_draw_panel(
		PLAY_BUTTON,
		COLOR_PINK.darkened(0.08) if play_ready else Color("#2b1836"),
		COLOR_PINK_LIGHT if play_ready else Color(1.0, 0.55, 0.72, 0.25),
		26
	)
	_draw_text_in_rect(PLAY_BUTTON, "PLAY", 38, Color.WHITE if play_ready else Color(1.0, 0.8, 0.88, 0.32))
	var load_enabled := not _is_analyzing
	_draw_panel(
		LOAD_TRACK_BUTTON,
		Color("#321841") if load_enabled else Color("#25142f"),
		COLOR_GOLD.darkened(0.15) if load_enabled else Color(1.0, 0.82, 0.45, 0.25),
		26
	)
	_draw_text_in_rect(LOAD_TRACK_BUTTON, "LOAD TRACK", 32, COLOR_GOLD if load_enabled else Color(1.0, 0.82, 0.45, 0.32))
	_draw_centered_text(
		"ENTER  PLAY      O  LOAD MP3/WAV/OGG      [ / ]  OFFSET      F11  WINDOW",
		940.0,
		18,
		Color(1.0, 0.84, 0.93, 0.56)
	)


func _draw_gameplay() -> void:
	if _session == null:
		return
	_draw_field()
	_draw_hud()


func _draw_field() -> void:
	var timeline: ScanTimeline = _session.timeline
	var current_pass: int = timeline.pass_index_for_time(_song_time_sec)
	var next_pass: int = current_pass + 1
	var field_left: float = FIELD_RECT.position.x
	var field_top: float = FIELD_RECT.position.y
	var field_bottom: float = FIELD_RECT.end.y
	var field_right: float = FIELD_RECT.end.x
	var mid_x: float = field_left + HALF_WIDTH
	var next_group: Dictionary = _next_pending_group()
	var next_ids: Dictionary = _group_id_set(next_group)
	var next_lanes: Array[bool] = _group_lane_flags(next_group)
	var next_pulse: float = 0.5 + 0.5 * sin(_anim_time * 7.0)

	_draw_panel(FIELD_RECT, Color(0.025, 0.012, 0.055, 0.84), Color(1.0, 0.42, 0.75, 0.28), 18)

	# Soft two-half tint: pink on the left (F), amber-bronze on the right (J).
	# Both tints dissolve towards the middle so the split reads clearly without a wall.
	var inset := 4.0
	var half_height := FIELD_RECT.size.y - inset * 2.0
	var left_press := clampf((_lane_flash_until[0] - _anim_time) / 0.16, 0.0, 1.0)
	var right_press := clampf((_lane_flash_until[1] - _anim_time) / 0.16, 0.0, 1.0)
	var left_alpha := 0.105 + 0.055 * left_press + (0.05 if _lane_down[0] else 0.0) + (0.035 * next_pulse if next_lanes[0] else 0.0)
	var right_alpha := 0.105 + 0.055 * right_press + (0.05 if _lane_down[1] else 0.0) + (0.035 * next_pulse if next_lanes[1] else 0.0)
	_draw_soft_half(Rect2(field_left + inset, field_top + inset, HALF_WIDTH - inset, half_height), SIDE_COLORS[0], left_alpha, true)
	_draw_soft_half(Rect2(mid_x, field_top + inset, HALF_WIDTH - inset, half_height), SIDE_COLORS[1], right_alpha, false)

	# Gentle central seam: soft glow fading to each side plus a thin translucent line.
	_draw_center_glow(Vector2(mid_x, field_top + inset), Vector2(mid_x, field_bottom - inset), 34.0)
	draw_line(Vector2(mid_x, field_top + 15.0), Vector2(mid_x, field_bottom - 15.0), Color(1.0, 0.88, 0.95, 0.16), 2.0, true)

	# Small half labels in the top corners keep the mapping obvious.
	_draw_text(Vector2(field_left + 20.0, field_top + 30.0), "F · LEFT", 17, Color(SIDE_COLORS[0].lightened(0.3), 0.42))
	_draw_right_text(Vector2(field_right - 20.0, field_top + 30.0), "RIGHT · J", 17, Color(SIDE_COLORS[1].lightened(0.3), 0.42))

	# Pressed half response while a key is physically held.
	for lane in Rules.LANE_COUNT:
		if _lane_down[lane]:
			var half_x := field_left + float(lane) * HALF_WIDTH
			draw_rect(Rect2(half_x + 7.0, field_top + 7.0, HALF_WIDTH - 14.0, FIELD_RECT.size.y - 14.0), Color(SIDE_COLORS[lane], 0.05), true)

	# The next pass is shown as dim outlines and always behind current-pass notes.
	for note: Dictionary in _session.notes:
		if String(note["state"]) != "pending" or int(note["pass_index"]) != next_pass:
			continue
		var ghost_pos := _note_screen_position(note, timeline)
		var ghost_color := _note_color(note)
		draw_arc(ghost_pos, 18.0, 0.0, TAU, 30, Color(ghost_color, 0.34), 3.0, true)
		draw_circle(ghost_pos, 4.0, Color(ghost_color, 0.36))

	# Every approaching note keeps its own global timer: the ring uses
	# note.time_sec - current song time, never the gap from the previous note.
	for note: Dictionary in _session.notes:
		var note_state := String(note["state"])
		if note_state != "pending" and note_state != "holding":
			continue
		var pass_index := int(note["pass_index"])
		var note_time := float(note["time_sec"])
		var carryover := (
			pass_index < current_pass
			and _song_time_sec <= note_time + Rules.HIT_WINDOW_MS / 1000.0 + 0.025
		)
		var is_next_target := next_ids.has(String(note["id"]))
		var remaining := maxf(0.0, note_time - _song_time_sec)
		var is_approaching := remaining <= Settings.NOTE_APPROACH_SECONDS + 0.001
		if pass_index != current_pass and not carryover and not is_next_target and not is_approaching and note_state != "holding":
			continue
		var note_pos := _note_screen_position(note, timeline)
		var note_color := _note_color(note)
		var is_hold := String(note["type"]) == "hold"
		if is_hold:
			_draw_hold_rail(note, timeline, note_color, note_state)
		var time_distance := absf(note_time - _song_time_sec)
		var near_line := time_distance <= Rules.HIT_WINDOW_MS / 1000.0 + 0.015
		var reveal := clampf(1.0 - maxf(0.0, remaining - 0.45) / 3.2, 0.28, 1.0)
		if is_next_target or is_approaching or note_state == "holding":
			reveal = 1.0
		if note_state == "pending" and is_approaching:
			var approach_progress := Rules.approach_progress(note_time, _song_time_sec, Settings.NOTE_APPROACH_SECONDS)
			var approach_radius := lerpf(90.0, 42.0, approach_progress)
			var approach_alpha := 0.60 + 0.32 * approach_progress if is_next_target else 0.42 + 0.42 * approach_progress
			if is_next_target:
				approach_alpha = maxf(approach_alpha, 0.74 + 0.20 * (0.5 + 0.5 * sin(_anim_time * 9.0)))
			draw_arc(
				note_pos,
				approach_radius,
				0.0,
				TAU,
				56,
				Color(note_color.lightened(0.32), approach_alpha),
				6.0 if is_next_target else 4.5,
				true
			)
		var core_radius := 29.0 if is_next_target else (25.0 if near_line else 22.0)
		var core_alpha := 0.58 + 0.42 * reveal
		draw_circle(note_pos, core_radius + 15.0, Color(note_color, 0.14 * core_alpha))
		draw_circle(note_pos, core_radius + 7.0, Color(note_color, 0.26 * core_alpha))
		draw_circle(note_pos, core_radius + 3.0, Color(0.05, 0.02, 0.09, 0.92 * core_alpha))
		draw_circle(note_pos, core_radius, Color(note_color, core_alpha))
		draw_circle(note_pos, core_radius * 0.42, Color(1.0, 1.0, 1.0, 0.34 * core_alpha))
		draw_arc(note_pos, core_radius, 0.0, TAU, 38, Color(1.0, 0.97, 0.99, 0.96 * core_alpha), 3.8, true)
		if is_hold:
			draw_arc(note_pos, core_radius - 8.0, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, 0.74 * core_alpha), 2.2, true)
		if near_line:
			draw_arc(note_pos, core_radius + 9.0, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.58), 2.0, true)
		if not is_hold and _note_is_chord(note):
			draw_arc(note_pos, core_radius + 14.0, 0.0, TAU, 38, Color(COLOR_GOLD, 0.82 * core_alpha), 2.6, true)

	# Short hit/miss rings are drawn under the scan line so the line stays unobscured.
	for note: Dictionary in _session.notes:
		var state := String(note["state"])
		if state != "hit" and state != "miss":
			continue
		var resolved_at := float(note["resolved_at_sec"])
		if resolved_at < 0.0 or _song_time_sec < resolved_at or _song_time_sec - resolved_at > 0.30:
			continue
		var age := clampf((_song_time_sec - resolved_at) / 0.30, 0.0, 1.0)
		var note_pos := _note_screen_position(note, timeline)
		if String(note["type"]) == "hold":
			var effect_time := clampf(
				resolved_at,
				float(note["time_sec"]),
				float(note["time_sec"]) + float(note["duration_sec"])
			)
			note_pos = _note_position_at_time(note, timeline, effect_time)
		var color := COLOR_MISS if state == "miss" else _grade_color(String(note["grade"]))
		var ring_radius := lerpf(27.0, 52.0, age)
		draw_arc(note_pos, ring_radius, 0.0, TAU, 36, Color(color, (1.0 - age) * 0.9), 4.0 * (1.0 - age) + 1.5, true)

	# High-contrast scan line across both halves.
	var line_y: float = timeline.line_y(_song_time_sec, field_top, field_bottom)
	var line_color := Color(1.0, 0.92, 0.97, 0.98)
	draw_rect(Rect2(field_left - 24.0, line_y - 9.0, (field_right - field_left) + 48.0, 18.0), Color(COLOR_PINK, 0.15), true)
	draw_rect(Rect2(field_left - 22.0, line_y - 1.8, (field_right - field_left) + 44.0, 3.6), line_color, true)
	draw_circle(Vector2(field_left - 24.0, line_y), 8.0, line_color)
	draw_circle(Vector2(field_right + 24.0, line_y), 8.0, line_color)
	var down: bool = timeline.is_downward(current_pass)
	var arrow_direction := 1.0 if down else -1.0
	var arrow_points := PackedVector2Array([
		Vector2(field_right + 17.0, line_y + arrow_direction * 18.0),
		Vector2(field_right + 31.0, line_y + arrow_direction * 18.0),
		Vector2(field_right + 24.0, line_y + arrow_direction * 33.0),
	])
	draw_colored_polygon(arrow_points, COLOR_PINK_LIGHT)

	# Big F / J pads under each half.
	for lane in Rules.LANE_COUNT:
		_draw_key_pad(lane, bool(next_lanes[lane]), next_pulse)


func _draw_soft_half(rect: Rect2, color: Color, outer_alpha: float, outer_on_left: bool) -> void:
	var outer := Color(color, outer_alpha)
	var center := Color(color, outer_alpha * 0.16)
	var points := PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	if outer_on_left:
		draw_polygon(points, PackedColorArray([outer, center, center, outer]))
	else:
		draw_polygon(points, PackedColorArray([center, outer, outer, center]))


func _draw_center_glow(top: Vector2, bottom: Vector2, half_width: float) -> void:
	var glow := Color(1.0, 0.9, 0.97, 0.06)
	var clear := Color(1.0, 0.9, 0.97, 0.0)
	draw_polygon(
		PackedVector2Array([
			Vector2(top.x - half_width, top.y),
			top,
			bottom,
			Vector2(bottom.x - half_width, bottom.y),
		]),
		PackedColorArray([clear, glow, glow, clear])
	)
	draw_polygon(
		PackedVector2Array([
			top,
			Vector2(top.x + half_width, top.y),
			Vector2(bottom.x + half_width, bottom.y),
			bottom,
		]),
		PackedColorArray([glow, clear, clear, glow])
	)


func _draw_key_pad(lane: int, next_lane: bool, next_pulse: float) -> void:
	var half_center_x: float = FIELD_RECT.position.x + (float(lane) + 0.5) * HALF_WIDTH
	var rect := Rect2(
		half_center_x - KEY_PAD_SIZE.x * 0.5,
		FIELD_RECT.end.y + KEY_PAD_GAP,
		KEY_PAD_SIZE.x,
		KEY_PAD_SIZE.y
	)
	var press_glow := clampf((_lane_flash_until[lane] - _anim_time) / 0.16, 0.0, 1.0)
	var held := _lane_down[lane]
	var glow := maxf(press_glow, 0.72 if held else 0.0)
	if next_lane:
		glow = maxf(glow, 0.34 + 0.24 * next_pulse)
	var base: Color = SIDE_COLORS[lane]
	var background := base.darkened(0.8).lerp(base.darkened(0.24), clampf(glow, 0.0, 1.0))
	var border := base.lightened(0.10 + 0.30 * glow)
	_draw_panel(rect, Color(background, 0.98), border, 20, 4)
	if next_lane:
		_draw_panel(rect.grow(-7.0), Color(0.0, 0.0, 0.0, 0.0), Color(1.0, 0.96, 0.99, 0.30 + 0.30 * next_pulse), 15, 2)
	var key_text := String(Rules.LANE_KEYS[lane])
	var center := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 63.0)
	_draw_centered_at(center + Vector2(0.0, 3.0), key_text, 58, Color(0.03, 0.01, 0.06, 0.55))
	_draw_centered_at(center, key_text, 58, Color(1.0, 0.97, 0.99, 0.98))
	_draw_text(Vector2(rect.position.x + 20.0, rect.position.y + 27.0), String(SIDE_NAMES[lane]), 15, Color(1.0, 0.95, 0.98, 0.68))
	if next_lane:
		var tag := "NEXT"
		var tag_width: float = ThemeDB.fallback_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15).x
		_draw_text(Vector2(rect.end.x - 20.0 - tag_width, rect.position.y + 27.0), tag, 15, Color(1.0, 0.98, 0.99, 0.86))


func _note_x_for(note: Dictionary) -> float:
	var lane := clampi(int(note.get("lane", 0)), 0, Rules.LANE_COUNT - 1)
	var half_left := FIELD_RECT.position.x + float(lane) * HALF_WIDTH
	var offset := clampf(float(note.get("x_offset", 0.5)), 0.0, 1.0)
	var span := 1.0 - 2.0 * NOTE_X_MARGIN_RATIO
	return half_left + HALF_WIDTH * (NOTE_X_MARGIN_RATIO + span * offset)


func _note_color(note: Dictionary) -> Color:
	var lane := clampi(int(note.get("lane", 0)), 0, Rules.LANE_COUNT - 1)
	var pass_index := int(note.get("pass_index", 0))
	var temperature := 1 if Rules.is_warm_pass(pass_index) else 0
	var variant := clampi(int(note.get("shade_variant", 0)), 0, 1)
	return NOTE_PALETTE[lane][temperature][variant]


func _note_screen_position(note: Dictionary, timeline: ScanTimeline) -> Vector2:
	var x := _note_x_for(note)
	var y := timeline.note_y(note, FIELD_RECT.position.y, FIELD_RECT.end.y)
	return Vector2(x, y)


func _note_position_at_time(note: Dictionary, timeline: ScanTimeline, time_sec: float) -> Vector2:
	var x := _note_x_for(note)
	var y := timeline.y_for_time_in_pass(
		time_sec,
		int(note["pass_index"]),
		FIELD_RECT.position.y,
		FIELD_RECT.end.y
	)
	return Vector2(x, y)


func _draw_hold_rail(note: Dictionary, timeline: ScanTimeline, note_color: Color, note_state: String) -> void:
	var start_time := float(note["time_sec"])
	var end_time := start_time + float(note["duration_sec"])
	var start_pos := _note_position_at_time(note, timeline, start_time)
	var end_pos := _note_position_at_time(note, timeline, end_time)
	var remaining := maxf(0.0, start_time - _song_time_sec)
	var visibility := 1.0 if remaining <= Settings.NOTE_APPROACH_SECONDS else 0.48
	draw_line(start_pos, end_pos, Color(0.05, 0.02, 0.08, 0.72 * visibility), 32.0, true)
	draw_line(start_pos, end_pos, Color(note_color, 0.24 * visibility), 24.0, true)
	draw_line(start_pos, end_pos, Color(note_color, 0.72 * visibility), 13.0, true)
	draw_line(start_pos, end_pos, Color(1.0, 0.96, 0.99, 0.44 * visibility), 3.0, true)
	draw_circle(end_pos, 16.0, Color(note_color, 0.88 * visibility))
	draw_arc(end_pos, 16.0, 0.0, TAU, 30, Color(1.0, 0.96, 0.99, 0.9 * visibility), 2.8, true)
	if note_state == "holding":
		var progress := clampf((_song_time_sec - start_time) / maxf(float(note["duration_sec"]), 0.001), 0.0, 1.0)
		var cursor_pos := start_pos.lerp(end_pos, progress)
		draw_line(start_pos, cursor_pos, Color(note_color.lightened(0.32), 0.96), 12.0, true)
		draw_circle(cursor_pos, 22.0, Color(note_color, 0.28))
		draw_circle(cursor_pos, 13.0, Color(1.0, 0.96, 0.99, 0.96))
		draw_arc(cursor_pos, 18.0, 0.0, TAU, 34, Color(note_color.lightened(0.36), 0.96), 3.4, true)

func _note_is_chord(note: Dictionary) -> bool:
	if _session == null:
		return false
	var note_time := float(note["time_sec"])
	for other: Dictionary in _session.notes:
		if other == note:
			continue
		if absf(float(other["time_sec"]) - note_time) < 0.0015:
			return true
	return false


func _next_pending_group() -> Dictionary:
	var group: Array[Dictionary] = []
	var group_time := -1.0
	if _session != null:
		for note: Dictionary in _session.notes:
			if String(note["state"]) != "pending":
				continue
			var note_time := float(note["time_sec"])
			if group_time < 0.0:
				group_time = note_time
			if absf(note_time - group_time) < 0.0015:
				group.append(note)
			elif note_time > group_time + 0.0015:
				break
	return {"time_sec": group_time, "notes": group}


func _group_id_set(group: Dictionary) -> Dictionary:
	var ids: Dictionary = {}
	var notes: Array = group.get("notes", [])
	for note: Variant in notes:
		ids[String((note as Dictionary)["id"])] = true
	return ids


func _group_lane_flags(group: Dictionary) -> Array[bool]:
	var flags: Array[bool] = []
	for lane in Rules.LANE_COUNT:
		flags.append(false)
	var notes: Array = group.get("notes", [])
	for note: Variant in notes:
		var lane := clampi(int((note as Dictionary)["lane"]), 0, Rules.LANE_COUNT - 1)
		flags[lane] = true
	return flags


func _format_group_keys(group: Dictionary) -> String:
	var flags := _group_lane_flags(group)
	var keys: Array[String] = []
	for lane in Rules.LANE_COUNT:
		if flags[lane]:
			keys.append(String(Rules.LANE_KEYS[lane]))
	return " + ".join(keys)


func _upcoming_group_labels(after_time: float, limit: int) -> Array[String]:
	var labels: Array[String] = []
	if _session == null or limit <= 0:
		return labels
	var previous_group_time := after_time + 0.0015
	for note: Dictionary in _session.notes:
		if String(note["state"]) != "pending":
			continue
		var note_time := float(note["time_sec"])
		if note_time < previous_group_time:
			continue
		var group: Array[Dictionary] = []
		var group_time := note_time
		for other: Dictionary in _session.notes:
			if String(other["state"]) == "pending" and absf(float(other["time_sec"]) - group_time) < 0.0015:
				group.append(other)
		if not group.is_empty():
			labels.append(_format_group_keys({"notes": group}))
			if labels.size() >= limit:
				break
			previous_group_time = group_time + 0.0015
	return labels


func _draw_hud() -> void:
	if _session == null:
		return
	var title := String(_chart.get("title", "Untitled Track")).to_upper()
	_draw_text(Vector2(54.0, 58.0), title, 29, COLOR_PINK_LIGHT)
	_draw_text(
		Vector2(55.0, 91.0), "2-KEY ACTIVE SCAN  /  %.1f BPM" % float(_chart["scan"]["bpm"]), 18, Color(1.0, 0.82, 0.91, 0.62)
	)
	_draw_text(Vector2(1236.0, 55.0), "SCORE", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1236.0, 96.0), "%07d" % int(_session.score), 39, Color.WHITE)
	_draw_text(Vector2(1502.0, 55.0), "COMBO", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1502.0, 96.0), "%03d" % int(_session.combo), 39, COLOR_GOLD)
	_draw_text(Vector2(1702.0, 55.0), "ACC", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1702.0, 96.0), "%.2f%%" % float(_session.accuracy()), 31, COLOR_CYAN)

	var next_group := _next_pending_group()
	var next_notes: Array = next_group.get("notes", [])
	if not next_notes.is_empty():
		_draw_centered_text("NEXT   " + _format_group_keys(next_group), 82.0, 33, Color.WHITE)
		var following := _upcoming_group_labels(float(next_group["time_sec"]), 5)
		if not following.is_empty():
			_draw_centered_text("THEN   " + "   ·   ".join(following), 116.0, 18, Color(1.0, 0.88, 0.95, 0.68))

	var last: Dictionary = _session.last_judgment()
	if not last.is_empty():
		var judged_at := float(last.get("time_sec", -10.0))
		if _song_time_sec - judged_at <= 0.38:
			var grade := String(last["grade"]).to_upper()
			var grade_color := _grade_color(String(last["grade"]))
			var alpha := clampf(1.0 - (_song_time_sec - judged_at - 0.24) / 0.14, 0.0, 1.0)
			_draw_centered_text(grade, 151.0, 27, Color(grade_color, alpha))

	var duration := maxf(float(_chart["duration_sec"]), 0.1)
	var progress := clampf(_song_time_sec / duration, 0.0, 1.0)
	draw_rect(Rect2(520.0, 1012.0, 880.0, 7.0), Color(1.0, 0.84, 0.92, 0.14), true)
	draw_rect(Rect2(520.0, 1012.0, 880.0 * progress, 7.0), COLOR_PINK, true)
	draw_circle(Vector2(520.0 + 880.0 * progress, 1015.5), 9.0, COLOR_PINK_LIGHT)
	_draw_centered_text(
		"OFFSET %+d ms    ESC / P  PAUSE" % int(round(_offset_ms)), 1054.0, 17, Color(1.0, 0.85, 0.93, 0.58)
	)


func _draw_pause_overlay() -> void:
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.025, 0.01, 0.05, 0.78), true)
	_draw_panel(Rect2(535.0, 260.0, 850.0, 520.0), Color("#1b0b2b"), Color(1.0, 0.34, 0.69, 0.72), 32)
	_draw_centered_text("PAUSED", 398.0, 70, COLOR_PINK_LIGHT)
	_draw_centered_text("ESC / P  RESUME       R  RESTART       Q  MENU", 492.0, 26, COLOR_GOLD)
	_draw_centered_text("Audio clock and note states are frozen until you resume.", 562.0, 20, Color(1.0, 0.86, 0.93, 0.68))
	_draw_centered_text("F = LEFT HALF     J = RIGHT HALF", 612.0, 21, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("UP-SCAN = WARM SHADES     DOWN-SCAN = COOL SHADES", 646.0, 21, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("Score %07d    Combo %d    %.2f%%" % [int(_session.score), int(_session.combo), float(_session.accuracy())], 700.0, 27, COLOR_CYAN)


func _draw_result_overlay() -> void:
	if _session == null:
		return
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.02, 0.008, 0.04, 0.80), true)
	_draw_panel(Rect2(360.0, 126.0, 1200.0, 824.0), Color(0.08, 0.028, 0.13, 0.96), Color(1.0, 0.34, 0.7, 0.72), 40)
	_draw_centered_text("TRACK COMPLETE", 218.0, 35, COLOR_PINK_LIGHT)
	_draw_centered_text(String(_session.rank()), 448.0, 188, COLOR_GOLD, Vector2(0.0, 9.0))
	_draw_centered_text(String(_session.rank()), 439.0, 188, Color("#fff2bb"))
	_draw_centered_text("RANK", 502.0, 22, Color(1.0, 0.84, 0.92, 0.65))
	_draw_centered_text("%07d" % int(_session.score), 608.0, 64, Color.WHITE)
	_draw_centered_text("SCORE", 642.0, 19, Color(1.0, 0.84, 0.92, 0.62))
	_draw_centered_text("%.2f%% ACCURACY     MAX COMBO %d" % [float(_session.accuracy()), int(_session.max_combo)], 700.0, 27, COLOR_CYAN)
	_draw_centered_text(
		"PERFECT %d    GOOD %d    HIT %d    MISS %d" % [
			int(_session.perfect_count),
			int(_session.good_count),
			int(_session.hit_count),
			int(_session.miss_count),
		],
		754.0,
		24,
		Color(1.0, 0.88, 0.94, 0.84)
	)
	_draw_panel(RETRY_BUTTON, COLOR_PINK.darkened(0.08), COLOR_PINK_LIGHT, 22)
	_draw_text_in_rect(RETRY_BUTTON, "RETRY", 29, Color.WHITE)
	_draw_panel(MENU_BUTTON, Color("#321841"), COLOR_GOLD.darkened(0.15), 22)
	_draw_text_in_rect(MENU_BUTTON, "MENU", 29, COLOR_GOLD)
	_draw_centered_text("ENTER / R  RETRY       ESC / Q  MENU", 950.0, 18, Color(1.0, 0.85, 0.93, 0.56))


func _grade_color(grade: String) -> Color:
	match grade:
		"perfect":
			return COLOR_CYAN
		"good":
			return COLOR_GOOD
		"hit":
			return COLOR_GOLD
		"miss":
			return COLOR_MISS
		_:
			return Color.WHITE


func _draw_panel(rect: Rect2, background: Color, border: Color, radius: int, border_width: int = 2) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = background
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)


func _draw_text(position: Vector2, text: String, size: int, color: Color) -> void:
	draw_string(ThemeDB.fallback_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_right_text(position: Vector2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(font, Vector2(position.x - width, position.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_centered_text(text: String, baseline_y: float, size: int, color: Color, offset: Vector2 = Vector2.ZERO) -> void:
	var font := ThemeDB.fallback_font
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(font, Vector2((1920.0 - width) * 0.5, baseline_y) + offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_centered_at(center: Vector2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var measured: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size)
	draw_string(font, Vector2(center.x - measured.x * 0.5, center.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_text_in_rect(rect: Rect2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	var baseline := rect.position.y + rect.size.y * 0.5 + float(size) * 0.34
	draw_string(font, Vector2(rect.position.x + (rect.size.x - width) * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
