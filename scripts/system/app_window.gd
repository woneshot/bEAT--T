extends PanelContainer

signal minimized
signal closed

var maximized := false
var _normal := Rect2()
var _dragging := false
var _grab := Vector2.ZERO


func _ready() -> void:
	%Minimize.pressed.connect(minimized.emit)
	%Maximize.pressed.connect(toggle_maximized)
	%Close.pressed.connect(closed.emit)
	%Header.gui_input.connect(_on_header_input)
	visibility_changed.connect(_stop_drag)


func configure(title: String, content: Control, rect: Rect2) -> void:
	%Title.text = title
	%Content.add_child(content)
	_normal = rect
	fit_workspace()


func set_active(active: bool) -> void:
	%Header.color = Color("#30598c") if active else Color("#657482")


func toggle_maximized() -> void:
	_stop_drag()
	maximized = not maximized
	%Maximize.tooltip_text = "Восстановить" if maximized else "Развернуть"
	%Maximize.text = "❐" if maximized else "□"
	fit_workspace()


func fit_workspace() -> void:
	var area := get_parent_area_size()
	size = area if maximized else _normal.size.min(area)
	position = Vector2.ZERO if maximized else _normal.position.clamp(Vector2.ZERO, (area - size).max(Vector2.ZERO))


func _stop_drag() -> void:
	_dragging = false


func _on_header_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.double_click:
			toggle_maximized()
		else:
			_dragging = event.pressed and not maximized
			_grab = event.position
	elif event is InputEventMouseMotion and _dragging:
		if not event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_stop_drag()
			return
		var target: Vector2 = position + event.position - _grab
		_normal.position = target.round().clamp(Vector2.ZERO, (get_parent_area_size() - size).max(Vector2.ZERO))
		position = _normal.position
