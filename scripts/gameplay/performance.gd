extends "res://scripts/gameplay/chart_controller.gd"

## The session, audio clock and lane input are independent of the window that hosts them.
signal playback_started

const Rules = preload("res://scripts/gameplay/game_rules.gd")
const SessionScript = preload("res://scripts/gameplay/game_session.gd")
const ResultStore = preload("res://scripts/gameplay/result_store.gd")
const Autoplay = preload("res://scripts/gameplay/autoplay.gd")
var _autoplay: Autoplay
const Practice = preload("res://scripts/gameplay/practice.gd")
var _practice := Practice.new()
var _auto_enabled := false
var _last_result: Dictionary = {}
var results_path := ResultStore.RESULTS_PATH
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
var _result_recorded := false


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
	if _is_analyzing or _chart.is_empty():
		return
	if _audio.stream == null and not _ensure_audio_stream():
		return
	_session = SessionScript.new(source)
	_autoplay = Autoplay.new(_session) if _auto_enabled else null
	_build_session_cache()
	_playback_start_sec = start_time
	_paused_song_time_sec = 0.0
	_countdown_remaining = 1.0 if _practice.active else Settings.START_COUNTDOWN_SECONDS
	_update_lead_in()
	_paused_countdown_remaining = 0.0
	_finish_timer = 0.0
	_result_recorded = false
	_last_result = {}
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	_screen = ScreenState.COUNTDOWN
	_audio.stop()
	_audio.stream_paused = false
	player_changed.emit()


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
	playback_started.emit()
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
		_last_result = ResultStore.record_result(_chart, _session, -1, results_path)
	for lane in Rules.LANE_COUNT:
		_lane_down[lane] = false
		_lane_flash_until[lane] = 0.0
	player_changed.emit()


func _go_to_menu() -> void:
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
	player_changed.emit()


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


func _performance_key(key: InputEventKey) -> void:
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


func _complete_section() -> void:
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


func _tick_performance(delta: float) -> void:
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
