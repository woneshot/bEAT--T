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

const FIELD_RECT := Rect2(360.0, 166.0, 1200.0, 700.0)
const HALF_WIDTH := 600.0
const NOTE_X_MARGIN_RATIO := 0.20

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
const SIDE_COLORS := StageSkin.CHANNELS

# Direction colors are independent of hand, with arrows for redundant contrast.
const NOTE_RADIUS := 38.0
# One shared projection for scan, heads, holds, rolls and spacing at turnarounds.
const SCAN_TOP := FIELD_RECT.position.y + NOTE_RADIUS + 14.0
const SCAN_BOTTOM := FIELD_RECT.end.y - NOTE_RADIUS - 14.0
const COLOR_NOTE_UP := Color("#39f6bd")
const COLOR_NOTE_UP_LIGHT := Color("#ccffe0")
const COLOR_NOTE_DOWN := Color("#ff1767")
const COLOR_NOTE_DOWN_LIGHT := Color("#ff82b3")
const COLOR_NOTE_EDGE := Color("#0c0a1a")
# Distant small balls recede toward a muted neutral tone so dense high-speed
# charts stay readable; full saturation returns as the note approaches the line.
const NOTE_FAR_TONE := Color("#5d5a72")
const NOTE_FAR_LIGHT := Color("#8b879f")
const Recorder = preload("res://scripts/ui/video_recorder.gd")
var _video: Recorder
var _record_requested := false
const Autoplay = preload("res://scripts/gameplay/autoplay.gd")
var _autoplay: Autoplay
const Practice = preload("res://scripts/gameplay/practice.gd")
var _practice := Practice.new()
var _library_poll := 0.0
var _local_paths := PackedStringArray()
const NOTE_VIVID_RAMP_END := 0.68
const HOLD_TRACK_EDGE_WIDTH := 28.0
const HOLD_TRACK_BODY_WIDTH := 18.0
const HOLD_TRACK_CORE_WIDTH := 5.0
const HOLD_TRACK_TICKS := 4
const HOLD_RELEASE_RADIUS := 19.0
const HOLD_CURSOR_RADIUS := 16.0
const COLOR_ROLL_CHARGE := Color("#ffd166")

enum ScreenState { MENU, PLAYING, PAUSED, RESULT, COUNTDOWN }

var _skin := StageSkin.new(self)

@onready var _backdrop: ParallaxBackdrop = $ParallaxBackdrop
@onready var _stage: Node2D = $LiveStage
@onready var _hub: HubScript = $Hub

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
var _seed := Settings.DEFAULT_CHART_SEED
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
const Chains = preload("res://scripts/ui/chain_layout.gd")
var _display_x: Dictionary = {}
var _hold_notes: Array[Dictionary] = []
var _chord_partner_by_id: Dictionary = {}
var _transfer_target_by_id: Dictionary = {}
var _hud_group_cursor := 0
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
	_stage.align_field(FIELD_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.parallax_strength = Settings.PARALLAX_STRENGTH
	_backdrop.menu_animation_fps = Settings.PARALLAX_MENU_FPS
	_backdrop.set_backdrop_enabled(Settings.PARALLAX_ENABLED)
	_backdrop.clear_external_driver()
	_offset_ms = Settings.load_audio_offset_ms()
	_difficulty = Settings.load_difficulty()
	_speed = Settings.load_speed(_difficulty)
	_seed = Settings.load_chart_seed()
	_menu_tracks = Library.build_menu_tracks()
	_local_paths = Library.local_files()
	_audio = AudioStreamPlayer.new()
	add_child(_audio)
	_setup_file_dialog()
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
	_hub.seed_selected.connect(_on_hub_seed_selected)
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
	var seed_progress: Dictionary = ResultStore.progress_for(_loaded_track_path, _difficulty)
	_hub.render_state({
		"tracks": _menu_tracks,
		"track_index": _track_index,
		"track_title": _track_title,
		"track_artist": _track_artist,
		"track_genre": _track_genre,
		"loaded_track_path": _loaded_track_path,
		"difficulty": _difficulty,
		"speed": _speed,
		"seed": _seed,
		"seeds": Settings.CHART_SEEDS,
		"seed_progress": seed_progress,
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


func _on_hub_seed_selected(value: int) -> void:
	_apply_chart_seed(value)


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
	return "%s|%s|%s|s%d|g%d|i%d|%s|%s" % [
		_loaded_track_path,
		_difficulty,
		_speed,
		_seed,
		Generator.GENERATOR_VERSION,
		Intelligence.VERSION,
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
		"seed": _seed,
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
	var analysis_result: Dictionary = AdvancedAnalyzer.analyze_or_native(path)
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


func _apply_chart_seed(value: int, persist: bool = true) -> void:
	if _is_analyzing:
		return
	var normalized := Settings.normalize_chart_seed(value)
	if normalized == _seed:
		return
	_seed = normalized
	if persist:
		Settings.save_chart_seed(_seed)
	_session = null
	_clear_session_cache()
	_screen = ScreenState.MENU
	_error_message = ""
	if not _restore_cached_selection():
		_chart = {}
		_analysis = {}
	_refresh_hub()


func _cycle_seed(direction: int) -> void:
	var index := Settings.chart_seed_index(_seed)
	var next_index := posmod(index + direction, Settings.CHART_SEEDS.size())
	_apply_chart_seed(int(Settings.CHART_SEEDS[next_index]))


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
	_session_groups.clear()
	_note_by_id.clear()
	_group_index_by_note_id.clear()
	_display_x.clear()
	_hold_notes.clear()
	_chord_partner_by_id.clear()
	_transfer_target_by_id.clear()
	_hud_group_cursor = 0


func _build_session_cache() -> void:
	_clear_session_cache()
	if _session == null:
		return
	Chains.plan(_session.notes, _session.timeline)
	var nearby: Array[Dictionary] = []
	for note_v: Variant in _session.notes:
		var note: Dictionary = note_v
		var note_id := String(note["id"])
		_note_by_id[note_id] = note
		if not (_session.roll_input_mode == "hold_both" and note.get("pattern", "") == "roll"):
			_place_note(note, nearby)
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
	if _is_analyzing or _chart.is_empty():
		return
	if _audio.stream == null and not _ensure_audio_stream():
		return
	_close_video()
	_record_requested = _hub.record_video.button_pressed
	_session = SessionScript.new(source)
	_autoplay = Autoplay.new(_session) if _hub.autoplay.button_pressed else null
	_build_session_cache()
	_song_time_sec = start_time
	_paused_song_time_sec = 0.0
	_countdown_remaining = 1.0 if _practice.active else Settings.START_COUNTDOWN_SECONDS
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


func _begin_playback() -> void:
	if _session == null or _audio.stream == null:
		return
	_countdown_remaining = 0.0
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
		ResultStore.record_result(_chart, _session, _seed)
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


func _input(event: InputEvent) -> void:
	if _file_dialog != null and _file_dialog.visible:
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
			if _screen == ScreenState.COUNTDOWN:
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
		elif _key_matches(key, KEY_S):
			_cycle_seed(1)
		elif _key_matches(key, KEY_BRACKETLEFT) or _key_matches(key, KEY_MINUS):
			_adjust_offset(-Settings.AUDIO_OFFSET_STEP_MS)
		elif _key_matches(key, KEY_BRACKETRIGHT) or _key_matches(key, KEY_EQUAL):
			_adjust_offset(Settings.AUDIO_OFFSET_STEP_MS)
	elif _screen == ScreenState.PAUSED:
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
	queue_redraw()


func _draw() -> void:
	if _screen == ScreenState.COUNTDOWN:
		_draw_gameplay()
		_draw_countdown_overlay()
	elif _screen == ScreenState.PLAYING or _screen == ScreenState.PAUSED:
		_draw_gameplay()
		if _screen == ScreenState.PAUSED:
			_draw_pause_overlay()
	elif _screen == ScreenState.RESULT:
		_draw_gameplay()
		_draw_result_overlay()
	if _debug_overlay_enabled:
		_draw_debug_overlay()


func _draw_gameplay() -> void:
	if _session == null:
		return
	var last: Dictionary = _session.last_judgment()
	var age := _song_time_sec - float(last.get("time_sec", -1.0))
	var pulse := clampf(1.0 - age / 0.2, 0, 1) if last.get("grade") != "miss" else 0.0
	var hit := pulse if _backdrop.enabled else 0.0
	_stage.present(_song_time_sec, _chart["scan"], _backdrop.enabled, hit)
	_skin.draw_stage(_song_time_sec, _backdrop.enabled, hit)
	_draw_field()
	_draw_hud(hit)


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
	var next_has_roll := false
	for note_v: Variant in next_group.get("notes", []):
		if String((note_v as Dictionary).get("pattern", "")) == "roll":
			next_has_roll = true
			break
	var roll_hold_prompt := roll_hold_active or next_has_roll
	if roll_hold_active:
		next_lanes[0] = true
		next_lanes[1] = true
		transfer_target_lane = -1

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

	# Pressed half response while a key is physically held.
	for lane in Rules.LANE_COUNT:
		if _lane_down[lane]:
			var half_x := field_left + float(lane) * HALF_WIDTH
			draw_rect(Rect2(half_x + 7.0, field_top + 7.0, HALF_WIDTH - 14.0, FIELD_RECT.size.y - 14.0), Color(SIDE_COLORS[lane], 0.05), true)

	var hold_both_rolls := _session != null and String(_session.roll_input_mode) == "hold_both"
	if hold_both_rolls:
		_draw_roll_chains(timeline)

	# Far notes are drawn first and kept muted; scale, saturation and opacity all
	# peak when the line crosses the centre so crowded fast charts stay readable.
	var visible_notes: Array[Dictionary] = []
	var notes: Array = _session.notes
	var appear_window := float(Settings.NOTE_LEAD[_difficulty]) + 0.001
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
	# Connections always sit behind heads, including earlier and later passes.
	for entry in visible_notes:
		var head: Dictionary = entry.note
		if head.get("pattern", "") == "lock":
			var grow := clampf(1.0 - float(entry.remaining) / appear_window, 0.0, 1.0)
			_draw_lock_rail(head, timeline, _note_appear_alpha(grow))
			continue
		if head.lane != 0 or head.type != "tap" or entry.state != "pending":
			continue
		var partner := _chord_partner(head)
		if not partner.is_empty() and partner.state == "pending":
			var progress := clampf(1.0 - float(entry.remaining) / appear_window, 0.0, 1.0)
			_draw_chord_link(_note_screen_position(head, timeline), _note_screen_position(partner, timeline), _note_appear_alpha(progress), progress)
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
			grow = clampf(1.0 - remaining / maxf(float(Settings.NOTE_LEAD[_difficulty]), 0.001), 0.0, 1.0)
		var scale := lerpf(Settings.NOTE_START_SCALE, 1.0, grow)
		var vivid := 1.0 if note_state == "holding" else _note_vividness(grow)
		var appear_alpha := 1.0 if note_state == "holding" else _note_appear_alpha(grow)
		var tone_now := _note_tone(tone, vivid, false)
		var tone_light_now := _note_tone(tone_light, vivid, true)
		var radius := NOTE_RADIUS * scale
		var delta_sec := _song_time_sec - note_time
		if pattern == "lock":
			_draw_lock(note, note_pos, radius, appear_alpha)
			continue
		if is_hold:
			_draw_hold_rail(note, timeline, tone, tone_light, note_state, appear_alpha, scale, vivid)
			if pattern == "transfer":
				var transfer_target := _transfer_target(note)
				if not transfer_target.is_empty():
					var tail_pos := _hold_position_at_time(note, timeline, note_time + float(note["duration_sec"]))
					_draw_transfer_link(tail_pos, _note_screen_position(transfer_target, timeline), appear_alpha, vivid)
		# A held note is represented by its rail, cursor and release target; the
		# original head ball disappears once the scan line has passed it.
		if note_state == "holding":
			continue
		_draw_note_ball(
			note_pos,
			radius,
			tone_now,
			tone_light_now,
			appear_alpha,
			vivid,
			scale,
			delta_sec,
			is_hold,
			int(note["lane"]) if pattern == "roll" else -1,
			line_up
		)
		if is_hold and remaining > 0.0 and _lane_down[int(note["lane"])]:
			_skin.draw_armed_hold(note_pos, radius, appear_alpha)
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
			note_pos = _hold_position_at_time(note, timeline, effect_time)
		var color := COLOR_MISS if state == "miss" else _grade_color(String(note["grade"]))
		if _backdrop.enabled and state != "miss":
			_skin.draw_hit(note_pos, color, age)
		var ring_radius := lerpf(NOTE_RADIUS + 4.0, NOTE_RADIUS + 24.0, age)
		draw_arc(note_pos, ring_radius, 0.0, TAU, 48, Color(color, (1.0 - age) * 0.9), 5.0 * (1.0 - age) + 2.0, true)

	# High-contrast scan line across both halves.
	var line_y: float = timeline.line_y(_song_time_sec, SCAN_TOP, SCAN_BOTTOM)
	_skin.draw_scan(FIELD_RECT, line_y, timeline.is_downward(current_pass))

	# Big F / J pads under each half.
	for lane in Rules.LANE_COUNT:
		_draw_key_pad(lane, bool(next_lanes[lane]), next_pulse, lane == transfer_target_lane, roll_hold_prompt)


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
	var press_glow := clampf((_lane_flash_until[lane] - _anim_time) / 0.16, 0.0, 1.0)
	var held := _lane_down[lane]
	var glow := maxf(press_glow, 0.72 if held else 0.0)
	if switch_target:
		next_lane = true
	if next_lane:
		glow = maxf(glow, 0.34 + 0.24 * next_pulse)
	var tag := "HOLD" if hold_roll else ("SWITCH" if switch_target else "NEXT")
	for note: Dictionary in _hold_notes:
		if note.lane == lane and note.state == "holding" and note.pattern == "lock":
			var left := 1.0 - (_song_time_sec - float(note.time_sec)) / float(note.duration_sec)
			_skin.draw_pad(lane, Rules.LANE_KEYS[lane], "LOCK", glow, held, clampf(left, 0, 1))
			return
	_skin.draw_pad(lane, String(Rules.LANE_KEYS[lane]), tag if next_lane else "", glow, held)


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


# Place once per session so heads, rails, links and judgment rings stay aligned.
func _place_note(note: Dictionary, nearby: Array[Dictionary]) -> void:
	var t := float(note["time_sec"])
	var lane := int(note["lane"])
	var y: float = _session.timeline.note_y(note, SCAN_TOP, SCAN_BOTTOM)
	var obstacles: Array[Vector2] = []
	for i in range(nearby.size() - 1, -1, -1):
		var old := nearby[i]
		if t > float(old["end"]) + float(Settings.NOTE_LEAD[_difficulty]) + Rules.HIT_WINDOW_MS / 1000.0:
			nearby.remove_at(i)
		elif int(old["lane"]) == lane:
			var dy := 0.0 if bool(old["hold"]) or note.type == "hold" else absf(y - float(old["y"]))
			obstacles.append(Vector2(float(old["x"]), dy))
	var left := FIELD_RECT.position.x + lane * HALF_WIDTH
	var x := _clear_note_x(_note_x_for(note), left, obstacles)
	_display_x[String(note["id"])] = x
	nearby.append({"lane": lane, "x": x, "y": y, "hold": note["type"] == "hold",
		"end": t + float(note.get("duration_sec", 0.0))})


func _clear_note_x(preferred: float, left: float, obstacles: Array[Vector2]) -> float:
	const GAP := 2.0 * (NOTE_RADIUS + 8.0)
	var best := preferred
	var best_clearance := -1.0
	# Try the nearest free position first. Saturated rows use the widest gap.
	for step in range(0, int(HALF_WIDTH / 4.0) + 1):
		for sign_x: float in [-1.0, 1.0]:
			var x := preferred + sign_x * step * 4.0
			if x < left + GAP * 0.5 or x > left + HALF_WIDTH - GAP * 0.5:
				continue
			var clearance := GAP * GAP
			for obstacle in obstacles:
				clearance = minf(clearance, obstacle.distance_squared_to(Vector2(x, 0.0)))
			if clearance >= GAP * GAP:
				return x
			if clearance > best_clearance:
				best = x
				best_clearance = clearance
	return best


func _note_x_for(note: Dictionary) -> float:
	var id := String(note.get("id", ""))
	if _display_x.has(id):
		return float(_display_x[id])
	var lane := clampi(int(note.get("lane", 0)), 0, Rules.LANE_COUNT - 1)
	if note.has("chain_width"):
		return FIELD_RECT.get_center().x + (-1 if lane == 0 else 1) * HALF_WIDTH * maxf(0.09, float(note.chain_width))
	var half_left := FIELD_RECT.position.x + float(lane) * HALF_WIDTH
	var offset := clampf(float(note.get("x_offset", 0.5)), 0.0, 1.0)
	var span := 1.0 - 2.0 * NOTE_X_MARGIN_RATIO
	return half_left + HALF_WIDTH * (NOTE_X_MARGIN_RATIO + span * offset)


func _note_screen_position(note: Dictionary, timeline: ScanTimeline) -> Vector2:
	var x := _note_x_for(note)
	var y := timeline.note_y(note, SCAN_TOP, SCAN_BOTTOM)
	return Vector2(x, y)


func _timing_hint(judgment: Dictionary) -> String:
	var delta := float(judgment.get("delta_ms", 0.0))
	if judgment.get("grade", "") not in ["good", "hit"] or is_zero_approx(delta):
		return ""
	return "   %s %d ms" % ["EARLY" if delta < 0 else "LATE", roundi(absf(delta))]


func _note_vividness(grow: float) -> float:
	return smoothstep(0.0, NOTE_VIVID_RAMP_END, clampf(grow, 0.0, 1.0))


func _note_appear_alpha(grow: float) -> float:
	var clean_grow := clampf(grow, 0.0, 1.0)
	var fade_in := smoothstep(0.0, 0.08, clean_grow)
	var presence := lerpf(float(Settings.NOTE_OPACITY[_difficulty]), 1.0, smoothstep(0.22, 0.73, clean_grow))
	return fade_in * presence


func _note_tone(tone: Color, vivid: float, light: bool) -> Color:
	var neutral := NOTE_FAR_LIGHT if light else NOTE_FAR_TONE
	return neutral.lerp(tone, clampf(vivid, 0.0, 1.0))


func _draw_note_ball(
	position: Vector2,
	radius: float,
	tone_now: Color,
	tone_light_now: Color,
	alpha: float,
	vivid: float,
	scale: float,
	delta_sec: float,
	is_hold: bool,
	roll_mark_lane: int = -1,
	line_up: bool = false
) -> void:
	var delta_ms := absf(delta_sec) * 1000.0
	_skin.draw_gem(position, radius, tone_now, tone_light_now, alpha, vivid, delta_ms)
	if not is_hold and roll_mark_lane < 0:
		var direction := -1.0 if line_up else 1.0
		var tick := PackedVector2Array()
		for point: Vector2 in [Vector2(-12, -5), Vector2(0, 6), Vector2(12, -5)]:
			tick.append(position + point * Vector2(1, direction) * scale)
		draw_polyline(tick, Color(COLOR_NOTE_EDGE, alpha * vivid * 0.86), 5 * scale, true)
	if is_hold:
		draw_circle(position, radius * 0.29, Color(COLOR_NOTE_EDGE, alpha * vivid), false, 4.0 * scale, true)
	if roll_mark_lane >= 0:
		_draw_roll_mark(position, roll_mark_lane, radius, alpha, vivid)


func _hold_position_at_time(note: Dictionary, timeline: ScanTimeline, time_sec: float) -> Vector2:
	var start_time := float(note["time_sec"])
	var end_time := start_time + float(note["duration_sec"])
	var clamped_time := clampf(time_sec, start_time, end_time)
	var probe_time := maxf(start_time, clamped_time - 0.001)
	var pass_index := timeline.pass_index_for_time(probe_time)
	var y := timeline.y_for_time_in_pass(
		clamped_time, pass_index, SCAN_TOP, SCAN_BOTTOM
	)
	return Vector2(_note_x_for(note), y)


func _draw_lock_rail(note: Dictionary, timeline: ScanTimeline, alpha: float) -> void:
	# Project the remaining path onto the field, including the return sweep.
	# The same column is reserved for the whole note by _place_note.
	var finish := float(note.time_sec) + float(note.duration_sec)
	var active: bool = note.state == "holding"
	var now := clampf(_song_time_sec, float(note.time_sec), finish) if active else float(note.time_sec)
	var current := timeline.pass_index_for_time(now)
	var last := timeline.pass_index_for_time(finish - 0.001)
	var cursor := Vector2(_note_x_for(note), timeline.line_y(now, SCAN_TOP, SCAN_BOTTOM))
	var tail := _hold_position_at_time(note, timeline, finish)
	var low := minf(cursor.y, tail.y)
	var high := maxf(cursor.y, tail.y)
	if current < last:
		if timeline.is_downward(current) or last - current >= 2:
			high = SCAN_BOTTOM
		if not timeline.is_downward(current) or last - current >= 2:
			low = SCAN_TOP
	_skin.draw_lock_rail(cursor.x, low, high, alpha, _song_time_sec, active)
	if current == last:
		draw_circle(tail, 12.0, Color(COLOR_NOTE_EDGE, alpha), true, -1, true)
		draw_circle(tail, 8.0, Color(COLOR_GOLD, alpha), true, -1, true)
	if active:
		_draw_hold_cursor(cursor, COLOR_GOLD, Color("#ffb13b"), 1.0)


func _draw_lock(note: Dictionary, pos: Vector2, radius: float, alpha: float) -> void:
	if note.state == "holding":
		return
	var delta := absf(_song_time_sec - float(note.time_sec))
	_skin.draw_gem(pos, radius, Color("#f79428"), Color("#ffe8aa"), alpha, 1.0, delta * 1000)
	_skin.draw_armed_hold(pos, radius, alpha)
	for side: float in [-1.0, 1.0]:
		var angle := side * PI * 0.5
		draw_arc(pos, radius * 1.16, angle - 0.66, angle + 0.66, 14, Color(COLOR_GOLD, alpha), 4.0, true)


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
	var start_pass := int(note["pass_index"])
	var end_pass := start_pass
	if end_time > float(timeline.passes[start_pass]["end_sec"]) + 0.0005:
		end_pass = timeline.pass_index_for_time(end_time - 0.001)
	var holding := note_state == "holding"
	var current_pass := start_pass
	if holding:
		current_pass = clampi(
			timeline.pass_index_for_time(_song_time_sec),
			start_pass,
			end_pass
		)
	var pass_start := float(timeline.passes[current_pass]["start_sec"])
	var pass_end := float(timeline.passes[current_pass]["end_sec"])
	var segment_start_time := clampf(_song_time_sec, start_time, end_time) if holding else maxf(start_time, pass_start)
	var segment_end_time := minf(end_time, pass_end)
	var final_segment := current_pass == end_pass
	if current_pass != start_pass:
		var line_up := not timeline.is_downward(current_pass)
		tone = COLOR_NOTE_UP if line_up else COLOR_NOTE_DOWN
		tone_light = COLOR_NOTE_UP_LIGHT if line_up else COLOR_NOTE_DOWN_LIGHT
	var rail_scale := lerpf(0.78, 1.0, clampf(scale, 0.0, 1.0))
	var body_color := _note_tone(tone, vivid, false)
	var light_color := _note_tone(tone_light, vivid, true)
	var edge_width := HOLD_TRACK_EDGE_WIDTH * rail_scale
	var body_width := HOLD_TRACK_BODY_WIDTH * rail_scale
	var core_width := HOLD_TRACK_CORE_WIDTH * rail_scale
	var edge_alpha := (0.62 if holding else lerpf(0.48, 0.84, vivid)) * alpha
	var body_alpha := (0.42 if holding else lerpf(0.34, 0.64, vivid)) * alpha
	var core_alpha := (0.32 if holding else lerpf(0.40, 0.76, vivid)) * alpha
	var x_pos := _note_x_for(note)
	var field_top := SCAN_TOP
	var field_bottom := SCAN_BOTTOM
	var start_pos := Vector2(
		x_pos,
		timeline.y_for_time_in_pass(segment_start_time, current_pass, field_top, field_bottom)
	)
	var end_pos := Vector2(
		x_pos,
		timeline.y_for_time_in_pass(segment_end_time, current_pass, field_top, field_bottom)
	)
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
	var distance := start_pos.distance_to(end_pos)
	if distance > 1.0:
		for side: float in [-1.0, 1.0]:
			var shift := Vector2(side * body_width * 0.55, 0)
			draw_line(start_pos + shift, end_pos + shift, Color(light_color, 0.85 * alpha), 2.5, true)
		var direction := start_pos.direction_to(end_pos)
		var offset := fposmod(_song_time_sec * (155.0 if holding else 80.0), 45.0)
		while offset < distance:
			var p := start_pos + direction * offset
			draw_polyline(PackedVector2Array([p - Vector2(7, 0), p + direction * 6, p + Vector2(7, 0)]),
				Color(Color.WHITE, (0.94 if holding else 0.57) * alpha), 3.0, true)
			offset += 45.0
	var release_pulse := 0.0
	var release_urgency := 0.0
	var in_release_window := false
	if holding and final_segment:
		var to_end := end_time - _song_time_sec
		release_urgency = clampf(1.0 - to_end / 0.45, 0.0, 1.0)
		var release_hit_sec := GameRules.HOLD_RELEASE_HIT_WINDOW_MS / 1000.0
		if to_end <= release_hit_sec and to_end >= -release_hit_sec:
			in_release_window = true
			release_pulse = 0.5 + 0.5 * sin(_anim_time * 20.0)
	if final_segment:
		_draw_hold_release_target(
			end_pos,
			scale,
			body_color,
			vivid,
			alpha,
			release_pulse,
			release_urgency,
			in_release_window
		)
	else:
		var remaining_screens := end_pass - current_pass + 1
		_draw_hold_continuation(
			end_pos,
			remaining_screens,
			scale,
			alpha,
			timeline.is_downward(current_pass)
		)
	if holding:
		_draw_hold_cursor(start_pos, body_color, light_color, 1.0)


func _draw_hold_continuation(
	position: Vector2,
	remaining_screens: int,
	scale: float,
	alpha: float,
	downward: bool
) -> void:
	var direction := 1.0 if downward else -1.0
	var cue_color := Color(COLOR_GOLD.lerp(Color.WHITE, 0.25), 0.92 * alpha)
	var base_y := position.y - direction * 28.0 * scale
	for index in 2:
		var tip_y := base_y + direction * (float(index) * 11.0 * scale + 8.0 * scale)
		var tip := Vector2(position.x, tip_y)
		var left := tip + Vector2(-9.0 * scale, -direction * 8.0 * scale)
		var right := tip + Vector2(9.0 * scale, -direction * 8.0 * scale)
		draw_polyline(
			PackedVector2Array([left, tip, right]),
			cue_color,
			maxf(2.4, 3.2 * scale),
			true
		)
	var label_y := position.y - 32.0 * scale if downward else position.y + 42.0 * scale
	_draw_text(
		Vector2(position.x + 22.0 * scale, label_y),
		"HOLD x%d" % remaining_screens,
		18,
		Color(COLOR_GOLD, 0.94 * alpha)
	)


func _draw_hold_cursor(position: Vector2, body_color: Color, light_color: Color, alpha: float) -> void:
	draw_circle(position, HOLD_CURSOR_RADIUS + 9.0, Color(body_color, 0.18 * alpha))
	draw_circle(position, HOLD_CURSOR_RADIUS + 2.0, Color(COLOR_NOTE_EDGE, 0.95 * alpha))
	draw_circle(position, HOLD_CURSOR_RADIUS - 3.0, Color(light_color, 0.98 * alpha))
	draw_arc(
		position,
		HOLD_CURSOR_RADIUS + 2.0,
		0.0,
		TAU,
		36,
		Color(1.0, 0.99, 1.0, 0.88 * alpha),
		2.8,
		true
	)
	draw_circle(position, 4.5, Color(1.0, 1.0, 1.0, 0.98 * alpha))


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
	release_pulse: float,
	release_urgency: float = 0.0,
	in_window: bool = false
) -> void:
	var radius := HOLD_RELEASE_RADIUS * scale
	var urgency := clampf(release_urgency, 0.0, 1.0)
	var cue_color := COLOR_GOLD.lerp(Color.WHITE, 0.25 + 0.35 * urgency)
	if in_window:
		draw_circle(
			position,
			radius + (14.0 + 4.0 * release_pulse) * scale,
			Color(COLOR_GOLD, (0.10 + 0.14 * release_pulse) * alpha)
		)
	if urgency > 0.001:
		var closing_radius := lerpf(radius + 34.0 * scale, radius + 8.0 * scale, urgency)
		draw_arc(
			position,
			closing_radius,
			0.0,
			TAU,
			48,
			Color(cue_color, (0.52 + 0.42 * urgency) * alpha),
			maxf(2.2, (2.4 + 2.2 * urgency) * scale),
			true
		)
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
		radius + 4.5 * scale,
		0.0,
		TAU,
		48,
		Color(COLOR_GOLD, (0.58 + 0.36 * release_pulse) * alpha),
		maxf(2.2, 3.4 * scale),
		true
	)
	if in_window:
		draw_arc(
			position,
			radius + 9.0 * scale,
			0.0,
			TAU,
			48,
			Color(1.0, 0.98, 0.90, (0.35 + 0.55 * release_pulse) * alpha),
			2.4 * scale,
			true
		)


func _draw_roll_chains(timeline: ScanTimeline) -> void:
	if _session == null or String(_session.roll_input_mode) != "hold_both":
		return
	var appear_sec := maxf(float(Settings.NOTE_LEAD[_difficulty]), 0.001)
	var left_x := _note_x_for({"lane": 0, "x_offset": 0.72})
	var right_x := _note_x_for({"lane": 1, "x_offset": 0.28})
	var field_top := SCAN_TOP
	var field_bottom := SCAN_BOTTOM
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
		var head_note: Dictionary = _session.notes[int(indices[0])]
		var pass_index := int(head_note["pass_index"])
		var start_y: float = timeline.y_for_time_in_pass(start_sec, pass_index, field_top, field_bottom)
		var end_y: float = timeline.y_for_time_in_pass(end_sec, pass_index, field_top, field_bottom)
		var left_start := Vector2(left_x, start_y)
		var right_start := Vector2(right_x, start_y)
		var left_end := Vector2(left_x, end_y)
		var right_end := Vector2(right_x, end_y)

		var scale := 1.0
		var vivid := 1.0
		var alpha := 1.0
		if state == "pending":
			var remaining := maxf(0.0, start_sec - _song_time_sec)
			var grow := clampf(1.0 - remaining / appear_sec, 0.0, 1.0)
			scale = lerpf(Settings.NOTE_START_SCALE, 1.0, grow)
			vivid = _note_vividness(grow)
			alpha = _note_appear_alpha(grow)
		elif state == "done" or state == "failed":
			var resolved_at := float(chain.get("resolved_at_sec", end_sec))
			var age := clampf((_song_time_sec - resolved_at) / 0.32, 0.0, 1.0)
			alpha *= 1.0 - age
		if alpha <= 0.001:
			continue

		var line_up := not timeline.is_downward(pass_index)
		var tone: Color = COLOR_NOTE_UP if line_up else COLOR_NOTE_DOWN
		var tone_light: Color = COLOR_NOTE_UP_LIGHT if line_up else COLOR_NOTE_DOWN_LIGHT
		var tone_now := _note_tone(tone, vivid, false)
		var tone_light_now := _note_tone(tone_light, vivid, true)

		var progress := 0.0
		var active := state == "active"
		var failed := state == "failed"
		if active:
			progress = clampf((_song_time_sec - start_sec) / maxf(end_sec - start_sec, 0.001), 0.0, 1.0)
		elif state == "done":
			progress = 1.0
		elif failed:
			var failed_at := float(chain.get("resolved_at_sec", start_sec))
			progress = clampf((failed_at - start_sec) / maxf(end_sec - start_sec, 0.001), 0.0, 1.0)

		_draw_roll_chain_rail(
			left_start, left_end, progress, tone, tone_light, vivid, alpha, scale, active, failed
		)
		_draw_roll_chain_rail(
			right_start, right_end, progress, tone, tone_light, vivid, alpha, scale, active, failed
		)
		var release_pulse := 0.0
		var release_urgency := 0.0
		var in_release_window := false
		if active:
			var to_end := end_sec - _song_time_sec
			release_urgency = clampf(1.0 - to_end / 0.45, 0.0, 1.0)
			var release_hit_sec := GameRules.HOLD_RELEASE_HIT_WINDOW_MS / 1000.0
			if to_end <= release_hit_sec and to_end >= -release_hit_sec:
				in_release_window = true
				release_pulse = 0.5 + 0.5 * sin(_anim_time * 20.0)
		var release_color := tone_now.lerp(COLOR_MISS, 0.45) if failed else tone_now
		_draw_hold_release_target(
			left_end, scale, release_color, vivid, alpha, release_pulse, release_urgency, in_release_window
		)
		_draw_hold_release_target(
			right_end, scale, release_color, vivid, alpha, release_pulse, release_urgency, in_release_window
		)

		var left_cursor := left_start.lerp(left_end, progress)
		var right_cursor := right_start.lerp(right_end, progress)
		if state == "pending":
			_draw_chord_link(left_start, right_start, alpha, vivid)
			var radius := NOTE_RADIUS * scale
			var delta_sec := _song_time_sec - start_sec
			_draw_note_ball(
				left_start, radius, tone_now, tone_light_now, alpha, vivid, scale, delta_sec, true, -1, line_up
			)
			_draw_note_ball(
				right_start, radius, tone_now, tone_light_now, alpha, vivid, scale, delta_sec, true, -1, line_up
			)
		elif active:
			_draw_chord_link(left_cursor, right_cursor, alpha, 1.0)
			_draw_hold_cursor(left_cursor, tone_now, tone_light_now, alpha)
			_draw_hold_cursor(right_cursor, tone_now, tone_light_now, alpha)
		elif state == "done":
			_draw_chord_link(left_end, right_end, alpha, 0.65)
		elif failed:
			draw_line(
				left_cursor, right_cursor, Color(COLOR_NOTE_EDGE, 0.82 * alpha), 12.0, true
			)
			draw_line(
				left_cursor, right_cursor, Color(COLOR_MISS, 0.86 * alpha), 5.0, true
			)


func _draw_roll_chain_rail(
	start_pos: Vector2,
	end_pos: Vector2,
	progress: float,
	tone: Color,
	tone_light: Color,
	vivid: float,
	alpha: float,
	scale: float,
	active: bool,
	failed: bool
) -> void:
	var rail_scale := lerpf(0.78, 1.0, clampf(scale, 0.0, 1.0))
	var body_color := _note_tone(tone, vivid, false)
	var light_color := _note_tone(tone_light, vivid, true)
	var edge_width := HOLD_TRACK_EDGE_WIDTH * rail_scale
	var body_width := HOLD_TRACK_BODY_WIDTH * rail_scale
	var core_width := HOLD_TRACK_CORE_WIDTH * rail_scale
	var edge_alpha := (0.62 if active else lerpf(0.48, 0.84, vivid)) * alpha
	var body_alpha := (0.42 if active else lerpf(0.34, 0.64, vivid)) * alpha
	var core_alpha := (0.32 if active else lerpf(0.40, 0.76, vivid)) * alpha
	if failed:
		body_color = body_color.lerp(COLOR_MISS, 0.45)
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
		Color(COLOR_NOTE_EDGE, (0.30 if active else 0.38) * alpha),
		HOLD_TRACK_TICKS
	)
	var cursor_pos := start_pos.lerp(end_pos, clampf(progress, 0.0, 1.0))
	if (active or progress >= 0.9999) and not failed:
		if (cursor_pos - start_pos).length_squared() > 0.001:
			_draw_hold_track_segment(
				start_pos,
				cursor_pos,
				edge_width + 2.0,
				body_width + 2.0,
				core_width + 1.0,
				Color(COLOR_NOTE_EDGE, 0.92 * alpha),
				Color(body_color, 0.96 * alpha),
				Color(1.0, 0.99, 1.0, 0.96 * alpha)
			)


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
	var tint := Color(COLOR_PINK_LIGHT, alpha * lerpf(0.18, 0.8, vivid))
	draw_dashed_line(a, b, tint, 2.5, 10.0)
	var mid := (a + b) * 0.5
	draw_colored_polygon(PackedVector2Array([mid + Vector2.UP * 7, mid + Vector2.RIGHT * 7,
		mid + Vector2.DOWN * 7, mid + Vector2.LEFT * 7]), tint)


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
	var hold_suffix := ""
	for note_v: Variant in notes:
		var note: Dictionary = note_v
		if String(note.get("pattern", "")) == "roll":
			return "F + J ROLL"
		if String(note.get("type", "")) == "hold":
			if note.get("pattern", "") == "lock":
				hold_suffix = " LOCK"
	var flags := _group_lane_flags(group)
	var keys: Array[String] = []
	for lane in Rules.LANE_COUNT:
		if flags[lane]:
			keys.append(String(Rules.LANE_KEYS[lane]))
	return " + ".join(keys) + hold_suffix


func _note_span_screens(note: Dictionary) -> int:
	if _session == null or _session.timeline == null:
		return 1
	var timeline: ScanTimeline = _session.timeline
	var start_time := float(note.get("time_sec", 0.0))
	var end_time := start_time + float(note.get("duration_sec", 0.0))
	var start_pass := int(note.get("pass_index", timeline.pass_index_for_time(start_time)))
	var end_pass := timeline.pass_index_for_time(maxf(start_time, end_time - 0.001))
	return maxi(1, end_pass - start_pass + 1)


func _upcoming_group_labels(
	after_group_index: int,
	limit: int,
	skip_roll_chain_index: int = -1
) -> Array[String]:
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
			if (
				skip_roll_chain_index >= 0
				and String(note.get("pattern", "")) == "roll"
				and int(note.get("roll_chain_index", -1)) == skip_roll_chain_index
			):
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


func _draw_hud(pulse: float) -> void:
	var gen: Dictionary = _chart.get("generation", {})
	var details := "%.1f BPM   /   %s   /   %s" % [
		float(_chart["scan"]["bpm"]), String(gen.get("difficulty", "mid")).to_upper(),
		String(gen.get("speed", "mid")).to_upper()]
	_skin.draw_header(String(_chart.get("title", "Untitled Track")), details,
		_session.million_score(), _session.accuracy(), _session.combo, pulse)
	var action := ""
	var following: Array[String] = []
	var transfer := _active_transfer_hint()
	if not _session.active_roll_chain().is_empty():
		action = "ROLL   KEEP F + J HELD"
	elif not transfer.is_empty():
		action = "RELEASE %s   /   HOLD %s" % [
			Rules.LANE_KEYS[int(transfer["from"])], Rules.LANE_KEYS[int(transfer["to"])]]
		following = _upcoming_group_labels(int(transfer.get("group_index", -1)), 5)
	else:
		var group := _next_pending_group()
		if not group.get("notes", []).is_empty():
			action = "NEXT   " + _format_group_keys(group)
			var skip_chain := -1
			for note: Dictionary in group["notes"]:
				if note.get("pattern", "") == "roll":
					skip_chain = int(note.get("roll_chain_index", -1))
					break
			following = _upcoming_group_labels(int(group.get("group_index", -1)), 5, skip_chain)
	_skin.draw_queue(action, following, not action.begins_with("NEXT"))
	var last: Dictionary = _session.last_judgment()
	var age := _song_time_sec - float(last.get("time_sec", -10.0))
	if not last.is_empty() and age <= 0.38:
		var grade := String(last["grade"])
		_skin.draw_judgment(grade.to_upper(), _timing_hint(last), _grade_color(grade), age)
	if _video != null and _screen == ScreenState.PLAYING:
		_draw_text(Vector2(380, 1054), _video.status, 16, COLOR_MISS)
	_skin.draw_transport(_song_time_sec, float(_chart["duration_sec"]), roundi(_offset_ms),
		"AUTOPLAY" if _autoplay != null else Settings.chart_seed_label(int(gen.get("seed", _seed))))


	if _practice.active:
		_draw_centered_text("PRACTICE   %d%%    %.0f - %.0f s" % [roundi(_audio.pitch_scale * 100), _practice.start, _practice.end], 945, 21, COLOR_GOLD)
		if _screen == ScreenState.COUNTDOWN:
			_draw_centered_text(_practice.previous, 760, 22, COLOR_GOLD)


func _draw_countdown_overlay() -> void:
	_skin.draw_countdown(_countdown_remaining, _backdrop.enabled)


func _draw_pause_overlay() -> void:
	draw_rect(Rect2(0.0, 0.0, 1920.0, 1080.0), Color(0.025, 0.01, 0.05, 0.78), true)
	_draw_panel(Rect2(535.0, 260.0, 850.0, 520.0), Color("#1b0b2b"), Color(1.0, 0.34, 0.69, 0.72), 32)
	if _practice.editing:
		_draw_practice_panel()
		return
	_draw_centered_text("PAUSED", 380.0, 64, COLOR_PINK_LIGHT)
	_draw_centered_text("ESC / P  RESUME       R  RESTART       Q  MENU (DIFFICULTY & SPEED)", 458.0, 24, COLOR_GOLD)
	_draw_centered_text("F = LEFT HALF     J = RIGHT HALF     /     TAP BALLS ON THE SCAN LINE", 512.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("MINT = LINE UP     PINK = LINE DOWN     /     LINKED BALLS = CHORD", 544.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("HOLD   RELEASE ON TAIL       /       LOCK   KEEP HELD UNTIL CLEAR", 576.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	if String(_session.roll_input_mode) == "hold_both":
		_draw_centered_text("ROLL: PRESS F + J ON THE HEAD AND KEEP BOTH HELD THROUGH THE CHARGE", 608.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	else:
		_draw_centered_text("ROLL: ALTERNATE F-J-F-J", 608.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("TRANSFER: GOLD FLOW — RELEASE SOURCE KEY ON TAIL + PRESS TARGET KEY", 636.0, 20, Color(1.0, 0.9, 0.95, 0.78))
	_draw_centered_text("T   PRACTICE SETTINGS          BACKSPACE   REPLAY LAST 10 SECONDS", 672.0, 18, Color(1.0, 0.86, 0.93, 0.6))
	_draw_centered_text("Score %07d    Combo %d    %.2f%%" % [int(_session.million_score()), int(_session.combo), float(_session.accuracy())], 720.0, 26, COLOR_CYAN)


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
		draw_circle(Vector2(960 + clampf(point.x, -150, 150) * 2, 590 + point.y * 48), 4, Color(SIDE_COLORS[int(point.y)], 0.72))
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
			Settings.chart_seed_label(int(result_generation.get("seed", _seed))),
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
		"SEED %s (%s)   /   %s   /   FOCUS %s   /   %s CONF %.2f" % [
			Settings.chart_seed_label(int(generation.get("seed", _seed))),
			String(generation.get("seed_profile", "")),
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
		var next_group := _next_pending_group()
		if not next_group.is_empty():
			start_index = int(next_group.get("group_index", 0))
		for group_index in range(start_index, mini(start_index + 6, _session_groups.size())):
			var group: Dictionary = _session_groups[group_index]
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
