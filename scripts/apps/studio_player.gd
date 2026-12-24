extends "res://scripts/gameplay/performance.gd"

## Local presentation and shortcuts only. The standalone scene uses the same performance.
signal transport_changed
signal delivery_requested
signal stats_changed(seconds: int, score: int, accuracy: float, combo: int, rank: String)

const Project = preload("res://scripts/apps/artist_project.gd")
var _project: Project
var _active := false
var _second := -1
var _judged := -1


func _ready() -> void:
	$ActiveScan/Readouts.hide()
	_offset_ms = Settings.load_audio_offset_ms()
	%Resume.pressed.connect(_resume)
	%Retry.pressed.connect(_start_game)
	%Leave.pressed.connect(_go_to_menu)
	%Next.pressed.connect(delivery_requested.emit)
	player_changed.connect(_update_view)
	resized.connect(_fit_scan)
	get_window().focus_exited.connect(pause)
	set_process(false)


func prepare(project: Project) -> void:
	if in_session() or _is_analyzing or not project.available:
		return
	if _project != project:
		_chart = {}
	_project = project
	_loaded_track_path = project.track.path
	_track_title = project.track.title
	_track_artist = project.track.artist
	$Hud/Left/Track.text = _track_title
	$Hud/Left/Artist.text = _track_artist
	$Hud/Left/Mode.text = "%s  /  %s" % [Project.DIFFICULTY.to_upper(), Project.SPEED.to_upper()]
	results_path = project.results_path
	_difficulty = Project.DIFFICULTY
	_speed = Project.SPEED
	_start_calculation()


func preparing_or_loaded(project: Project) -> bool:
	return _project == project


func leave_result() -> void:
	if _screen == ScreenState.RESULT:
		_go_to_menu()


func show_delivery_error() -> void:
	%Summary.text = "Не удалось сохранить отправку. Попробуй ещё раз."


func offer_switch(title: String) -> void:
	%Leave.text = "К проекту" if title.is_empty() else "Открыть " + title


func set_active(active: bool) -> void:
	_active = active
	if not active:
		pause()


func in_session() -> bool:
	return _screen != ScreenState.MENU


func busy() -> bool:
	return _is_analyzing


func failed() -> bool:
	return not _error_message.is_empty()


func ready_to_play() -> bool:
	return not busy() and not failed() and not _chart.is_empty() and _audio.stream != null


func running() -> bool:
	return _screen in [ScreenState.COUNTDOWN, ScreenState.PLAYING]


func paused() -> bool:
	return _screen == ScreenState.PAUSED


func play() -> void:
	if not _active:
		return
	if running():
		pause()
	elif paused():
		_resume()
	elif ready_to_play():
		_start_game()


func pause() -> void:
	if running():
		_pause_game()
		_update_view()


func _resume() -> void:
	if _active and _screen == ScreenState.PAUSED:
		_resume_game()
		_update_view()


func _input(event: InputEvent) -> void:
	if not _active or not in_session() or not (event is InputEventKey) or event.echo:
		return
	var key := event as InputEventKey
	if running():
		_performance_key(key)
		if _screen == ScreenState.PAUSED:
			_update_view()
		if _event_lane(key) < 0 and not (_key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P)):
			return
	elif key.pressed and _key_matches(key, KEY_R):
		_start_game()
	elif key.pressed and _key_matches(key, KEY_Q):
		_go_to_menu()
	elif key.pressed and _screen == ScreenState.PAUSED and (_key_matches(key, KEY_ESCAPE) or _key_matches(key, KEY_P)):
		_resume()
	elif key.pressed and _screen == ScreenState.RESULT and _key_matches(key, KEY_ESCAPE):
		_go_to_menu()
	else:
		return
	get_viewport().set_input_as_handled()


func _fit_scan() -> void:
	# Keep the chart's reference geometry unchanged when the DAW is maximized.
	# The line's direction markers extend 24 px beyond each side.
	var bounds := _scan.field.get_rect().merge($ActiveScan/KeyJ.get_rect()).grow_individual(30, 6, 30, 6)
	var factor := minf(size.x / bounds.size.x, size.y / bounds.size.y)
	_scan.scale = Vector2.ONE * factor
	_scan.position = size * 0.5 - bounds.get_center() * factor
	%Feedback.position.y = _scan.position.y + $ActiveScan/KeyJ.position.y * factor
	%Feedback.size.y = $ActiveScan/KeyJ.size.y * factor
	var side_width := clampf((size.x - bounds.size.x * factor) * 0.5 - 22.0, 118.0, 196.0)
	$Hud/Left.offset_left = 12.0
	$Hud/Left.offset_right = 12.0 + side_width
	$Hud/Right.offset_left = -12.0 - side_width
	$Hud/Right.offset_right = -12.0


func _update_view() -> void:
	set_process(busy() or running())
	_scan.visible = running() or _screen == ScreenState.PAUSED
	%Hud.visible = running()
	%Overlay.visible = _screen in [ScreenState.PAUSED, ScreenState.RESULT]
	%Resume.visible = _screen == ScreenState.PAUSED
	%Next.hide()
	offer_switch("")
	%Countdown.visible = _screen == ScreenState.COUNTDOWN
	%Feedback.visible = running()
	if running():
		_second = -1
		_judged = -1
		_present()
	elif _screen == ScreenState.PAUSED:
		%Heading.text = "Пауза"
		%Summary.text = "Esc   Продолжить      R   Заново      Q   К проекту"
	elif _screen == ScreenState.RESULT:
		_show_result()
	transport_changed.emit()


func _show_result() -> void:
	var saved := bool(_last_result.get("ok", false))
	if saved:
		_project.refresh_record()
	%Next.visible = _project.can_deliver()
	%Heading.text = "%s    /    %s" % [_track_title, _session.rank()]
	%Summary.text = (
		"%d очков      %.2f%%      Макс. комбо  %d\n\n" % [
			_session.million_score(), _session.accuracy(), _session.max_combo]
		+ "Perfect  %d      Good  %d      Hit  %d      Miss  %d\n\n" % [
			_session.perfect_count, _session.good_count, _session.hit_count, _session.miss_count]
		+ ("Личный рекорд    " + _project.best if saved else "Не удалось сохранить результат")
	)
	_emit_stats()


func _process(delta: float) -> void:
	_anim_time += delta
	if busy():
		_poll_calculation(delta)
	elif running():
		_tick_performance(delta)
		if running():
			_present()


func _present() -> void:
	_scan.present(_song_time_sec, _anim_time, _lane_down, _lane_flash_until, true)
	%Countdown.visible = _screen == ScreenState.COUNTDOWN
	if %Countdown.visible:
		%Countdown.text = str(ceili(_countdown_remaining))
	var cue: Label = $ActiveScan/Readouts.current_cue()
	%Feedback.text = cue.text
	%Feedback.modulate = cue.modulate
	if _second != int(_song_time_sec) or _judged != _session.judged_notes:
		_emit_stats()


func _emit_stats() -> void:
	_second = int(_song_time_sec)
	_judged = _session.judged_notes
	var seconds: int = maxi(0, _second)
	var score: int = int(_session.million_score())
	var accuracy: float = float(_session.accuracy())
	var combo: int = int(_session.combo)
	var rank: String = String(_session.rank()) if _judged > 0 else "—"
	$Hud/Right/Time.text = "%02d:%02d" % [seconds / 60, seconds % 60]
	$Hud/Right/Rank.text = rank
	$Hud/Right/Score.text = "%d очков" % score
	$Hud/Right/Accuracy.text = "Точность %.2f%%" % accuracy
	$Hud/Right/Combo.text = "Комбо %d" % combo
	stats_changed.emit(seconds, score, accuracy, combo, rank)
