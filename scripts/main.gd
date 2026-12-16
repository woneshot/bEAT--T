extends Control

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const Pipeline = preload("res://scripts/audio/track_pipeline.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const Library = preload("res://scripts/audio/track_library.gd")

const FIELD_RECT := Rect2(360.0, 166.0, 1200.0, 700.0)
const HALF_WIDTH := 600.0
const KEY_PAD_SIZE := Vector2(320.0, 84.0)
const KEY_PAD_GAP := 18.0
const NOTE_X_MARGIN_RATIO := 0.20

const CALCULATE_BUTTON := Rect2(505.0, 816.0, 340.0, 72.0)
const PLAY_BUTTON := Rect2(861.0, 816.0, 240.0, 72.0)
const LOAD_TRACK_BUTTON := Rect2(1117.0, 816.0, 300.0, 72.0)
const RETRY_BUTTON := Rect2(650.0, 850.0, 280.0, 72.0)
const MENU_BUTTON := Rect2(990.0, 850.0, 280.0, 72.0)
const OFFSET_MINUS_BUTTON := Rect2(794.0, 704.0, 56.0, 34.0)
const OFFSET_PLUS_BUTTON := Rect2(1070.0, 704.0, 56.0, 34.0)
const OPTION_BUTTON_SIZE := Vector2(168.0, 40.0)
const OPTION_BUTTON_GAP := 12.0
const OPTION_ROW_TRACK := 0
const OPTION_ROW_DIFFICULTY := 1
const OPTION_ROW_SPEED := 2
const OPTION_ROW_COUNT := 3
const OPTION_ROW_DIFFICULTY_Y := 604.0
const OPTION_ROW_SPEED_Y := 654.0
const TRACK_PREV_BUTTON := Rect2(468.0, 478.0, 54.0, 40.0)
const TRACK_NEXT_BUTTON := Rect2(1398.0, 478.0, 54.0, 40.0)
const TRACK_SELECTOR_RECT := Rect2(532.0, 478.0, 856.0, 40.0)

const COLOR_BG_TOP := Color("#10051c")
const COLOR_BG_BOTTOM := Color("#38112f")
const COLOR_PINK := Color("#ff4fa3")
const COLOR_PINK_LIGHT := Color("#ffd0e8")
const COLOR_GOLD := Color("#ffd166")
const COLOR_CYAN := Color("#75e6ff")
const COLOR_MISS := Color("#ff667d")
const COLOR_GOOD := Color("#fff0b8")
const COLOR_LEFT := Color("#ff4fa3")
const COLOR_RIGHT := Color("#b88a67")
const SIDE_COLORS := [COLOR_LEFT, COLOR_RIGHT]
const SIDE_NAMES := ["LEFT", "RIGHT"]

# ---- Parallax backdrop template ---------------------------------------------
# Simple primitive layers inspired by the Y2K gyaru concepts. Each table is a
# drop-in slot for future hand-drawn art: replace positions/colors or swap a
# layer painter without touching gameplay drawing.
const PARALLAX_BOKEH := [
	{"pos": Vector2(1380.0, 350.0), "radius": 470.0, "color": Color(1.0, 0.12, 0.55, 0.050)},
	{"pos": Vector2(420.0, 300.0), "radius": 250.0, "color": Color(0.45, 0.54, 1.0, 0.045)},
	{"pos": Vector2(1620.0, 880.0), "radius": 320.0, "color": Color(0.65, 0.20, 1.0, 0.048)},
	{"pos": Vector2(250.0, 910.0), "radius": 280.0, "color": Color(1.0, 0.55, 0.72, 0.040)},
]
const PARALLAX_BEAMS := [
	{"top": Vector2(1090.0, 0.0), "width": 170.0, "skew": 390.0, "color": Color(1.0, 0.35, 0.75, 0.036)},
	{"top": Vector2(1400.0, 0.0), "width": 90.0, "skew": 300.0, "color": Color(1.0, 0.82, 0.40, 0.030)},
	{"top": Vector2(720.0, 0.0), "width": 120.0, "skew": 260.0, "color": Color(0.50, 0.75, 1.0, 0.024)},
]
const PARALLAX_HEARTS := [
	{"pos": Vector2(150.0, 180.0), "size": 38.0, "color": Color(1.0, 0.82, 0.40, 0.16), "phase": 0.0},
	{"pos": Vector2(1770.0, 160.0), "size": 34.0, "color": Color(1.0, 0.31, 0.64, 0.18), "phase": 1.4},
	{"pos": Vector2(320.0, 255.0), "size": 22.0, "color": Color(0.46, 0.90, 1.0, 0.10), "phase": 2.5},
	{"pos": Vector2(1600.0, 255.0), "size": 24.0, "color": Color(1.0, 0.31, 0.64, 0.10), "phase": 0.8},
	{"pos": Vector2(120.0, 880.0), "size": 40.0, "color": Color(1.0, 0.31, 0.64, 0.10), "phase": 2.0},
	{"pos": Vector2(1800.0, 890.0), "size": 42.0, "color": Color(1.0, 0.82, 0.40, 0.13), "phase": 3.1},
]
const PARALLAX_LEOPARD := [
	{"pos": Vector2(235.0, 300.0), "scale": 1.00},
	{"pos": Vector2(1685.0, 290.0), "scale": 0.95},
	{"pos": Vector2(230.0, 790.0), "scale": 0.85},
	{"pos": Vector2(1690.0, 805.0), "scale": 0.95},
	{"pos": Vector2(84.0, 460.0), "scale": 0.72},
	{"pos": Vector2(1836.0, 455.0), "scale": 0.72},
]
const PARALLAX_CARDS := [
	{
		"pos": Vector2(210.0, 530.0),
		"size": Vector2(150.0, 192.0),
		"rotation": -0.14,
		"accent": Color("#ff4fa3"),
		"inner": Color("#4a174e"),
	},
	{
		"pos": Vector2(1715.0, 610.0),
		"size": Vector2(162.0, 202.0),
		"rotation": 0.12,
		"accent": Color("#ffd166"),
		"inner": Color("#2a2c6e"),
	},
]
const PARALLAX_SPARKLES := [
	{"pos": Vector2(170.0, 115.0), "size": 16.0, "color": Color(1.0, 0.82, 0.40, 0.52), "phase": 0.0},
	{"pos": Vector2(600.0, 145.0), "size": 10.0, "color": Color(1.0, 0.55, 0.78, 0.42), "phase": 1.2},
	{"pos": Vector2(1320.0, 132.0), "size": 12.0, "color": Color(0.55, 0.92, 1.0, 0.42), "phase": 2.4},
	{"pos": Vector2(1745.0, 105.0), "size": 16.0, "color": Color(1.0, 0.82, 0.40, 0.50), "phase": 0.8},
	{"pos": Vector2(335.0, 430.0), "size": 10.0, "color": Color(1.0, 0.55, 0.78, 0.40), "phase": 2.1},
	{"pos": Vector2(1585.0, 430.0), "size": 10.0, "color": Color(0.55, 0.92, 1.0, 0.38), "phase": 1.7},
	{"pos": Vector2(260.0, 700.0), "size": 13.0, "color": Color(1.0, 0.82, 0.40, 0.40), "phase": 2.8},
	{"pos": Vector2(1665.0, 720.0), "size": 12.0, "color": Color(1.0, 0.55, 0.78, 0.40), "phase": 0.4},
	{"pos": Vector2(1100.0, 76.0), "size": 9.0, "color": Color(0.55, 0.92, 1.0, 0.36), "phase": 3.0},
]

# One Cytus-style ball for every note: all blue, with two tones separating the
# scan direction (light blue = line going up, deep blue = line going down).
const NOTE_RADIUS := 38.0
const COLOR_NOTE_UP := Color("#7fe3ff")
const COLOR_NOTE_UP_LIGHT := Color("#d6f8ff")
const COLOR_NOTE_DOWN := Color("#4e7dff")
const COLOR_NOTE_DOWN_LIGHT := Color("#a9c2ff")
const COLOR_NOTE_EDGE := Color("#0c0a1a")
# Distant small balls recede toward a muted neutral tone so dense high-speed
# charts stay readable; full saturation returns as the note approaches the line.
const NOTE_FAR_TONE := Color("#5d5a72")
const NOTE_FAR_LIGHT := Color("#8b879f")
const NOTE_FAR_ALPHA := 0.42
const NOTE_VIVID_RAMP_END := 0.68
const HOLD_TRACK_EDGE_WIDTH := 28.0
const HOLD_TRACK_BODY_WIDTH := 18.0
const HOLD_TRACK_CORE_WIDTH := 5.0
const HOLD_TRACK_TICKS := 4
const HOLD_RELEASE_RADIUS := 19.0
const HOLD_CURSOR_RADIUS := 16.0
const ROLL_RADIUS := 16.0
const COLOR_ROLL_GLOW := Color("#65d9ff")
const COLOR_ROLL_CORE := Color("#f4fdff")
const COLOR_ROLL_CHARGE := Color("#ffd166")

enum ScreenState { MENU, PLAYING, PAUSED, RESULT, COUNTDOWN }

var _screen := ScreenState.MENU
var _chart: Dictionary = {}
var _analysis: Dictionary = {}
var _session: RefCounted = null
var _audio: AudioStreamPlayer
var _file_dialog: FileDialog
var _error_message := ""
var _is_analyzing := false
var _loaded_track_path := ""
var _track_title := ""
var _track_artist := ""
var _track_genre := ""
var _menu_tracks: Array[Dictionary] = []
var _track_index := -1
var _difficulty := "mid"
var _speed := "mid"
var _option_row := OPTION_ROW_DIFFICULTY
var _song_time_sec := 0.0
var _paused_song_time_sec := 0.0
var _countdown_remaining := 0.0
var _paused_screen := ScreenState.PLAYING
var _paused_countdown_remaining := 0.0
var _offset_ms := Settings.DEFAULT_AUDIO_OFFSET_MS
var _lane_down: Array[bool] = [false, false]
var _lane_flash_until: Array[float] = [0.0, 0.0]
var _anim_time := 0.0
var _finish_timer := 0.0
var _session_groups: Array[Dictionary] = []
var _note_by_id: Dictionary = {}
var _group_index_by_note_id: Dictionary = {}
var _hold_notes: Array[Dictionary] = []
var _chord_partner_by_id: Dictionary = {}
var _transfer_target_by_id: Dictionary = {}
var _hud_group_cursor := 0
var _panel_style_cache: Dictionary = {}
var _parallax_enabled := Settings.PARALLAX_ENABLED
var _parallax_redraw_accum := 0.0
var _analysis_cache: Dictionary = {}
var _chart_cache: Dictionary = {}
var _calc_thread: Thread = null
var _calc_path := ""
var _calc_key := ""
var _calc_elapsed_sec := 0.0
var _audio_track_path := ""


func _ready() -> void:
	_configure_startup_window()
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_offset_ms = Settings.load_audio_offset_ms()
	_difficulty = Settings.load_difficulty()
	_speed = Settings.load_speed(_difficulty)
	_menu_tracks = Library.build_menu_tracks()
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_setup_file_dialog()
	call_deferred("_load_default_track")
	queue_redraw()


func _exit_tree() -> void:
	if _calc_thread != null:
		_calc_thread.wait_to_finish()
		_calc_thread = null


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
	_select_custom_track_file(path)


func _load_default_track() -> void:
	if _menu_tracks.is_empty() and FileAccess.file_exists(Settings.DEFAULT_FALLBACK_AUDIO):
		_menu_tracks.append({
			"id": "fallback_monkeys",
			"path": Settings.DEFAULT_FALLBACK_AUDIO,
			"title": "Monkeys Spinning Monkeys",
			"artist": "Kevin MacLeod",
			"genre": "Comedy / Test fallback",
			"bpm_hint": 0,
			"length_hint": "",
			"license": "CC BY 4.0",
			"source_url": "",
		})
	var preferred_index := Library.index_of_path(_menu_tracks, Settings.LOCAL_SNAKE_EYES_AUDIO)
	if preferred_index < 0 and not _menu_tracks.is_empty():
		preferred_index = 0
	if preferred_index >= 0 and _select_track_index(preferred_index):
		return
	_error_message = "No playable MP3/WAV/OGG track found. Use O to load a track."
	queue_redraw()


func _select_track_index(index: int) -> bool:
	if index < 0 or index >= _menu_tracks.size():
		return false
	var entry: Dictionary = _menu_tracks[index]
	_track_index = index
	return _apply_track_selection(
		String(entry["path"]),
		String(entry.get("title", "")),
		String(entry.get("artist", "")),
		entry
	)


func _select_custom_track_file(path: String) -> bool:
	if path.is_empty() or not FileAccess.file_exists(path):
		_error_message = "Track file does not exist: %s" % path
		queue_redraw()
		return false
	var library_metadata := Library.metadata_for_path(_menu_tracks, path)
	var title := String(library_metadata.get("title", Pipeline.title_from_path(path)))
	var artist := String(library_metadata.get("artist", "Custom File"))
	return _apply_track_selection(path, title, artist, library_metadata)


func _apply_track_selection(path: String, title: String, artist: String, metadata: Dictionary) -> bool:
	if _is_analyzing:
		return false
	_audio.stop()
	_audio.stream_paused = false
	_audio.stream = null
	_audio_track_path = ""
	_loaded_track_path = path
	_track_title = title if not title.is_empty() else Pipeline.title_from_path(path)
	_track_artist = artist
	_track_genre = String(metadata.get("genre", ""))
	if _track_genre.is_empty():
		var library_metadata := Library.metadata_for_path(_menu_tracks, path)
		_track_genre = String(library_metadata.get("genre", ""))
	if _track_genre.is_empty():
		_track_genre = path.get_extension().to_upper() + " FILE"
	_track_index = Library.index_of_path(_menu_tracks, path)
	_session = null
	_clear_session_cache()
	_screen = ScreenState.MENU
	_error_message = ""
	if not _restore_cached_selection():
		_chart = {}
		_analysis = {}
	queue_redraw()
	return true


func _cycle_track(direction: int) -> void:
	if _is_analyzing or _menu_tracks.is_empty():
		return
	var current := _track_index
	if current < 0:
		current = Library.index_of_path(_menu_tracks, _loaded_track_path)
	var next_index := posmod(current + direction, _menu_tracks.size())
	_select_track_index(next_index)


func _selection_key() -> String:
	return "%s|%s|%s|%s|%s" % [
		_loaded_track_path,
		_difficulty,
		_speed,
		_track_title,
		_track_artist,
	]


func _ensure_audio_stream() -> bool:
	if _loaded_track_path.is_empty():
		return false
	if _audio.stream != null and _audio_track_path == _loaded_track_path:
		return true
	_audio.stop()
	_audio.stream_paused = false
	var stream: AudioStream = Pipeline.load_audio_stream(_loaded_track_path)
	_audio.stream = stream
	_audio_track_path = _loaded_track_path if stream != null else ""
	return stream != null


func _restore_cached_selection() -> bool:
	if _loaded_track_path.is_empty():
		return false
	var key := _selection_key()
	if not _chart_cache.has(key):
		return false
	_chart = _chart_cache[key]
	_analysis = _analysis_cache.get(_loaded_track_path, {})
	_session = null
	_clear_session_cache()
	_screen = ScreenState.MENU
	if _ensure_audio_stream():
		_error_message = ""
	else:
		_error_message = "The chart is cached, but Godot could not open the audio stream for playback."
	return true


func _cache_analysis(path: String, analysis: Dictionary) -> void:
	_analysis_cache[path] = analysis
	if _analysis_cache.size() <= 8:
		return
	var evict := ""
	for cached_path: Variant in _analysis_cache.keys():
		var key := String(cached_path)
		if key != path and key != _loaded_track_path:
			evict = key
			break
	if not evict.is_empty():
		_analysis_cache.erase(evict)


func _cache_chart(key: String, chart: Dictionary) -> void:
	_chart_cache[key] = chart
	if _chart_cache.size() <= 24:
		return
	var evict := ""
	for cached_key: Variant in _chart_cache.keys():
		if String(cached_key) != key:
			evict = String(cached_key)
			break
	if not evict.is_empty():
		_chart_cache.erase(evict)


func _start_calculation() -> bool:
	if _is_analyzing:
		return false
	if _loaded_track_path.is_empty() or not FileAccess.file_exists(_loaded_track_path):
		_error_message = "Select a valid MP3, WAV or OGG file before calculating."
		queue_redraw()
		return false
	var key := _selection_key()
	if _chart_cache.has(key):
		_error_message = ""
		_restore_cached_selection()
		queue_redraw()
		return true
	var overrides: Dictionary = {
		"difficulty": _difficulty,
		"speed": _speed,
	}
	if not _track_title.is_empty():
		overrides["title"] = _track_title
	if not _track_artist.is_empty():
		overrides["artist"] = _track_artist
	_calc_key = key
	_calc_path = _loaded_track_path
	_calc_elapsed_sec = 0.0
	_error_message = ""
	if _analysis_cache.has(_calc_path):
		var generated: Dictionary = Generator.generate(_analysis_cache[_calc_path], _calc_path, overrides)
		if not bool(generated["ok"]):
			_error_message = String(generated["error"])
			queue_redraw()
			return false
		_cache_chart(key, generated["chart"])
		_restore_cached_selection()
		queue_redraw()
		return true
	_is_analyzing = true
	_calc_thread = Thread.new()
	var start_error := _calc_thread.start(_calculate_worker.bind(_calc_path, overrides))
	if start_error != OK:
		_calc_thread = null
		_is_analyzing = false
		_error_message = "Could not start background calculation (error %d)." % start_error
		queue_redraw()
		return false
	queue_redraw()
	return true


func _calculate_worker(path: String, overrides: Dictionary) -> Dictionary:
	var analysis: Dictionary = Analyzer.analyze_file(path)
	if not bool(analysis.get("ok", false)):
		return {"ok": false, "error": String(analysis.get("error", "Audio analysis failed."))}
	var generated: Dictionary = Generator.generate(analysis, path, overrides)
	if not bool(generated.get("ok", false)):
		return {"ok": false, "error": String(generated.get("error", "Chart generation failed."))}
	return {
		"ok": true,
		"analysis": analysis,
		"chart": generated["chart"],
	}


func _finish_background_calculation(result: Dictionary) -> void:
	_is_analyzing = false
	_calc_elapsed_sec = 0.0
	if not bool(result.get("ok", false)):
		_error_message = String(result.get("error", "Calculation failed."))
		queue_redraw()
		return
	var analysis: Dictionary = result["analysis"]
	var chart: Dictionary = result["chart"]
	_cache_analysis(_calc_path, analysis)
	_cache_chart(_calc_key, chart)
	if _calc_key == _selection_key():
		_restore_cached_selection()
	queue_redraw()


func _apply_play_options(difficulty: String, speed: String, persist: bool = true) -> void:
	if _is_analyzing:
		return
	var new_difficulty := Settings.normalize_difficulty(difficulty)
	var new_speed := Settings.normalize_speed(new_difficulty, speed)
	if new_difficulty == _difficulty and new_speed == _speed:
		return
	_difficulty = new_difficulty
	_speed = new_speed
	if persist:
		Settings.save_play_options(_difficulty, _speed)
	_session = null
	_clear_session_cache()
	_screen = ScreenState.MENU
	_error_message = ""
	if not _restore_cached_selection():
		_chart = {}
		_analysis = {}
	queue_redraw()


func _cycle_option(row: int, direction: int) -> void:
	if row == OPTION_ROW_TRACK:
		_cycle_track(direction)
	elif row == OPTION_ROW_DIFFICULTY:
		var index := Settings.DIFFICULTIES.find(_difficulty)
		if index < 0:
			index = 1
		var next_difficulty := String(Settings.DIFFICULTIES[posmod(index + direction, Settings.DIFFICULTIES.size())])
		_apply_play_options(next_difficulty, Settings.normalize_speed(next_difficulty, _speed))
	elif row == OPTION_ROW_SPEED:
		var allowed := Settings.allowed_speeds(_difficulty)
		var index := allowed.find(_speed)
		if index < 0:
			index = 0
		_apply_play_options(_difficulty, allowed[posmod(index + direction, allowed.size())])


func _option_button_rect(row: int, item_index: int) -> Rect2:
	var count := 4
	var total_w := float(count) * OPTION_BUTTON_SIZE.x + float(count - 1) * OPTION_BUTTON_GAP
	var start_x := 960.0 - total_w * 0.5
	var y := OPTION_ROW_DIFFICULTY_Y if row == OPTION_ROW_DIFFICULTY else OPTION_ROW_SPEED_Y
	return Rect2(start_x + float(item_index) * (OPTION_BUTTON_SIZE.x + OPTION_BUTTON_GAP), y, OPTION_BUTTON_SIZE.x, OPTION_BUTTON_SIZE.y)


func _clear_session_cache() -> void:
	_session_groups.clear()
	_note_by_id.clear()
	_group_index_by_note_id.clear()
	_hold_notes.clear()
	_chord_partner_by_id.clear()
	_transfer_target_by_id.clear()
	_hud_group_cursor = 0


func _build_session_cache() -> void:
	_clear_session_cache()
	if _session == null:
		return
	for note_v: Variant in _session.notes:
		var note: Dictionary = note_v
		var note_id := String(note["id"])
		_note_by_id[note_id] = note
		if String(note["type"]) == "hold":
			_hold_notes.append(note)
		var note_time := float(note["time_sec"])
		if _session_groups.is_empty() or absf(note_time - float(_session_groups.back()["time_sec"])) >= 0.0015:
			_session_groups.append({"time_sec": note_time, "notes": [note]})
		else:
			(_session_groups.back()["notes"] as Array).append(note)
		_group_index_by_note_id[note_id] = _session_groups.size() - 1
	for group_v: Variant in _session_groups:
		var group: Dictionary = group_v
		var group_notes: Array = group["notes"]
		if group_notes.size() != 2:
			continue
		var first: Dictionary = group_notes[0]
		var second: Dictionary = group_notes[1]
		if (
			String(first["type"]) == "tap"
			and String(second["type"]) == "tap"
			and int(first["lane"]) != int(second["lane"])
		):
			_chord_partner_by_id[String(first["id"])] = second
			_chord_partner_by_id[String(second["id"])] = first
	for note_v: Variant in _hold_notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) != "transfer":
			continue
		var end_time := float(note["time_sec"]) + float(note["duration_sec"])
		for other_v: Variant in _hold_notes:
			var other: Dictionary = other_v
			if String(other["id"]) == String(note["id"]) or int(other["lane"]) == int(note["lane"]):
				continue
			if absf(float(other["time_sec"]) - end_time) < 0.0015:
				_transfer_target_by_id[String(note["id"])] = other
				break


func _start_game() -> void:
	if _is_analyzing or _chart.is_empty():
		return
	if _audio.stream == null and not _ensure_audio_stream():
		return
	_session = SessionScript.new(_chart)
	_build_session_cache()
	_song_time_sec = 0.0
	_paused_song_time_sec = 0.0
	_countdown_remaining = Settings.START_COUNTDOWN_SECONDS
	_paused_countdown_remaining = 0.0
	_finish_timer = 0.0
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	_screen = ScreenState.COUNTDOWN
	_audio.stop()
	_audio.stream_paused = false


func _begin_playback() -> void:
	if _session == null or _audio.stream == null:
		return
	_countdown_remaining = 0.0
	_song_time_sec = 0.0
	_finish_timer = 0.0
	_screen = ScreenState.PLAYING
	_audio.stop()
	_audio.stream_paused = false
	_audio.play(0.0)


func _pause_game() -> void:
	if _screen != ScreenState.PLAYING and _screen != ScreenState.COUNTDOWN:
		return
	_paused_screen = _screen
	_paused_song_time_sec = _song_time_sec
	_paused_countdown_remaining = _countdown_remaining
	if _audio.playing:
		_audio.stream_paused = true
	_screen = ScreenState.PAUSED
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false


func _resume_game() -> void:
	if _screen != ScreenState.PAUSED:
		return
	for lane in Rules.LANE_COUNT:
		var lane_key: Key = KEY_F if lane == 0 else KEY_J
		_lane_down[lane] = Input.is_action_pressed(String(Rules.LANE_ACTIONS[lane])) or Input.is_physical_key_pressed(lane_key)
	if _paused_screen == ScreenState.COUNTDOWN:
		_countdown_remaining = _paused_countdown_remaining
		_screen = ScreenState.COUNTDOWN
		return
	_audio.stream_paused = false
	_screen = ScreenState.PLAYING


func _finish_game() -> void:
	_audio.stop()
	_audio.stream_paused = false
	_countdown_remaining = 0.0
	_screen = ScreenState.RESULT
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0


func _go_to_menu() -> void:
	_audio.stop()
	_audio.stream_paused = false
	_session = null
	_clear_session_cache()
	_countdown_remaining = 0.0
	_paused_screen = ScreenState.PLAYING
	_screen = ScreenState.MENU
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
	queue_redraw()

func _adjust_offset(delta_ms: float) -> void:
	_offset_ms = clampf(
		_offset_ms + delta_ms,
		-Settings.AUDIO_OFFSET_LIMIT_MS,
		Settings.AUDIO_OFFSET_LIMIT_MS
	)
	Settings.save_audio_offset_ms(_offset_ms)
	queue_redraw()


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
			if CALCULATE_BUTTON.has_point(mouse_position):
				_start_calculation()
			elif PLAY_BUTTON.has_point(mouse_position):
				_start_game()
			elif LOAD_TRACK_BUTTON.has_point(mouse_position):
				_open_track_dialog()
			elif TRACK_PREV_BUTTON.has_point(mouse_position):
				_cycle_track(-1)
			elif TRACK_NEXT_BUTTON.has_point(mouse_position):
				_cycle_track(1)
			elif OFFSET_MINUS_BUTTON.has_point(mouse_position):
				_adjust_offset(-Settings.AUDIO_OFFSET_STEP_MS)
			elif OFFSET_PLUS_BUTTON.has_point(mouse_position):
				_adjust_offset(Settings.AUDIO_OFFSET_STEP_MS)
			else:
				for di in Settings.DIFFICULTIES.size():
					if _option_button_rect(OPTION_ROW_DIFFICULTY, di).has_point(mouse_position):
						_apply_play_options(String(Settings.DIFFICULTIES[di]), _speed)
						return
				for si in Settings.SPEEDS.size():
					if _option_button_rect(OPTION_ROW_SPEED, si).has_point(mouse_position):
						var clicked_speed := String(Settings.SPEEDS[si])
						if Settings.is_speed_allowed(_difficulty, clicked_speed):
							_apply_play_options(_difficulty, clicked_speed)
						return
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
	if _key_matches(key, KEY_F11) and key.pressed:
		_toggle_fullscreen()
		return
	if _key_matches(key, KEY_F2) and key.pressed:
		_parallax_enabled = not _parallax_enabled
		queue_redraw()
		return
	if _is_analyzing:
		return

	if _screen == ScreenState.COUNTDOWN:
		if key.pressed and (_key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P)):
			_pause_game()
		return

	if _screen == ScreenState.PLAYING and _session != null:
		if key.pressed and (_key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P)):
			_pause_game()
			return
		# Detect lanes by action OR by physical key / Cyrillic unicode so F and J
		# work under any keyboard layout (English, Russian, etc.).
		var lane := _event_lane(key)
		if lane >= 0:
			if key.pressed:
				_lane_down[lane] = true
				_lane_flash_until[lane] = _anim_time + 0.16
				var press_time := _timeline_time_now()
				_session.advance(press_time, _lane_down)
				_session.press_lane(lane, press_time, _lane_down)
			else:
				_lane_down[lane] = false
				_session.advance(_timeline_time_now(), _lane_down)
		return

	if not key.pressed:
		return

	if _screen == ScreenState.MENU:
		if _key_matches(key, KEY_ENTER) or _key_matches(key, KEY_KP_ENTER) or _key_matches(key, KEY_SPACE):
			if _chart.is_empty():
				_start_calculation()
			else:
				_start_game()
		elif _key_matches(key, KEY_C):
			_start_calculation()
		elif _key_matches(key, KEY_TAB):
			_option_row = (_option_row + 1) % OPTION_ROW_COUNT
			queue_redraw()
		elif _key_matches(key, KEY_LEFT):
			_cycle_option(_option_row, -1)
		elif _key_matches(key, KEY_RIGHT):
			_cycle_option(_option_row, 1)
		elif _key_matches(key, KEY_O):
			_open_track_dialog()
		elif _key_matches(key, KEY_BRACKETLEFT) or _key_matches(key, KEY_MINUS):
			_adjust_offset(-Settings.AUDIO_OFFSET_STEP_MS)
		elif _key_matches(key, KEY_BRACKETRIGHT) or _key_matches(key, KEY_EQUAL):
			_adjust_offset(Settings.AUDIO_OFFSET_STEP_MS)
	elif _screen == ScreenState.PAUSED:
		if _key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P):
			_resume_game()
		elif _key_matches(key, KEY_R):
			_start_game()
		elif _key_matches(key, KEY_Q):
			_go_to_menu()
	elif _screen == ScreenState.RESULT:
		if _key_matches(key, KEY_ENTER) or _key_matches(key, KEY_KP_ENTER) or _key_matches(key, KEY_R):
			_start_game()
		elif _key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_Q):
			_go_to_menu()


func _key_matches(key: InputEventKey, code: Key) -> bool:
	return key.keycode == code or key.physical_keycode == code


func _event_lane(key: InputEventKey) -> int:
	for lane in Rules.LANE_COUNT:
		var action: String = Rules.LANE_ACTIONS[lane]
		if key.is_action_pressed(action) or key.is_action_released(action):
			return lane
	var code: int = int(key.physical_keycode)
	if code == 0:
		code = int(key.keycode)
	if code == KEY_F:
		return 0
	if code == KEY_J:
		return 1
	# Cyrillic layouts: physical F types "А"/"а", physical J types "О"/"о".
	if key.unicode == 0x0430 or key.unicode == 0x0410:
		return 0
	if key.unicode == 0x043E or key.unicode == 0x041E:
		return 1
	return -1

func _process(delta: float) -> void:
	_anim_time += delta
	if _is_analyzing:
		_calc_elapsed_sec += delta
		if _calc_thread != null and not _calc_thread.is_alive():
			var result: Dictionary = _calc_thread.wait_to_finish()
			_calc_thread = null
			_finish_background_calculation(result)
		queue_redraw()
		return
	if _screen == ScreenState.MENU:
		if _parallax_enabled and Settings.PARALLAX_MENU_FPS > 0.0:
			_parallax_redraw_accum += delta
			var redraw_interval := 1.0 / Settings.PARALLAX_MENU_FPS
			if _parallax_redraw_accum >= redraw_interval:
				_parallax_redraw_accum = fmod(_parallax_redraw_accum, redraw_interval)
				queue_redraw()
		return
	if _screen == ScreenState.COUNTDOWN and _session != null:
		_countdown_remaining -= delta
		if _countdown_remaining <= 0.0:
			_begin_playback()
	elif _screen == ScreenState.PLAYING and _session != null:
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
	elif _screen == ScreenState.COUNTDOWN:
		_draw_gameplay()
		_draw_countdown_overlay()
	elif _screen == ScreenState.PLAYING or _screen == ScreenState.PAUSED:
		_draw_gameplay()
		if _screen == ScreenState.PAUSED:
			_draw_pause_overlay()
	elif _screen == ScreenState.RESULT:
		_draw_gameplay()
		_draw_result_overlay()


func _draw_backdrop() -> void:
	if not _parallax_enabled:
		_draw_backdrop_plain()
		return
	_draw_backdrop_sky()
	var driver := _backdrop_parallax_driver()
	_draw_backdrop_far(driver * 10.0)
	_draw_backdrop_mid(driver * 24.0)
	_draw_backdrop_frame()
	_draw_backdrop_near(driver * 44.0)


func _draw_backdrop_plain() -> void:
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


func _draw_backdrop_sky() -> void:
	var bands := 18
	for band in bands:
		var amount := float(band) / float(bands - 1)
		draw_rect(
			Rect2(0.0, amount * 1080.0, 1920.0, 1080.0 / float(bands) + 1.0),
			COLOR_BG_TOP.lerp(COLOR_BG_BOTTOM, amount)
		)


func _backdrop_parallax_driver() -> Vector2:
	var strength := Settings.PARALLAX_STRENGTH
	if _session != null and _screen != ScreenState.MENU and _session.timeline != null:
		var field_top := FIELD_RECT.position.y
		var field_bottom := FIELD_RECT.end.y
		var line_y: float = _session.timeline.line_y(_song_time_sec, field_top, field_bottom)
		var y_norm := clampf((line_y - field_top) / maxf(field_bottom - field_top, 1.0), 0.0, 1.0) * 2.0 - 1.0
		var duration := maxf(float(_chart.get("duration_sec", 1.0)), 1.0)
		var progress := clampf(_song_time_sec / duration, 0.0, 1.0)
		return Vector2(sin(progress * TAU), y_norm) * strength
	return Vector2(sin(_anim_time * 0.23), cos(_anim_time * 0.19)) * 0.65 * strength


func _draw_backdrop_far(offset: Vector2) -> void:
	# Far layer: bokeh lights and studio spotlight cones.
	for entry_v: Variant in PARALLAX_BOKEH:
		var entry: Dictionary = entry_v
		var pos: Vector2 = entry["pos"] + offset
		draw_circle(pos, float(entry["radius"]), entry["color"])
	for beam_v: Variant in PARALLAX_BEAMS:
		var beam: Dictionary = beam_v
		var top: Vector2 = beam["top"] + offset
		var width := float(beam["width"])
		var skew := float(beam["skew"])
		var beam_color: Color = beam["color"]
		draw_polygon(
			PackedVector2Array([
				top,
				top + Vector2(width, 0.0),
				Vector2(top.x + width - skew, 970.0) + offset,
				Vector2(top.x - skew, 970.0) + offset,
			]),
			PackedColorArray([
				beam_color,
				Color(beam_color, beam_color.a * 0.85),
				Color(beam_color, 0.0),
				Color(beam_color, 0.0),
			])
		)
	for stripe in 7:
		var x := 1110.0 + float(stripe) * 120.0
		var phase := fmod(_anim_time * 14.0, 120.0)
		draw_line(
			Vector2(x + phase, 0.0) + offset * 0.5,
			Vector2(x - 500.0 + phase, 965.0) + offset * 0.5,
			Color(1.0, 0.45, 0.78, 0.018),
			12.0
		)


func _draw_backdrop_mid(offset: Vector2) -> void:
	# Mid layer: photo cards, hearts and leopard rosettes. Positions live in
	# PARALLAX_CARDS / PARALLAX_HEARTS / PARALLAX_LEOPARD above.
	for card_v: Variant in PARALLAX_CARDS:
		_draw_parallax_card(card_v, offset)
	for cluster_v: Variant in PARALLAX_LEOPARD:
		var cluster: Dictionary = cluster_v
		_draw_leopard_cluster((cluster["pos"] as Vector2) + offset, float(cluster["scale"]))
	for heart_v: Variant in PARALLAX_HEARTS:
		var heart: Dictionary = heart_v
		var phase := float(heart["phase"])
		var bob := Vector2(0.0, sin(_anim_time * 1.8 + phase) * 4.0)
		var pulse := 0.92 + 0.08 * sin(_anim_time * 2.0 + phase)
		var heart_color: Color = heart["color"]
		_draw_heart(
			(heart["pos"] as Vector2) + offset + bob,
			float(heart["size"]) * pulse,
			Color(heart_color, heart_color.a * (0.72 + 0.28 * (0.5 + 0.5 * sin(_anim_time * 1.6 + phase))))
		)


func _draw_backdrop_frame() -> void:
	draw_rect(Rect2(0.0, 0.0, 130.0, 960.0), Color(0.035, 0.015, 0.065, 0.56))
	draw_rect(Rect2(1790.0, 0.0, 130.0, 960.0), Color(0.035, 0.015, 0.065, 0.56))
	draw_line(Vector2(130.0, 0.0), Vector2(130.0, 960.0), Color(1.0, 0.45, 0.78, 0.12), 2.0)
	draw_line(Vector2(1790.0, 0.0), Vector2(1790.0, 960.0), Color(1.0, 0.45, 0.78, 0.12), 2.0)
	draw_rect(Rect2(0.0, 970.0, 1920.0, 110.0), Color(0.051, 0.024, 0.086, 0.96))
	draw_line(Vector2(0.0, 970.0), Vector2(1920.0, 970.0), Color(1.0, 0.27, 0.65, 0.36), 3.0)


func _draw_backdrop_near(offset: Vector2) -> void:
	# Near layer: corner ribbons, pulsing LED equalizers and twinkling sparkles.
	draw_arc(
		Vector2(40.0, 1080.0) + offset * 0.40,
		330.0,
		-PI * 0.52,
		-PI * 0.06,
		28,
		Color(COLOR_PINK, 0.15),
		32.0,
		true
	)
	draw_arc(
		Vector2(40.0, 1080.0) + offset * 0.40,
		392.0,
		-PI * 0.46,
		-PI * 0.11,
		28,
		Color(COLOR_GOLD, 0.10),
		9.0,
		true
	)
	draw_arc(
		Vector2(1880.0, 1080.0) + offset * 0.40,
		360.0,
		-PI * 0.94,
		-PI * 0.48,
		28,
		Color(COLOR_GOLD, 0.12),
		24.0,
		true
	)
	draw_arc(
		Vector2(1880.0, 1080.0) + offset * 0.40,
		422.0,
		-PI * 0.90,
		-PI * 0.57,
		28,
		Color(COLOR_CYAN, 0.08),
		8.0,
		true
	)
	for side in 2:
		var base_x := 18.0 if side == 0 else 1796.0
		for bar in 7:
			var wave := 0.5 + 0.5 * sin(_anim_time * (1.9 + 0.17 * float(bar)) + float(bar) * 0.82 + float(side) * 1.4)
			var bar_height := 64.0 + 168.0 * wave
			var bar_rect := Rect2(base_x + float(bar) * 15.0, 748.0 - bar_height, 9.0, bar_height)
			var bar_color := COLOR_PINK if (bar + side) % 3 != 0 else COLOR_GOLD
			draw_rect(bar_rect, Color(bar_color, 0.24 + 0.20 * wave), true)
			draw_rect(
				Rect2(bar_rect.position.x, bar_rect.end.y - 5.0, bar_rect.size.x, 5.0),
				Color(1.0, 0.95, 0.98, 0.20 + 0.24 * wave),
				true
			)
	for sparkle_v: Variant in PARALLAX_SPARKLES:
		var sparkle: Dictionary = sparkle_v
		var phase := float(sparkle["phase"])
		var twinkle := 0.55 + 0.45 * (0.5 + 0.5 * sin(_anim_time * 2.8 + phase))
		var sparkle_color: Color = sparkle["color"]
		var size := float(sparkle["size"]) * (0.78 + 0.22 * twinkle)
		_draw_sparkle(
			(sparkle["pos"] as Vector2) + offset,
			size,
			Color(sparkle_color, sparkle_color.a * twinkle)
		)


func _draw_heart(center: Vector2, size: float, color: Color, rotation: float = 0.0) -> void:
	var points := PackedVector2Array()
	var cos_r := cos(rotation)
	var sin_r := sin(rotation)
	var scale := size / 22.0
	for index in 24:
		var t := TAU * float(index) / 24.0
		var local := Vector2(
			16.0 * pow(sin(t), 3.0),
			-(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		) * scale
		points.append(center + Vector2(local.x * cos_r - local.y * sin_r, local.x * sin_r + local.y * cos_r))
	draw_colored_polygon(points, color)


func _draw_sparkle(center: Vector2, size: float, color: Color) -> void:
	var horizontal := size
	var vertical := size * 0.28
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(-horizontal, 0.0),
			center + Vector2(0.0, -vertical),
			center + Vector2(horizontal, 0.0),
			center + Vector2(0.0, vertical),
		]),
		color
	)
	draw_colored_polygon(
		PackedVector2Array([
			center + Vector2(0.0, -horizontal),
			center + Vector2(vertical, 0.0),
			center + Vector2(0.0, horizontal),
			center + Vector2(-vertical, 0.0),
		]),
		color
	)
	draw_circle(center, maxf(1.5, size * 0.18), Color(1.0, 0.98, 0.95, minf(1.0, color.a * 1.2)))


func _draw_parallax_card(card_v: Variant, offset: Vector2) -> void:
	var card: Dictionary = card_v
	var center: Vector2 = (card["pos"] as Vector2) + offset
	var size: Vector2 = card["size"]
	var rotation := float(card["rotation"])
	var accent: Color = card["accent"]
	var inner: Color = card["inner"]
	var half := size * 0.5
	var cos_r := cos(rotation)
	var sin_r := sin(rotation)
	var outer := PackedVector2Array([
		center + Vector2(-half.x * cos_r + half.y * sin_r, -half.x * sin_r - half.y * cos_r),
		center + Vector2(half.x * cos_r + half.y * sin_r, half.x * sin_r - half.y * cos_r),
		center + Vector2(half.x * cos_r - half.y * sin_r, half.x * sin_r + half.y * cos_r),
		center + Vector2(-half.x * cos_r - half.y * sin_r, -half.x * sin_r + half.y * cos_r),
	])
	draw_colored_polygon(outer, Color(0.055, 0.022, 0.095, 0.86))
	var closed := PackedVector2Array([outer[0], outer[1], outer[2], outer[3], outer[0]])
	draw_polyline(closed, Color(accent, 0.42), 3.0, true)
	var inner_half := Vector2(half.x - 13.0, half.y - 31.0)
	var inner_center := center + Vector2(0.0, -11.0)
	var inner_points := PackedVector2Array([
		inner_center + Vector2(-inner_half.x * cos_r + inner_half.y * sin_r, -inner_half.x * sin_r - inner_half.y * cos_r),
		inner_center + Vector2(inner_half.x * cos_r + inner_half.y * sin_r, inner_half.x * sin_r - inner_half.y * cos_r),
		inner_center + Vector2(inner_half.x * cos_r - inner_half.y * sin_r, inner_half.x * sin_r + inner_half.y * cos_r),
		inner_center + Vector2(-inner_half.x * cos_r - inner_half.y * sin_r, -inner_half.x * sin_r + inner_half.y * cos_r),
	])
	draw_colored_polygon(inner_points, Color(inner, 0.74))
	draw_circle(inner_center + Vector2(-18.0, -16.0), 42.0, Color(accent, 0.11))
	_draw_heart(inner_center + Vector2(0.0, 4.0), 24.0, Color(accent.lightened(0.25), 0.72), rotation)
	var caption_a := Vector2(-half.x + 18.0, half.y - 20.0)
	var caption_b := Vector2(half.x - 34.0, half.y - 20.0)
	var caption_c := Vector2(-half.x + 18.0, half.y - 10.0)
	var caption_d := Vector2(-half.x + 54.0, half.y - 10.0)
	draw_line(
		center + Vector2(caption_a.x * cos_r - caption_a.y * sin_r, caption_a.x * sin_r + caption_a.y * cos_r),
		center + Vector2(caption_b.x * cos_r - caption_b.y * sin_r, caption_b.x * sin_r + caption_b.y * cos_r),
		Color(accent, 0.42),
		3.0,
		true
	)
	draw_line(
		center + Vector2(caption_c.x * cos_r - caption_c.y * sin_r, caption_c.x * sin_r + caption_c.y * cos_r),
		center + Vector2(caption_d.x * cos_r - caption_d.y * sin_r, caption_d.x * sin_r + caption_d.y * cos_r),
		Color(1.0, 0.88, 0.94, 0.30),
		2.0,
		true
	)


func _draw_leopard_cluster(center: Vector2, scale: float) -> void:
	var offsets := [
		Vector2(0.0, 0.0),
		Vector2(24.0, -16.0),
		Vector2(-20.0, 18.0),
		Vector2(22.0, 20.0),
		Vector2(-26.0, -20.0),
	]
	for index in offsets.size():
		var rosette_center := center + (offsets[index] as Vector2) * scale
		var radius := (7.0 + float(index % 2) * 2.0) * scale
		draw_arc(
			rosette_center,
			radius,
			0.20 + float(index) * 0.33,
			TAU - 0.22 + float(index) * 0.11,
			14,
			Color(0.95, 0.70, 0.32, 0.18),
			3.2 * scale,
			true
		)
		draw_circle(rosette_center, radius * 0.42, Color(0.18, 0.08, 0.16, 0.28))


func _draw_menu() -> void:
	_draw_centered_text("bEAT-!T", 196.0, 118, Color(1.0, 0.08, 0.49, 0.32), Vector2(0.0, 7.0))
	_draw_centered_text("bEAT-!T", 190.0, 118, COLOR_PINK_LIGHT)
	_draw_centered_text("2-KEY ACTIVE SCAN", 244.0, 32, COLOR_GOLD)
	_draw_centered_text("F LEFT HALF  /  J RIGHT HALF  /  BIDIRECTIONAL SCAN LINE  /  TAP + CHORD + HOLD + ROLL + TRANSFER", 286.0, 19, Color(1.0, 0.86, 0.93, 0.7))

	for lane in Rules.LANE_COUNT:
		var key_center := Vector2(840.0 + lane * 240.0, 350.0)
		var key_rect := Rect2(key_center - Vector2(80.0, 40.0), Vector2(160.0, 80.0))
		_draw_panel(key_rect, SIDE_COLORS[lane].darkened(0.74), SIDE_COLORS[lane].lightened(0.16), 18, 3)
		_draw_centered_at(key_center + Vector2(0.0, 16.0), String(Rules.LANE_KEYS[lane]), 46, Color.WHITE)
		_draw_centered_at(key_center + Vector2(0.0, 66.0), String(SIDE_NAMES[lane]) + " HALF", 15, Color(1.0, 0.94, 0.98, 0.7))

	_draw_panel(Rect2(410.0, 414.0, 1100.0, 516.0), Color(0.055, 0.025, 0.09, 0.86), Color(1.0, 0.31, 0.68, 0.42), 30)
	if _is_analyzing:
		_draw_calculation_overlay()
	else:
		var display_title := _track_title if not _track_title.is_empty() else String(_chart.get("title", "No Track Selected"))
		_draw_centered_text(display_title.to_upper(), 452.0, 27, COLOR_PINK_LIGHT)
		_draw_track_selector()
		if _chart.is_empty():
			_draw_centered_text("LEVEL NOT CALCULATED", 554.0, 25, COLOR_GOLD)
			_draw_centered_text("CHOOSE TRACK, DIFFICULTY & SPEED, THEN PRESS CALCULATE  (C)", 586.0, 17, Color(1.0, 0.86, 0.93, 0.72))
		else:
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
			_draw_centered_text(summary, 548.0, 19, Color(1.0, 0.86, 0.93, 0.76))
			var source_format := String(generation.get("source_format", String(_chart.get("audio", "")).get_extension())).to_upper()
			var density_class := String(generation.get("density_class", "standard")).to_upper()
			var notes_per_sec := float(stats.get("note_count", 0)) / maxf(float(_chart["duration_sec"]), 0.1)
			_draw_centered_text(
				"AUTO %s  /  %s DENSITY  /  %.2f NOTES PER SEC  /  %d ROLL NOTES  /  %d TRANSFERS" % [
					source_format,
					density_class,
					notes_per_sec,
					int(generation.get("roll_note_count", 0)),
					int(generation.get("transfer_pair_count", 0)),
				],
				572.0,
				17,
				COLOR_GOLD
			)
			_draw_centered_text("F LEFT HALF / PINK      J RIGHT HALF / MILKY BROWN      LIGHT BLUE = LINE UP / DEEP BLUE = LINE DOWN", 592.0, 15, COLOR_CYAN)
		_draw_option_row(OPTION_ROW_DIFFICULTY, "DIFFICULTY", Settings.DIFFICULTIES, _difficulty, Settings.DIFFICULTY_LABELS, [])
		_draw_option_row(OPTION_ROW_SPEED, "SCAN SPEED", Settings.SPEEDS, _speed, Settings.SPEED_LABELS, Settings.allowed_speeds(_difficulty))
		_draw_text(Vector2(604.0, 727.0), "AUDIO OFFSET", 14, Color(1.0, 0.84, 0.92, 0.62))
		_draw_panel(OFFSET_MINUS_BUTTON, Color("#341943"), COLOR_GOLD.darkened(0.15), 12)
		_draw_text_in_rect(OFFSET_MINUS_BUTTON, "-", 24, COLOR_GOLD)
		_draw_centered_text("%+d ms" % int(round(_offset_ms)), 728.0, 23, Color.WHITE)
		_draw_panel(OFFSET_PLUS_BUTTON, Color("#341943"), COLOR_GOLD.darkened(0.15), 12)
		_draw_text_in_rect(OFFSET_PLUS_BUTTON, "+", 24, COLOR_GOLD)
		_draw_centered_text("DIFFICULTY SETS DENSITY, FOCUS & PATTERNS  /  SPEED SETS BEATS PER SCAN PASS", 766.0, 15, Color(1.0, 0.86, 0.93, 0.5))
		if not _error_message.is_empty():
			_draw_centered_text("ERROR: " + _error_message, 788.0, 15, COLOR_MISS)

	var calc_enabled := not _is_analyzing and not _loaded_track_path.is_empty() and FileAccess.file_exists(_loaded_track_path)
	var calc_label := "CALCULATING..." if _is_analyzing else ("RECALCULATE" if not _chart.is_empty() else "CALCULATE")
	_draw_panel(
		CALCULATE_BUTTON,
		COLOR_PINK.darkened(0.18) if calc_enabled else Color("#2b1836"),
		COLOR_GOLD if calc_enabled and _chart.is_empty() else (COLOR_PINK_LIGHT if calc_enabled else Color(1.0, 0.55, 0.72, 0.25)),
		24,
		3 if calc_enabled and _chart.is_empty() else 2
	)
	_draw_text_in_rect(
		CALCULATE_BUTTON,
		calc_label,
		27 if calc_label.length() <= 11 else 23,
		Color.WHITE if calc_enabled else Color(1.0, 0.8, 0.88, 0.36)
	)
	var play_ready := not _is_analyzing and not _chart.is_empty() and _audio != null and _audio.stream != null
	_draw_panel(
		PLAY_BUTTON,
		Color("#1f8ba4").darkened(0.25) if play_ready else Color("#2b1836"),
		COLOR_CYAN if play_ready else Color(1.0, 0.55, 0.72, 0.25),
		24
	)
	_draw_text_in_rect(PLAY_BUTTON, "PLAY", 32, Color.WHITE if play_ready else Color(1.0, 0.8, 0.88, 0.32))
	var load_enabled := not _is_analyzing
	_draw_panel(
		LOAD_TRACK_BUTTON,
		Color("#321841") if load_enabled else Color("#25142f"),
		COLOR_GOLD.darkened(0.15) if load_enabled else Color(1.0, 0.82, 0.45, 0.25),
		24
	)
	_draw_text_in_rect(LOAD_TRACK_BUTTON, "LOAD TRACK", 30, COLOR_GOLD if load_enabled else Color(1.0, 0.82, 0.45, 0.32))
	_draw_centered_text(
		"C  CALCULATE      ENTER  PLAY      TAB + LEFT/RIGHT  OPTIONS      O  LOAD TRACK      [ / ]  OFFSET      F2  PARALLAX      F11  WINDOW",
		958.0,
		17,
		Color(1.0, 0.84, 0.93, 0.56)
	)


func _draw_calculation_overlay() -> void:
	_draw_panel(Rect2(436.0, 440.0, 1048.0, 340.0), Color(0.025, 0.012, 0.05, 0.94), Color(1.0, 0.42, 0.75, 0.44), 24, 2)
	_draw_centered_text("CALCULATING LEVEL", 500.0, 36, COLOR_PINK_LIGHT)
	var track_name := _track_title if not _track_title.is_empty() else _loaded_track_path.get_file()
	_draw_centered_text(track_name.to_upper(), 542.0, 22, COLOR_GOLD)
	_draw_centered_text(
		"DECODING AUDIO  ·  DETECTING BEATS  ·  BUILDING 2-KEY CHART",
		580.0,
		17,
		Color(1.0, 0.86, 0.93, 0.74)
	)
	var bar_rect := Rect2(650.0, 612.0, 620.0, 16.0)
	_draw_panel(bar_rect, Color("#21102f"), Color(1.0, 0.55, 0.78, 0.35), 8, 2)
	var shuttle_width := 220.0
	var shuttle_t := 0.5 - 0.5 * cos(_anim_time * 3.4)
	var shuttle_x := bar_rect.position.x + 4.0 + (bar_rect.size.x - shuttle_width - 8.0) * shuttle_t
	draw_rect(Rect2(shuttle_x, bar_rect.position.y + 4.0, shuttle_width, bar_rect.size.y - 8.0), COLOR_GOLD, true)
	_draw_centered_text("%.1f s" % _calc_elapsed_sec, 670.0, 25, COLOR_CYAN)
	_draw_centered_text(
		"THE MENU STAYS RESPONSIVE · RESULT IS CACHED FOR THIS TRACK / DIFFICULTY / SPEED",
		712.0,
		15,
		Color(1.0, 0.86, 0.93, 0.58)
	)


func _draw_track_selector() -> void:
	var focused := _option_row == OPTION_ROW_TRACK and not _menu_tracks.is_empty()
	var fill := Color("#321841") if _menu_tracks.size() > 0 else Color("#25142f")
	var border := COLOR_PINK_LIGHT if focused else Color(1.0, 0.72, 0.88, 0.42)
	_draw_panel(TRACK_SELECTOR_RECT, fill, border, 13, 3 if focused else 2)
	var display_title := _track_title if not _track_title.is_empty() else String(_chart.get("title", "No Track"))
	var genre := _track_genre if not _track_genre.is_empty() else "NO GENRE"
	var position_label := "CUSTOM"
	if _track_index >= 0 and not _menu_tracks.is_empty():
		position_label = "%d/%d" % [_track_index + 1, _menu_tracks.size()]
	_draw_text_in_rect(
		TRACK_SELECTOR_RECT,
		"TRACK %s  ·  %s  ·  %s" % [position_label, display_title.to_upper(), genre.to_upper()],
		19,
		Color(1.0, 0.96, 0.99, 0.96)
	)
	var arrows_enabled := not _is_analyzing and _menu_tracks.size() > 1
	for side in 2:
		var rect := TRACK_PREV_BUTTON if side == 0 else TRACK_NEXT_BUTTON
		_draw_panel(
			rect,
			Color("#341943") if arrows_enabled else Color("#25142f"),
			COLOR_GOLD.darkened(0.15) if arrows_enabled else Color(1.0, 0.82, 0.45, 0.22),
			12
		)
		_draw_text_in_rect(rect, "<" if side == 0 else ">", 24, COLOR_GOLD if arrows_enabled else Color(1.0, 0.82, 0.45, 0.3))


func _draw_option_row(row: int, label: String, values: Array, selected: String, labels: Dictionary, allowed: Array) -> void:
	var y := OPTION_ROW_DIFFICULTY_Y if row == OPTION_ROW_DIFFICULTY else OPTION_ROW_SPEED_Y
	_draw_text(Vector2(440.0, y + 27.0), label, 16, Color(1.0, 0.86, 0.93, 0.66))
	for i in values.size():
		var value := String(values[i])
		var rect := _option_button_rect(row, i)
		var enabled := allowed.is_empty() or value in allowed
		var is_selected := value == selected
		var focused_row := row == _option_row
		var bg := Color("#2a1638")
		var border := Color(1.0, 0.55, 0.78, 0.28)
		if enabled:
			if is_selected:
				bg = COLOR_PINK.darkened(0.14)
				border = COLOR_PINK_LIGHT
			elif focused_row:
				bg = Color("#3a1d4d")
				border = Color(1.0, 0.72, 0.88, 0.62)
		var text_color := Color(1.0, 0.96, 0.99, 0.96) if enabled else Color(1.0, 0.7, 0.8, 0.25)
		_draw_panel(rect, bg, border, 12, 3 if is_selected else 2)
		_draw_text_in_rect(rect, String(labels.get(value, value.to_upper())), 19, text_color)

func _draw_gameplay() -> void:
	if _session == null:
		return
	_draw_field()
	_draw_hud()


func _draw_field() -> void:
	var timeline: ScanTimeline = _session.timeline
	var current_pass: int = timeline.pass_index_for_time(_song_time_sec)
	var field_left: float = FIELD_RECT.position.x
	var field_top: float = FIELD_RECT.position.y
	var field_bottom: float = FIELD_RECT.end.y
	var field_right: float = FIELD_RECT.end.x
	var mid_x: float = field_left + HALF_WIDTH
	var next_group: Dictionary = _next_pending_group()
	var next_lanes: Array[bool] = _group_lane_flags(next_group)
	var next_pulse: float = 0.5 + 0.5 * sin(_anim_time * 7.0)
	var transfer_hint := _active_transfer_hint()
	var transfer_target_lane := int(transfer_hint.get("to", -1))
	var active_roll: Dictionary = _session.active_roll_chain()
	var roll_hold_active := not active_roll.is_empty()
	if roll_hold_active:
		next_lanes[0] = true
		next_lanes[1] = true
		transfer_target_lane = -1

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

	var hold_both_rolls := _session != null and String(_session.roll_input_mode) == "hold_both"
	if hold_both_rolls:
		_draw_roll_chains(timeline)

	# Cytus-style notes: every ball is blue. Light blue marks a note to hit while
	# the scan line travels up; deep blue marks a note for the downward pass.
	# Far notes are drawn first and kept muted; scale, saturation and opacity all
	# peak when the line crosses the centre so crowded fast charts stay readable.
	var visible_notes: Array[Dictionary] = []
	var notes: Array = _session.notes
	var appear_window := Settings.NOTE_APPEAR_SECONDS + 0.001
	var window_start := maxf(0.0, _song_time_sec - Rules.HIT_WINDOW_MS / 1000.0 - 0.05)
	var scan_index := _lower_bound_note_time(notes, window_start)
	while scan_index < notes.size():
		var note: Dictionary = notes[scan_index]
		scan_index += 1
		var note_time := float(note["time_sec"])
		if note_time > _song_time_sec + appear_window:
			break
		if String(note["state"]) != "pending":
			continue
		if hold_both_rolls and String(note.get("pattern", "")) == "roll":
			continue
		visible_notes.append({
			"note": note,
			"state": "pending",
			"remaining": maxf(0.0, note_time - _song_time_sec),
			"lane": int(note["lane"]),
		})
	for hold_note: Dictionary in _hold_notes:
		if String(hold_note["state"]) == "holding":
			visible_notes.append({
				"note": hold_note,
				"state": "holding",
				"remaining": 0.0,
				"lane": int(hold_note["lane"]),
			})
	visible_notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_hold := String(a["state"]) == "holding"
		var b_hold := String(b["state"]) == "holding"
		if a_hold != b_hold:
			return not a_hold
		if is_equal_approx(float(a["remaining"]), float(b["remaining"])):
			return int(a["lane"]) < int(b["lane"])
		return float(a["remaining"]) > float(b["remaining"])
	)
	for entry_v: Variant in visible_notes:
		var entry: Dictionary = entry_v
		var note: Dictionary = entry["note"]
		var note_state := String(entry["state"])
		var note_time := float(note["time_sec"])
		var remaining := float(entry["remaining"])
		var pass_index := int(note["pass_index"])
		var line_up := not timeline.is_downward(pass_index)
		var tone: Color = COLOR_NOTE_UP if line_up else COLOR_NOTE_DOWN
		var tone_light: Color = COLOR_NOTE_UP_LIGHT if line_up else COLOR_NOTE_DOWN_LIGHT
		var note_pos := _note_screen_position(note, timeline)
		var is_hold := String(note["type"]) == "hold"
		var pattern := String(note.get("pattern", ""))
		var grow := 1.0
		if note_state == "pending":
			grow = clampf(1.0 - remaining / maxf(Settings.NOTE_APPEAR_SECONDS, 0.001), 0.0, 1.0)
		var scale := lerpf(Settings.NOTE_START_SCALE, 1.0, grow)
		var vivid := 1.0 if note_state == "holding" else _note_vividness(grow)
		var appear_alpha := 1.0 if note_state == "holding" else _note_appear_alpha(grow)
		var tone_now := _note_tone(tone, vivid, false)
		var tone_light_now := _note_tone(tone_light, vivid, true)
		var radius := NOTE_RADIUS * scale
		var time_distance := absf(note_time - _song_time_sec)
		var near_line := time_distance <= Rules.HIT_WINDOW_MS / 1000.0 + 0.015
		if is_hold:
			_draw_hold_rail(note, timeline, tone, tone_light, note_state, appear_alpha, scale, vivid)
			if pattern == "transfer":
				var transfer_target := _transfer_target(note)
				if not transfer_target.is_empty():
					var tail_pos := _note_position_at_time(note, timeline, note_time + float(note["duration_sec"]))
					_draw_transfer_link(tail_pos, _note_screen_position(transfer_target, timeline), appear_alpha, vivid)
		# A held note is represented by its rail, cursor and release target; the
		# original head ball disappears once the scan line has passed it.
		if note_state == "holding":
			continue
		if not is_hold and int(note["lane"]) == 0:
			var partner := _chord_partner(note)
			if not partner.is_empty():
				_draw_chord_link(note_pos, _note_screen_position(partner, timeline), appear_alpha, vivid)
		# Soft outer halo, dark rim and the growing blue body.
		draw_circle(note_pos, radius + 17.0 * scale, Color(tone_now, lerpf(0.025, 0.10, vivid) * appear_alpha))
		draw_circle(note_pos, radius + 6.0 * scale, Color(COLOR_NOTE_EDGE, lerpf(0.48, 0.94, vivid) * appear_alpha))
		draw_circle(note_pos, radius, Color(tone_now, 0.96 * appear_alpha))
		draw_circle(note_pos, radius * 0.50, Color(tone_light_now, lerpf(0.28, 0.70, vivid) * appear_alpha))
		draw_arc(
			note_pos,
			radius,
			0.0,
			TAU,
			56,
			Color(1.0, 0.99, 1.0, lerpf(0.25, 0.96, vivid) * appear_alpha),
			maxf(1.4, 5.5 * scale),
			true
		)
		if is_hold:
			draw_arc(
				note_pos,
				radius * 0.76,
				0.0,
				TAU,
				44,
				Color(1.0, 1.0, 1.0, lerpf(0.22, 0.55, vivid) * appear_alpha),
				maxf(1.2, 2.6 * scale),
				true
			)
		if pattern == "roll":
			_draw_roll_mark(note_pos, int(note["lane"]), radius, appear_alpha, vivid)
		# The outer ring brightens as the scan line closes in, peaking at the centre.
		if near_line:
			var closeness := 1.0 - time_distance / (Rules.HIT_WINDOW_MS / 1000.0 + 0.015)
			draw_arc(
				note_pos,
				radius + 12.0,
				0.0,
				TAU,
				56,
				Color(1.0, 1.0, 1.0, (0.30 + 0.60 * closeness) * appear_alpha),
				4.0,
				true
			)
	# Short hit/miss rings are drawn under the scan line so the line stays unobscured.
	var recent: Array = _session.recent_judgments
	var drawn_effects := {}
	for judgment_index in range(recent.size() - 1, -1, -1):
		var judgment: Dictionary = recent[judgment_index]
		var resolved_at := float(judgment.get("time_sec", -1.0))
		if resolved_at < 0.0 or _song_time_sec < resolved_at:
			continue
		if _song_time_sec - resolved_at > 0.30:
			break
		var note_id := String(judgment.get("note_id", ""))
		if drawn_effects.has(note_id):
			continue
		var note: Dictionary = _note_by_id.get(note_id, {})
		if note.is_empty():
			continue
		var state := String(note["state"])
		if state != "hit" and state != "miss":
			continue
		if hold_both_rolls and String(note.get("pattern", "")) == "roll":
			continue
		drawn_effects[note_id] = true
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
		var ring_radius := lerpf(NOTE_RADIUS + 4.0, NOTE_RADIUS + 36.0, age)
		draw_arc(note_pos, ring_radius, 0.0, TAU, 48, Color(color, (1.0 - age) * 0.9), 5.0 * (1.0 - age) + 2.0, true)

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
		_draw_key_pad(lane, bool(next_lanes[lane]), next_pulse, lane == transfer_target_lane, roll_hold_active)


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


func _draw_key_pad(
	lane: int,
	next_lane: bool,
	next_pulse: float,
	switch_target: bool = false,
	hold_roll: bool = false
) -> void:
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
	if switch_target:
		next_lane = true
	if next_lane:
		glow = maxf(glow, 0.34 + 0.24 * next_pulse)
	var base: Color = SIDE_COLORS[lane]
	var background := base.darkened(0.8).lerp(base.darkened(0.24), clampf(glow, 0.0, 1.0))
	var border := base.lightened(0.10 + 0.30 * glow)
	if switch_target:
		background = background.lerp(COLOR_GOLD.darkened(0.42), 0.34 + 0.12 * next_pulse)
		border = COLOR_GOLD.lightened(0.08 + 0.20 * next_pulse)
	elif hold_roll:
		border = COLOR_ROLL_CHARGE.lightened(0.08 + 0.16 * next_pulse)
	_draw_panel(rect, Color(background, 0.98), border, 20, 4)
	if next_lane:
		var inner_border := Color(1.0, 0.96, 0.99, 0.30 + 0.30 * next_pulse)
		if switch_target:
			inner_border = Color(COLOR_GOLD, 0.66 + 0.28 * next_pulse)
		elif hold_roll:
			inner_border = Color(COLOR_ROLL_CHARGE, 0.58 + 0.32 * next_pulse)
		_draw_panel(rect.grow(-7.0), Color(0.0, 0.0, 0.0, 0.0), inner_border, 15, 2)
	var key_text := String(Rules.LANE_KEYS[lane])
	var center := Vector2(rect.position.x + rect.size.x * 0.5, rect.position.y + 63.0)
	_draw_centered_at(center + Vector2(0.0, 3.0), key_text, 58, Color(0.03, 0.01, 0.06, 0.55))
	_draw_centered_at(center, key_text, 58, Color(1.0, 0.97, 0.99, 0.98))
	_draw_text(Vector2(rect.position.x + 20.0, rect.position.y + 27.0), String(SIDE_NAMES[lane]), 15, Color(1.0, 0.95, 0.98, 0.68))
	if next_lane:
		var tag := "HOLD" if hold_roll else ("SWITCH" if switch_target else "NEXT")
		var tag_width: float = ThemeDB.fallback_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15).x
		var tag_color := Color(1.0, 0.98, 0.99, 0.86)
		if switch_target:
			tag_color = Color(1.0, 0.95, 0.72, 0.96)
		elif hold_roll:
			tag_color = Color(1.0, 0.93, 0.68, 0.96)
		_draw_text(Vector2(rect.end.x - 20.0 - tag_width, rect.position.y + 27.0), tag, 15, tag_color)


func _lower_bound_note_time(notes: Array, time_sec: float) -> int:
	var low := 0
	var high := notes.size()
	while low < high:
		var middle := (low + high) >> 1
		if float((notes[middle] as Dictionary)["time_sec"]) < time_sec:
			low = middle + 1
		else:
			high = middle
	return low


func _note_x_for(note: Dictionary) -> float:
	var lane := clampi(int(note.get("lane", 0)), 0, Rules.LANE_COUNT - 1)
	var half_left := FIELD_RECT.position.x + float(lane) * HALF_WIDTH
	var offset := clampf(float(note.get("x_offset", 0.5)), 0.0, 1.0)
	var span := 1.0 - 2.0 * NOTE_X_MARGIN_RATIO
	return half_left + HALF_WIDTH * (NOTE_X_MARGIN_RATIO + span * offset)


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


func _note_vividness(grow: float) -> float:
	return smoothstep(0.0, NOTE_VIVID_RAMP_END, clampf(grow, 0.0, 1.0))


func _note_appear_alpha(grow: float) -> float:
	var clean_grow := clampf(grow, 0.0, 1.0)
	var fade_in := smoothstep(0.0, 0.08, clean_grow)
	var presence := lerpf(NOTE_FAR_ALPHA, 1.0, smoothstep(0.0, 0.45, clean_grow))
	return fade_in * presence


func _note_tone(tone: Color, vivid: float, light: bool) -> Color:
	var neutral := NOTE_FAR_LIGHT if light else NOTE_FAR_TONE
	return neutral.lerp(tone, clampf(vivid, 0.0, 1.0))


func _draw_hold_rail(
	note: Dictionary,
	timeline: ScanTimeline,
	tone: Color,
	tone_light: Color,
	note_state: String,
	alpha: float,
	scale: float,
	vivid: float
) -> void:
	var start_time := float(note["time_sec"])
	var end_time := start_time + float(note["duration_sec"])
	var start_pos := _note_position_at_time(note, timeline, start_time)
	var end_pos := _note_position_at_time(note, timeline, end_time)
	var rail_scale := lerpf(0.78, 1.0, clampf(scale, 0.0, 1.0))
	var body_color := _note_tone(tone, vivid, false)
	var light_color := _note_tone(tone_light, vivid, true)
	var holding := note_state == "holding"
	var edge_width := HOLD_TRACK_EDGE_WIDTH * rail_scale
	var body_width := HOLD_TRACK_BODY_WIDTH * rail_scale
	var core_width := HOLD_TRACK_CORE_WIDTH * rail_scale
	var edge_alpha := (0.62 if holding else lerpf(0.48, 0.84, vivid)) * alpha
	var body_alpha := (0.42 if holding else lerpf(0.34, 0.64, vivid)) * alpha
	var core_alpha := (0.32 if holding else lerpf(0.40, 0.76, vivid)) * alpha
	# A consistent rounded capsule reads as one continuous hold lane instead of
	# a wedge; the darker sleeve and light core keep it separate from the balls.
	_draw_hold_track_segment(
		start_pos,
		end_pos,
		edge_width,
		body_width,
		core_width,
		Color(COLOR_NOTE_EDGE, edge_alpha),
		Color(body_color, body_alpha),
		Color(light_color, core_alpha)
	)
	_draw_hold_track_ticks(
		start_pos,
		end_pos,
		body_width * 0.34,
		Color(COLOR_NOTE_EDGE, (0.30 if holding else 0.38) * alpha),
		HOLD_TRACK_TICKS
	)
	var release_pulse := 0.0
	if holding:
		var to_end := end_time - _song_time_sec
		if to_end <= 0.45 and to_end >= -0.18:
			release_pulse = 0.5 + 0.5 * sin(_anim_time * 20.0)
	var progress := 0.0
	var cursor_pos := start_pos
	if holding:
		progress = clampf(
			(_song_time_sec - start_time) / maxf(float(note["duration_sec"]), 0.001),
			0.0,
			1.0
		)
		cursor_pos = start_pos.lerp(end_pos, progress)
		if (cursor_pos - start_pos).length_squared() > 0.001:
			_draw_hold_track_segment(
				start_pos,
				cursor_pos,
				edge_width + 2.0,
				body_width + 2.0,
				core_width + 1.0,
				Color(COLOR_NOTE_EDGE, 0.92),
				Color(body_color, 0.96),
				Color(1.0, 0.99, 1.0, 0.96)
			)
	_draw_hold_release_target(end_pos, scale, body_color, vivid, alpha, release_pulse)
	if holding:
		draw_circle(cursor_pos, HOLD_CURSOR_RADIUS + 9.0, Color(body_color, 0.18))
		draw_circle(cursor_pos, HOLD_CURSOR_RADIUS + 2.0, Color(COLOR_NOTE_EDGE, 0.95))
		draw_circle(cursor_pos, HOLD_CURSOR_RADIUS - 3.0, Color(light_color, 0.98))
		draw_arc(
			cursor_pos,
			HOLD_CURSOR_RADIUS + 2.0,
			0.0,
			TAU,
			36,
			Color(1.0, 0.99, 1.0, 0.88),
			2.8,
			true
		)
		draw_circle(cursor_pos, 4.5, Color(1.0, 1.0, 1.0, 0.98))


func _draw_hold_track_segment(
	start_pos: Vector2,
	end_pos: Vector2,
	edge_width: float,
	body_width: float,
	core_width: float,
	edge_color: Color,
	body_color: Color,
	core_color: Color
) -> void:
	var delta := end_pos - start_pos
	if delta.length_squared() < 0.001:
		return
	draw_line(start_pos, end_pos, edge_color, edge_width, true)
	draw_circle(start_pos, edge_width * 0.5, edge_color)
	draw_circle(end_pos, edge_width * 0.5, edge_color)
	draw_line(start_pos, end_pos, body_color, body_width, true)
	draw_circle(start_pos, body_width * 0.5, body_color)
	draw_circle(end_pos, body_width * 0.5, body_color)
	draw_line(start_pos, end_pos, core_color, core_width, true)
	draw_circle(start_pos, core_width * 0.5, core_color)
	draw_circle(end_pos, core_width * 0.5, core_color)


func _draw_hold_track_ticks(
	start_pos: Vector2,
	end_pos: Vector2,
	half_length: float,
	color: Color,
	count: int
) -> void:
	var delta := end_pos - start_pos
	if delta.length_squared() < 0.001 or count <= 0 or half_length <= 0.0:
		return
	var normal := Vector2(-delta.y, delta.x).normalized()
	for index in count:
		var t := float(index + 1) / float(count + 1)
		var center := start_pos.lerp(end_pos, t)
		draw_line(
			center - normal * half_length,
			center + normal * half_length,
			color,
			2.4,
			true
		)


func _draw_hold_release_target(
	position: Vector2,
	scale: float,
	body_color: Color,
	vivid: float,
	alpha: float,
	release_pulse: float
) -> void:
	var radius := HOLD_RELEASE_RADIUS * scale
	draw_circle(position, radius + 8.0 * scale, Color(COLOR_NOTE_EDGE, lerpf(0.64, 0.94, vivid) * alpha))
	draw_circle(position, radius, Color(body_color, 0.96 * alpha))
	draw_circle(position, radius * 0.44, Color(1.0, 0.99, 1.0, lerpf(0.28, 0.70, vivid) * alpha))
	draw_arc(
		position,
		radius,
		0.0,
		TAU,
		38,
		Color(1.0, 0.99, 1.0, lerpf(0.52, 0.94, vivid) * alpha),
		maxf(1.8, 3.2 * scale),
		true
	)
	draw_arc(
		position,
		radius + 8.0 * scale,
		0.0,
		TAU,
		44,
		Color(1.0, 0.99, 1.0, (0.14 + 0.72 * release_pulse) * alpha),
		(2.0 + 2.0 * release_pulse) * scale,
		true
	)


func _draw_roll_chains(timeline: ScanTimeline) -> void:
	if _session == null or String(_session.roll_input_mode) != "hold_both":
		return
	var appear_sec := maxf(Settings.NOTE_APPEAR_SECONDS, 0.001)
	var hit_window_sec := Rules.HIT_WINDOW_MS / 1000.0
	for chain_v: Variant in _session.roll_chains:
		var chain: Dictionary = chain_v
		var state := String(chain["state"])
		var start_sec := float(chain["start_sec"])
		var end_sec := float(chain["end_sec"])
		if start_sec > _song_time_sec + appear_sec + 0.001:
			continue
		if state == "pending" and end_sec < _song_time_sec - 0.18:
			continue
		if state == "done" or state == "failed":
			var resolved_at := float(chain.get("resolved_at_sec", end_sec))
			if _song_time_sec - resolved_at > 0.34 or _song_time_sec > end_sec + 0.42:
				continue
		var indices: Array = chain["note_indices"]
		if indices.is_empty():
			continue
		var left_points: Array[Vector2] = []
		var right_points: Array[Vector2] = []
		var step_notes: Array[Dictionary] = []
		for index_v: Variant in indices:
			var note: Dictionary = _session.notes[int(index_v)]
			if (
				not step_notes.is_empty()
				and absf(float(note["time_sec"]) - float(step_notes.back()["time_sec"])) < 0.001
			):
				continue
			var note_pos := _note_screen_position(note, timeline)
			var lane := int(note["lane"])
			var mirror_offset := 1.0 - clampf(float(note.get("x_offset", 0.5)), 0.0, 1.0)
			var partner_x := _note_x_for({"lane": 1 - lane, "x_offset": mirror_offset})
			var partner_pos := Vector2(partner_x, note_pos.y)
			if lane == 0:
				left_points.append(note_pos)
				right_points.append(partner_pos)
			else:
				left_points.append(partner_pos)
				right_points.append(note_pos)
			step_notes.append(note)
		if step_notes.is_empty():
			continue

		var grow := 1.0
		var vivid := 1.0
		var appear_alpha := 1.0
		if state == "pending":
			var remaining := maxf(0.0, start_sec - _song_time_sec)
			grow = clampf(1.0 - remaining / appear_sec, 0.0, 1.0)
			vivid = _note_vividness(grow)
			appear_alpha = _note_appear_alpha(grow)
		var trail_alpha := appear_alpha
		if state == "done" or state == "failed":
			var resolved_at := float(chain.get("resolved_at_sec", end_sec))
			var age := clampf((_song_time_sec - resolved_at) / 0.32, 0.0, 1.0)
			trail_alpha *= 1.0 - age
		if trail_alpha <= 0.001:
			continue

		var glow := _note_tone(COLOR_ROLL_GLOW, vivid, false)
		var core := _note_tone(COLOR_ROLL_CORE, vivid, true)
		var charge := _note_tone(COLOR_ROLL_CHARGE, vivid, false)
		_draw_roll_rail(
			left_points,
			Color(COLOR_NOTE_EDGE, 0.78 * trail_alpha),
			Color(glow, 0.28 * trail_alpha),
			Color(core, 0.34 * trail_alpha)
		)
		_draw_roll_rail(
			right_points,
			Color(COLOR_NOTE_EDGE, 0.78 * trail_alpha),
			Color(glow, 0.28 * trail_alpha),
			Color(core, 0.34 * trail_alpha)
		)

		var progress := 0.0
		if state == "active":
			progress = clampf((_song_time_sec - start_sec) / maxf(end_sec - start_sec, 0.001), 0.0, 1.0)
		elif state == "done":
			progress = 1.0
		elif state == "failed":
			var failed_at := float(chain.get("resolved_at_sec", start_sec))
			progress = clampf((failed_at - start_sec) / maxf(end_sec - start_sec, 0.001), 0.0, 1.0)

		var span_sec := maxf(end_sec - start_sec, 0.001)
		for step_index in step_notes.size():
			var note: Dictionary = step_notes[step_index]
			var left_pos := left_points[step_index]
			var right_pos := right_points[step_index]
			var note_state := String(note["state"])
			var rung_color := Color(COLOR_MISS, 0.72 * trail_alpha) if note_state == "miss" else Color(glow, 0.64 * trail_alpha)
			draw_line(left_pos, right_pos, Color(COLOR_NOTE_EDGE, 0.82 * trail_alpha), 11.0, true)
			draw_line(left_pos, right_pos, rung_color, 5.2, true)
			draw_line(left_pos, right_pos, Color(core, 0.34 * trail_alpha), 2.0, true)
			var step_progress := clampf((float(note["time_sec"]) - start_sec) / span_sec, 0.0, 1.0)
			var is_charged_step := (
				note_state == "hit"
				and (state == "done" or ((state == "active" or state == "failed") and step_progress <= progress + 0.001))
			)
			if is_charged_step:
				draw_line(left_pos, right_pos, Color(COLOR_NOTE_EDGE, 0.88 * trail_alpha), 9.0, true)
				draw_line(left_pos, right_pos, Color(charge, 0.90 * trail_alpha), 5.0, true)
				draw_line(left_pos, right_pos, Color(1.0, 0.99, 0.94, 0.95 * trail_alpha), 2.0, true)

		if state == "active" or state == "done":
			_draw_roll_charge_rail(left_points, progress, trail_alpha)
			_draw_roll_charge_rail(right_points, progress, trail_alpha)
			if state == "active" and left_points.size() >= 2:
				var left_charge := _roll_polyline_sample(left_points, progress)
				var right_charge := _roll_polyline_sample(right_points, progress)
				var pulse := 0.5 + 0.5 * sin(_anim_time * 19.0)
				_draw_roll_charge_bar(left_charge, right_charge, pulse, trail_alpha)
		elif state == "pending" and left_points.size() >= 2:
			var pulse_t := fposmod(_anim_time * 1.25, 1.0)
			var left_hint := _roll_polyline_sample(left_points, pulse_t)
			var right_hint := _roll_polyline_sample(right_points, pulse_t)
			draw_circle(left_hint, 5.5, Color(core, 0.36 * trail_alpha))
			draw_circle(right_hint, 5.5, Color(core, 0.36 * trail_alpha))

		for step_index in step_notes.size():
			var note: Dictionary = step_notes[step_index]
			var note_state := String(note["state"])
			var node_scale := 1.0
			var node_alpha := trail_alpha
			if state == "pending" and note_state == "pending":
				node_scale = lerpf(Settings.NOTE_START_SCALE, 1.0, grow)
				node_alpha = appear_alpha
			elif note_state == "hit":
				node_alpha *= 0.52
			var radius := ROLL_RADIUS * node_scale
			if step_index == 0 and state == "pending":
				radius *= 1.12
			for side in 2:
				var pos := left_points[step_index] if side == 0 else right_points[step_index]
				if note_state == "miss":
					draw_arc(pos, radius, 0.0, TAU, 34, Color(COLOR_MISS, 0.86 * node_alpha), 3.8, true)
					draw_line(pos - Vector2(7.0, 7.0), pos + Vector2(7.0, 7.0), Color(COLOR_MISS, 0.80 * node_alpha), 2.8, true)
					draw_line(pos + Vector2(-7.0, 7.0), pos + Vector2(7.0, -7.0), Color(COLOR_MISS, 0.80 * node_alpha), 2.8, true)
					continue
				var charged_node := note_state == "hit" or state == "done"
				var socket_glow := charge if charged_node else glow
				var socket_core := Color(1.0, 0.99, 0.94) if charged_node else core
				var socket_alpha := node_alpha * (0.62 if charged_node else 1.0)
				draw_circle(pos, radius + 7.0, Color(socket_glow, 0.12 * socket_alpha))
				draw_circle(pos, radius + 3.5, Color(COLOR_NOTE_EDGE, lerpf(0.56, 0.94, vivid) * socket_alpha))
				draw_circle(pos, radius, Color(socket_glow, 0.88 * socket_alpha))
				draw_circle(pos, radius * 0.42, Color(socket_core, 0.96 * socket_alpha))
				draw_arc(
					pos,
					radius,
					0.0,
					TAU,
					36,
					Color(1.0, 1.0, 1.0, 0.92 * socket_alpha),
					maxf(1.8, 3.0 * node_scale),
					true
				)
				draw_arc(
					pos,
					radius * 0.70,
					0.0,
					TAU,
					28,
					Color(socket_core, 0.52 * socket_alpha),
					maxf(1.2, 1.8 * node_scale),
					true
				)
				if step_index == 0 and state == "pending":
					var time_distance := absf(float(note["time_sec"]) - _song_time_sec)
					if time_distance <= hit_window_sec + 0.015:
						var closeness := 1.0 - time_distance / (hit_window_sec + 0.015)
						draw_arc(
							pos,
							radius + 9.0,
							0.0,
							TAU,
							40,
							Color(1.0, 1.0, 1.0, (0.34 + 0.58 * closeness) * node_alpha),
							3.4,
							true
						)


func _draw_roll_rail(
	rail: Array[Vector2],
	edge_color: Color,
	body_color: Color,
	core_color: Color
) -> void:
	if rail.size() < 2:
		return
	var packed := PackedVector2Array(rail)
	draw_polyline(packed, edge_color, 11.0, true)
	draw_polyline(packed, body_color, 6.0, true)
	draw_polyline(packed, core_color, 2.2, true)


func _draw_roll_charge_rail(rail: Array[Vector2], progress: float, alpha: float) -> void:
	var prefix := _roll_polyline_prefix(rail, progress)
	if prefix.size() < 2:
		return
	draw_polyline(prefix, Color(COLOR_NOTE_EDGE, 0.90 * alpha), 10.0, true)
	draw_polyline(prefix, Color(COLOR_ROLL_CHARGE, 0.88 * alpha), 6.5, true)
	draw_polyline(prefix, Color(1.0, 0.99, 0.94, 0.95 * alpha), 2.5, true)


func _draw_roll_charge_bar(left_pos: Vector2, right_pos: Vector2, pulse: float, alpha: float) -> void:
	draw_line(left_pos, right_pos, Color(COLOR_ROLL_CHARGE, 0.16 * alpha), 22.0 + 6.0 * pulse, true)
	draw_line(left_pos, right_pos, Color(COLOR_NOTE_EDGE, 0.94 * alpha), 13.0, true)
	draw_line(left_pos, right_pos, Color(COLOR_ROLL_CHARGE, 0.96 * alpha), 8.5, true)
	draw_line(left_pos, right_pos, Color(1.0, 0.99, 0.94, 0.98 * alpha), 3.2, true)
	for side in 2:
		var pos := left_pos if side == 0 else right_pos
		draw_circle(pos, 27.0 + 4.0 * pulse, Color(COLOR_ROLL_CHARGE, 0.16 * alpha))
		draw_circle(pos, 15.0, Color(COLOR_NOTE_EDGE, 0.95 * alpha))
		draw_circle(pos, 11.5, Color(COLOR_ROLL_CHARGE, 0.98 * alpha))
		draw_circle(pos, 5.0, Color(1.0, 1.0, 1.0, 0.98 * alpha))
		draw_arc(pos, 18.0 + 2.0 * pulse, 0.0, TAU, 34, Color(1.0, 0.98, 0.92, 0.82 * alpha), 2.8, true)


func _roll_polyline_sample(points: Array[Vector2], progress: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1:
		return points[0]
	var total_length := 0.0
	for i in range(1, points.size()):
		total_length += points[i - 1].distance_to(points[i])
	if total_length <= 0.001:
		return points[0]
	var target := clampf(progress, 0.0, 1.0) * total_length
	var traversed := 0.0
	for i in range(1, points.size()):
		var segment := points[i - 1].distance_to(points[i])
		if target <= traversed + segment:
			var local := (target - traversed) / maxf(segment, 0.0001)
			return points[i - 1].lerp(points[i], local)
		traversed += segment
	return points[points.size() - 1]


func _roll_polyline_prefix(points: Array[Vector2], progress: float) -> PackedVector2Array:
	if points.is_empty():
		return PackedVector2Array()
	var clamped := clampf(progress, 0.0, 1.0)
	if clamped <= 0.0001:
		return PackedVector2Array([points[0]])
	if clamped >= 0.9999:
		return PackedVector2Array(points)
	var total_length := 0.0
	for i in range(1, points.size()):
		total_length += points[i - 1].distance_to(points[i])
	if total_length <= 0.001:
		return PackedVector2Array(points)
	var target := clamped * total_length
	var result := PackedVector2Array([points[0]])
	var traversed := 0.0
	for i in range(1, points.size()):
		var segment := points[i - 1].distance_to(points[i])
		if traversed + segment >= target:
			var local := (target - traversed) / maxf(segment, 0.0001)
			result.append(points[i - 1].lerp(points[i], local))
			break
		result.append(points[i])
		traversed += segment
	return result


func _chord_partner(note: Dictionary) -> Dictionary:
	var partner: Dictionary = _chord_partner_by_id.get(String(note.get("id", "")), {})
	if partner.is_empty():
		return {}
	var partner_state := String(partner["state"])
	if partner_state != "pending" and partner_state != "holding":
		return {}
	return partner


func _transfer_target(note: Dictionary) -> Dictionary:
	if String(note["type"]) != "hold":
		return {}
	var target: Dictionary = _transfer_target_by_id.get(String(note.get("id", "")), {})
	if target.is_empty():
		return {}
	var target_state := String(target["state"])
	if target_state != "pending" and target_state != "holding":
		return {}
	return target


func _active_transfer_hint() -> Dictionary:
	if _session == null:
		return {}
	for note: Dictionary in _hold_notes:
		if (
			String(note["state"]) == "holding"
			and String(note.get("pattern", "")) == "transfer"
		):
			var target := _transfer_target(note)
			if not target.is_empty() and String(target["state"]) == "pending":
				return {
					"from": int(note["lane"]),
					"to": int(target["lane"]),
					"time_sec": float(target["time_sec"]),
					"group_index": int(_group_index_by_note_id.get(String(target["id"]), -1)),
				}
	return {}


func _draw_chord_link(a: Vector2, b: Vector2, alpha: float, vivid: float) -> void:
	draw_line(a, b, Color(COLOR_NOTE_EDGE, lerpf(0.34, 0.88, vivid) * alpha), lerpf(7.0, 16.0, vivid), true)
	draw_line(a, b, Color(NOTE_FAR_LIGHT.lerp(Color(0.70, 0.92, 1.0), vivid), lerpf(0.18, 0.40, vivid) * alpha), lerpf(4.0, 10.0, vivid), true)
	draw_line(a, b, Color(1.0, 0.98, 1.0, lerpf(0.28, 0.95, vivid) * alpha), lerpf(2.0, 4.8, vivid), true)


func _draw_roll_mark(pos: Vector2, lane: int, radius: float, alpha: float, vivid: float) -> void:
	var direction := 1.0 if lane == 0 else -1.0
	var mark_scale := clampf(radius / NOTE_RADIUS, 0.35, 1.0)
	var unit := 8.5 * mark_scale
	var color := Color(COLOR_NOTE_EDGE, lerpf(0.35, 0.92, vivid) * alpha)
	for i in 2:
		var cx := pos.x + (-unit * 0.55 + float(i) * unit * 1.1) * direction
		var tip := Vector2(cx + unit * 0.55 * direction, pos.y)
		var top := Vector2(cx - unit * 0.55 * direction, pos.y - unit * 0.85)
		var bottom := Vector2(cx - unit * 0.55 * direction, pos.y + unit * 0.85)
		draw_polyline(PackedVector2Array([top, tip, bottom]), color, 3.4 * mark_scale, true)


func _draw_transfer_link(a: Vector2, b: Vector2, alpha: float, vivid: float) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 2.0:
		return
	var unit := delta / length
	var side := Vector2(-unit.y, unit.x)
	var color := Color(1.0, 0.93, 0.70, lerpf(0.30, 0.95, vivid) * alpha)
	var line_width := lerpf(2.2, 4.2, vivid)
	var arrow_scale := lerpf(0.65, 1.0, vivid)
	var dash := 14.0
	var gap := 9.0
	var period := dash + gap
	var end_margin := 18.0 * arrow_scale
	var flow_offset := fposmod(_anim_time * 54.0, period)
	draw_line(
		a,
		b - unit * end_margin,
		Color(COLOR_GOLD, 0.10 * vivid * alpha),
		line_width + 8.0,
		true
	)
	var cursor := -flow_offset
	while cursor < length - 16.0:
		var seg_start := maxf(cursor, 0.0)
		var seg_end := minf(cursor + dash, length - end_margin)
		if seg_end > seg_start:
			draw_line(a + unit * seg_start, a + unit * seg_end, color, line_width, true)
		cursor += period
	var tip := b - unit * 4.0
	draw_colored_polygon(
		PackedVector2Array([
			tip - unit * 16.0 * arrow_scale + side * 9.0 * arrow_scale,
			tip,
			tip - unit * 16.0 * arrow_scale - side * 9.0 * arrow_scale,
		]),
		color
	)

func _is_note_queued_roll(note: Dictionary) -> bool:
	if _session == null or String(note.get("pattern", "")) != "roll":
		return false
	return bool(_session.is_note_queued_roll(note))


func _next_pending_group() -> Dictionary:
	var empty := {"time_sec": -1.0, "notes": [], "group_index": -1}
	if _session == null:
		return empty
	while _hud_group_cursor < _session_groups.size():
		var group: Dictionary = _session_groups[_hud_group_cursor]
		var pending: Array[Dictionary] = []
		for note_v: Variant in group["notes"]:
			var note: Dictionary = note_v
			if String(note["state"]) == "pending" and not _is_note_queued_roll(note):
				pending.append(note)
		if not pending.is_empty():
			return {
				"time_sec": float(group["time_sec"]),
				"notes": pending,
				"group_index": _hud_group_cursor,
			}
		_hud_group_cursor += 1
	return empty


func _group_lane_flags(group: Dictionary) -> Array[bool]:
	var flags: Array[bool] = []
	for lane in Rules.LANE_COUNT:
		flags.append(false)
	var notes: Array = group.get("notes", [])
	for note: Variant in notes:
		var note_dict: Dictionary = note
		if String(note_dict.get("pattern", "")) == "roll":
			flags[0] = true
			flags[1] = true
			continue
		var lane := clampi(int(note_dict["lane"]), 0, Rules.LANE_COUNT - 1)
		flags[lane] = true
	return flags


func _format_group_keys(group: Dictionary) -> String:
	var notes: Array = group.get("notes", [])
	for note_v: Variant in notes:
		if String((note_v as Dictionary).get("pattern", "")) == "roll":
			return "F + J ROLL"
	var flags := _group_lane_flags(group)
	var keys: Array[String] = []
	for lane in Rules.LANE_COUNT:
		if flags[lane]:
			keys.append(String(Rules.LANE_KEYS[lane]))
	return " + ".join(keys)


func _upcoming_group_labels(after_group_index: int, limit: int) -> Array[String]:
	var labels: Array[String] = []
	if _session == null or limit <= 0 or after_group_index < 0:
		return labels
	var group_index := after_group_index + 1
	while group_index < _session_groups.size() and labels.size() < limit:
		var group: Dictionary = _session_groups[group_index]
		var pending: Array[Dictionary] = []
		var roll_note: Dictionary = {}
		for note_v: Variant in group["notes"]:
			var note: Dictionary = note_v
			if String(note["state"]) != "pending" or _is_note_queued_roll(note):
				continue
			pending.append(note)
			if roll_note.is_empty() and String(note.get("pattern", "")) == "roll":
				roll_note = note
		if pending.is_empty():
			group_index += 1
			continue
		if not roll_note.is_empty():
			var chain_index := int(roll_note.get("roll_chain_index", -1))
			if chain_index >= 0 and chain_index < _session.roll_chains.size():
				var chain: Dictionary = _session.roll_chains[chain_index]
				if String(chain["state"]) == "pending":
					labels.append("F + J ROLL")
					var chain_end := float(chain["end_sec"])
					group_index += 1
					while (
						group_index < _session_groups.size()
						and float(_session_groups[group_index]["time_sec"]) <= chain_end + 0.0015
					):
						group_index += 1
					continue
		labels.append(_format_group_keys({"notes": pending}))
		group_index += 1
	return labels


func _draw_hud() -> void:
	if _session == null:
		return
	var title := String(_chart.get("title", "Untitled Track")).to_upper()
	_draw_text(Vector2(54.0, 58.0), title, 29, COLOR_PINK_LIGHT)
	var hud_gen: Dictionary = _chart.get("generation", {})
	_draw_text(
		Vector2(55.0, 91.0),
		"2-KEY ACTIVE SCAN  /  %.1f BPM  /  %s  /  SPEED %s" % [
			float(_chart["scan"]["bpm"]),
			String(hud_gen.get("difficulty", "mid")).to_upper(),
			String(hud_gen.get("speed", "mid")).to_upper(),
		],
		18,
		Color(1.0, 0.82, 0.91, 0.62)
	)
	_draw_text(Vector2(1236.0, 55.0), "SCORE", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1236.0, 96.0), "%07d" % int(_session.score), 39, Color.WHITE)
	_draw_text(Vector2(1502.0, 55.0), "COMBO", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1502.0, 96.0), "%03d" % int(_session.combo), 39, COLOR_GOLD)
	_draw_text(Vector2(1702.0, 55.0), "ACC", 16, Color(1.0, 0.82, 0.92, 0.64))
	_draw_text(Vector2(1702.0, 96.0), "%.2f%%" % float(_session.accuracy()), 31, COLOR_CYAN)

	var active_roll: Dictionary = _session.active_roll_chain()
	if not active_roll.is_empty():
		var roll_color := 0.72 + 0.28 * (0.5 + 0.5 * sin(_anim_time * 16.0))
		_draw_centered_text("ROLL   KEEP F + J HELD", 82.0, 33, Color(COLOR_ROLL_CHARGE, 0.72 + 0.28 * roll_color))
	else:
		var transfer_hint := _active_transfer_hint()
		if not transfer_hint.is_empty():
			var from_key := String(Rules.LANE_KEYS[int(transfer_hint["from"])])
			var to_key := String(Rules.LANE_KEYS[int(transfer_hint["to"])])
			var switch_pulse := 0.72 + 0.28 * (0.5 + 0.5 * sin(_anim_time * 14.0))
			_draw_centered_text(
				"TRANSFER   RELEASE %s  ·  HOLD %s" % [from_key, to_key],
				82.0,
				32,
				Color(COLOR_GOLD, switch_pulse)
			)
			var after_transfer := _upcoming_group_labels(int(transfer_hint.get("group_index", -1)), 5)
			if not after_transfer.is_empty():
				_draw_centered_text("THEN   " + "   ·   ".join(after_transfer), 116.0, 18, Color(1.0, 0.88, 0.95, 0.68))
		else:
			var next_group := _next_pending_group()
			var next_notes: Array = next_group.get("notes", [])
			if not next_notes.is_empty():
				_draw_centered_text("NEXT   " + _format_group_keys(next_group), 82.0, 33, Color.WHITE)
				var following := _upcoming_group_labels(int(next_group.get("group_index", -1)), 5)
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


func _draw_countdown_overlay() -> void:
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.02, 0.008, 0.04, 0.42), true)
	_draw_panel(Rect2(710.0, 356.0, 500.0, 350.0), Color(0.07, 0.025, 0.12, 0.94), Color(1.0, 0.34, 0.69, 0.72), 36)
	var seconds := int(ceil(maxf(_countdown_remaining, 0.0)))
	var pulse := 0.5 + 0.5 * sin(_anim_time * 8.0)
	_draw_centered_text("GET READY", 430.0, 34, COLOR_PINK_LIGHT)
	_draw_centered_text(str(seconds), 610.0, 168, Color(COLOR_PINK_LIGHT, 0.86 + 0.14 * pulse), Vector2(0.0, 6.0))
	_draw_centered_text(str(seconds), 604.0, 168, Color(COLOR_PINK_LIGHT, 0.86 + 0.14 * pulse))
	_draw_centered_text("F = LEFT HALF     J = RIGHT HALF", 654.0, 19, Color(1.0, 0.88, 0.94, 0.7))
	_draw_centered_text("ESC / P  PAUSE", 682.0, 16, Color(1.0, 0.88, 0.94, 0.52))


func _draw_pause_overlay() -> void:
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.025, 0.01, 0.05, 0.78), true)
	_draw_panel(Rect2(535.0, 260.0, 850.0, 520.0), Color("#1b0b2b"), Color(1.0, 0.34, 0.69, 0.72), 32)
	_draw_centered_text("PAUSED", 380.0, 64, COLOR_PINK_LIGHT)
	_draw_centered_text("ESC / P  RESUME       R  RESTART       Q  MENU (DIFFICULTY & SPEED)", 458.0, 24, COLOR_GOLD)
	_draw_centered_text("F = LEFT HALF     J = RIGHT HALF     /     TAP BALLS ON THE SCAN LINE", 512.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("LIGHT BLUE = LINE UP     DEEP BLUE = LINE DOWN     /     LINKED BALLS = CHORD", 544.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("HOLD: PRESS ON HEAD, RELEASE ON TAIL (RELEASE TIMING COUNTS)", 576.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	if String(_session.roll_input_mode) == "hold_both":
		_draw_centered_text("ROLL: PRESS F + J ON THE HEAD AND KEEP BOTH HELD THROUGH THE CHARGE", 608.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	else:
		_draw_centered_text("ROLL: ALTERNATE F-J-F-J", 608.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("TRANSFER: GOLD FLOW — RELEASE SOURCE KEY ON TAIL + PRESS TARGET KEY", 636.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("Audio clock and note states are frozen until you resume.", 672.0, 18, Color(1.0, 0.86, 0.93, 0.6))
	_draw_centered_text("Score %07d    Combo %d    %.2f%%" % [int(_session.score), int(_session.combo), float(_session.accuracy())], 720.0, 26, COLOR_CYAN)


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


func _panel_color_bucket(color: Color) -> int:
	var red := int(round(clampf(color.r, 0.0, 1.0) * 63.0))
	var green := int(round(clampf(color.g, 0.0, 1.0) * 63.0))
	var blue := int(round(clampf(color.b, 0.0, 1.0) * 63.0))
	var alpha := int(round(clampf(color.a, 0.0, 1.0) * 63.0))
	return (red << 18) | (green << 12) | (blue << 6) | alpha


func _draw_panel(rect: Rect2, background: Color, border: Color, radius: int, border_width: int = 2) -> void:
	var background_bucket := _panel_color_bucket(background)
	var border_bucket := _panel_color_bucket(border)
	var cache_key := (
		background_bucket
		| (border_bucket << 24)
		| ((radius & 0x7F) << 48)
		| ((border_width & 0x07) << 55)
	)
	var style := _panel_style_cache.get(cache_key) as StyleBoxFlat
	if style == null:
		style = StyleBoxFlat.new()
		style.bg_color = background
		style.border_color = border
		style.set_border_width_all(border_width)
		style.set_corner_radius_all(radius)
		if _panel_style_cache.size() >= 256:
			_panel_style_cache.clear()
		_panel_style_cache[cache_key] = style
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
