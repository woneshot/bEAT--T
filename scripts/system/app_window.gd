extends PanelContainer

const Icons = preload("res://scripts/system/system_icons.gd")
const SYMBOLS = preload("res://assets/system/window_buttons.svg")

signal minimized
signal closed

var maximized := false
var _normal := Rect2()
var _dragging := false
var _grab := Vector2.ZERO


func _ready() -> void:
	%Minimize.icon = _symbol(0)
	%Maximize.icon = _symbol(1)
	%Close.icon = _symbol(3)
	%Minimize.pressed.connect(minimized.emit)
	%Maximize.pressed.connect(toggle_maximized)
	%Close.pressed.connect(closed.emit)
	%Header.gui_input.connect(_on_header_input)
	visibility_changed.connect(_stop_drag)


func _symbol(index: int) -> AtlasTexture:
	var symbol := AtlasTexture.new()
	symbol.atlas = SYMBOLS
	symbol.region = Rect2(index * 24, 0, 24, 24)
	return symbol


func configure(title: String, content: Control, rect: Rect2) -> void:
	%Title.text = title
	%Icon.texture = Icons.texture(name)
	%Content.add_child(content)
	_normal = rect
	fit_workspace()
	# Complex scenes settle their minimum size after the first layout pass.
	fit_workspace.call_deferred()


func set_active(active: bool) -> void:
	%Header.theme_type_variation = &"TitleBar" if active else &"InactiveBar"
	%Title.add_theme_color_override("font_color", Color("#f4ffe7") if active else Color("#c1d3b1"))
	%Title.add_theme_color_override("font_shadow_color", Color("#153b02") if active else Color("#050b04"))
	%Close.self_modulate = Color.WHITE if active else Color("#aebda6")
	%Close.theme_type_variation = &"CloseKey" if active else &"SystemKey"


func toggle_maximized() -> void:
	_stop_drag()
	maximized = not maximized
	%Maximize.tooltip_text = "Восстановить" if maximized else "Развернуть"
	%Maximize.icon = _symbol(2 if maximized else 1)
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
