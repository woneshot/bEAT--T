extends Control

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const Settings = preload("res://scripts/gameplay/game_settings.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const AdvancedAnalyzer = preload("res://scripts/audio/advanced_analyzer_bridge.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Pipeline = preload("res://scripts/audio/track_pipeline.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const ResultStore = preload("res://scripts/gameplay/result_store.gd")
const Library = preload("res://scripts/audio/track_library.gd")
const ParallaxBackdrop = preload("res://scripts/ui/parallax_backdrop.gd")
const HubScript = preload("res://scripts/ui/hub.gd")

const ActiveScan = preload("res://scripts/ui/scan/active_scan.gd")
@onready var _scan: ActiveScan = $ActiveScan
@onready var _audio: AudioStreamPlayer = $Music
@onready var _file_dialog: FileDialog = $TrackPicker

const RETRY_BUTTON := Rect2(650.0, 850.0, 280.0, 72.0)
const MENU_BUTTON := Rect2(990.0, 850.0, 280.0, 72.0)
const OPTION_ROW_TRACK := 0
const OPTION_ROW_DIFFICULTY := 1
const OPTION_ROW_SPEED := 2
const OPTION_ROW_COUNT := 3

const COLOR_PINK := Color("#ff4fa3")
const COLOR_PINK_LIGHT := Color("#ffd0e8")
const COLOR_GOLD := Color("#ffd166")
const COLOR_CYAN := Color("#75e6ff")
const COLOR_MISS := Color("#ff667d")
const COLOR_GOOD := Color("#fff0b8")
const StageSkin = preload("res://scripts/ui/stage_skin.gd")
const Recorder = preload("res://scripts/ui/video_recorder.gd")
var _video: Recorder
var _record_requested := false
const Autoplay = preload("res://scripts/gameplay/autoplay.gd")
var _autoplay: Autoplay
const Practice = preload("res://scripts/gameplay/practice.gd")
var _practice := Practice.new()
var _library_poll := 0.0
var _local_paths := PackedStringArray()
enum ScreenState { MENU, PLAYING, PAUSED, RESULT, COUNTDOWN }

var _skin := StageSkin.new(self)

@onready var _backdrop: ParallaxBackdrop = $ParallaxBackdrop
var _closing_studio := false
@onready var _stage: Node2D = $LiveStage
@onready var _hub: HubScript = $Hub

var _screen := ScreenState.MENU
var _chart: Dictionary = {}
var _analysis: Dictionary = {}
var _session: RefCounted = null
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
var _playback_start_sec := 0.0
var _paused_song_time_sec := 0.0
var _countdown_remaining := 0.0
var _paused_screen := ScreenState.PLAYING
var _paused_countdown_remaining := 0.0
var _offset_ms := Settings.DEFAULT_AUDIO_OFFSET_MS
var _lane_down: Array[bool] = [false, false]
var _lane_flash_until: Array[float] = [0.0, 0.0]
var _anim_time := 0.0
var _finish_timer := 0.0
var _panel_style_cache: Dictionary = {}
var _analysis_cache: Dictionary = {}
var _event_graph_cache: Dictionary = {}
var _skeleton_cache: Dictionary = {}
var _chart_cache: Dictionary = {}
var _calc_thread: Thread = null
var _calc_path := ""
var _calc_key := ""
var _calc_elapsed_sec := 0.0
var _audio_track_path := ""
var _result_recorded := false
var _debug_overlay_enabled := false


func _ready() -> void:
	_configure_startup_window()
	_stage.align_field(_scan.field.get_rect())
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.parallax_strength = Settings.PARALLAX_STRENGTH
	_backdrop.menu_animation_fps = Settings.PARALLAX_MENU_FPS
	_backdrop.set_backdrop_enabled(Settings.PARALLAX_ENABLED)
	_backdrop.clear_external_driver()
	_offset_ms = Settings.load_audio_offset_ms()
	_difficulty = Settings.load_difficulty()
	_speed = Settings.load_speed(_difficulty)
	_menu_tracks = Library.build_menu_tracks()
	_local_paths = Library.local_files()
	_file_dialog.file_selected.connect(_on_track_file_selected)
	_connect_hub_signals()
	_hub.visible = _screen == ScreenState.MENU
	_refresh_hub()
	call_deferred("_load_default_track")


func _connect_hub_signals() -> void:
	_hub.recordings_button.pressed.connect(Recorder.open_folder)
	RenderingServer.frame_post_draw.connect(_capture_video)
	_hub.calculate_requested.connect(_start_calculation)
	_hub.play_requested.connect(_start_game)
	_hub.load_track_requested.connect(_open_track_dialog)
	_hub.track_previous_requested.connect(_cycle_track.bind(-1))
	_hub.track_next_requested.connect(_cycle_track.bind(1))
	_hub.track_selected.connect(_on_hub_track_selected)
	_hub.difficulty_selected.connect(_on_hub_difficulty_selected)
	_hub.speed_selected.connect(_on_hub_speed_selected)
	_hub.offset_changed.connect(_adjust_offset)
	_hub.parallax_toggle_requested.connect(_on_hub_parallax_toggle)
	_hub.fullscreen_toggle_requested.connect(_toggle_fullscreen)


func _refresh_hub() -> void:
	if _hub == null:
		return
	_hub.visible = _screen == ScreenState.MENU
	if _hub.visible:
		queue_redraw()
	_backdrop.visible = _hub.visible
	_stage.visible = not _hub.visible
	_present_field()
	_backdrop.set_process(_hub.visible and _backdrop.enabled)
	if not _hub.visible:
		return
	var play_ready := (
		not _is_analyzing
		and not _chart.is_empty()
		and _audio != null
		and _audio.stream != null
	)
	var calc_enabled := (
		not _is_analyzing
		and not _loaded_track_path.is_empty()
		and FileAccess.file_exists(_loaded_track_path)
	)
	_hub.render_state({
		"tracks": _menu_tracks,
		"track_index": _track_index,
		"track_title": _track_title,
		"track_artist": _track_artist,
		"track_genre": _track_genre,
		"loaded_track_path": _loaded_track_path,
		"difficulty": _difficulty,
		"speed": _speed,
		"allowed_speeds": Settings.allowed_speeds(_difficulty),
		"offset_ms": _offset_ms,
		"option_row": _option_row,
		"is_analyzing": _is_analyzing,
		"calc_elapsed_sec": _calc_elapsed_sec,
		"has_chart": not _chart.is_empty(),
		"chart": _chart,
		"calc_enabled": calc_enabled,
		"play_ready": play_ready,
		"error_message": _error_message,
		"parallax_enabled": _backdrop.enabled,
	})


func _on_hub_track_selected(index: int) -> void:
	_select_track_index(index)
	_refresh_hub()


func _on_hub_difficulty_selected(value: String) -> void:
	_apply_play_options(value, _speed)


func _on_hub_speed_selected(value: String) -> void:
	if Settings.is_speed_allowed(_difficulty, value):
		_apply_play_options(_difficulty, value)


func _on_hub_parallax_toggle() -> void:
	_backdrop.toggle_backdrop()
	_refresh_hub()


func _capture_video() -> void:
	if _video != null and _video.capturing and _screen in [ScreenState.PLAYING, ScreenState.RESULT]:
		_video.capture(get_viewport(), _raw_audio_position_sec(), _screen == ScreenState.RESULT)


func _close_video() -> void:
	if _video != null:
		_video.stop()
		_video.poll(true)
		_video = null


func _exit_tree() -> void:
	_close_video()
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
	var config := ConfigFile.new()
	config.load(Settings.SETTINGS_PATH)
	var last := String(config.get_value("library", "selected", ""))
	var preferred_index := Library.index_of_path(_menu_tracks, last)
	if preferred_index < 0:
		preferred_index = Library.index_of_path(_menu_tracks, Settings.LOCAL_SNAKE_EYES_AUDIO)
	if preferred_index < 0 and not _menu_tracks.is_empty():
		preferred_index = 0
	if preferred_index >= 0 and _select_track_index(preferred_index):
		return
	_error_message = "No playable MP3/WAV/OGG track found. Use O to load a track."
	_refresh_hub()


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
		_refresh_hub()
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
	if Library.index_of_path(_menu_tracks, path) >= 0:
		var config := ConfigFile.new()
		config.load(Settings.SETTINGS_PATH)
		config.set_value("library", "selected", path)
		config.save(Settings.SETTINGS_PATH)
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
	_refresh_hub()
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
	return "%s|%s|%s|g%d.%d|i%d|t%d.%d|%s|%s" % [
		_loaded_track_path,
		_difficulty,
		_speed,
		Generator.GENERATOR_VERSION,
		Generator.GRAMMAR_VERSION,
		Intelligence.VERSION,
		Analyzer.TIMING_VERSION,
		Generator.TapTiming.VERSION,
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
	_event_graph_cache[path] = analysis.get("events", [])
	_skeleton_cache[path] = analysis.get("musical_skeleton", [])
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
		_event_graph_cache.erase(evict)
		_skeleton_cache.erase(evict)


func _analysis_cache_compatible(analysis: Dictionary) -> bool:
	if not bool(analysis.get("ok", false)):
		return false
	if int(analysis.get("analysis_version", 0)) != Analyzer.ANALYSIS_VERSION:
		return false
	if analysis.get("analyzer_backend", "native_gdscript") == "native_gdscript" \
			and int(analysis.get("timing_version", 0)) != Analyzer.TIMING_VERSION:
		return false
	var intelligence: Variant = analysis.get("intelligence", {})
	if typeof(intelligence) != TYPE_DICTIONARY:
		return false
	return int((intelligence as Dictionary).get("version", 0)) == Intelligence.VERSION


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
		_refresh_hub()
		return false
	var key := _selection_key()
	if _chart_cache.has(key):
		_error_message = ""
		_restore_cached_selection()
		_refresh_hub()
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
	if _analysis_cache.has(_calc_path) and not _analysis_cache_compatible(_analysis_cache[_calc_path]):
		_analysis_cache.erase(_calc_path)
		_event_graph_cache.erase(_calc_path)
		_skeleton_cache.erase(_calc_path)
	if _analysis_cache.has(_calc_path):
		var generated: Dictionary = Generator.generate(_analysis_cache[_calc_path], _calc_path, overrides)
		if not bool(generated["ok"]):
			_error_message = String(generated["error"])
			_refresh_hub()
			return false
		_cache_chart(key, generated["chart"])
		_restore_cached_selection()
		_refresh_hub()
		return true
	_is_analyzing = true
	_calc_thread = Thread.new()
	var start_error := _calc_thread.start(_calculate_worker.bind(_calc_path, overrides))
	if start_error != OK:
		_calc_thread = null
		_is_analyzing = false
		_error_message = "Could not start background calculation (error %d)." % start_error
		_refresh_hub()
		return false
	_refresh_hub()
	return true


func _calculate_worker(path: String, overrides: Dictionary) -> Dictionary:
	var analysis_result: Dictionary = AdvancedAnalyzer.analyze_for_chart(path)
	var analysis: Dictionary = analysis_result.get("analysis", {})
	if not bool(analysis.get("ok", false)):
		return {"ok": false, "error": String(analysis.get("error", "Audio analysis failed."))}
	analysis = Intelligence.prepare(analysis)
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
		_refresh_hub()
		return
	var analysis: Dictionary = result["analysis"]
	var chart: Dictionary = result["chart"]
	_cache_analysis(_calc_path, analysis)
	_cache_chart(_calc_key, chart)
	if _calc_key == _selection_key():
		_restore_cached_selection()
	_refresh_hub()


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
	_refresh_hub()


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


func _clear_session_cache() -> void:
	_scan.frame.clear()


func _build_session_cache() -> void:
	_scan.bind(_session, _difficulty)


func _start_game() -> void:
	_practice = Practice.new()
	_audio.pitch_scale = 1.0
	_prepare_play(_chart, 0.0)


func _start_section() -> void:
	var section := _practice.section(_chart)
	if section.notes.is_empty():
		_practice.message = "NO COMPLETE NOTES IN RANGE"
		_practice.editing = true
		return
	_practice.active = true
	_practice.save_range()
	_practice.editing = false
	_audio.pitch_scale = _practice.speed / 100.0
	_prepare_play(section, maxf(0.0, _practice.start - 0.8))


func _prepare_play(source: Dictionary, start_time: float) -> void:
	_stage.restore()
	_closing_studio = false
	if _is_analyzing or _chart.is_empty():
		return
	if _audio.stream == null and not _ensure_audio_stream():
		return
	_close_video()
	_record_requested = _hub.record_video.button_pressed
	_session = SessionScript.new(source)
	_autoplay = Autoplay.new(_session) if _hub.autoplay.button_pressed else null
	_build_session_cache()
	_playback_start_sec = start_time
	_paused_song_time_sec = 0.0
	_countdown_remaining = 1.0 if _practice.active else Settings.START_COUNTDOWN_SECONDS
	_update_lead_in()
	_paused_countdown_remaining = 0.0
	_finish_timer = 0.0
	_result_recorded = false
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	_screen = ScreenState.COUNTDOWN
	_audio.stop()
	_audio.stream_paused = false
	_refresh_hub()


# Chart time flows through zero. Only the audio player uses a non-negative seek.
func _update_lead_in() -> void:
	_song_time_sec = _playback_start_sec - maxf(0.0, _countdown_remaining) * _audio.pitch_scale


func _begin_playback() -> void:
	if _session == null or _audio.stream == null:
		return
	_countdown_remaining = 0.0
	_song_time_sec = _playback_start_sec
	_finish_timer = 0.0
	_screen = ScreenState.PLAYING
	_audio.stop()
	_audio.stream_paused = false
	if _record_requested:
		_video = Recorder.new()
		var mode := "AUTO" if _autoplay != null else "PLAY"
		_video.start(_loaded_track_path, mode + " " + _track_title, _song_time_sec, _audio.pitch_scale)
	_audio.play(_song_time_sec)


func _pause_game() -> void:
	if _screen != ScreenState.PLAYING and _screen != ScreenState.COUNTDOWN:
		return
	_paused_screen = _screen
	_paused_song_time_sec = _song_time_sec
	_paused_countdown_remaining = _countdown_remaining
	if _audio.playing:
		_audio.stream_paused = true
	_screen = ScreenState.PAUSED
	if _autoplay != null:
		return
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false


func _resume_game() -> void:
	_closing_studio = false
	if _screen != ScreenState.PAUSED:
		return
	for lane in Rules.LANE_COUNT:
		if _autoplay != null:
			break
		var lane_key: Key = KEY_F if lane == 0 else KEY_J
		_lane_down[lane] = Input.is_action_pressed(String(Rules.LANE_ACTIONS[lane])) or Input.is_physical_key_pressed(lane_key)
	if _practice.active and _paused_song_time_sec >= _practice.end:
		_start_section()
		return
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
	if _autoplay == null and not _practice.active and not _result_recorded and _session != null and bool(_session.finished):
		_result_recorded = true
		ResultStore.record_result(_chart, _session)
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	_refresh_hub()


func _go_to_menu() -> void:
	_close_video()
	_autoplay = null
	_practice = Practice.new()
	_audio.pitch_scale = 1.0
	_audio.stop()
	_audio.stream_paused = false
	_session = null
	_clear_session_cache()
	_countdown_remaining = 0.0
	_paused_screen = ScreenState.PLAYING
	_screen = ScreenState.MENU
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
	_backdrop.clear_external_driver()
	_refresh_hub()

func _adjust_offset(delta_ms: float) -> void:
	_offset_ms = clampf(
		_offset_ms + delta_ms,
		-Settings.AUDIO_OFFSET_LIMIT_MS,
		Settings.AUDIO_OFFSET_LIMIT_MS
	)
	Settings.save_audio_offset_ms(_offset_ms)
	_refresh_hub()


func _raw_audio_position_sec() -> float:
	if _audio == null or _audio.stream == null:
		return 0.0
	if not _audio.playing:
		return _song_time_sec
	var position := _audio.get_playback_position()
	position += (AudioServer.get_time_since_last_mix() - AudioServer.get_output_latency()) * _audio.pitch_scale
	return clampf(position, 0.0, float(_chart.get("duration_sec", 0.0)))


func _sync_song_clock() -> float:
	if _screen == ScreenState.COUNTDOWN:
		return _song_time_sec
	if _screen == ScreenState.PAUSED:
		return _paused_song_time_sec
	var raw_time := _raw_audio_position_sec()
	# Positive offset delays notes relative to the audible output.
	var chart_offset_ms := 0.0
	var scan: Dictionary = _chart.get("scan", {})
	chart_offset_ms = float(scan.get("offset_ms", 0.0))
	var total_offset_ms := chart_offset_ms + _offset_ms
	# A new audio mix can report a slightly older sample. Input and drawing
	# must never disagree about the last time already judged.
	var now := clampf(raw_time - total_offset_ms / 1000.0, 0.0, float(_chart.get("duration_sec", 0.0)))
	_song_time_sec = maxf(_song_time_sec, now)
	return _song_time_sec


func _studio_pointer(event: InputEventMouse) -> void:
	if _screen == ScreenState.PAUSED and not _stage.minimized and not _stage.launcher and not _practice.editing:
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
			var p: Vector2 = _stage.window_transform.affine_inverse() * event.position
			if StageSkin.RESUME.has_point(p):
				_resume_game()
				return
			if StageSkin.EXIT.has_point(p):
				_go_to_menu()
				return
	var action: String = _stage.pointer(event)
	match action:
		"minimize", "start", "close":
			_closing_studio = action == "close"
			if _closing_studio:
				_practice.editing = false
			_pause_game()
		"pause":
			if _screen == ScreenState.PAUSED:
				_practice.editing = false
				_resume_game()
			else:
				_pause_game()
		"fullscreen":
			_toggle_fullscreen()
	queue_redraw()


func _input(event: InputEvent) -> void:
	if _file_dialog != null and _file_dialog.visible:
		return
	if _screen in [ScreenState.PLAYING, ScreenState.COUNTDOWN, ScreenState.PAUSED] and event is InputEventMouse:
		_studio_pointer(event)
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if not event.pressed or _is_analyzing:
			return
		if _screen == ScreenState.RESULT:
			var mouse_position: Vector2 = event.position
			if RETRY_BUTTON.has_point(mouse_position):
				_start_game()
			elif MENU_BUTTON.has_point(mouse_position):
				_go_to_menu()
		# Menu clicks are handled by the Hub Control nodes; gameplay ignores mouse.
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
		_backdrop.toggle_backdrop()
		_refresh_hub()
		return
	if _key_matches(key, KEY_F3) and key.pressed:
		_debug_overlay_enabled = not _debug_overlay_enabled
		return
	if _is_analyzing:
		return

	if _screen in [ScreenState.COUNTDOWN, ScreenState.PLAYING] and _session != null:
		if key.pressed and (_key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P)):
			_pause_game()
			return
		# Detect lanes by action OR by physical key / Cyrillic unicode so F and J
		# work under any keyboard layout (English, Russian, etc.).
		var lane := _event_lane(key)
		if lane >= 0:
			if _autoplay != null:
				return
			_lane_down[lane] = key.pressed
			if _screen == ScreenState.COUNTDOWN and _song_time_sec < _playback_start_sec - Rules.HIT_WINDOW_MS / 1000.0:
				return
			if key.pressed:
				_lane_flash_until[lane] = _anim_time + 0.16
				var press_time := _sync_song_clock()
				_session.advance(press_time, _lane_down)
				_session.press_lane(lane, press_time, _lane_down)
			else:
				_session.advance(_sync_song_clock(), _lane_down)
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
			_refresh_hub()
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
		if _stage.minimized or _stage.launcher:
			_stage.restore()
			if _key_matches(key, KEY_ESCAPE):
				return
		if _practice_input(key):
			get_viewport().set_input_as_handled()
			return
		if _key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P):
			_resume_game()
		elif _key_matches(key, KEY_R):
			_start_game()
		elif _key_matches(key, KEY_Q):
			_go_to_menu()
	elif _screen == ScreenState.RESULT:
		if _key_matches(key, KEY_V) and _video != null and _video.status == "VIDEO SAVED":
			OS.shell_open(_video.path)
		elif _key_matches(key, KEY_ENTER) or _key_matches(key, KEY_KP_ENTER) or _key_matches(key, KEY_R):
			_start_game()
		elif _key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_Q):
			_go_to_menu()


func _practice_input(key: InputEventKey) -> bool:
	var duration := float(_chart.duration_sec)
	if _key_matches(key, KEY_BACKSPACE):
		_practice.recent(_paused_song_time_sec, duration)
		_start_section()
		return true
	if _key_matches(key, KEY_T):
		if _practice.editing:
			_practice.cancel()
			return true
		if not _practice.active:
			_practice.recent(_paused_song_time_sec, duration)
		_practice.editing = not _practice.editing
		return true
	if not _practice.editing:
		return false
	if _key_matches(key, KEY_LEFT) or _key_matches(key, KEY_RIGHT):
		var step := 10.0 if key.ctrl_pressed else 1.0
		_practice.adjust(-step if _key_matches(key, KEY_LEFT) else step, key.shift_pressed, duration)
	elif _key_matches(key, KEY_UP) or _key_matches(key, KEY_DOWN):
		_practice.speed = clampi(_practice.speed + (5 if _key_matches(key, KEY_UP) else -5), 50, 100)
	elif _key_matches(key, KEY_L):
		_practice.loop = not _practice.loop
	elif _key_matches(key, KEY_ENTER):
		_start_section()
	elif _key_matches(key, KEY_ESCAPE):
		_practice.cancel()
	elif _key_matches(key, KEY_Q):
		_go_to_menu()
	elif _key_matches(key, KEY_R):
		_start_game()
	return true


func _complete_section() -> void:
	if _video != null:
		_video.stop()
	_practice.previous = _practice.report(_session.notes).label
	if _practice.loop:
		_start_section()
	else:
		_pause_game()
		_practice.editing = true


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

func _advance_play(now: float) -> void:
	if _autoplay == null:
		_session.advance(now, _lane_down)
		return
	var pressed := _autoplay.advance(_session, now, _lane_down)
	for lane in Rules.LANE_COUNT:
		if pressed & (1 << lane):
			_lane_flash_until[lane] = _anim_time + 0.16


func _process(delta: float) -> void:
	if _video != null:
		_video.poll()
	_anim_time += delta
	if _is_analyzing:
		_calc_elapsed_sec += delta
		if _calc_thread != null and not _calc_thread.is_alive():
			var result: Dictionary = _calc_thread.wait_to_finish()
			_calc_thread = null
			_finish_background_calculation(result)
		_hub.set_calculation_elapsed(_calc_elapsed_sec)
		return
	if _screen == ScreenState.MENU:
		_library_poll -= delta
		if _library_poll <= 0.0:
			_library_poll = 2.0
			var paths := Library.local_files()
			if paths != _local_paths:
				var removed := _local_paths.has(_loaded_track_path) and not paths.has(_loaded_track_path)
				_local_paths = paths
				_menu_tracks = Library.build_menu_tracks()
				_track_index = Library.index_of_path(_menu_tracks, _loaded_track_path)
				if removed:
					_load_default_track()
				else:
					_refresh_hub()
		return
	if _screen == ScreenState.COUNTDOWN and _session != null:
		_countdown_remaining -= delta
		_update_lead_in()
		if _countdown_remaining <= 0.0:
			_begin_playback()
	elif _screen == ScreenState.PLAYING and _session != null:
		if _audio.playing:
			_sync_song_clock()
			_advance_play(_song_time_sec)
			if _practice.active:
				if _song_time_sec >= _practice.end + 0.30:
					_complete_section()
			elif _session.finished:
				_finish_timer += delta
				if _finish_timer >= 0.32:
					_finish_game()
		else:
			_song_time_sec = maxf(_song_time_sec, float(_chart["duration_sec"]))
			_advance_play(_song_time_sec + Rules.HIT_WINDOW_MS / 1000.0 + 0.05)
			if _practice.active:
				_complete_section()
			else:
				_finish_game()
	_present_field()
	queue_redraw()


func _present_field() -> void:
	_scan.visible = _screen != ScreenState.MENU and not _stage.minimized and _session != null
	if _scan.visible:
		_scan.transform = _stage.window_transform
		_scan.present(_song_time_sec, _anim_time, _lane_down, _lane_flash_until, _backdrop.enabled)


func _draw() -> void:
	if _screen == ScreenState.MENU:
		return
	if _stage.minimized:
		if _stage.launcher:
			_stage.draw_launcher(self)
		return
	draw_set_transform_matrix(_stage.window_transform)
	if _screen == ScreenState.COUNTDOWN:
		_draw_gameplay()
		_draw_countdown_overlay()
	elif _screen == ScreenState.PLAYING or _screen == ScreenState.PAUSED:
		_draw_gameplay()
		if _screen == ScreenState.PAUSED:
			_draw_pause_overlay()
	elif _screen == ScreenState.RESULT:
		_draw_gameplay()
		draw_set_transform(Vector2.ZERO)
		_draw_result_overlay()
	draw_set_transform(Vector2.ZERO)
	if _stage.launcher:
		_stage.draw_launcher(self)
	if _debug_overlay_enabled:
		_draw_debug_overlay()


func _draw_gameplay() -> void:
	if _session == null:
		return
	var last: Dictionary = _session.last_judgment()
	var age := _song_time_sec - float(last.get("time_sec", -1.0))
	var pulse := clampf(1.0 - age / 0.2, 0, 1) if last.get("grade") != "miss" else 0.0
	var hit := pulse if _backdrop.enabled else 0.0
	_stage.present(_song_time_sec, _backdrop.enabled)
	_skin.draw_stage()
	if _stage.maximized:
		_skin.draw_inspectors(_chart, _session, roundi(_offset_ms))
	_draw_hud(hit)


func _timing_hint(judgment: Dictionary) -> String:
	var delta := float(judgment.get("delta_ms", 0.0))
	if judgment.get("grade", "") not in ["good", "hit"] or is_zero_approx(delta):
		return ""
	return "   %s %d ms" % ["EARLY" if delta < 0 else "LATE", roundi(absf(delta))]


func _draw_hud(pulse: float) -> void:
	var gen: Dictionary = _chart.get("generation", {})
	var details := "%.1f BPM   /   %s   /   %s" % [
		float(_chart["scan"]["bpm"]), String(gen.get("difficulty", "mid")).to_upper(),
		String(gen.get("speed", "mid")).to_upper()]
	_skin.draw_header(String(_chart.get("title", "Untitled Track")), details,
		_session.million_score(), _session.accuracy(), _session.combo, pulse)
	var action := ""
	var following: Array[String] = []
	var transfer := _scan.frame.active_transfer_hint()
	if not _session.active_roll_chain().is_empty():
		action = "HOLD" if _song_time_sec < float(_session.active_roll_chain().end_sec) - 0.11 else "RELEASE"
	elif not transfer.is_empty():
		action = "RELEASE %s   /   HOLD %s" % [
			Rules.LANE_KEYS[int(transfer["from"])], Rules.LANE_KEYS[int(transfer["to"])]]
		following = _scan.frame.upcoming_group_labels(int(transfer.get("group_index", -1)), 5)
	else:
		var group := _scan.frame.next_pending_group()
		if not group.get("notes", []).is_empty():
			action = "NEXT   " + _scan.frame.format_group_keys(group)
			var skip_chain := -1
			for note: Dictionary in group["notes"]:
				if note.get("pattern", "") == "roll":
					skip_chain = int(note.get("roll_chain_index", -1))
					break
			following = _scan.frame.upcoming_group_labels(int(group.get("group_index", -1)), 5, skip_chain)
	_skin.draw_queue(action, following, not action.begins_with("NEXT"))
	var last: Dictionary = _session.last_judgment()
	var age := _song_time_sec - float(last.get("time_sec", -10.0))
	if not last.is_empty() and age <= 0.38:
		var grade := String(last["grade"])
		_skin.draw_judgment(grade.to_upper(), _timing_hint(last), _grade_color(grade), age)
	if _video != null and _screen == ScreenState.PLAYING:
		_draw_text(Vector2(354, 917), _video.status, 16, StageSkin.MUTED)
	_skin.draw_transport(maxf(_song_time_sec, 0.0), float(_chart["duration_sec"]), roundi(_offset_ms),
		"AUTOPLAY" if _autoplay != null else "F / J",
		_screen == ScreenState.PAUSED)


	if _practice.active:
		_draw_centered_text("PRACTICE   %d%%    %.0f - %.0f s" % [roundi(_audio.pitch_scale * 100), _practice.start, _practice.end], 917, 16, StageSkin.INK, Vector2(482, 0))
		if _screen == ScreenState.COUNTDOWN:
			_draw_centered_text(_practice.previous, 760, 22, COLOR_GOLD)


func _draw_countdown_overlay() -> void:
	_skin.draw_countdown(_countdown_remaining, _backdrop.enabled)


func _draw_pause_overlay() -> void:
	if _practice.editing:
		_draw_panel(Rect2(535, 260, 850, 520), StageSkin.INK, StageSkin.LIGHT, 5)
		_draw_practice_panel()
		return
	_skin.draw_pause(_closing_studio, _session.million_score(), _session.combo,
		_session.accuracy(), _session.roll_input_mode == "hold_both")


func _draw_practice_panel() -> void:
	_draw_centered_text("PRACTICE", 333, 44, COLOR_PINK_LIGHT)
	_draw_centered_text("A   %.0fs       B   %.0fs       %d%%       LOOP  %s" % [
		_practice.start, _practice.end, _practice.speed, "ON" if _practice.loop else "OFF"], 395, 29, COLOR_GOLD)
	_draw_centered_text("LEFT / RIGHT   A      SHIFT + LEFT / RIGHT   B      CTRL   10s STEP", 440, 18, Color.WHITE)
	_draw_centered_text("UP / DOWN   SPEED       L   LOOP       ENTER   PLAY       ESC   BACK", 475, 18, Color.WHITE)
	var report := _practice.report(_session.notes)
	_draw_centered_text(report.label, 535, 22, COLOR_PINK_LIGHT)
	draw_line(Vector2(960, 568), Vector2(960, 665), Color.WHITE, 2)
	for lane in 2:
		var y := 590.0 + lane * 48.0
		_draw_text(Vector2(610, y + 6), Rules.LANE_KEYS[lane], 21, COLOR_GOLD)
		draw_line(Vector2(660, y), Vector2(1260, y), Color(Color.WHITE, 0.35), 2)
	for point: Vector2 in report.dots:
		draw_circle(Vector2(960 + clampf(point.x, -150, 150) * 2, 590 + point.y * 48), 4, Color(StageSkin.CHANNELS[int(point.y)], 0.72))
	_draw_centered_text("EARLY  -150 ms                         0                         +150 ms  LATE", 693, 17, Color.WHITE)
	_draw_centered_text(_practice.message if not _practice.message.is_empty() else "R   FULL RESTART        Q   MENU        /        UNRANKED", 748, 19, COLOR_GOLD)


func _draw_result_overlay() -> void:
	if _session == null:
		return
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.02, 0.008, 0.04, 0.80), true)
	_draw_panel(Rect2(360.0, 126.0, 1200.0, 824.0), Color(0.08, 0.028, 0.13, 0.96), Color(1.0, 0.34, 0.7, 0.72), 40)
	_draw_centered_text("AUTOPLAY   /   UNRANKED" if _autoplay != null else "TRACK COMPLETE", 218.0, 35, COLOR_PINK_LIGHT)
	var result_generation: Dictionary = _chart.get("generation", {})
	_draw_centered_text(
		"%s   /   %s   /   CHART FOCUS %s" % [
			String(result_generation.get("difficulty", "mid")).to_upper(),
			String(result_generation.get("speed", "mid")).to_upper(),
			String(result_generation.get("chart_focus", "AUTO")),
		],
		252.0,
		18,
		Color(1.0, 0.85, 0.93, 0.68)
	)
	_draw_centered_text(String(_session.rank()), 448.0, 188, COLOR_GOLD, Vector2(0.0, 9.0))
	_draw_centered_text(String(_session.rank()), 439.0, 188, Color("#fff2bb"))
	_draw_centered_text("RANK", 502.0, 22, Color(1.0, 0.84, 0.92, 0.65))
	_draw_centered_text("%07d" % int(_session.million_score()), 608.0, 64, Color.WHITE)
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
	if _session.million_score() == 1000000:
		_draw_centered_text("ALL PERFECT", 807.0, 31, COLOR_GOLD)
	elif _session.good_count == 1 and _session.hit_count + _session.miss_count == 0:
		_draw_centered_text("1 GOOD FROM ALL PERFECT", 807.0, 26, COLOR_GOLD)
	_draw_panel(RETRY_BUTTON, COLOR_PINK.darkened(0.08), COLOR_PINK_LIGHT, 22)
	_draw_text_in_rect(RETRY_BUTTON, "RETRY", 29, Color.WHITE)
	_draw_panel(MENU_BUTTON, Color("#321841"), COLOR_GOLD.darkened(0.15), 22)
	_draw_text_in_rect(MENU_BUTTON, "MENU", 29, COLOR_GOLD)
	if _video != null and not _video.capturing:
		var info := "V   WATCH RECORDING" if _video.status == "VIDEO SAVED" else _video.status
		_draw_centered_text(info, 994, 22, COLOR_GOLD)
	_draw_centered_text("ENTER / R  RETRY       ESC / Q  MENU", 950.0, 18, Color(1.0, 0.85, 0.93, 0.56))


func _draw_debug_overlay() -> void:
	if _screen == ScreenState.MENU or _chart.is_empty():
		return
	var panel := Rect2(42.0, 136.0, 860.0, 438.0)
	_draw_panel(panel, Color(0.025, 0.018, 0.055, 0.92), Color(0.46, 0.90, 1.0, 0.72), 18)
	var generation: Dictionary = _chart.get("generation", {})
	var scan: Dictionary = _chart.get("scan", {})
	var stats: Dictionary = _chart.get("stats", {})
	_draw_text(Vector2(64.0, 170.0), "DEVELOPER DIAGNOSTICS  [F3]", 21, COLOR_CYAN)
	_draw_text(
		Vector2(64.0, 198.0),
		"CHART %s   HASH %s" % [
			String(_chart.get("chart_id", "")),
			String(_chart.get("chart_hash", "")).substr(0, 16),
		],
		14,
		Color(1.0, 0.86, 0.94, 0.72)
	)
	_draw_text(
		Vector2(64.0, 222.0),
		"%s   /   FOCUS %s   /   %s CONF %.2f" % [
			String(generation.get("difficulty", "mid")).to_upper(),
			String(generation.get("chart_focus", "AUTO")),
			String(generation.get("timing_mode", "grid")).to_upper(),
			float(generation.get("timing_confidence", 0.0)),
		],
		14,
		Color(1.0, 0.86, 0.94, 0.82)
	)
	_draw_text(
		Vector2(64.0, 246.0),
		"ENGINE %s   ANALYZER %s   GRID %d%s   VARIABLE %s   SEGMENTS %d" % [
			String(generation.get("engine", "")),
			String(generation.get("analyzer_backend", "native_gdscript")),
			int(scan.get("grid_divisions", 4)),
			(" / SWING %.2f" % float(scan.get("swing_ratio", 0.5))) if is_equal_approx(float(scan.get("swing_ratio", 0.5)), 2.0 / 3.0) else "",
			str(bool(generation.get("variable_tempo", false))),
			int(generation.get("timing_segments", 1)),
		],
		13,
		Color(0.75, 0.93, 1.0, 0.76)
	)
	var lane_counts := [0, 0]
	var role_counts: Dictionary = {}
	var reason_counts: Dictionary = {}
	var all_notes: Array = _session.notes if _session != null else []
	for note_v: Variant in all_notes:
		var note: Dictionary = note_v
		if int(note.get("lane", 0)) == 0:
			lane_counts[0] += 1
		else:
			lane_counts[1] += 1
		var role := String(note.get("role", "UNKNOWN"))
		role_counts[role] = int(role_counts.get(role, 0)) + 1
		var reason := String(note.get("mapping_reason", "musical_event"))
		reason_counts[reason] = int(reason_counts.get(reason, 0)) + 1
	_draw_text(
		Vector2(64.0, 274.0),
		"NOTES %d   HOLDS %d   CHORDS %d   ROLLS %d   PASSES %d   F/J %d/%d" % [
			int(stats.get("note_count", 0)),
			int(stats.get("hold_count", 0)),
			int(stats.get("chord_count", 0)),
			int(generation.get("roll_note_count", 0)),
			int(stats.get("pass_count", 0)),
			lane_counts[0],
			lane_counts[1],
		],
		14,
		Color.WHITE
	)
	var role_parts: Array[String] = []
	for role: String in role_counts.keys():
		role_parts.append("%s:%d" % [role, int(role_counts[role])])
	_draw_text(Vector2(64.0, 298.0), "ROLES " + "  ".join(role_parts), 12, Color(1.0, 0.86, 0.94, 0.68))
	_draw_text(
		Vector2(64.0, 320.0),
		"NOTE PROVENANCE (NEXT GROUPS)",
		14,
		COLOR_GOLD
	)
	var y := 344.0
	if _session != null:
		var printed := 0
		var start_index := 0
		var next_group := _scan.frame.next_pending_group()
		if not next_group.is_empty():
			start_index = int(next_group.get("group_index", 0))
		for group_index in range(start_index, mini(start_index + 6, _scan.frame.session_groups.size())):
			var group: Dictionary = _scan.frame.session_groups[group_index]
			var group_notes: Array = group.get("notes", [])
			if group_notes.is_empty():
				continue
			var first: Dictionary = group_notes[0]
			var lanes_text := ""
			for note_v: Variant in group_notes:
				var note: Dictionary = note_v
				lanes_text += ("F" if int(note["lane"]) == 0 else "J") + String(note["type"]).substr(0, 1).to_upper()
			_draw_text(
				Vector2(64.0, y),
				"%.2fs  %-5s %-13s tier %-2d %-8s %-22s %s" % [
					float(first["time_sec"]),
					lanes_text,
					String(first.get("role", "UNKNOWN")).substr(0, 13),
					int(first.get("skeleton_tier", 9)),
					String(first.get("focus", "PULSE")).substr(0, 8),
					String(first.get("timing_mode", "grid")).substr(0, 13),
					String(first.get("mapping_reason", "musical_event")).substr(0, 24),
				],
				12,
				Color(0.92, 0.92, 0.98, 0.82)
			)
			y += 22.0
			printed += 1
			if printed >= 6:
				break
	_draw_text(
		Vector2(64.0, 506.0),
		"REASONS " + str(reason_counts),
		11,
		Color(0.72, 0.88, 0.98, 0.58)
	)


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


func _draw_centered_text(text: String, baseline_y: float, size: int, color: Color, offset: Vector2 = Vector2.ZERO) -> void:
	var font := ThemeDB.fallback_font
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	draw_string(font, Vector2((1920.0 - width) * 0.5, baseline_y) + offset, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)


func _draw_text_in_rect(rect: Rect2, text: String, size: int, color: Color) -> void:
	var font := ThemeDB.fallback_font
	var width: float = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	var baseline := rect.position.y + rect.size.y * 0.5 + float(size) * 0.34
	draw_string(font, Vector2(rect.position.x + (rect.size.x - width) * 0.5, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, color)
