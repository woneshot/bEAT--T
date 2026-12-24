extends SceneTree

const Computer := preload("res://scenes/system/computer.tscn")
const Profile = preload("res://scripts/system/profile.gd")
const TrackLibrary = preload("res://scripts/audio/track_library.gd")
const TEST_LOCAL_DIR := "res://assets/audio/fixtures/"

var _path := "user://test_desktop_%s_%s.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failures := 0
var _shutdown := false
var _original_local_dir := TrackLibrary.LOCAL_DIR


func _initialize() -> void:
	_original_local_dir = TrackLibrary.local_dir
	TrackLibrary.local_dir = TEST_LOCAL_DIR
	_run.call_deferred()


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(message)


func _capture(label: String) -> void:
	if OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var file := OS.get_environment("TEMP").path_join("xp_" + label + ".png")
		root.get_texture().get_image().save_png(file)
		print(file)


func _button(point: Vector2, down: bool, twice := false) -> void:
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = MOUSE_BUTTON_LEFT
	event.pressed = down
	event.double_click = twice
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	root.push_input(event, true)


func _click(control: Control, twice := false) -> void:
	var point := control.get_global_rect().get_center()
	_button(point, true, twice)
	_button(point, false)
	await process_frame
	await process_frame


func _drag(control: Control, delta: Vector2) -> void:
	var point := control.get_global_rect().get_center()
	_button(point, true)
	var event := InputEventMouseMotion.new()
	event.position = point + delta
	event.global_position = event.position
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.relative = delta
	root.push_input(event, true)
	_button(event.position, false)
	await process_frame


func _boot() -> Control:
	var computer := Computer.instantiate()
	computer.profile = Profile.new(_path)
	computer.splash_seconds = 0
	root.add_child(computer)
	_check(computer.has_node("Boot"), "starts with splash")
	await _capture("boot")
	for i in 6:
		await process_frame
	return computer


func _run() -> void:
	_check(ProjectSettings.get_setting("application/run/main_scene") == Computer.resource_path, "F5 opens X-Pression")
	if OS.get_cmdline_user_args().has("--capture") and DisplayServer.get_name() != "headless":
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(1280, 720)
		await process_frame
		await process_frame
		print("Capture size ", root.size)
	var computer := await _boot()
	var setup := computer.get_node("Screen/Setup")
	await _capture("setup")
	setup.get_node("%Nickname").text = "    "
	await _click(setup.get_node("%Continue"))
	_check(not FileAccess.file_exists(_path), "blank name is rejected")
	setup.get_node("%Nickname").text = "  Музыкант  "
	setup.get_node("%Levels/Volume").value = 0
	_check(AudioServer.is_bus_mute(0), "mute preview")
	setup.get_node("%Levels/Brightness").value = 90
	_check(is_equal_approx(computer.get_node("Dimmer").color.a, 0.1), "brightness preview")
	await _click(setup.get_node("%Continue"))
	var desktop := computer.get_node("Screen/Desktop")
	var manager := desktop.get_node("%Windows")
	var tasks := desktop.get_node("Taskbar/Row/Tasks")
	var shortcuts := desktop.get_node("%Shortcuts")
	_check(tasks.get_child_count() == 0 and manager.active == "", "clean desktop")
	_check(desktop.get_node("%Username").text == "Музыкант", "trimmed nickname")
	_check(shortcuts.get_node("mail").text == "Почта (1)", "one unread mail on first entry")
	await _capture("desktop")
	var explorer := shortcuts.get_node("explorer")
	await _drag(explorer, Vector2(200, 0))
	_check(explorer.position.x > 200, "move shortcut")
	await _click(explorer)
	_check(manager.active == "", "single click does not open")
	await _click(explorer, true)
	var frame := manager.get_node("explorer")
	_check(frame.visible and manager.active == "explorer", "launch by double click")
	var initial: Vector2 = frame.position
	await _drag(frame.get_node("%Header"), Vector2(45, 12))
	_check(frame.position.is_equal_approx(initial + Vector2(45, 12)), "move window")
	await _click(shortcuts.get_node("browser"), true)
	_check(tasks.get_child_count() == 2 and manager.active == "browser", "second app")
	await _click(frame.get_node("%Header"))
	_check(manager.active == "explorer", "raise inactive window")
	await _click(tasks.get_node("browser"))
	_check(manager.active == "browser", "task switch")
	await _click(tasks.get_node("browser"))
	_check(manager.active == "explorer" and not manager.get_node("browser").visible, "minimize active task")
	await _click(tasks.get_node("browser"))
	await _click(shortcuts.get_node("settings"), true)
	var settings := manager.get_node("settings")
	var levels := settings.get_node("%Content").get_child(0).get_child(0)
	levels.get_node("Volume").value = 64
	_check(not AudioServer.is_bus_mute(0), "desktop volume applies")
	await _click(desktop.get_node("Taskbar/Row/Start"))
	_check(desktop.get_node("Menu").visible, "open menu")
	await _capture("windows")
	await _click(desktop.get_node("%Apps/explorer"))
	_check(not desktop.get_node("Menu").visible and manager.active == "explorer", "launch through menu")
	_check(tasks.get_child_count() == 3, "single instance")
	var normal: Rect2 = frame.get_rect()
	await _click(frame.get_node("%Maximize"))
	_check(frame.size == manager.size and frame.position == Vector2.ZERO, "maximize above taskbar")
	await _click(frame.get_node("%Maximize"))
	_check(frame.get_rect() == normal, "restore geometry")
	await _drag(frame.get_node("%Header"), Vector2(3000, 3000))
	_check(frame.get_rect().end == manager.size, "window stays inside workspace")
	await _drag(frame.get_node("%Header"), normal.position - frame.position)
	await _click(frame.get_node("%Minimize"))
	_check(not frame.visible and tasks.has_node("explorer"), "minimized task retained")
	await _click(tasks.get_node("explorer"))
	await _click(frame.get_node("%Close"))
	_check(not frame.visible and not tasks.has_node("explorer"), "closed task removed")
	await _click(explorer, true)
	_check(frame.visible and frame.get_rect() == normal, "reopen existing window")
	computer.queue_free()
	await process_frame
	# Stage 1 profiles did not have a mail section.
	var legacy := ConfigFile.new()
	_check(legacy.load(_path) == OK, "load test profile")
	legacy.erase_section("mail")
	_check(legacy.save(_path) == OK, "prepare profile from previous stage")
	computer = await _boot()
	desktop = computer.get_node("Screen/Desktop")
	_check(not computer.has_node("Screen/Setup"), "skip setup on second launch")
	_check(desktop.get_node("%Shortcuts/mail").text == "Почта (1)", "existing profile receives first message")
	_check(computer.profile.nickname == "Музыкант", "name persisted")
	_check(computer.profile.volume == 64 and computer.profile.brightness == 90, "levels persisted")
	_check(desktop.get_node("%Shortcuts/explorer").position.x > 200, "shortcut persisted")
	await _click(desktop.get_node("Taskbar/Row/Levels"))
	_check(desktop.get_node("%Windows").active == "settings", "tray opens settings")
	await _click(desktop.get_node("%Shortcuts/studio"), true)
	_check(desktop.get_node("%Windows").active == "studio", "open DAW frame")
	await _click(desktop.get_node("Taskbar/Row/Start"))
	_button(Vector2(1600, 38), true)
	_button(Vector2(1600, 38), false)
	_check(not desktop.get_node("Menu").visible, "outside click closes menu")
	await _test_projects(desktop)
	await _test_browser(desktop)
	computer.queue_free()
	await process_frame
	computer = await _boot()
	desktop = computer.get_node("Screen/Desktop")
	_check(desktop.get_node("%Shortcuts/mail").text == "Почта", "read status persisted")
	_check(desktop.get_node("%Apps/mail").text == "Почта", "start menu persisted")
	_check(desktop.get_node("Taskbar/Row/Tasks").get_child_count() == 0, "restart with a clean desktop")
	await _click(desktop.get_node("Taskbar/Row/Quick/explorer"))
	_check(desktop.get_node("%Windows").active == "explorer", "quick launch explorer")
	await _click(desktop.get_node("Taskbar/Row/Quick/browser"))
	_check(desktop.get_node("%Windows").active == "browser", "quick launch browser")
	await _click(desktop.get_node("Taskbar/Row/Quick/studio"))
	_check(desktop.get_node("%Windows").active == "studio", "quick launch DAW")
	desktop.shutdown_requested.disconnect(computer._shutdown)
	desktop.shutdown_requested.connect(func(): _shutdown = true)
	await _click(desktop.get_node("Taskbar/Row/Start"))
	await _click(desktop.get_node("%Shutdown"))
	_check(_shutdown, "shutdown via menu")
	computer.queue_free()
	await process_frame
	DirAccess.remove_absolute(_path)
	print("DESKTOP: %d checks, %d failures" % [_checks, _failures])
	TrackLibrary.local_dir = _original_local_dir
	quit(1 if _failures else 0)


func _test_projects(desktop: Control) -> void:
	var manager := desktop.get_node("%Windows")
	var studio := manager.get_node("studio/%Content/Studio")
	var explorer := manager.get_node("explorer/%Content/Explorer")
	var workspace := manager.get_global_rect() as Rect2
	_check(workspace.encloses(manager.get_node("studio").get_global_rect()), "DAW fits workspace")
	_check(studio.get_node("Toolbar/Play").disabled, "cannot play an empty project")
	await _capture("studio")
	await _click(studio.get_node("%Help"))
	_check(studio.get_node("%Instructions").is_visible_in_tree(), "F/J help")
	_check(workspace.encloses(manager.get_node("studio").get_global_rect()), "DAW fits with help")
	await _click(studio.get_node("%Help"))
	await _click(studio.get_node("%Folders/%Personal"))
	await _click(studio.get_node("%ShowFolder"))
	_check(manager.active == "explorer", "DAW opens explorer")
	_check(explorer.get_node("%Folders").current == "personal", "personal folder forwarded")
	_check(not explorer.get_node("%Mail").visible, "no inbox for personal projects")
	_check(workspace.encloses(manager.get_node("explorer").get_global_rect()), "explorer fits workspace")
	await _click(explorer.get_node("%Folders/%Artists"))
	await _capture("explorer")
	await _click(explorer.get_node("%Studio"))
	_check(manager.active == "studio", "explorer opens DAW")
	_check(studio.get_node("%Folders").current == "artists", "artist folder forwarded")
	await _click(studio.get_node("%Explorer"))
	await _click(explorer.get_node("%Mail"))
	_check(manager.active == "browser", "explorer opens webmail")


func _test_browser(desktop: Control) -> void:
	var manager := desktop.get_node("%Windows")
	var frame := manager.get_node("browser")
	var browser := frame.get_node("%Content/Browser")
	var mail := browser.get_node("%Mail")
	var shortcut := desktop.get_node("%Shortcuts/mail")
	var tasks := desktop.get_node("Taskbar/Row/Tasks")
	_check(mail.get_node("%Messages").is_visible_in_tree(), "mail lands on inbox")
	_check(mail.unread and shortcut.text == "Почта (1)", "inbox alone does not mark mail read")
	await _capture("inbox")
	await _click(mail.get_node("%List/order_loopster"))
	_check(mail.get_node("%Reader").is_visible_in_tree(), "read message")
	_check(mail.get_node("%Body").text.contains("Музыкант"), "profile in message")
	_check(not mail.unread and shortcut.text == "Почта", "unread counter cleared")
	_check(desktop.get_node("%Apps/mail").text == "Почта", "menu badge updated")
	_check(manager.get_global_rect().encloses(frame.get_global_rect()), "letter fits workspace")
	await _capture("letter")
	await _click(browser.get_node("%Back"))
	_check(mail.get_node("%Messages").visible, "back to inbox")
	await _click(browser.get_node("%Forward"))
	_check(mail.get_node("%Reader").visible, "forward to message")
	var stored := Profile.new(_path)
	_check(stored.read() == OK and stored.read_messages.size() == 1, "re-reading does not duplicate read ID")
	await _click(frame.get_node("%Close"))
	await _click(desktop.get_node("%Shortcuts/browser"), true)
	_check(mail.get_node("%Reader").is_visible_in_tree(), "browser reopens on last page")
	await _click(mail.get_node("%Return"))
	await _click(mail.get_node("%Sent"))
	_check(mail.get_node("%Empty").is_visible_in_tree(), "sent folder")
	await _click(frame.get_node("%Minimize"))
	var total := tasks.get_child_count()
	await _click(shortcut, true)
	_check(manager.active == "browser" and mail.get_node("%Messages").visible, "shortcut restores inbox")
	_check(tasks.get_child_count() == total and not tasks.has_node("mail"), "mail shares browser task")
	await _click(browser.get_node("%Home"))
	_check(browser.get_node("%Start").visible, "home")
	await _click(browser.get_node("%Refresh"))
	_check(
		browser.get_node("%Start").visible and browser.get_node("%Status").text == "Готово",
		"refresh home"
	)
	await _click(browser.get_node("%Inbox"))
	_check(mail.get_node("%Messages").is_visible_in_tree(), "inbox from favourites")
	browser.get_node("%Address").text = "https://example.invalid"
	await _click(browser.get_node("%Go"))
	_check(browser.get_node("%Missing").visible, "external address stays local")
	await _click(browser.get_node("%Back"))
	await _click(mail.get_node("%Sent"))
	_check(browser.get_node("%Forward").disabled, "fresh navigation clears forward history")
	await _click(desktop.get_node("Taskbar/Row/Start"))
	await _click(desktop.get_node("%Apps/mail"))
	_check(mail.get_node("%Messages").is_visible_in_tree(), "mail from system menu")
