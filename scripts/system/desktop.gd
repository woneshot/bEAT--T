extends ColorRect

signal shutdown_requested
signal levels_changed(brightness: int, volume: int)

const Profile = preload("res://scripts/system/profile.gd")
const LevelsScene := preload("res://scenes/system/levels.tscn")

var _profile: Profile
var _titles: Dictionary[String, String] = {}


func _ready() -> void:
	%Windows.task_opened.connect(_add_task)
	%Windows.task_closed.connect($Taskbar.remove_task)
	%Windows.active_changed.connect($Taskbar.set_active)
	%Shortcuts.launched.connect(_launch)
	%Shortcuts.moved.connect(_on_shortcut_moved)
	$Taskbar.task_selected.connect(%Windows.toggle_task)
	$Taskbar.menu_toggled.connect(_set_menu)
	$Taskbar.settings_requested.connect(_launch.bind("settings"))
	%Shutdown.pressed.connect(shutdown_requested.emit)
	$SaveDelay.timeout.connect(_save)


func _exit_tree() -> void:
	if not $SaveDelay.is_stopped():
		_save()


func configure(profile: Profile) -> void:
	_profile = profile
	%Username.text = profile.nickname
	%Username.tooltip_text = profile.nickname
	$Taskbar.update_levels(profile.brightness, profile.volume)
	# The application owns its content, the window manager only owns the frame.
	_register("explorer", "Проводник", Control.new(), Rect2(280, 126, 860, 530))
	_register("browser", "Браузер", Control.new(), Rect2(430, 200, 1020, 660))
	_register("studio", "DAW", Control.new(), Rect2(315, 78, 1290, 850))
	var levels := LevelsScene.instantiate()
	var center := CenterContainer.new()
	center.add_child(levels)
	_register("settings", "Параметры", center, Rect2(640, 340, 640, 300))
	levels.configure(profile.brightness, profile.volume)
	levels.changed.connect(_on_levels_changed)


func _register(id: String, title: String, content: Control, rect: Rect2) -> void:
	var cell := Vector2i(0, _titles.size())
	_titles[id] = title
	%Windows.register(id, title, content, rect)
	%Shortcuts.add_shortcut(id, title, _profile.shortcuts.get(id, cell))
	var item := Button.new()
	item.text = title
	item.name = id
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.custom_minimum_size.y = 48
	item.pressed.connect(_launch.bind(id))
	%Apps.add_child(item)


func _add_task(id: String) -> void:
	$Taskbar.add_task(id, _titles[id])


func _launch(id: String) -> void:
	_set_menu(false)
	%Windows.show_app(id)


func _set_menu(open: bool) -> void:
	$Menu.visible = open
	$Taskbar.set_menu_open(open)
	if open:
		%Apps.get_child(0).grab_focus()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and $Menu.visible:
		_set_menu(false)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if $Menu.visible:
			if $Menu.get_global_rect().has_point(event.position) or $Taskbar.over_start(event.position):
				return
			_set_menu(false)
		%Windows.raise_at(event.position)


func _on_levels_changed(brightness: int, volume: int) -> void:
	_profile.brightness = brightness
	_profile.volume = volume
	levels_changed.emit(brightness, volume)
	$Taskbar.update_levels(brightness, volume)
	$SaveDelay.start()


func _on_shortcut_moved(id: String, cell: Vector2i) -> void:
	_profile.shortcuts[id] = cell
	_save()


func _save() -> void:
	$SaveDelay.stop()
	$SaveError.visible = _profile.save() != OK
