extends RefCounted

# Two responding groups of discrete key presses. These are normal taps, so
# holding both keys or relying on OS key repeat never plays the pattern.
const PROFILES := {
	"high": {"minimum": 0.132, "sizes": [4, 3], "rest": 12.0},
	"extra": {"minimum": 0.100, "sizes": [4, 5, 3], "rest": 7.5},
}
const MAX_GAP := 0.211


# Reserve a clear, short change of timbre from native events before slot
# pruning. In particular, a grid-generated hold must not swallow a drum fill.
static func _band(event: Dictionary) -> String:
	var band := String(event.get("dominant_band", ""))
	return "low" if band in ["kick", "bass", "low"] else band


static func calls(events: Array, options: Dictionary) -> Array:
	var profile: Dictionary = PROFILES.get(options.difficulty, {})
	var found := []
	if profile.is_empty() or options.custom_fingers or not options.get("hand_phrases", false):
		return found
	var free := 3.0
	for i in maxi(0, events.size() - 5):
		var first: Dictionary = events[i]
		if first.time_sec < free or first.get("dominant_band", "") == "":
			continue
		for size: int in profile.sizes:
			var end := i + 2 * size
			if end > events.size():
				continue
			var middle: Dictionary = events[i + size]
			var band := _band(middle)
			if band.is_empty() or band == _band(first):
				continue
			var step := float(middle.time_sec - first.time_sec) / size
			if step < maxf(options.min_global_gap_ms * 0.001, profile.minimum) - 0.001 or step > MAX_GAP:
				continue
			var aligned := true
			for j in range(i, end):
				var e: Dictionary = events[j]
				var voice := _band(first) if j < i + size else band
				if _band(e) != voice or e.get("confidence", 0.0) < 0.60 \
						or e.get("duration_sec", 0.0) > 1.4 * step or e.get("sustain_score", 0.0) > 0.4:
					aligned = false
					break
				if j > i:
					var delta := float(e.time_sec - events[j - 1].time_sec)
					if absf(delta - step) > 0.10 * step or delta < profile.minimum - 0.002:
						aligned = false
						break
			if not aligned:
				continue
			found.append({"start": i, "size": size, "step": step})
			free = events[end - 1].time_sec + profile.rest
			break
	return found


static func _restore(notes: Array, analysis: Dictionary, gap: float) -> int:
	var count := 0
	for call: Dictionary in analysis.get("run_candidates", []):
		var events: Array = analysis.events
		var size := int(call.size)
		var first := int(call.start)
		var start := float(events[first].time_sec)
		var last := float(events[first + 2 * size - 1].time_sec)
		if last > analysis.duration_sec - 0.18:
			continue
		var lo := 0
		var busy := 0.0
		while lo < notes.size() and notes[lo].time_sec < start - 0.05:
			busy = maxf(busy, notes[lo].time_sec + notes[lo].duration_sec)
			lo += 1
		if start - busy < gap:
			continue
		var hi := lo
		var valid := true
		while hi < notes.size() and notes[hi].time_sec <= last + 0.05:
			var n: Dictionary = notes[hi]
			if n.pattern in ["roll", "transfer"] or (n.type == "hold" and n.sustain_score > 0.4):
				valid = false
				break
			hi += 1
		# Never leave an unvoiced grid filler immediately after a complete response.
		while hi < notes.size() and notes[hi].time_sec < last + 0.40 and notes[hi].source_event_index < 0 \
				and notes[hi].type == "tap" and notes[hi].pattern == "":
			hi += 1
		if not valid or hi == lo or (hi < notes.size() and notes[hi].time_sec - last < gap):
			continue
		var begin := 0 if events[first].dominant_band in ["kick", "bass", "low"] else 1
		var taps := []
		for j in 2 * size:
			var e: Dictionary = events[first + j]
			var tap := {
				"time_sec": e.time_sec, "lane": begin if j < size else 1 - begin,
				"type": "tap", "duration_sec": 0.0, "pattern": "", "accent": j % size == 0,
				"source_event_index": first + j, "role": e.role, "register": e.get("register", "unknown"),
				"strength": e.salience, "energy": e.get("energy", 0.0), "sustain_score": e.get("sustain_score", 0.0),
				"pitch": e.get("pitch", -1.0), "motif_id": e.motif_id, "phrase_id": e.phrase_id, "bar_index": e.bar_index,
				"skeleton_tier": e.skeleton_tier, "timing_mode": "onset_anchored", "mapping_reason": "timbre_response",
				"layer": 1, "seed": notes[lo].seed, "seed_profile": notes[lo].seed_profile,
			}
			_mark(tap, j % size, size)
			taps.append(tap)
		notes.assign(notes.slice(0, lo) + taps + notes.slice(hi))
		count += 1
	return count


static func _mark(tap: Dictionary, step: int, size: int) -> void:
	tap.x_offset = snappedf(lerpf(0.12, 0.88, float(step) / (size - 1)), 0.001)
	tap.figure = "hand_run"
	tap.run_index = step
	tap.run_length = size


static func apply(notes: Array, options: Dictionary, beat: float, analysis: Dictionary = {}) -> Dictionary:
	var profile: Dictionary = PROFILES.get(options.difficulty, {})
	var stats := {"figures": 0, "taps": 0, "longest": 0}
	if profile.is_empty() or not options.get("hand_phrases", false) or options.get("custom_fingers", false):
		return stats
	var ordinary := float(options.min_same_lane_interval_ms) / 1000.0
	var minimum := maxf(profile.minimum, options.min_global_gap_ms * 0.001)
	stats.restored = _restore(notes, analysis, ordinary)
	var free := 0.0
	var i := 0
	while i + 6 <= notes.size():
		var first: Dictionary = notes[i]
		if first.get("figure", "") == "hand_run":
			var length := int(first.run_length)
			i += length * 2
			free = float(notes[i - 1].time_sec) + float(profile.rest)
			stats.figures += 1
			stats.taps += length * 2
			stats.longest = maxi(stats.longest, length)
			continue
		if first.type == "hold":
			free = maxf(free, first.time_sec + first.duration_sec + ordinary)
		if first.time_sec < free or first.get("intensity_stage", "") == "rest":
			i += 1
			continue
		var chosen := 0
		var lead := -1
		var best := 0.0
		for size: int in profile.sizes:
			var end := i + size * 2
			if end > notes.size():
				continue
			var lane := _entrance(notes, i, end, ordinary)
			if lane < 0:
				continue
			var value := _score(notes, i, size, minimum, beat)
			if value > best:
				best = value
				chosen = size
				lead = lane
		if chosen == 0:
			i += 1
			continue
		for j in chosen * 2:
			var tap: Dictionary = notes[i + j]
			var step := j % chosen
			tap.lane = lead if j < chosen else 1 - lead
			_mark(tap, step, chosen)
		i += chosen * 2
		free = float(notes[i - 1].time_sec) + float(profile.rest)
		stats.figures += 1
		stats.taps += chosen * 2
		stats.longest = maxi(stats.longest, chosen)
	return stats


static func _entrance(notes: Array, start: int, end: int, gap: float) -> int:
	var lane := int(notes[start].lane)
	if start > 0:
		var prev: Dictionary = notes[start - 1]
		if notes[start].time_sec - prev.time_sec < 0.002:
			return -1
		if notes[start].time_sec - prev.time_sec < gap + 0.06:
			lane = 1 - int(prev.lane)
	if end < notes.size():
		var exit: Dictionary = notes[end]
		if exit.time_sec - notes[end - 1].time_sec < 0.002:
			return -1
		if exit.time_sec - notes[end - 1].time_sec < gap + 0.06 and exit.lane != lane:
			return -1
	# A chord on either side occupies both hands.
	for j in range(maxi(0, start - 2), start):
		if notes[j].lane == lane and notes[start].time_sec - notes[j].time_sec < gap:
			return -1
	for j in range(end, mini(end + 2, notes.size())):
		if notes[j].lane != lane and notes[j].time_sec - notes[end - 1].time_sec < gap:
			return -1
	return lane


static func _score(notes: Array, start: int, size: int, minimum: float, beat: float) -> float:
	var first: Dictionary = notes[start]
	var answer: Dictionary = notes[start + size]
	var step := (float(notes[start + 2 * size - 1].time_sec) - float(first.time_sec)) / (2 * size - 1)
	if step < minimum - 0.0001 or step > MAX_GAP:
		return 0.0
	var supported := 0
	var agreement := 0
	for j in 2 * size:
		var n: Dictionary = notes[start + j]
		if n.has("figure") or n.type != "tap" or n.pattern != "" or n.get("source_event_index", -1) < 0:
			return 0.0
		if n.get("phrase_id", 0) != first.get("phrase_id", 0) or n.get("intensity_stage", "") == "rest":
			return 0.0
		if j > 0:
			var delta := float(n.time_sec - notes[start + j - 1].time_sec)
			if delta < minimum - 0.0001 or absf(delta - step) > step * 0.16:
				return 0.0
		var head := first if j < size else answer
		agreement += int(n.get("role", "") == head.get("role", "") and n.get("role", "") != "UNKNOWN")
		supported += int(n.get("skeleton_tier", 9) <= 1 or n.get("accent", false))
	var accented: bool = first.get("accent", false) and answer.get("accent", false)
	var voices: bool = first.get("role", "") != answer.get("role", "") and agreement >= ceili(1.5 * size)
	var beats := step * size / maxf(beat, 0.001)
	var metric := absf(beats - roundf(beats)) <= 0.08
	if not voices and not (accented and (metric or agreement >= size + 1)):
		return 0.0
	if supported < size:
		return 0.0
	return 1.0 + float(voices) + 0.4 * float(metric) + 0.15 * float(size == 4) + 0.1 * supported / size
