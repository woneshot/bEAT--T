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
		if shape == "heart":
			var counts := [0, 0]
			for n: Dictionary in group:
				counts[n.lane] += 1
			if mini(counts[0], counts[1]) < 3:
				shape = "steps"
		var ranks := [0, 0]
		for n: Dictionary in group:
			var y := timeline.note_y(n, 0, 1)
			if shape == "steps":
				n.chain_width = 0.18 + 0.19 * (int(ranks[n.lane]) % 4)
				ranks[n.lane] += 1
			else:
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
		"wave": return 0.51 + 0.31 * sin(y * TAU)
		_: return 0.14 + 0.68 * sin(y * PI)
