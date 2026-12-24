extends ColorRect

signal shutdown_requested
signal levels_changed(brightness: int, volume: int)

const Profile = preload("res://scripts/system/profile.gd")
const Icons = preload("res://scripts/system/system_icons.gd")
const Project = preload("res://scripts/apps/artist_project.gd")
const Orders = preload("res://scripts/apps/artist_orders.gd")
const LevelsScene := preload("res://scenes/system/levels.tscn")
const ExplorerScene := preload("res://scenes/apps/explorer.tscn")
const BrowserScene := preload("res://scenes/apps/browser.tscn")
const StudioScene := preload("res://scenes/apps/studio.tscn")

var _profile: Profile
var _titles: Dictionary[String, String] = {}
var _browser: Control
var _explorer: Control
var _studio: Control


func _ready() -> void:
	%Windows.task_opened.connect(_add_task)
	%Windows.task_closed.connect($Taskbar.remove_task)
	%Windows.active_changed.connect($Taskbar.set_active)
	%Shortcuts.launched.connect(_launch)
	%Shortcuts.moved.connect(_on_shortcut_moved)
	$Taskbar.task_selected.connect(%Windows.toggle_task)
	$Taskbar.launch_requested.connect(_launch)
	$Taskbar.menu_toggled.connect(_set_menu)
	$Taskbar.settings_requested.connect(_launch.bind("settings"))
	%ProjectsLink.pressed.connect(_launch.bind("explorer"))
	%MailLink.pressed.connect(_launch.bind("mail"))
	%SettingsLink.pressed.connect(_launch.bind("settings"))
	%Shutdown.pressed.connect(shutdown_requested.emit)
	Icons.assign(%ProjectsLink, "explorer", 32)
	Icons.assign(%MailLink, "mail", 32)
	Icons.assign(%SettingsLink, "settings", 32)
	$SaveDelay.timeout.connect(_save)


func _exit_tree() -> void:
	if not $SaveDelay.is_stopped():
		_save()


func configure(profile: Profile) -> void:
	_profile = profile
	%Username.text = profile.nickname
	%Username.tooltip_text = profile.nickname
	$Taskbar.update_levels(profile.brightness, profile.volume)
	_explorer = ExplorerScene.instantiate()
	_browser = BrowserScene.instantiate()
	_studio = StudioScene.instantiate()
	_register("explorer", "Проводник", _explorer, Rect2(280, 126, 980, 580))
	_register("browser", "Браузер", _browser, Rect2(430, 200, 1080, 680))
	_register("studio", "DAW", _studio, Rect2(315, 78, 1290, 850))
	_explorer.studio_requested.connect(_open_studio)
	_explorer.mail_requested.connect(_launch.bind("mail"))
	_studio.explorer_requested.connect(_open_explorer)
	_studio.mail_requested.connect(_launch.bind("mail"))
	var orders := Orders.new(profile)
	_explorer.configure(orders.projects)
	_studio.configure(orders.projects)
	_explorer.project_requested.connect(_open_project)
	_browser.project_requested.connect(_open_project)
	_studio.delivered.connect(_open_reply)
	%Windows.active_changed.connect(_on_active_changed)
	_browser.configure(orders, profile.nickname, profile.read_messages)
	_browser.message_read.connect(_on_message_read)
	%MailLink.text = _browser.mail_title()
	_register_settings(profile)
	_add_shortcut("mail", _browser.mail_title())
	$Taskbar.set_mail_title(_browser.mail_title())


func _register_settings(profile: Profile) -> void:
	var levels := LevelsScene.instantiate()
	var center := CenterContainer.new()
	center.add_child(levels)
	_register("settings", "Параметры", center, Rect2(640, 340, 640, 300))
	levels.configure(profile.brightness, profile.volume)
	levels.changed.connect(_on_levels_changed)


func _register(id: String, title: String, content: Control, rect: Rect2) -> void:
	_titles[id] = title
	%Windows.register(id, title, content, rect)
	_add_shortcut(id, title)


func _add_shortcut(id: String, title: String) -> void:
	var cell := Vector2i(0, %Apps.get_child_count())
	%Shortcuts.add_shortcut(id, title, _profile.shortcuts.get(id, cell))
	var item := Button.new()
	item.text = title
	item.name = id
	item.theme_type_variation = &"MenuEntry"
	Icons.assign(item, id, 38)
	item.alignment = HORIZONTAL_ALIGNMENT_LEFT
	item.custom_minimum_size.y = 54
	item.pressed.connect(_launch.bind(id))
	%Apps.add_child(item)


func _add_task(id: String) -> void:
	$Taskbar.add_task(id, _titles[id])


func _launch(id: String) -> void:
	_set_menu(false)
	if id == "mail":
		_browser.open_mail()
		id = "browser"
	%Windows.show_app(id)


func _open_studio(folder: String) -> void:
	_studio.open_folder(folder)
	_launch("studio")


func _open_project(project: Project) -> void:
	_studio.select_project(project)
	_launch("studio")


func _open_reply(id: String) -> void:
	_browser.open_reply(id)
	_launch("browser")


func _open_explorer(folder: String) -> void:
	_explorer.open_folder(folder)
	_launch("explorer")


func _on_message_read(id: String) -> void:
	_profile.read_messages.append(id)
	var title: String = _browser.mail_title()
	%Shortcuts.set_title("mail", title)
	%Apps.get_node("mail").text = title
	%MailLink.text = title
	$Taskbar.set_mail_title(title)
	_save()


func _set_menu(open: bool) -> void:
	$Menu.visible = open
	_on_active_changed(%Windows.active)
	$Taskbar.set_menu_open(open)
	if open:
		%Apps.get_child(0).grab_focus()


func _on_active_changed(id: String) -> void:
	_studio.set_active(id == "studio" and not $Menu.visible)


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
