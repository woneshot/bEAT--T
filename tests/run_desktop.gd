extends SceneTree

const Computer := preload("res://scenes/system/computer.tscn")
const Profile = preload("res://scripts/system/profile.gd")

var _path := "user://test_desktop_%s_%s.cfg" % [OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failures := 0
var _shutdown := false


func _initialize() -> void:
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
	computer = await _boot()
	desktop = computer.get_node("Screen/Desktop")
	_check(not computer.has_node("Screen/Setup"), "skip setup on second launch")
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
	desktop.shutdown_requested.disconnect(computer._shutdown)
	desktop.shutdown_requested.connect(func(): _shutdown = true)
	await _click(desktop.get_node("Taskbar/Row/Start"))
	await _click(desktop.get_node("%Shutdown"))
	_check(_shutdown, "shutdown via menu")
	computer.queue_free()
	await process_frame
	DirAccess.remove_absolute(_path)
	print("DESKTOP: %d checks, %d failures" % [_checks, _failures])
	quit(1 if _failures else 0)
