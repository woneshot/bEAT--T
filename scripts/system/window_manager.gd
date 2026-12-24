extends Control

## A closed app retains its content. A minimized app also retains its task.
signal task_opened(id: String)
signal task_closed(id: String)
signal active_changed(id: String)

const Frame = preload("res://scripts/system/app_window.gd")
const FrameScene := preload("res://scenes/system/app_window.tscn")

var active := ""
var windows: Dictionary[String, Frame] = {}
var _open: Dictionary[String, bool] = {}


func _ready() -> void:
	resized.connect(_layout)


func register(id: String, title: String, content: Control, rect: Rect2) -> void:
	var frame: Frame = FrameScene.instantiate()
	frame.name = id
	frame.hide()
	add_child(frame)
	frame.configure(title, content, rect)
	frame.minimized.connect(minimize.bind(id))
	frame.closed.connect(close.bind(id))
	windows[id] = frame


func show_app(id: String) -> void:
	if not _open.has(id):
		_open[id] = true
		task_opened.emit(id)
	windows[id].show()
	windows[id].fit_workspace()
	_fit_after_show.call_deferred(windows[id])
	_activate(id)


func _fit_after_show(frame: Frame) -> void:
	# Hidden containers defer their minimum size until after they become visible.
	await get_tree().process_frame
	if is_instance_valid(frame) and frame.visible:
		frame.fit_workspace()


func toggle_task(id: String) -> void:
	if id == active:
		minimize(id)
	else:
		show_app(id)


func minimize(id: String) -> void:
	windows[id].hide()
	if active == id:
		for index in range(get_child_count() - 1, -1, -1):
			var candidate := get_child(index) as Frame
			if candidate.visible:
				_activate(candidate.name)
				return
		_activate("")


func close(id: String) -> void:
	minimize(id)
	_open.erase(id)
	task_closed.emit(id)


func _activate(id: String) -> void:
	if active == id:
		return
	if not active.is_empty():
		windows[active].set_active(false)
		var focus := get_viewport().gui_get_focus_owner()
		if focus and windows[active].is_ancestor_of(focus):
			focus.release_focus()
	active = id
	if not active.is_empty():
		var frame := windows[id]
		move_child(frame, -1)
		frame.set_active(true)
	active_changed.emit(id)


# Called before GUI dispatch so clicks on child controls also raise the window.
func raise_at(point: Vector2) -> void:
	for index in range(get_child_count() - 1, -1, -1):
		var frame := get_child(index) as Frame
		if frame.visible and frame.get_global_rect().has_point(point):
			_activate(frame.name)
			return


func _layout() -> void:
	for frame in windows.values():
		frame.fit_workspace()
