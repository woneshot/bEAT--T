extends "res://tests/run_order.gd"

var computer: Control
var desktop: Control
var studio: Control
var player: Control
var browser: Control
var mail: Control
var explorer: Control
var first_title := ""
var second_title := ""


func _start() -> void:
	computer = await _boot()
	desktop = computer.get_node("Screen/Desktop")
	studio = desktop._studio
	player = studio.get_node("%Player")
	browser = desktop._browser
	mail = browser.get_node("%Mail")
	explorer = desktop._explorer
	for project in studio._projects:
		project.results_path = _results
		if project.available:
			project.refresh_record()
	if studio._projects.size() > 0:
		first_title = String(studio._projects[0].track.get("title", ""))
	if studio._projects.size() > 1:
		second_title = String(studio._projects[1].track.get("title", ""))


func _restart() -> void:
	computer.queue_free()
	await process_frame
	await _start()


func _run() -> void:
	if OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		await process_frame
		await process_frame
	var profile := Profile.new(_path)
	profile.nickname = "Музыкант"
	profile.volume = 0
	_check(profile.save() == OK, "temporary profile")
	await _start()
	_check(studio._projects.size() == 2, "two local tracks create the two-order story")
	_check(
		String(studio._projects[0].track.get("path", "")).begins_with(TrackLibrary.local_dir)
		and String(studio._projects[1].track.get("path", "")).begins_with(TrackLibrary.local_dir),
		"artist orders use only local licensed tracks"
	)
	await _click(desktop.get_node("%Shortcuts/mail"), true)
	_check(mail.get_node("%List").get_child_count() == 1, "one initial order")
	browser.navigate("mail.local/order_voxel_revolution")
	await process_frame
	await process_frame
	await _capture("locked")
	_check(browser.get_node("%Missing").visible, "address cannot bypass order lock")
	_check(studio._projects[1].download() == ERR_UNAVAILABLE, "locked attachment")
	await _click(browser.get_node("%Back"))
	await _capture("back")
	_check(mail.get_node("%Messages").is_visible_in_tree(), "back from locked address")
	await _click(mail.get_node("%List/order_loopster"))
	_check(mail.get_node("%Reader").is_visible_in_tree(), "open Loopster")
	await _click(mail.get_node("%Attachment"))
	_check(studio._project.available, "download Loopster")
	await _click(mail.get_node("%Attachment"))
	_check(desktop.get_node("%Windows").active == "studio", "open studio")
	_check(studio._project.deliver() == ERR_UNAVAILABLE, "cannot submit unfinished track")
	if await _finish("loopster"):
		await _capture("first_result")
		_check(player.get_node("%Next").is_visible_in_tree(), "Next appears on first clear")
		computer.profile.nickname = ""
		await _click(player.get_node("%Next"))
		_check(computer.profile.delivered.is_empty() and player.in_session(), "failed save leaves result open")
		_check(not studio._projects[1].unlocked(), "failed save preserves lock")
		computer.profile.nickname = profile.nickname
		await _click(player.get_node("%Next"))
		_check(desktop.get_node("%Windows").active == "browser" and not player.in_session(), "Next opens browser")
		_check(mail.get_node("%Quoted").is_visible_in_tree() and mail.get_node("%Quoted").text.contains("бочки"), "outgoing message")
		_check(mail.get_node("%Body").text.contains("Саша"), "reply from artist")
		_check(not mail.get_node("%Scroll").get_v_scroll_bar().visible, "reply fits the default frame")
		_check(mail.get_node("%NextOrder").visible and mail.unread_count == 1, "next order unread")
		_check(desktop.get_node("%Shortcuts/mail").text == "Почта (1)", "badge refreshed")
		_check(studio._project.deliver() == ERR_UNAVAILABLE, "send only once")
		await _capture("reply")
		await _click(mail.get_node("%Sent"))
		_check(mail.get_node("%List").get_child_count() == 1, "one outgoing letter")
		await _click(mail.get_node("%List/sent_loopster"))
		_check(not mail.get_node("%AttachmentBox").visible and mail.unread, "sent mail has no download")
		await _click(mail.get_node("%Return"))
		_check(mail.get_node("%List/sent_loopster").is_visible_in_tree(), "return to sent")
		await _restart()
		await _second_order()
	computer.queue_free()
	await process_frame
	DirAccess.remove_absolute(_path)
	if FileAccess.file_exists(_results):
		DirAccess.remove_absolute(_results)
	print("STORY: %d checks, %d failures" % [_checks, _failures])
	TrackLibrary.local_dir = _original_local_dir
	quit(1 if _failures else 0)


func _second_order() -> void:
	_check(mail.unread and computer.profile.delivered == PackedStringArray(["loopster"]), "delivery and unread survive restart")
	await _click(desktop.get_node("%Shortcuts/mail"), true)
	_check(mail.get_node("%List").get_child_count() == 3, "original, reply and new order")
	await _capture("orders")
	await _click(mail.get_node("%List/reply_loopster"))
	await _click(mail.get_node("%NextOrder"))
	_check(not mail.unread and mail.get_node("%File").text.contains(second_title), "open next letter")
	await _click(mail.get_node("%Attachment"))
	_check(computer.profile.projects.size() == 2, "both projects downloaded")
	await _click(mail.get_node("%Attachment"))
	if not await _finish("voxel_revolution"):
		return
	await _click(player.get_node("%Leave"))
	_check(studio.get_node("%Send").is_visible_in_tree(), "can defer sending")
	await _restart()
	await _click(desktop.get_node("%Shortcuts/studio"), true)
	_check(studio.get_node("%Send").is_visible_in_tree(), "can submit existing result on reboot")
	await _click(studio.get_node("%Send"))
	_check(computer.profile.delivered.size() == 2 and not mail.unread, "second submission")
	_check(not mail.get_node("%NextOrder").visible, "no phantom third order")
	await _capture("second_reply")
	await _click(mail.get_node("%Return"))
	_check(mail.get_node("%List").get_child_count() == 4, "four inbox entries")
	await _click(mail.get_node("%Sent"))
	_check(mail.get_node("%List").get_child_count() == 2, "two outgoing messages")
	await _click(desktop.get_node("%Shortcuts/explorer"), true)
	_check(explorer.get_node("%Tracks/voxel_revolution").is_visible_in_tree(), "both projects in explorer")
	await _capture("two_projects")
	await _click(explorer.get_node("%Tracks/loopster"))
	if not await _finish("loopster"):
		return
	_check(not player.get_node("%Next").visible, "no story on replay")
	_check(player._last_result.record.attempts == 2, "replay saved against original chart")
	await _click(player.get_node("%Leave"))
	_check(not studio.get_node("%Send").visible, "no second send")
	await _click(studio.get_node("%Projects/voxel_revolution"))
	_check(player.ready_to_play() and player._chart.title == second_title, "restore cached second chart")
	await _capture("two_tracks")
	await _click(studio.get_node("%Play"))
	await _click(desktop.get_node("Taskbar/Row/Tasks/explorer"))
	await _click(explorer.get_node("%Tracks/loopster"))
	_check(player.paused() and player._chart.title == second_title, "switch protects active run")
	await _click(player.get_node("%Leave"))
	_check(player.ready_to_play() and player._chart.title == first_title, "confirmed switch")
	await _restart()
	_check(not mail.unread and computer.profile.delivered.size() == 2, "no duplicate mail on reboot")
	_check(ResultStore.load_data(_results).records.size() == 2, "independent records")


func _finish(id: String) -> bool:
	var deadline := Time.get_ticks_msec() + 60000
	while player.busy() and Time.get_ticks_msec() < deadline:
		await create_timer(0.05).timeout
	var ready: bool = player.ready_to_play() and player.results_path == _results and studio._project.id == id
	_check(ready, "prepared " + id)
	if not ready:
		return false
	_check(player._chart.audio == studio._project.track.path and player._audio_track_path == player._chart.audio, "matching audio and chart")
	print(id, " ", player._chart.notes.size(), " notes, ", player._chart.duration_sec, " s")
	await _click(studio.get_node("%Play"))
	_check(player.running(), "start " + id)
	deadline = Time.get_ticks_msec() + 8000
	while not player._audio.playing and Time.get_ticks_msec() < deadline:
		await process_frame
	if not player._audio.playing:
		_check(false, "playback timeout")
		return false
	await create_timer(1.2).timeout
	if id == "voxel_revolution":
		await _capture("voxel")
	player._audio.seek(player._chart.duration_sec - 0.6)
	deadline = Time.get_ticks_msec() + 5000
	while player.running() and Time.get_ticks_msec() < deadline:
		await process_frame
	await process_frame
	await process_frame
	var done: bool = player._last_result.get("ok", false)
	_check(done, "finish " + id)
	return done
