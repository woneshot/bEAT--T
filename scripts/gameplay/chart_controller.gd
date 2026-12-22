extends Control

## Shared by both the DAW and the standalone test scene.
signal player_changed

const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Analyzer = preload("res://scripts/audio/audio_analyzer.gd")
const AdvancedAnalyzer = preload("res://scripts/audio/advanced_analyzer_bridge.gd")
const Intelligence = preload("res://scripts/audio/music_intelligence.gd")
const Pipeline = preload("res://scripts/audio/track_pipeline.gd")
const Generator = preload("res://scripts/gameplay/beatmap_generator.gd")
const ActiveScan = preload("res://scripts/ui/scan/active_scan.gd")
@onready var _scan: ActiveScan = $ActiveScan
@onready var _audio: AudioStreamPlayer = $Music
enum ScreenState { MENU, PLAYING, PAUSED, RESULT, COUNTDOWN }

var _screen := ScreenState.MENU
var _chart: Dictionary = {}
var _analysis: Dictionary = {}
var _session: RefCounted = null
var _error_message := ""
var _is_analyzing := false
var _loaded_track_path := ""
var _track_title := ""
var _track_artist := ""
var _difficulty := "low"
var _speed := "mid"
var _analysis_cache: Dictionary = {}
var _event_graph_cache: Dictionary = {}
var _skeleton_cache: Dictionary = {}
var _chart_cache: Dictionary = {}
var _calc_thread: Thread = null
var _calc_path := ""
var _calc_key := ""
var _calc_elapsed_sec := 0.0
var _audio_track_path := ""


func _exit_tree() -> void:
	if _calc_thread != null:
		_calc_thread.wait_to_finish()
		_calc_thread = null


func _selection_key() -> String:
	return "%s|%s|%s|g%d.%d|i%d|t%d.%d|%s|%s|%d" % [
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
		hash(_scan.geometry()),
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
		player_changed.emit()
		return false
	var key := _selection_key()
	if _chart_cache.has(key):
		_error_message = ""
		_restore_cached_selection()
		player_changed.emit()
		return true
	var overrides: Dictionary = {
		"scan_geometry": _scan.geometry(),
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
			player_changed.emit()
			return false
		_cache_chart(key, generated["chart"])
		_restore_cached_selection()
		player_changed.emit()
		return true
	_is_analyzing = true
	_calc_thread = Thread.new()
	var start_error := _calc_thread.start(_calculate_worker.bind(_calc_path, overrides))
	if start_error != OK:
		_calc_thread = null
		_is_analyzing = false
		_error_message = "Could not start background calculation (error %d)." % start_error
		player_changed.emit()
		return false
	player_changed.emit()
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
		player_changed.emit()
		return
	var analysis: Dictionary = result["analysis"]
	var chart: Dictionary = result["chart"]
	_cache_analysis(_calc_path, analysis)
	_cache_chart(_calc_key, chart)
	if _calc_key == _selection_key():
		_restore_cached_selection()
	player_changed.emit()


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
	player_changed.emit()


func _clear_session_cache() -> void:
	_scan.frame.clear()


func _poll_calculation(delta: float) -> void:
	_calc_elapsed_sec += delta
	if _calc_thread != null and not _calc_thread.is_alive():
		var result: Dictionary = _calc_thread.wait_to_finish()
		_calc_thread = null
		_finish_background_calculation(result)
