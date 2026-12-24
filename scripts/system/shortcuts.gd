extends Control

signal launched(id: String)
signal moved(id: String, cell: Vector2i)

const Icons = preload("res://scripts/system/system_icons.gd")
const STEP := Vector2(132, 126)
const INSET := Vector2(9, 12)
var _cells: Dictionary[String, Vector2i] = {}
var _grab := Vector2.ZERO
var _dragging := ""


func add_shortcut(id: String, title: String, preferred: Vector2i) -> void:
	var button := Button.new()
	button.name = id
	button.theme_type_variation = &"DesktopIcon"
	button.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	button.add_theme_constant_override("outline_size", 4)
	button.add_theme_color_override("font_outline_color", Color("#041004e0"))
	button.add_theme_constant_override("h_separation", 4)
	Icons.assign(button, id, 68)
	button.text = title
	button.size = STEP - INSET
	button.gui_input.connect(_on_input.bind(button, id))
	add_child(button)
	var cell := _bounded(preferred)
	if cell in _cells.values():
		cell = Vector2i.ZERO
		while cell in _cells.values():
			cell.y += 1
	_cells[id] = cell
	button.position = INSET + Vector2(cell) * STEP


func _bounded(cell: Vector2i) -> Vector2i:
	return cell.clamp(Vector2i.ZERO, Vector2i((size - STEP) / STEP))


func set_title(id: String, title: String) -> void:
	get_node(id).text = title


func _on_input(event: InputEvent, button: Button, id: String) -> void:
	if event.is_action_pressed("ui_accept") and not event.is_echo():
		launched.emit(id)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and event.double_click:
			_dragging = ""
			launched.emit(id)
		elif event.pressed:
			_dragging = id
			_grab = event.position
			button.move_to_front()
		elif _dragging == id:
			_dragging = ""
			var target := _bounded(Vector2i(((button.position - INSET) / STEP).round()))
			if target not in _cells.values():
				_cells[id] = target
				moved.emit(id, target)
			button.position = INSET + Vector2(_cells[id]) * STEP
	elif event is InputEventMouseMotion and _dragging == id and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		button.position = (button.position + event.position - _grab).clamp(Vector2.ZERO, size - button.size)
