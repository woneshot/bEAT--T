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
	var last_heart := -8
	for index: int in groups:
		var group: Array = groups[index]
		if index <= last + 1 or group.size() < 2 or not _all_taps(group):
			continue
		var shape: String = SHAPES[1 + sequence % 3]
		if index >= last_heart + 7:
			var pair := group
			if not _balanced(pair) and groups.has(index + 1):
				pair = group + groups[index + 1]
			if _balanced(pair) and _all_taps(pair) and float(pair.back().time_sec) - float(pair.front().time_sec) <= 1.35:
				_place_heart(pair, timeline)
				result[index] = "heart"
				last = int(pair.back().pass_index)
				last_heart = index
				continue
		if group.size() < 3 or not group.any(func(n: Dictionary) -> bool: return n.lane != group[0].lane):
			continue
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


static func _all_taps(notes: Array) -> bool:
	return notes.all(func(n: Dictionary) -> bool: return n.type == "tap" and n.get("pattern", "") != "roll" and n.get("figure", "") == "")


static func _balanced(notes: Array) -> bool:
	var counts := [0, 0]
	for n: Dictionary in notes:
		counts[n.lane] += 1
	return mini(counts[0], counts[1]) >= 3


static func _place_heart(notes: Array, timeline: ScanTimeline) -> void:
	# Rank each hand by actual screen height, including the return sweep.
	# The second-highest tap creates the notch when there are enough attacks.
	for hand in 2:
		var side := notes.filter(func(n: Dictionary) -> bool: return n.lane == hand)
		side.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return timeline.note_y(a, 0, 1) < timeline.note_y(b, 0, 1))
		var shoulder := 2 if side.size() >= 4 else 1
		side[0].chain_width = 0.43
		if shoulder == 2:
			side[1].chain_width = 0.12
		for i in range(shoulder, side.size()):
			var t := float(i - shoulder) / float(side.size() - shoulder - 1)
			side[i].chain_width = lerpf(0.72, 0.10, t)


static func width(shape: String, y: float) -> float:
	if shape == "wave":
		return 0.51 + 0.31 * sin(y * TAU)
	return 0.14 + 0.68 * sin(y * PI)
