extends RefCounted

# Geometry is expressed in scan coordinates. No time, key or score changes.
const SHAPES := ["heart", "steps", "wave", "arches"]


static func plan(notes: Array, timeline: ScanTimeline) -> Dictionary:
	var groups := {}
	for note: Dictionary in notes:
		var index := int(note.pass_index)
		if not groups.has(index):
			groups[index] = []
		groups[index].append(note)
	var result := {}
	var sequence := 0
	var last := -2
	for index: int in groups:
		var group: Array = groups[index]
		if index <= last + 1 or group.size() < 3:
			continue
		var hands := 0
		var clean := true
		for n: Dictionary in group:
			hands |= 1 << int(n.lane)
			if n.type != "tap" or n.get("pattern", "") == "roll":
				clean = false
		if not clean or hands != 3:
			continue
		var shape: String = SHAPES[sequence % SHAPES.size()]
		for n: Dictionary in group:
			var y := timeline.note_y(n, 0, 1)
			n.chain_width = width(shape, y)
		result[index] = shape
		last = index
		sequence += 1
	return result


static func width(shape: String, y: float) -> float:
	match shape:
		"heart":
			if y < 0.28:
				return 0.41 + 0.32 * sqrt(maxf(0, 1.0 - pow((y - 0.28) / 0.28, 2)))
			return 0.73 * cos(PI * 0.5 * pow((y - 0.28) / 0.72, 0.82))
		"steps": return 0.18 + minf(4, floor(y * 5.0)) * 0.15
		"wave": return 0.51 + 0.31 * sin(y * TAU)
		_: return 0.14 + 0.68 * sin(y * PI)


static func draw(canvas: CanvasItem, shape: String, area: Rect2, alpha: float) -> void:
	var center := area.get_center().x
	var half := area.size.x * 0.5
	for side: float in [-1.0, 1.0]:
		var path := PackedVector2Array()
		if shape == "heart":
			for j in 21:
				var angle := j / 20.0 * PI * 0.5
				path.append(Vector2(center + side * half * 0.41 * (1.0 - cos(angle)),
					area.position.y + area.size.y * 0.19 * (1.0 - sin(angle))))
		for i in 81:
			var y := i / 80.0
			var point := Vector2(center + side * half * width(shape, y), area.position.y + area.size.y * y)
			if shape == "steps" and i > 0 and i % 16 == 0:
				path.append(Vector2(path[-1].x, point.y))
			path.append(point)
		canvas.draw_polyline(path, Color(1.0, 0.16, 0.48, alpha * 0.10), 10.0, true)
		canvas.draw_polyline(path, Color(1.0, 0.70, 0.81, alpha * 0.38), 2.5, true)
