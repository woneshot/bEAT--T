extends RefCounted

# The detector supplies [time, strength, band, votes]. Matching is separate
# from moving a note: even a locked timestamp can inform the choice of hand.
const VERSION := 1
const GROUP_EPS := 0.001
const GRID_EPS := 0.00025
const MAX_INTERVAL := 1.0


static func match_peaks(notes: Array, attacks: Array, beat: float) -> int:
	if attacks.is_empty():
		return 0
	var radius := minf(0.040, beat * 0.085)
	var first := 0
	var matches := 0
	for note: Dictionary in notes:
		var time := float(note.time_sec)
		while first < attacks.size() and float(attacks[first][0]) < time - radius:
			first += 1
		var score := 0.47
		var i := first
		while i < attacks.size() and float(attacks[i][0]) <= time + radius:
			var candidate: Array = attacks[i]
			var value := float(candidate[1]) - 0.24 * absf(float(candidate[0]) - time) / radius
			if value > score:
				score = value
				note.attack = candidate
			i += 1
		matches += int(note.has("attack"))
	return matches


# Work in groups, so a chord in the middle of a stream does not split it.
# Compare the original intervals before moving any tap. No rounding to beats:
# triplets and repeated long-short (swing / dotted) pairs keep their own IOIs.
static func protected_groups(times: PackedFloat64Array) -> PackedByteArray:
	var keep := PackedByteArray()
	keep.resize(times.size())
	for i in range(2, times.size()):
		var last := times[i] - times[i - 1]
		var prev := times[i - 1] - times[i - 2]
		if maxf(last, prev) > MAX_INTERVAL:
			continue
		if absf(last - prev) <= GRID_EPS:
			for j in range(i - 2, i + 1):
				keep[j] = 1
		elif i >= 4 and last + prev <= MAX_INTERVAL:
			var earlier := times[i - 2] - times[i - 3]
			var first := times[i - 3] - times[i - 4]
			if absf(last - earlier) <= GRID_EPS and absf(prev - first) <= GRID_EPS:
				for j in range(i - 4, i + 1):
					keep[j] = 1
	return keep


static func align(notes: Array, passes: Array[Dictionary], options: Dictionary, end: float) -> Dictionary:
	var times := PackedFloat64Array()
	var starts := PackedInt32Array()
	for i in notes.size():
		var t := float(notes[i].time_sec)
		if times.is_empty() or t - times[-1] >= GROUP_EPS:
			starts.append(i)
			times.append(t)
	starts.append(notes.size())
	var keep := protected_groups(times)
	var gap := float(options.min_global_gap_ms) / 1000.0
	var finger := float(options.double_interval_ms) / 1000.0
	var last_end := [-INF, -INF]
	var moved := 0
	var protected_count := 0
	var pass_index := 0
	for g in times.size():
		var t := times[g]
		var i := starts[g]
		var note: Dictionary = notes[i]
		while pass_index + 1 < passes.size() and t >= float(passes[pass_index].end_sec) - 0.0005:
			pass_index += 1
		if starts[g + 1] == i + 1 and note.has("attack") and note.type == "tap" and note.pattern == "":
			var target := float(note.attack[0])
			if keep[g]:
				protected_count += 1
			elif absf(target - t) >= 0.003 and target >= GameSettings.INTRO_SECONDS and target <= end:
				var left := float(passes[pass_index].start_sec) - 0.0005
				var right := float(passes[pass_index].end_sec) - 0.0005
				if target >= left and target < right and target - float(last_end[note.lane]) >= finger \
						and _clear(notes, i, target, gap, finger):
					note.time_sec = target
					note.timing_mode = "attack"
					# Preserve the original quantization error, separately record
					# the signed displacement from the planned musical position.
					note.timing_correction_sec = target - t
					moved += 1
		for j in range(i, starts[g + 1]):
			var item: Dictionary = notes[j]
			last_end[item.lane] = float(item.time_sec) + float(item.duration_sec)
			item.erase("attack")
	return {"aligned": moved, "protected": protected_count}


static func _clear(notes: Array, index: int, target: float, gap: float, finger: float) -> bool:
	var lane := int(notes[index].lane)
	for direction: int in [-1, 1]:
		var j := index + direction
		while j >= 0 and j < notes.size():
			var other: Dictionary = notes[j]
			var distance := (float(other.time_sec) - target) * direction
			var adjacent := absi(j - index) == 1
			if not adjacent and distance > maxf(gap, finger) + 0.05:
				break
			if distance < gap or (other.lane == lane and distance < finger):
				return false
			if other.pattern in ["transfer", "roll"] or (adjacent and other.type == "hold"):
				return false
			j += direction
	return true
