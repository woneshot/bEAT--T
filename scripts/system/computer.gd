extends Control

const Profile = preload("res://scripts/system/profile.gd")
const DESKTOP := "res://scenes/system/desktop.tscn"
const SetupScene := preload("res://scenes/system/setup.tscn")

@export var splash_seconds := 1.0
var profile := Profile.new()
var _desktop_scene: PackedScene
var _remaining := 0.0


func _ready() -> void:
	_remaining = splash_seconds
	if profile.read() != OK:
		_fail("Не удалось прочитать профиль. Проверьте файл x_pression.cfg.")
		return
	_apply_levels(profile.brightness, profile.volume)
	# Draw the splash before loading the small shell. No song analysis on boot.
	set_process(false)
	await get_tree().process_frame
	_desktop_scene = load(DESKTOP) as PackedScene
	if _desktop_scene == null:
		_fail("Не удалось загрузить рабочий стол.")
		return
	set_process(true)


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining > 0.0:
		return
	set_process(false)
	$Boot.queue_free()
	if profile.nickname.is_empty():
		var setup := SetupScene.instantiate()
		$Screen.add_child(setup)
		setup.levels_changed.connect(_apply_levels)
		setup.submitted.connect(_create_profile.bind(setup))
		setup.configure(profile.brightness, profile.volume)
	else:
		_enter_desktop()


func _fail(message: String) -> void:
	set_process(false)
	$Boot/Progress.hide()
	$Boot/Error.text = message


func _create_profile(nickname: String, brightness: int, volume: int, setup: Control) -> void:
	profile.nickname = nickname
	profile.brightness = brightness
	profile.volume = volume
	if profile.save() != OK:
		setup.show_error("Не удалось сохранить профиль. Проверьте доступ к диску.")
		return
	setup.queue_free()
	_enter_desktop()


func _enter_desktop() -> void:
	var desktop := _desktop_scene.instantiate()
	desktop.shutdown_requested.connect(_shutdown)
	desktop.levels_changed.connect(_apply_levels)
	$Screen.add_child(desktop)
	desktop.configure(profile)


func _apply_levels(brightness: int, volume: int) -> void:
	$Dimmer.color = Color(0, 0, 0, 1.0 - brightness / 100.0)
	AudioServer.set_bus_mute(0, volume == 0)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxi(volume, 1) / 100.0))


func _shutdown() -> void:
	get_tree().quit()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	if event.keycode == KEY_F11:
		var window := get_window()
		window.mode = Window.MODE_FULLSCREEN if window.mode == Window.MODE_WINDOWED else Window.MODE_WINDOWED
	elif event.keycode in [KEY_ENTER, KEY_SPACE, KEY_ESCAPE]:
		_remaining = 0.0
