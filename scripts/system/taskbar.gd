extends PanelContainer

signal menu_toggled(open: bool)
signal task_selected(id: String)
signal settings_requested
signal launch_requested(id: String)

const Icons = preload("res://scripts/system/system_icons.gd")
const QUICK := {"explorer": "Проводник", "browser": "Браузер", "studio": "DAW"}
var _tasks: Dictionary[String, Button] = {}


func _ready() -> void:
	for id in QUICK:
		var button := Button.new()
		button.name = id
		button.theme_type_variation = &"Quick"
		button.tooltip_text = QUICK[id]
		button.custom_minimum_size.x = 44
		Icons.assign(button, id, 30)
		button.pressed.connect(launch_requested.emit.bind(id))
		$Row/Quick.add_child(button)
	Icons.assign($Row/Inbox, "mail", 30)
	$Row/Inbox.pressed.connect(launch_requested.emit.bind("mail"))
	$Row/Start.toggled.connect(menu_toggled.emit)
	$Row/Levels.pressed.connect(settings_requested.emit)
	$Clock.timeout.connect(_update_time)
	_update_time()


func _update_time() -> void:
	%Time.text = Time.get_time_string_from_system().left(5)
	%Time.tooltip_text = Time.get_date_string_from_system()


func update_levels(brightness: int, volume: int) -> void:
	$Row/Levels.tooltip_text = "Яркость %d%%     Звук %d%%" % [brightness, volume]
	$Row/Levels.self_modulate = Color("#8f9e86") if volume == 0 else Color.WHITE


func set_mail_title(title: String) -> void:
	$Row/Inbox.visible = title.contains("(")
	$Row/Inbox.tooltip_text = title


func set_menu_open(open: bool) -> void:
	$Row/Start.set_pressed_no_signal(open)


func over_start(point: Vector2) -> bool:
	return $Row/Start.get_global_rect().has_point(point)


func add_task(id: String, title: String) -> void:
	var button := Button.new()
	button.name = id
	button.text = title
	button.theme_type_variation = &"TaskButton"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	Icons.assign(button, id, 26)
	button.custom_minimum_size.x = 212
	button.toggle_mode = true
	button.pressed.connect(task_selected.emit.bind(id))
	$Row/Tasks.add_child(button)
	_tasks[id] = button


func remove_task(id: String) -> void:
	_tasks[id].queue_free()
	_tasks.erase(id)


func set_active(id: String) -> void:
	for key in _tasks:
		_tasks[key].set_pressed_no_signal(key == id)
