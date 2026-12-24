extends "res://tests/run_desktop.gd"

## Exercise the actual desktop controls and audio clock with an isolated profile.
var _results := _path + ".json"


func _key(code: Key, down := true) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	root.push_input(event, true)


func _tap(code: Key) -> void:
	_key(code)
	_key(code, false)


func _run() -> void:
	if OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		await process_frame
		await process_frame
	var old := Profile.new(_path)
	old.nickname = "Музыкант"
	old.volume = 0
	old.read_messages.append("hello")
	_check(old.save() == OK, "create previous profile")
	var computer := await _boot()
	var desktop := computer.get_node("Screen/Desktop")
	var studio: Control = desktop._studio
	var player := studio.get_node("%Player")
	var mail: Control = desktop._browser.get_node("%Mail")
	var explorer: Control = desktop._explorer
	var tasks := desktop.get_node("Taskbar/Row/Tasks")
	var windows := desktop.get_node("%Windows")
	var project = studio._project
	project.results_path = _results
	_check(
		not project.track.is_empty()
		and String(project.track.get("path", "")).begins_with(TrackLibrary.local_dir)
		and not String(project.track.get("license", "")).is_empty(),
		"first order uses an isolated local track"
	)
	_check(mail.unread, "previous welcome letter does not hide the order")
	await _click(desktop.get_node("%Shortcuts/studio"), true)
	await _click(studio.get_node("%ShowFolder"))
	_check(windows.active == "browser" and mail.get_node("%Messages").is_visible_in_tree(), "empty DAW leads to inbox")
	await _click(mail.get_node("%List/order_loopster"))
	_check(mail.get_node("%Subject").text.contains(String(project.track.title)), "order letter uses local track title")
	_check(not project.available and not explorer.get_node("%Tracks/loopster").visible, "reading does not download")
	await _capture("order")
	await _click(mail.get_node("%Attachment"))
	_check(project.available and explorer.get_node("%Tracks/loopster").visible, "same project available in explorer")
	_check(mail.get_node("%Attachment").text == "Открыть в DAW", "download becomes launch")
	await _click(mail.get_node("%Attachment"))
	_check(windows.active == "studio" and player.results_path == _results, "open order in DAW")
	var deadline := Time.get_ticks_msec() + 45000
	while player.busy() and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	_check(player.ready_to_play() and not studio.get_node("%Play").disabled, "analysis enables play")
	if player.ready_to_play() and player.results_path == _results:
		print(String(project.track.title), " ", player._chart.notes.size(), " notes, ", player._chart.duration_sec, " s")
		await _capture("ready")
		var normal_rect: Rect2 = windows.get_node("studio").get_rect()
		await _click(studio.get_node("%Play"))
		_check(player.running() and player.get_node("%Countdown").visible, "play inside DAW")
		if player.running():
			await _play_song(desktop, player, normal_rect)
		await _click(studio.get_node("%Explorer"))
		_check(windows.active == "explorer" and explorer.get_node("%Tracks/loopster/%Best").text != "—", "record in explorer")
		await _capture("downloaded")
		await _click(explorer.get_node("%Tracks/loopster"))
		_check(windows.active == "studio" and player.ready_to_play(), "project row reuses prepared chart")
		await _click(studio.get_node("%ShowFolder"))
		_check(player.running(), "central play button starts a new run")
		await _click(tasks.get_node("studio"))
		_check(not player.running(), "minimize pauses countdown")
	computer.queue_free()
	await process_frame
	computer = await _boot()
	desktop = computer.get_node("Screen/Desktop")
	_check(computer.profile.projects == PackedStringArray(["loopster"]), "one project after reboot")
	_check(not desktop._browser.get_node("%Mail").unread, "message stays read")
	_check(desktop._explorer.get_node("%Tracks/loopster").visible, "download survives reboot")
	desktop._studio._project.results_path = _results
	desktop._studio._project.refresh_record()
	_check(desktop._explorer.get_node("%Tracks/loopster/%Best").text != "—", "record survives reboot")
	computer.queue_free()
	await process_frame
	DirAccess.remove_absolute(_path)
	if FileAccess.file_exists(_results):
		DirAccess.remove_absolute(_results)
	print("ORDER: %d checks, %d failures" % [_checks, _failures])
	TrackLibrary.local_dir = _original_local_dir
	quit(1 if _failures else 0)


func _play_song(desktop: Control, player: Control, normal_rect: Rect2) -> void:
	var tasks := desktop.get_node("Taskbar/Row/Tasks")
	var frame := desktop.get_node("%Windows/studio")
	var music := player.get_node("Music") as AudioStreamPlayer
	var studio: Control = desktop._studio
	_tap(KEY_ESCAPE)
	await process_frame
	await process_frame
	_check(not player.running() and player.get_node("%Resume").is_visible_in_tree(), "pause countdown")
	await _click(player.get_node("%Resume"))
	_check(player.running(), "resume countdown")
	await _click(desktop.get_node("Taskbar/Row/Start"))
	_check(player.paused(), "start menu pauses performance")
	_tap(KEY_ESCAPE)
	_check(player.paused() and not desktop.get_node("Menu").visible, "Esc closes menu without unpausing")
	await _click(player.get_node("%Resume"))
	_check(player.running(), "resume from pause overlay")
	for code in [KEY_F, KEY_J]:
		_key(code)
		_check(player._lane_down == [code == KEY_F, code == KEY_J], "physical key selects correct side")
		_key(code, false)
	var deadline := Time.get_ticks_msec() + 15000
	for note in player._session.notes:
		if note.type != "tap":
			continue
		while player._song_time_sec < note.time_sec and Time.get_ticks_msec() < deadline:
			await process_frame
		_tap(KEY_F if note.lane == 0 else KEY_J)
		break
	_check(music.playing and player._song_time_sec > 0, "live MP3 clock")
	_check(player._session.million_score() > 0, "keyboard event scores on a real note")
	_check(frame.maximized, "DAW automatically maximizes for gameplay")
	_check(
		not studio.get_node("%Library").visible
		and not studio.get_node("%Rank").visible
		and not studio.get_node("%Toolbar").visible
		and player.get_node("Hud").visible,
		"gameplay hides side panels and shows compact HUD"
	)
	var field_rect := (player.get_node("ActiveScan/Field") as Control).get_global_rect()
	var hud_left_rect := (player.get_node("Hud/Left") as Control).get_global_rect()
	var hud_right_rect := (player.get_node("Hud/Right") as Control).get_global_rect()
	var reference_scale := Vector2(1280.0, 720.0) / root.get_visible_rect().size
	var field_physical := field_rect.size * reference_scale
	print("Field at 1280x720: %.1fx%.1f" % [field_physical.x, field_physical.y])
	_check(
		field_physical.x >= 800.0 and field_physical.y >= 467.0,
		"gameplay field is at least 800x467 physical pixels"
	)
	_check(
		not field_rect.intersects(hud_left_rect) and not field_rect.intersects(hud_right_rect),
		"gameplay field does not overlap the side HUD"
	)
	await _capture("playing")
	await _capture("maximized")
	await _click(tasks.get_node("browser"))
	_check(music.stream_paused and not player.running(), "switching apps pauses audio")
	await _click(tasks.get_node("studio"))
	_check(not player.running(), "restoring does not resume unexpectedly")
	await _capture("paused")
	_tap(KEY_ESCAPE)
	_check(player.running() and not music.stream_paused, "resume in place")
	if not OS.get_cmdline_user_args().has("--full"):
		music.seek(player._chart.duration_sec - 0.6)
	deadline = Time.get_ticks_msec() + (195000 if OS.get_cmdline_user_args().has("--full") else 5000)
	while player.running() and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(player._session.finished and not music.playing, "song ends within DAW")
	_check(player._last_result.get("ok", false) and FileAccess.file_exists(_results), "score saved")
	_check(player._last_result.get("record", {}).get("attempts") == 1, "one attempt")
	await process_frame
	await process_frame
	await _capture("result")
	await _click(player.get_node("%Retry"))
	_check(player.running() and player._session.judged_notes == 0, "retry clears judgments")
	_tap(KEY_P)
	await process_frame
	await process_frame
	await _click(player.get_node("%Leave"))
	_check(not player.in_session() and player.ready_to_play(), "back to prepared project")
	_check(
		not frame.maximized and frame.get_rect() == normal_rect,
		"leaving gameplay restores the previous DAW window"
	)
	_check(ResultStore.load_data(_results).records.size() == 1, "abort does not create another record")
