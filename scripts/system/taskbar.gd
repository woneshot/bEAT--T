extends PanelContainer

signal menu_toggled(open: bool)
signal task_selected(id: String)
signal settings_requested

var _tasks: Dictionary[String, Button] = {}


func _ready() -> void:
	$Row/Start.toggled.connect(menu_toggled.emit)
	$Row/Levels.pressed.connect(settings_requested.emit)
	$Clock.timeout.connect(_update_time)
	_update_time()


func _update_time() -> void:
	$Row/Time.text = Time.get_time_string_from_system().left(5)


func update_levels(brightness: int, volume: int) -> void:
	$Row/Levels.text = "Яркость %d%%     Звук %d%%" % [brightness, volume]


func set_menu_open(open: bool) -> void:
	$Row/Start.set_pressed_no_signal(open)


func over_start(point: Vector2) -> bool:
	return $Row/Start.get_global_rect().has_point(point)


func add_task(id: String, title: String) -> void:
	var button := Button.new()
	button.name = id
	button.text = title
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
