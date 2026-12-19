extends Node2D

## Desktop under the active Studio window. The exported strip
## follows the order of desktopApps in BeatDesk v6 (src/art.tsx + surface.tsx).
const ICONS := preload("res://assets/stage/beatdesk_icons.png")
const CAPTIONS := ["Мой\nкомпьютер", "Моя музыка", "Браузер", "bEAT-!T Studio", "BeatPlayer", "Сообщения", "Экран"]
const BORDER := Color("#697e99")
const TEXT := Color("#102237")
const HIGHLIGHT := Color("#f6fbff")
const STUDIO := 3
const PLAYER := 4
const CHAT := 5

var _cells: Array[Vector2i] = []
var _selected := -1
var _drag_origin := Vector2.ZERO
var _drag_delta := Vector2.ZERO
var _regular := SystemFont.new()
var _bold := SystemFont.new()
var _start := SystemFont.new()
var _active := true
var _clock := ""
var _refresh_in := 0.0


func _ready() -> void:
	for i in CAPTIONS.size():
		_cells.append(Vector2i(0, i))
	for font: SystemFont in [_regular, _bold, _start]:
		font.font_names = PackedStringArray(["Tahoma", "Arial", "DejaVu Sans"])
	_bold.font_weight = 700
	_start.font_names = PackedStringArray(["Arial", "DejaVu Sans"])
	_start.font_weight = 900
	_start.font_italic = true
	visibility_changed.connect(_on_visibility_changed)
	_on_visibility_changed()


func _on_visibility_changed() -> void:
	set_process(is_visible_in_tree())
	_refresh_in = 0.0


func _process(delta: float) -> void:
	_refresh_in -= delta
	if _refresh_in > 0.0:
		return
	_refresh_in = 1.0
	var now := Time.get_time_string_from_system().left(5)
	if now != _clock:
		_clock = now
		queue_redraw()


func _icon(index: int, x: float, y: float, size: float) -> void:
	draw_texture_rect_region(ICONS, Rect2(x, y, size, size), Rect2(index * 96, 0, 96, 96))


func _strip(r: Rect2, top: Color, bottom: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),
		r.end, Vector2(r.position.x, r.end.y)]), PackedColorArray([top, top, bottom, bottom]))


func set_active(value: bool) -> void:
	if value != _active:
		_active = value
		queue_redraw()


func desktop_pointer(event: InputEventMouse) -> bool:
	if event is InputEventMouseMotion:
		if _selected >= 0 and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_drag_delta = event.position - _drag_origin
			queue_redraw()
		return false
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return false
	var cell := Vector2i((event.position / Vector2(146, 121)).floor())
	if event.pressed:
		_drag_origin = event.position
		_selected = _cells.find(cell)
	elif _selected >= 0 and _drag_delta.length() > 5:
		cell = cell.clamp(Vector2i.ZERO, Vector2i(12, 7))
		if not _cells.has(cell):
			_cells[_selected] = cell
	_drag_delta = Vector2.ZERO
	queue_redraw()
	return event.pressed and event.double_click and _selected == STUDIO


func clear_selection() -> void:
	_selected = -1
	_drag_delta = Vector2.ZERO
	queue_redraw()


func _desktop() -> void:
	for i in CAPTIONS.size():
		var y := 15
		var selected := i == _selected
		var origin := Vector2(_cells[i]) * Vector2(146, 121)
		if selected:
			origin += _drag_delta
		draw_set_transform(origin)
		_icon(i, 40, y, 65)
		if i in [2, STUDIO, PLAYER]:
			draw_rect(Rect2(40, y + 45, 19, 19), HIGHLIGHT)
			draw_rect(Rect2(40, y + 45, 19, 19), BORDER, false, 1.5)
			draw_colored_polygon(PackedVector2Array([Vector2(43, y+61), Vector2(46, y+51),
				Vector2(44, y+48), Vector2(56, y+48), Vector2(56, y+59),
				Vector2(52, y+55)]), Color("#183f9c"))
		var baseline := y + 87
		for line in CAPTIONS[i].split("\n"):
			if selected:
				draw_rect(Rect2(8, baseline - 17, 130, 21), Color("#23549c"))
			else:
				draw_string(_regular, Vector2(2, baseline + 2), line, HORIZONTAL_ALIGNMENT_CENTER, 146, 18, Color.BLACK)
			draw_string(_regular, Vector2(0, baseline), line, HORIZONTAL_ALIGNMENT_CENTER, 146, 18, Color.WHITE)
			baseline += 21
	draw_set_transform(Vector2.ZERO)


func _start_button() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#154888")
	style.set_border_width_all(2)
	style.border_color = Color("#052957")
	style.border_width_top = 1
	style.corner_radius_top_right = 14
	style.corner_radius_bottom_right = 14
	style.anti_aliasing = true
	draw_style_box(style, Rect2(-4, 1029, 142, 51))
	_strip(Rect2(0, 1031, 128, 22), Color("#84b6ef"), Color("#235fa1"))
	_strip(Rect2(0, 1053, 128, 23), Color("#154888"), Color("#2765af"))
	var bolt := PackedVector2Array([Vector2(24, 1039), Vector2(42, 1037), Vector2(28, 1050),
		Vector2(41, 1049), Vector2(14, 1071), Vector2(23, 1056), Vector2(12, 1059)])
	draw_polygon(bolt, PackedColorArray([Color("#ffed91"), Color("#ffbd37"), Color.ORANGE,
		Color("#ff8500"), Color("#ff7300"), Color("#ffae21"), Color("#fff7a0")]))
	draw_string(_start, Vector2(53, 1066), "Пуск", HORIZONTAL_ALIGNMENT_LEFT, -1, 25, TEXT)
	draw_string(_start, Vector2(51, 1064), "Пуск", HORIZONTAL_ALIGNMENT_LEFT, -1, 25, Color.WHITE)


func _taskbar() -> void:
	_strip(Rect2(0, 1028, 1920, 9), HIGHLIGHT, Color("#c2cfde"))
	_strip(Rect2(0, 1037, 1920, 43), Color("#c2cfde"), Color("#94aac6"))
	_start_button()
	for i in 3:
		_icon([0, STUDIO, PLAYER][i], 151 + 41 * i, 1040, 27)
	draw_rect(Rect2(270, 1035, 3, 39), HIGHLIGHT)
	draw_rect(Rect2(270, 1035, 1.5, 39), BORDER)
	var app := Rect2(283, 1035, 244, 38)
	draw_rect(app, HIGHLIGHT)
	draw_rect(app, BORDER, false, 1.5)
	for i in (72 if _active else 0):
		var x := 286 + i * 3.34
		draw_line(Vector2(x, 1037), Vector2(x, 1071), Color("#c2d2e6"), 1.4)
	_icon(STUDIO, 290, 1041, 26)
	draw_string(_bold if _active else _regular, Vector2(324, 1061), "bEAT-!T Studio", HORIZONTAL_ALIGNMENT_LEFT, -1, 18, TEXT)
	draw_rect(Rect2(1742, 1035, 171, 38), HIGHLIGHT, false, 2)
	_strip(Rect2(1742, 1035, 170, 37), Color("#95aeca"), Color("#e1ebf8"))
	draw_line(Vector2(1741, 1034), Vector2(1913, 1034), BORDER, 1.5)
	_icon(CHAT, 1749, 1041, 25)
	draw_rect(Rect2(1783, 1050, 6, 9), TEXT)
	draw_colored_polygon(PackedVector2Array([Vector2(1787, 1051), Vector2(1795, 1044),
		Vector2(1795, 1064), Vector2(1787, 1058)]), TEXT)
	for radius in [6, 10]:
		draw_arc(Vector2(1796, 1054), radius, -0.85, 0.85, 12, TEXT, 1.7, true)
	for d in [Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1), Vector2(1,1)]:
		var p: Vector2 = Vector2(1829, 1054) + d * 9
		draw_line(p, p - Vector2(6 * d.x, 0), TEXT, 2)
		draw_line(p, p - Vector2(0, 6 * d.y), TEXT, 2)
	draw_string(_regular, Vector2(1850, 1061), _clock, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, TEXT)


func _draw() -> void:
	_desktop()
	_taskbar()
