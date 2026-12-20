extends RefCounted

# Unit costs: wrong voice, unsupported transition, physical effort, deviation
# from the existing motif. The last four fingers determine the short history.
const WEIGHTS := Vector4(0.32, 0.31, 0.25, 0.12)
const WINDOW := 16
const WIDTH := 8


static func _voice(note: Dictionary) -> int:
	if note.has("attack") and note.attack[1] >= 0.68:
		return 0 if note.attack[2] <= 1 else 1
	match note.get("role", ""):
		"KICK", "BASS": return 0
		"SNARE", "HI_HAT", "CYMBAL": return 1
		"LEAD", "MELODY", "RIFF":
			if note.get("pitch", -1.0) >= 0.0:
				return int(note.pitch >= 62.0)
	return -1


static func _solo(notes: Array, i: int) -> bool:
	var n: Dictionary = notes[i]
	return n.type == "tap" and n.get("pattern", "") == "" \
			and (i == 0 or n.time_sec - notes[i - 1].time_sec > 0.002) \
			and (i + 1 == notes.size() or notes[i + 1].time_sec - n.time_sec > 0.002)


static func _better(a: Dictionary, b: Dictionary) -> bool:
	if a.score == b.score:
		return a.path < b.path
	return a.score < b.score


static func _cost(path: int, lane: int, step: Dictionary) -> Vector4:
	var repeated := (path & 1) == lane
	var timbre := float(step.voice >= 0 and step.voice != lane)
	var transition := 0.0
	var effort := 0.0
	if repeated:
		transition = 0.0 if step.support else 1.0
		effort = minf(1.0, step.speed + (0.35 if (path & 6) == 0 or (path & 6) == 6 else 0.0))
	elif step.support:
		transition = 0.38
	var change := float(lane != step.original) * (1.0 if step.motif else 0.45)
	return Vector4(timbre, transition, effort, change)


static func _search(notes: Array, first: int, end: int, minimum: float, width: int) -> Dictionary:
	var beam := [{"path": 0, "score": 0.0, "parts": Vector4.ZERO}]
	var original := 0
	var baseline := Vector4.ZERO
	var previous_voice := -1
	for i in range(first, end):
		var note: Dictionary = notes[i]
		var voice := _voice(note)
		var head := i - first
		var delta := float(note.time_sec - notes[i - 1].time_sec) if head > 0 else INF
		var support := voice >= 0 and voice == previous_voice
		var step := {"voice": voice, "original": note.lane, "motif": note.get("motif_id", -1) >= 0,
			"support": support, "speed": clampf((0.33 - delta) / maxf(0.33 - minimum, 0.05), 0.0, 1.0)}
		previous_voice = voice
		# Lock both ends, including the approach to a chord or a hold.
		var fixed := head < 2 or i >= end - 2
		var best := {}
		for state: Dictionary in beam:
			var path := int(state.path)
			for lane in 2:
				if fixed and note.lane != lane:
					continue
				if head > 0 and (path & 1) == lane:
					if delta < minimum - 0.0001 or (head >= 2 and (path & 3) == 3 * lane):
						continue
					if not support and not fixed:
						continue
				if head >= 2 and ((path >> 1) & 1) == lane and note.time_sec - notes[i - 2].time_sec < minimum - 0.0001:
					continue
				var key := (path << 1) | lane
				var parts: Vector4 = state.parts
				if head > 0:
					parts += _cost(path, lane, step)
				var score := parts.dot(WEIGHTS)
				var id := key & 15
				if not best.has(id) or score < best[id].score:
					best[id] = {"path": key, "score": score, "parts": parts}
		if best.is_empty():
			return {}
		beam = best.values()
		beam.sort_custom(_better)
		if beam.size() > width:
			beam.resize(width)
		if head > 0:
			baseline += _cost(original, note.lane, step)
		original = (original << 1) | int(note.lane)
	if beam[0].score >= baseline.dot(WEIGHTS) - 0.001:
		return {}
	return {"path": beam[0].path, "gain": baseline - beam[0].parts}


static func optimize(notes: Array, options: Dictionary, beat: float, width: int = WIDTH) -> Dictionary:
	var minimum := float(options.double_interval_ms) * 0.001
	var i := 0
	var free := 0.0
	var stats := {"windows": 0, "changed": 0, "doubles": 0, "width": width}
	var gain := Vector4.ZERO
	while i < notes.size():
		var n: Dictionary = notes[i]
		if n.type == "hold":
			free = maxf(free, n.time_sec + n.duration_sec + minimum)
		if n.time_sec < free or not _solo(notes, i):
			i += 1
			continue
		var end := i + 1
		while end < mini(notes.size(), i + WINDOW) and _solo(notes, end):
			if notes[end].time_sec - notes[end - 1].time_sec > beat * 1.15:
				break
			if notes[end].get("phrase_id", 0) != n.get("phrase_id", 0):
				break
			end += 1
		if end - i >= 6:
			stats.windows += 1
			var result := _search(notes, i, end, minimum, maxi(1, width))
			if not result.is_empty():
				gain += result.gain
				stats.changed += 1
				for j in range(i + 2, end - 2):
					var tap: Dictionary = notes[j]
					var lane := (int(result.path) >> (end - 1 - j)) & 1
					if tap.lane != lane:
						tap.lane = lane
						tap.x_offset = 1.0 - float(tap.get("x_offset", 0.5))
					stats.doubles += int(notes[j - 1].lane == lane)
		i = end
	stats.gain = {"voice": gain.x, "transition": gain.y, "effort": gain.z, "motif": gain.w}
	return stats
