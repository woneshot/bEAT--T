extends SceneTree

const Settings = preload("res://scripts/gameplay/game_settings.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	if condition:
		_passed += 1
	else:
		_failed += 1
		push_error("FAILED: " + label)


func _wait_for_calculation(main: Node, timeout_sec: float = 15.0) -> bool:
	var waited := 0.0
	while bool(main.get("_is_analyzing")) and waited < timeout_sec:
		await create_timer(0.05, true, false, true).timeout
		waited += 0.05
	return not bool(main.get("_is_analyzing"))


func _window_click(main: Node, point: Vector2) -> void:
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = point
		mouse.pressed = down
		main.call("_input", mouse)


func _test_studio(main: Node, stage: Node2D) -> void:
	var remaining: float = main._countdown_remaining
	_window_click(main, Vector2(1505, 50))
	_check(stage.minimized and main._screen == 2, "minimize pauses the countdown")
	_window_click(main, Vector2(400, 1050))
	_check(not stage.minimized and main._screen == 2, "taskbar restore stays paused")
	_window_click(main, Vector2(1534, 51))
	_check(stage.maximized and stage.window_transform * Vector2(960, 514) == Vector2(960, 514),
		"maximized window centers the play space")
	_window_click(main, Vector2(1866, 18))
	_check(not stage.maximized and stage.window_transform == Transform2D.IDENTITY, "restore window geometry")
	_window_click(main, Vector2(1565, 50))
	_check(main._closing_studio and main._session != null, "close requests confirmation")
	_window_click(main, Vector2(777, 657))
	_check(main._screen == 4 and main._countdown_remaining == remaining, "cancel close restores countdown")


func _test_performance_layers(stage: Node2D) -> void:
	var alloy := stage.get_node("Alloy") as Sprite2D
	stage.present(0.0, false)
	var origin := alloy.position
	stage.present(4.31, true)
	var drift := alloy.position - origin
	_check(drift.length() > 0 and drift.length() < 16, "alloy motion stays within overscan")
	var bounds := Rect2(alloy.position - alloy.texture.get_size() * alloy.scale / 2, alloy.texture.get_size() * alloy.scale)
	_check(bounds.encloses(Rect2(0, 0, 1920, 1080)), "wallpaper covers the play screen")
	stage.present(10.0, false)
	_check(alloy.position == origin, "F2 freezes the wallpaper")


func _run() -> void:
	_check(TrackLibrary.local_dir == TrackLibrary.LOCAL_DIR, "app flow starts with default local_dir")
	var main_scene := load("res://scenes/main/main.tscn") as PackedScene
	var main := main_scene.instantiate()
	root.add_child(main)
	await process_frame
	await process_frame
	var audio := main.get("_audio") as AudioStreamPlayer
	var hub := main.get_node_or_null("Hub") as Control
	var saved_path := String(main.get("_loaded_track_path"))
	var test_fixture_path := "res://assets/audio/fixtures/beat_regular.mp3"
	var menu_tracks: Array = main.get("_menu_tracks")
	var expected: String = ""
	if not menu_tracks.is_empty():
		expected = (
			Settings.LOCAL_SNAKE_EYES_AUDIO
			if TrackLibrary.index_of_path(menu_tracks, Settings.LOCAL_SNAKE_EYES_AUDIO) >= 0
			else String(menu_tracks[0].path)
		)
		main._select_track_index(TrackLibrary.index_of_path(menu_tracks, expected))
	var loaded_path := String(main.get("_loaded_track_path"))
	_check(int(main.get("_screen")) == 0, "app opens on the menu")
	_check(not bool(main.get("_is_analyzing")), "startup does not run heavy analysis")
	_check(main.get("_calc_thread") == null, "startup does not spawn a calculation thread")
	_check((main.get("_chart") as Dictionary).is_empty(), "startup menu has no auto-calculated chart")
	_check(audio != null and audio.stream == null and not audio.playing, "startup menu does not preload an audio stream")
	_check(main.get("_session") == null, "menu keeps the game session cleared before PLAY")
	var local_files := TrackLibrary.local_files()
	_check(menu_tracks.size() == local_files.size(), "menu exposes only local tracks (%d)" % menu_tracks.size())
	var local_only := true
	for entry_v: Variant in menu_tracks:
		var entry: Dictionary = entry_v
		var path := String(entry.get("path", ""))
		if not path.begins_with("res://assets/audio/local/") or path.contains("/validation/"):
			local_only = false
		if String(entry.get("license", "")) != TrackLibrary.LOCAL_LICENSE:
			local_only = false
	_check(local_only, "menu never falls back to bundled or open audio")
	if not menu_tracks.is_empty():
		_check(loaded_path == expected, "preferred local track is selected by default")
	else:
		_check(
			loaded_path.is_empty() and not String(main.get("_error_message")).is_empty(),
			"missing local tracks produce an error without a fallback"
		)
		main.call("_select_custom_track_file", test_fixture_path)
		loaded_path = String(main.get("_loaded_track_path"))
	_check(hub != null and hub.visible, "main scene instances the editable Hub control")
	if hub != null:
		var hub_title := hub.get_node("%TrackTitleLabel") as Label
		var track_list := hub.get_node("%TrackList") as ItemList
		_check(
			hub_title != null and not hub_title.text.is_empty(),
			"Hub shows the selected track title"
		)
		_check(
			track_list != null and track_list.item_count == menu_tracks.size(),
			"Hub library lists every available local track"
		)
		_check(
			(hub.get_node("%PlayPage") as Control).visible
			and not (hub.get_node("%LibraryPage") as Control).visible
			and not (hub.get_node("%SettingsPage") as Control).visible,
			"Hub opens on the PLAY page"
		)
		(hub.get_node("%NavLibraryButton") as Button).pressed.emit()
		_check(
			(hub.get_node("%LibraryPage") as Control).visible
			and not (hub.get_node("%PlayPage") as Control).visible,
			"Hub switches between PLAY and LIBRARY pages"
		)
		(hub.get_node("%NavPlayButton") as Button).pressed.emit()
		_check(
			(hub.get_node("%PlayButton") as Button).disabled,
			"Hub disables PLAY until the level is calculated"
		)
		_check(
			(hub.get_node("%CalculateButton") as Button).text.contains("CALCULATE"),
			"Hub exposes a real CALCULATE button"
		)
	var backdrop := main.get_node("ParallaxBackdrop") as CanvasLayer
	var stage := main.get_node("LiveStage") as Node2D
	_check(not stage.visible, "performance layers stay hidden in the Hub")
	_check(backdrop != null, "main scene instances the editable parallax backdrop scene")
	var sky: CanvasItem = null
	var frame: Control = null
	var far_layer: Parallax2D = null
	var mid_layer: Parallax2D = null
	var near_layer: Parallax2D = null
	var sparkle_layer: Parallax2D = null
	if backdrop != null:
		sky = backdrop.get_node_or_null("Sky") as CanvasItem
		frame = backdrop.get_node_or_null("Frame") as Control
		far_layer = backdrop.get_node_or_null("FarLayer") as Parallax2D
		mid_layer = backdrop.get_node_or_null("MidLayer") as Parallax2D
		near_layer = backdrop.get_node_or_null("NearLayer") as Parallax2D
		sparkle_layer = backdrop.get_node_or_null("SparkleLayer") as Parallax2D
	_check(
		sky != null and frame != null and far_layer != null and mid_layer != null
		and near_layer != null and sparkle_layer != null,
		"backdrop uses real Sky/Frame controls and Parallax2D layers"
	)
	if backdrop != null:
		var hearts := backdrop.get_node_or_null("MidLayer/Hearts")
		var equalizer_left := backdrop.get_node_or_null("EqualizerLayer/EqualizerLeft")
		_check(
			backdrop.get_node_or_null("MidLayer/CardLeft") != null
			and backdrop.get_node_or_null("MidLayer/CardRight") != null
			and hearts != null and hearts.get_child_count() == 6,
			"backdrop cards and hearts are editable scene nodes"
		)
		_check(
			equalizer_left != null and equalizer_left.get_child_count() == 7,
			"backdrop equalizer bars are editable Control nodes"
		)
		backdrop.call("_process", 0.1)
		_check(
			far_layer.scroll_offset.length() > 0.0 and mid_layer.scroll_offset.length() > 0.0,
			"backdrop depth layers animate through Parallax2D scroll offsets"
		)
	var parallax_before := bool(backdrop.get("enabled")) if backdrop != null else false
	var f2_toggle := InputEventKey.new()
	f2_toggle.keycode = KEY_F2
	f2_toggle.pressed = true
	main.call("_input", f2_toggle)
	_check(
		backdrop != null and bool(backdrop.get("enabled")) != parallax_before,
		"F2 toggles the parallax backdrop"
	)
	_check(
		far_layer != null and far_layer.visible == bool(backdrop.get("enabled"))
		and sky != null and sky.visible and frame != null and frame.visible,
		"F2 hides only decorative layers while preserving the sky and frame"
	)
	main.call("_input", f2_toggle)
	_check(
		backdrop != null and bool(backdrop.get("enabled")) == parallax_before,
		"F2 restores the parallax backdrop"
	)
	if hub != null:
		(hub.get_node("%NavSettingsButton") as Button).pressed.emit()
		var parallax_button := hub.get_node("%ParallaxToggleButton") as Button
		parallax_button.pressed.emit()
		_check(
			backdrop != null and bool(backdrop.get("enabled")) != parallax_before
			and parallax_button.button_pressed == bool(backdrop.get("enabled")),
			"Hub settings button toggles the parallax backdrop"
		)
		parallax_button.pressed.emit()
		_check(
			backdrop != null and bool(backdrop.get("enabled")) == parallax_before,
			"Hub settings button restores the parallax backdrop"
		)
		(hub.get_node("%NavPlayButton") as Button).pressed.emit()
	main.call("_start_game")
	_check(int(main.get("_screen")) == 0, "PLAY is ignored until a level is calculated")

	main.call("_apply_play_options", "mid", "mid", false)
	_check(main.get("_difficulty") == "low" and main.get("_speed") == "mid", "Migrate difficulty independently of speed")
	_check(main.get_node("Hub").find_child("DifficultyMidButton") == null, "One combined entry difficulty")
	if hub != null:
		var option_before := int(main.get("_option_row"))
		var tab_key := InputEventKey.new()
		tab_key.keycode = KEY_TAB
		tab_key.pressed = true
		main.call("_input", tab_key)
		_check(
			int(main.get("_option_row")) == (option_before + 1) % 3
			and (hub.get_node("%FocusHintLabel") as Label).text.contains(
				["TRACK", "DIFFICULTY", "SCAN SPEED"][int(main.get("_option_row"))]
			),
			"TAB updates Hub keyboard focus row"
		)
		main.call("_apply_play_options", "mid", "mid", false)
	_check(
		(main.get("_chart") as Dictionary).is_empty() and not bool(main.get("_is_analyzing")),
		"changing options does not auto-calculate"
	)
	var calculate_button: Button = null
	if hub != null:
		calculate_button = hub.get_node("%CalculateButton") as Button
	_check(calculate_button != null and not calculate_button.disabled, "Hub CALCULATE button is enabled")
	if calculate_button != null:
		calculate_button.pressed.emit()
	_check(
		bool(main.get("_is_analyzing")) and String(main.get("_calc_path")) == loaded_path,
		"CALCULATE button starts background calculation for the selected track"
	)
	var calc_finished: bool = await _wait_for_calculation(main)
	_check(calc_finished, "background calculation completes without blocking the menu")
	if hub != null:
		_check(
			not (hub.get_node("%CalcOverlay") as Control).visible,
			"Hub hides the calculation overlay after completion"
		)
		_check(
			not (hub.get_node("%PlayButton") as Button).disabled,
			"Hub enables PLAY after the level is ready"
		)
	var chart: Dictionary = main.get("_chart")
	_check(not chart.is_empty(), "calculated track produces a chart")
	_check(audio != null and audio.stream != null, "calculated track attaches an audio stream")
	_check(audio != null and audio.stream is AudioStreamMP3, "calculated track is a decoded MP3 stream")
	_check(
		audio != null and audio.stream.get_length() > (100.0 if loaded_path == Settings.LOCAL_SNAKE_EYES_AUDIO else 0.0),
		"calculated MP3 is a full-length track"
	)
	_check(not (main.get("_chart_cache") as Dictionary).is_empty(), "calculated chart is stored in the cache")
	_check(not (main.get("_analysis_cache") as Dictionary).is_empty(), "audio analysis is stored in the cache")
	if loaded_path == Settings.LOCAL_SNAKE_EYES_AUDIO:
		_check(String(chart.get("title", "")) == Settings.SNAKE_EYES_TITLE, "Snake Eyes title is displayed")
		var snake_bpm := float(chart.get("scan", {}).get("bpm", 0.0))
		_check(absf(snake_bpm - 87.0) < 0.6, "Snake Eyes tempo is locked near 87 BPM (%.2f)" % snake_bpm)
		var intro_notes := 0
		var breakdown_notes := 0
		for note_v: Variant in chart.get("notes", []):
			var note: Dictionary = note_v
			var note_time := float(note["time_sec"])
			if note_time < 3.0:
				intro_notes += 1
			if note_time >= 108.0 and note_time <= 132.0:
				breakdown_notes += 1
		_check(intro_notes > 0, "Snake Eyes opens on the audible intro (%d)" % intro_notes)
		_check(breakdown_notes > 0, "Snake Eyes breakdown has notes (%d)" % breakdown_notes)
	else:
		_check(int(chart.get("stats", {}).get("note_count", 0)) > 0, "default calculated chart has notes")
	_check(int(main.get("_screen")) == 0, "app stays on the menu after calculation")
	_check(main.get("_session") == null, "menu keeps the game session cleared before PLAY")
	_check(audio != null and not audio.playing, "calculated track waits in the menu until PLAY")

	main.call("_start_game")
	_check(int(main.get("_screen")) == 4, "PLAY starts the 3-second countdown")
	_check(hub == null or not hub.visible, "Hub hides when gameplay starts")
	var countdown_initial := float(main.get("_countdown_remaining"))
	_check(is_equal_approx(float(main.get("_song_time_sec")), -countdown_initial), "pre-roll begins before audio zero")
	main.call("_pause_game")
	main.call("_resume_game")
	_check(int(main.get("_screen")) == 4 and is_equal_approx(float(main.call("_sync_song_clock")), -countdown_initial),
		"pausing preserves the approach clock")
	_check(countdown_initial > 2.5 and countdown_initial <= 3.001, "countdown starts at 3 seconds (%.2f)" % countdown_initial)
	_check(main.get("_session") != null, "game session is created on PLAY")
	var scan_scene = main.get_node("ActiveScan")
	var scan_view = scan_scene.frame
	_check(scan_scene.visible and not scan_scene.get_node("Field/PreviewGlass").visible, "Player uses live glass")
	_check(scan_view.session == main._session and scan_view.field_size == scan_scene.field.size, "Shared scan display geometry")
	_check(main.get_node("Music") == audio and main.get_node("TrackPicker").filters.size() == 3, "Scene owns audio and format picker")
	var obstacles: Array[Vector2] = [Vector2(300, 0), Vector2(208, 0)]
	var shifted := float(scan_view.Layout.new().free_x(300.0, obstacles))
	_check(shifted == 392.0, "overlapping heads move to nearest free slot in same half")
	_check(scan_view.Layout.new().free_x(450.0, obstacles) == 450.0, "clear heads keep authored position")
	_check(scan_scene.get_node("Readouts").timing_hint({"grade": "good", "delta_ms": -61.0}) == "   EARLY 61 ms", "early feedback")
	_check(scan_scene.get_node("Readouts").timing_hint({"grade": "hit", "delta_ms": 100.0}) == "   LATE 100 ms", "late feedback")
	_check(scan_scene.get_node("Readouts").timing_hint({"grade": "good", "delta_ms": 0.0}) == "", "no false timing for automatic judgments")
	var test_lock := {"time_sec": 0.5, "duration_sec": 2.0, "pattern": "lock"}
	for t: float in [0.25, 0.5, 1.0, 1.5, 2.5, 2.8]:
		main._song_time_sec = t
		main._present_field()
		_check(is_equal_approx(scan_view.lock_progress(test_lock), clampf((t - 0.5) * 0.5, 0.0, 1.0)),
			"lock progress follows audio over every reversal")
	main._update_lead_in()
	main._present_field()
	var cached_groups: Array = scan_view.session_groups
	var cached_notes: Dictionary = scan_view.note_by_id
	var active_session: RefCounted = main.get("_session")
	_check(not backdrop.visible and not backdrop.is_processing(), "menu artwork sleeps during gameplay")
	_check(stage.visible, "live stage appears at countdown")
	_test_performance_layers(stage)
	_test_studio(main, stage)
	var heads_inside := true
	var scan_aligned := true
	for note: Dictionary in active_session.notes:
		var pos: Vector2 = scan_view.note_screen_position(note, active_session.timeline)
		var y: float = active_session.timeline.line_y(note.time_sec, scan_view.top, scan_view.bottom)
		heads_inside = heads_inside and scan_view.rect.grow(-scan_view.radius).has_point(pos)
		scan_aligned = scan_aligned and is_equal_approx(pos.y, y)
	_check(heads_inside, "full-size note heads fit inside the stage even near turns")
	_check(scan_aligned, "scan passes through each note center at its scheduled time")
	_check(
		not cached_groups.is_empty() and cached_notes.size() == active_session.notes.size(),
		"play start precomputes note and HUD group caches"
	)
	var cached_next: Dictionary = scan_view.next_pending_group()
	_check(
		int(cached_next.get("group_index", -1)) >= 0 and not (cached_next.get("notes", []) as Array).is_empty(),
		"cached HUD queue finds the next pending group"
	)
	_check(audio != null and not audio.playing, "audio waits for the countdown to finish")
	var prepared_key := InputEventKey.new()
	prepared_key.physical_keycode = KEY_J
	prepared_key.pressed = true
	main.call("_input", prepared_key)
	_check(main.get("_lane_down")[1] and active_session.last_judgment().is_empty(),
		"countdown remembers a held J without scoring")
	await create_timer(0.30, true, false, true).timeout
	_check(
		int(main.get("_screen")) == 4 and float(main.get("_countdown_remaining")) < countdown_initial - 0.1,
		"countdown runs before playback"
	)
	var countdown_guard := 0
	while int(main.get("_screen")) == 4 and countdown_guard < 120:
		await create_timer(0.05, true, false, true).timeout
		countdown_guard += 1
	_check(int(main.get("_screen")) == 1, "gameplay starts after the countdown")
	_check(main.get("_lane_down")[1], "key held through countdown is still down at playback")
	prepared_key.pressed = false
	main.call("_input", prepared_key)
	_check(audio != null and audio.playing, "Snake Eyes/default MP3 starts after the countdown")

	await create_timer(0.35, true, false, true).timeout
	var started_time := float(main.get("_song_time_sec"))
	await create_timer(0.35, true, false, true).timeout
	var progressed_time := float(main.get("_song_time_sec"))
	var session_after_start: Variant = main.get("_session")
	_check(audio != null and audio.playing, "Snake Eyes/default MP3 keeps playing")
	_check(
		progressed_time > started_time + 0.15 and progressed_time < 1.5,
		"audio clock advances after start (%.3f -> %.3f)" % [started_time, progressed_time]
	)
	_check(session_after_start != null, "game session stays active in play")

	# Layout-independent input: physical F/J keys and Cyrillic unicode fallback.
	var ru_f := InputEventKey.new()
	ru_f.physical_keycode = KEY_F
	ru_f.unicode = 0x0430
	ru_f.pressed = true
	main.call("_input", ru_f)
	_check(bool((main.get("_lane_down") as Array)[0]), "physical F works with a Cyrillic layout")
	var ru_f_up := InputEventKey.new()
	ru_f_up.physical_keycode = KEY_F
	ru_f_up.unicode = 0x0430
	ru_f_up.pressed = false
	main.call("_input", ru_f_up)
	_check(not bool((main.get("_lane_down") as Array)[0]), "physical F releases with a Cyrillic layout")
	var ru_j := InputEventKey.new()
	ru_j.physical_keycode = KEY_J
	ru_j.unicode = 0x043E
	ru_j.pressed = true
	main.call("_input", ru_j)
	_check(bool((main.get("_lane_down") as Array)[1]), "physical J works with a Cyrillic layout")
	var ru_j_up := InputEventKey.new()
	ru_j_up.physical_keycode = KEY_J
	ru_j_up.unicode = 0x043E
	ru_j_up.pressed = false
	main.call("_input", ru_j_up)
	_check(not bool((main.get("_lane_down") as Array)[1]), "physical J releases with a Cyrillic layout")

	# P under a Cyrillic layout pauses by its physical key; Escape resumes.
	var ru_p := InputEventKey.new()
	ru_p.physical_keycode = KEY_P
	ru_p.pressed = true
	main.call("_input", ru_p)
	_check(int(main.get("_screen")) == 2, "P pauses gameplay regardless of keyboard layout")
	var resume_esc := InputEventKey.new()
	resume_esc.keycode = KEY_ESCAPE
	resume_esc.pressed = true
	main.call("_input", resume_esc)
	_check(int(main.get("_screen")) == 1, "Escape resumes from pause")

	main.call("_pause_game")
	var paused_time := float(main.get("_song_time_sec"))
	await create_timer(0.30, true, false, true).timeout
	_check(is_equal_approx(float(main.get("_song_time_sec")), paused_time), "pause freezes the audio clock")
	main.call("_resume_game")
	await create_timer(0.30, true, false, true).timeout
	var resumed_time := float(main.get("_song_time_sec"))
	_check(resumed_time > paused_time + 0.12 and resumed_time < paused_time + 0.75, "resume continues without a clock jump")

	var fixture_path := "res://assets/audio/fixtures/beat_regular.mp3"
	var selected_fixture: bool = bool(main.call("_select_custom_track_file", fixture_path))
	_check(selected_fixture, "MP3 file can be selected through app pipeline")
	_check(
		(main.get("_chart") as Dictionary).is_empty() and not bool(main.get("_is_analyzing")),
		"selecting a custom MP3 does not auto-calculate"
	)
	_check(int(main.get("_screen")) == 0, "custom track selection returns to menu")
	main.call("_apply_play_options", "mid", "mid", false)
	main.call("_start_calculation")
	_check(bool(main.get("_is_analyzing")), "CALCULATE starts background analysis for the fixture MP3")
	var fixture_calc_done: bool = await _wait_for_calculation(main)
	_check(fixture_calc_done, "fixture MP3 background calculation completes")
	_check((main.get("_analysis_cache") as Dictionary).has(fixture_path), "fixture analysis is cached by track path")
	var fixture_chart: Dictionary = main.get("_chart")
	audio = main.get("_audio") as AudioStreamPlayer
	var fixture_notes := int(fixture_chart.get("stats", {}).get("note_count", 0))
	_check(fixture_notes >= 24 and fixture_notes <= 44 and absf(fixture_chart.notes[0].time_sec - 0.274) < 0.05, "loaded MP3 produces its own generated chart (%d notes)" % fixture_notes)
	_check(audio != null and audio.stream != null, "calculated fixture attaches an audio stream")
	var zero_chart: Dictionary = fixture_chart.duplicate(true)
	zero_chart.notes[0].time_sec = 0.0
	zero_chart.notes[0].type = "tap"
	zero_chart.notes[0].duration_sec = 0.0
	main._prepare_play(zero_chart, 0.0)
	var early := InputEventKey.new()
	early.physical_keycode = KEY_F if zero_chart.notes[0].lane == 0 else KEY_J
	early.pressed = true
	main._input(early)
	_check(main._session.judged_notes == 0, "a premature countdown press scores nothing")
	early.pressed = false
	main._input(early)
	main._countdown_remaining = 0.055
	main._update_lead_in()
	early.pressed = true
	main._input(early)
	_check(main._session.perfect_count == 1 and not audio.playing, "a time-zero attack accepts the early side of the timing window")
	early.pressed = false
	main._input(early)
	main._begin_playback()
	_check(main._song_time_sec == 0.0 and main._session.judged_notes == 1, "zero starts without a second judgment or a shifted seek")
	main.call("_start_game")
	_check(int(main.get("_screen")) == 4, "calculated fixture starts a countdown before playback")
	var fixture_guard := 0
	while int(main.get("_screen")) == 4 and fixture_guard < 120:
		await create_timer(0.05, true, false, true).timeout
		fixture_guard += 1
	await create_timer(0.30, true, false, true).timeout
	var fixture_time_a := float(main.get("_song_time_sec"))
	await create_timer(0.25, true, false, true).timeout
	var fixture_time_b := float(main.get("_song_time_sec"))
	_check(audio != null and audio.playing, "calculated fixture starts playback after the countdown")
	_check(
		fixture_time_b > fixture_time_a + 0.08 and fixture_time_b < 1.5,
		"fixture MP3 clock advances (%.3f -> %.3f)" % [fixture_time_a, fixture_time_b]
	)

	main._pause_game()
	var setup := InputEventKey.new()
	setup.pressed = true
	setup.keycode = KEY_T
	main._input(setup)
	_check(main._practice.editing, "practice controls open from pause")
	main._practice.start = 4.0
	main._practice.end = 9.0
	main._practice.speed = 75
	setup.keycode = KEY_ENTER
	main._input(setup)
	_check(main._practice.active and audio.pitch_scale == 0.75, "training speed applied")
	_check(main._session.total_notes > 0 and main._session.total_notes < fixture_notes, "practice selects a subset")
	main._begin_playback()
	await create_timer(0.25).timeout
	_check(main._song_time_sec > 3.2 and main._song_time_sec < 4.0, "practice seeks with lead-in")
	var first_session: RefCounted = main._session
	main._complete_section()
	_check(main._session != first_session and main._screen == 4 and not main._result_recorded, "loop starts clean without ranking")
	main._begin_playback()
	main._practice.loop = false
	main._complete_section()
	_check(main._screen == 2 and main._practice.editing, "one-shot training opens report")
	var auto_check := hub.get_node("%AutoplayCheck") as CheckBox
	var record_check := hub.get_node("%RecordCheck") as CheckBox
	_check(not auto_check.button_pressed and not record_check.button_pressed, "manual and private by default")
	auto_check.button_pressed = true
	main._start_game()
	main._advance_play(float(fixture_chart.duration_sec))
	main._finish_game()
	_check(main._session.million_score() == 1000000 and main._screen == 3, "autoplay reaches results across skipped frames")
	_check(not main._result_recorded and not record_check.button_pressed, "autoplay is unranked and recording is independent")
	auto_check.button_pressed = false
	main.call("_go_to_menu")
	_check(audio.pitch_scale == 1.0 and not main._practice.active, "leaving practice restores normal speed")
	_check(main.get("_session") == null, "menu transition clears active session")
	_check(audio != null and not audio.playing, "menu transition stops playback")
	_check(hub == null or hub.visible, "Hub returns when gameplay exits to menu")
	_check(backdrop.visible and backdrop.is_processing() == parallax_before, "menu background restored after gameplay")
	_check(not stage.visible, "live stage is hidden on return to Hub")

	var cache_size_before_low: int = (main.get("_chart_cache") as Dictionary).size()
	main.call("_apply_play_options", "low", "extra", false)
	_check(
		String(main.get("_difficulty")) == "low" and String(main.get("_speed")) == "extra",
		"the fastest scan remains available on Low"
	)
	_check(
		(main.get("_chart") as Dictionary).is_empty() and not bool(main.get("_is_analyzing")),
		"changing difficulty/speed does not auto-calculate"
	)
	main.call("_start_calculation")
	_check(not bool(main.get("_is_analyzing")), "cached analysis builds a new chart without another thread")
	var low_chart: Dictionary = main.get("_chart")
	_check(
		String(low_chart.get("generation", {}).get("difficulty", "")) == "low",
		"CALCULATE builds the requested low chart from cached analysis"
	)
	_check((main.get("_chart_cache") as Dictionary).size() > cache_size_before_low, "calculated chart is cached by track/difficulty/speed")
	var cache_size_after_low: int = (main.get("_chart_cache") as Dictionary).size()
	main.call("_apply_play_options", "mid", "mid", false)
	_check(
		String((main.get("_chart") as Dictionary).get("generation", {}).get("difficulty", "")) == "low",
		"legacy Mid restores the Low chart without another calculation"
	)
	_check(
		not bool(main.get("_is_analyzing")) and (main.get("_chart_cache") as Dictionary).size() == cache_size_after_low,
		"cached restore does not rebuild the chart or add cache entries"
	)

	var target_index := menu_tracks.size() - 1
	var target_path := (
		String((menu_tracks[target_index] as Dictionary).get("path", ""))
		if target_index >= 0
		else test_fixture_path
	)
	if target_index >= 0:
		main.call("_select_track_index", target_index)
	else:
		main.call("_select_custom_track_file", target_path)
	_check(String(main.get("_loaded_track_path")) == target_path, "track selector selects a library track without analyzing")
	_check(
		(main.get("_chart") as Dictionary).is_empty() and not bool(main.get("_is_analyzing")),
		"selecting an uncalculated track does not auto-analyze"
	)
	_check(not String(main.get("_track_genre")).is_empty(), "selected library track exposes genre metadata")
	main.call("_start_calculation")
	_check(bool(main.get("_is_analyzing")), "CALCULATE starts background analysis for a new library track")
	var library_done: bool = await _wait_for_calculation(main)
	_check(library_done, "library track background calculation completes")
	var selected_chart: Dictionary = main.get("_chart")
	_check(
		not selected_chart.is_empty() and bool(selected_chart.get("scan", {}).has("bpm")),
		"selected library track produces a playable chart after CALCULATE"
	)
	var selected_audio := main.get("_audio") as AudioStreamPlayer
	_check(selected_audio != null and selected_audio.stream != null, "selected library track attaches an audio stream after CALCULATE")

	main._load_default_track()
	if target_index >= 0:
		_check(main._loaded_track_path == target_path, "last local selection persists")
		main._select_track_index(TrackLibrary.index_of_path(main._menu_tracks, saved_path))
	else:
		_check(
			main._loaded_track_path.is_empty() and not String(main.get("_error_message")).is_empty(),
			"empty local library reports an error on reload"
		)
	_check(TrackLibrary.local_dir == TrackLibrary.LOCAL_DIR, "app flow does not leak local_dir")
	if _failed == 0:
		print("APP FLOW PASSED (%d checks)" % _passed)
		quit(0)
	else:
		push_error("APP FLOW FAILED (%d failed, %d passed)" % [_failed, _passed])
		quit(1)
