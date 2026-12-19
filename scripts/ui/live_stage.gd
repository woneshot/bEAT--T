extends Node2D

## Desktop and window furniture, independent of the audio clock and chart.
const Surface = preload("res://scripts/ui/beatdesk_surface.gd")
const FRAME := Rect2(331, 32, 1258, 964)
const WORKSPACE := Rect2(0, 0, 1920, 1028)
const TASK := Rect2(283, 1035, 244, 38)
const START := Rect2(0, 1028, 138, 52)
const LIGHT := Color("#f6fbff")
const EDGE := Color("#697789")
const INK := Color("#102237")

@onready var _wall: Sprite2D = $Alloy
@onready var _glass: ColorRect = $Glass
var _font := SystemFont.new()
var _field: Rect2
var window_transform := Transform2D.IDENTITY
var minimized := false
var maximized := false
var launcher := false
var _desktop_drag := false
var _dragging := false
var _anchor := Vector2.ZERO
var _offset := Vector2.ZERO
var _pressed := ""
var _hover := ""


func align_field(field: Rect2) -> void:
	_field = field
	var size := _wall.texture.get_size()
	_wall.scale = Vector2.ONE * maxf(1952.0 / size.x, 1100.0 / size.y)
	_font.font_names = PackedStringArray(["Tahoma", "Arial", "DejaVu Sans"])
	_font.font_weight = 700
	_layout()


func present(seconds: float, motion: bool) -> void:
	var drift := Vector2(12 * sin(seconds * 0.3), 7 * sin(seconds * 0.46))
	_wall.position = Vector2(960, 540) + (drift if motion else Vector2.ZERO)


func _layout() -> void:
	window_transform = Transform2D(0, _offset)
	if maximized:
		var factor := WORKSPACE.size.y / FRAME.size.y
		window_transform = Transform2D(0, Vector2.ONE * factor, 0,
			WORKSPACE.get_center() - FRAME.get_center() * factor)
	_glass.position = window_transform * _field.position
	_glass.size = window_transform.get_scale() * _field.size
	_glass.visible = not minimized
	$Desktop.set_active(not minimized and not launcher)
	queue_redraw()


func restore() -> void:
	$Desktop.clear_selection()
	_desktop_drag = false
	minimized = false
	launcher = false
	_pressed = ""
	_dragging = false
	_layout()


func _button_rect(index: int) -> Rect2:
	var r := WORKSPACE if maximized else FRAME
	return Rect2(r.end.x - 97 + index * 31, r.position.y + 6, 27, 26)


func _target(p: Vector2) -> String:
	if START.has_point(p):
		return "start"
	if launcher:
		if Rect2(4, 890, 337, 138).has_point(p):
			return ["studio", "fullscreen", "close"][int((p.y - 890) / 46)]
		return "dismiss"
	if TASK.has_point(p):
		return "studio" if minimized else "minimize"
	if minimized:
		return ""
	for i in 3:
		if _button_rect(i).has_point(p):
			return ["minimize", "maximize", "close"][i]
	var r := WORKSPACE if maximized else FRAME
	if Rect2(r.position, Vector2(r.size.x, 38)).has_point(p):
		return "title"
	if Rect2(1510, 958, 70, 32).has_point(window_transform.affine_inverse() * p):
		return "pause"
	return ""


func pointer(event: InputEventMouse) -> String:
	var p := event.position
	if _dragging and event is InputEventMouseMotion:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_offset = (p - _anchor).clamp(-FRAME.position, WORKSPACE.end - FRAME.end).round()
			_layout()
			return ""
		_dragging = false
	var target := _target(p)
	var frame := WORKSPACE if maximized else Rect2(FRAME.position + _offset, FRAME.size)
	var click: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	if click and event.pressed and not launcher:
		_desktop_drag = WORKSPACE.has_point(p) and (minimized or not frame.has_point(p))
		if not _desktop_drag:
			$Desktop.clear_selection()
	if _desktop_drag:
		if $Desktop.desktop_pointer(event):
			restore()
			return "studio"
		if click and not event.pressed:
			_desktop_drag = false
		return ""
	if Rect2(190, 1035, 34, 39).has_point(p) and not launcher:
		target = "studio"
	if Rect2(1814, 1035, 30, 39).has_point(p) and not launcher:
		target = "fullscreen"
	if _hover != target:
		_hover = target
		queue_redraw()
	if not event is InputEventMouseButton or event.button_index != MOUSE_BUTTON_LEFT:
		return ""
	queue_redraw()
	if event.pressed:
		_pressed = target
		if target == "title":
			if event.double_click:
				maximized = not maximized
				_layout()
			elif not maximized:
				_dragging = true
				_anchor = p - _offset
		if target == "dismiss":
			launcher = false
			_layout()
		return ""
	_dragging = false
	var action := _pressed
	_pressed = ""
	if action.is_empty() or action != target:
		return ""
	launcher = action == "start" and not launcher
	match action:
		"studio", "close":
			minimized = false
		"minimize":
			minimized = true
		"maximize":
			maximized = not maximized
	_layout()
	return action


func _gradient(r: Rect2, a: Color, b: Color) -> void:
	draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y),
		r.end, Vector2(r.position.x, r.end.y)]), PackedColorArray([a, a, b, b]))


func _title(r: Rect2) -> void:
	var x := r.position.x
	var y := r.position.y
	_gradient(Rect2(x+1, y+1, r.size.x-2, 15), Color("#779cdc"), Color("#315f9d"))
	_gradient(Rect2(x+1, y+16, r.size.x-2, 22), Color("#295893"), Color("#103262"))
	draw_texture_rect_region(Surface.ICONS, Rect2(x+8, y+6, 26, 26), Rect2(288, 0, 96, 96))
	var title := "bEAT-!T Studio  —  Active Scan"
	draw_string(_font, Vector2(x+43, y+28), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, INK)
	draw_string(_font, Vector2(x+42, y+26), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE)
	for i in 3:
		var b := _button_rect(i)
		var action: String = ["minimize", "maximize", "close"][i]
		var down := _pressed == action and _hover == action
		var top := Color("#ffad85") if i == 2 else Color.WHITE
		var bottom := Color("#bf3108") if i == 2 else Color("#9fb2ca")
		if _hover == action:
			bottom = bottom.lightened(0.24)
		draw_rect(b.grow(1), INK)
		_gradient(b, bottom if down else top, top if down else bottom)
		draw_rect(b.grow(-1), Color(LIGHT, 0.7), false, 1)
		var c := b.get_center() + (Vector2.ONE if down else Vector2.ZERO)
		if i == 0:
			draw_rect(Rect2(c + Vector2(-7, 4), Vector2(14, 3)), INK)
		elif i == 1:
			if maximized:
				draw_rect(Rect2(c + Vector2(-3,-7), Vector2(10,10)), INK, false, 2)
				draw_rect(Rect2(c + Vector2(-7,-3), Vector2(10,10)), LIGHT)
			var box := Rect2(c + Vector2(-7,-3), Vector2(10,10)) if maximized else Rect2(c - Vector2(7,6), Vector2(14,12))
			draw_rect(box, INK, false, 2)
			draw_line(box.position, box.position + Vector2(box.size.x, 0), INK, 3)
		else:
			for d in [Vector2(6,6), Vector2(6,-6)]:
				draw_line(c-d, c+d, Color.WHITE, 2.5, true)


func _draw() -> void:
	if minimized:
		return
	var r := WORKSPACE if maximized else Rect2(FRAME.position + _offset, FRAME.size)
	if not maximized:
		for i in range(1, 6):
			draw_rect(Rect2(r.position + Vector2(2, 4), r.size).grow(i * 2), Color(Color.BLACK, 0.14), false, 2.5)
	draw_rect(r, EDGE, false, 2)
	draw_rect(r.grow(-1.5), LIGHT, false, 1.5)
	var field := window_transform * _field
	_gradient(Rect2(r.position.x+2, r.position.y+38, r.size.x-4, field.position.y-r.position.y-38),
		Color("#f6f8fb"), Color("#c1ccda"))
	_gradient(Rect2(r.position.x+2, field.end.y, r.size.x-4, r.end.y-field.end.y-2),
		Color("#f6f8fb"), Color("#c2cfde"))
	for side in [-1, 1]:
		var x := r.position.x + 2 if side < 0 else field.end.x
		draw_rect(Rect2(x, field.position.y, field.position.x-r.position.x-2, field.size.y), Color("#c4d0df"))
	_title(r)
	draw_set_transform_matrix(window_transform)
	draw_rect(_field.grow(4), LIGHT, false, 2)
	draw_rect(_field.grow(2), EDGE, false, 2)
	draw_rect(_field, INK, false, 2)
	for x in range(410, 1560, 50):
		draw_line(Vector2(x, 166), Vector2(x, 866), Color(LIGHT, 0.038))
	for y in range(216, 866, 50):
		draw_line(Vector2(360, y), Vector2(1560, y), Color(LIGHT, 0.047))
	for side in [-1, 1]:
		for i in 41:
			var p := Vector2(960 + side * 598, 218 + i * 14.9)
			draw_line(p, p - Vector2(side * (17 if i % 5 == 0 else 7), 0), Color("#759ebb"), 1.3)
	for y in [952, 954]:
		draw_line(Vector2(334, y), Vector2(1586, y), EDGE if y == 952 else LIGHT, 1.5)


func draw_launcher(canvas: CanvasItem) -> void:
	var r := Rect2(4, 890, 337, 138)
	canvas.draw_rect(r.grow(4), EDGE)
	canvas.draw_rect(r.grow(2), LIGHT)
	var labels := ["bEAT-!T Studio", "Полный экран     F11", "Закрыть студию…"]
	for i in 3:
		var y := 890 + i * 46
		var selected: bool = _hover == ["studio", "fullscreen", "close"][i]
		if selected:
			canvas.draw_rect(Rect2(4, y, 337, 46), Color("#25579a"))
		canvas.draw_texture_rect_region(Surface.ICONS, Rect2(14, y+5, 36, 36), Rect2([3,6,0][i] * 96, 0, 96, 96))
		canvas.draw_string(_font, Vector2(62, y+30), labels[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 19, Color.WHITE if selected else INK)
