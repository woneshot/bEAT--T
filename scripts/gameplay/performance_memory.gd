extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")


# Store what survived hand assignment and timing repair, never a cross-song template.
static func apply(notes: Array, analysis: Dictionary, options: Dictionary, beat: float) -> Dictionary:
	var stats := {"recognized": 0, "replayed": 0, "adapted": 0, "declined": 0}
	var phrases: Array = analysis.get("musical_structure", {}).get("phrases", [])
	var events: Array = analysis.get("events", [])
	var played: Array[Array] = []
	var out := []
	var i := 0
	for p: Dictionary in phrases:
		var start := i
		while i < notes.size() and notes[i].time_sec < p.end_sec - 0.0005:
			i += 1
		var current := notes.slice(start, i)
		var ref := int(p.get("repeat_of", -1))
		if ref >= 0 and p.has("links"):
			stats.recognized += 1
			var revised := _echo(played[ref], current, p.links)
			if not revised.is_empty() and _fits(out, revised, notes, i, options, beat):
				current = revised
				stats.adapted += 1
			else:
				stats.declined += 1
		elif ref >= 0 and p.repeat_kind in ["EXACT_REPEAT", "TRANSPOSED_REPEAT", "TIMESTRETCHED_REPEAT", "VARIATION"]:
			stats.recognized += 1
			var original: Dictionary = phrases[ref]
			var candidate := _recall(played[ref], current, events, original, p, analysis.duration_sec)
			if not candidate.is_empty() and _fits(out, candidate, notes, i, options, beat):
				current = candidate
				if p.repeat_kind == "EXACT_REPEAT":
					stats.replayed += 1
				else:
					stats.adapted += 1
			else:
				stats.declined += 1
		played.append(current)
		out.append_array(current)
	if stats.replayed + stats.adapted > 0:
		out.append_array(notes.slice(i))
		notes.assign(out)
	return stats


# Approximate repeats preserve the new attacks, gaps and durations. Only
# transfer hands for runs of corresponding, independent single taps.
static func _echo(source: Array, target: Array, links: Dictionary) -> Array:
	var taps := {}
	for i in source.size():
		if _solo(source, i):
			taps[int(source[i].source_event_index)] = i
	var result := target.duplicate()
	var run := 0
	var last := -2
	var changed := false
	for i in target.size():
		var ref := int(taps.get(links.get(int(target[i].source_event_index), -1), -1))
		if ref < 0 or not _solo(target, i):
			run = 0
			continue
		run = run + 1 if ref == last + 1 else 1
		last = ref
		if run < 3:
			continue
		for k in range(3 if run == 3 else 1):
			var model: Dictionary = source[ref - k]
			if target[i - k].lane != model.lane:
				var copy: Dictionary = target[i - k].duplicate()
				copy.lane = model.lane
				copy.x_offset = model.x_offset
				copy.mapping_reason = "phrase_rhythmic_echo"
				result[i - k] = copy
				changed = true
	return result if changed else []


static func _solo(notes: Array, i: int) -> bool:
	var n: Dictionary = notes[i]
	return n.type == "tap" and n.pattern == "" and n.source_event_index >= 0 \
			and (i == 0 or n.time_sec - notes[i - 1].time_sec > 0.002) \
			and (i + 1 == notes.size() or notes[i + 1].time_sec - n.time_sec > 0.002)


static func _recall(source: Array, target: Array, events: Array, a: Dictionary, b: Dictionary, duration: float) -> Array:
	if source.size() < 3 or target.is_empty() or a.start_sec < Settings.INTRO_SECONDS - 0.001:
		return []
	var n: int = int(b.prefix_events) if b.repeat_kind == "VARIATION" else b.event_indices.size()
	if n < 3 or n > a.event_indices.size():
		return []
	var origin := float(events[a.event_indices[0]].time_sec)
	var dest := float(events[b.event_indices[0]].time_sec)
	var ratio := float(b.tempo_scale) if b.repeat_kind == "TIMESTRETCHED_REPEAT" else 1.0
	var cut := float(b.end_sec)
	var source_cut := float(a.end_sec)
	if n < b.event_indices.size():
		cut = events[b.event_indices[n]].time_sec - 0.04
		source_cut = events[a.event_indices[n]].time_sec - 0.04
	var result := []
	for note: Dictionary in source:
		if note.time_sec >= source_cut:
			break
		if note.pattern in ["transfer", "roll"] or note.time_sec + note.duration_sec > source_cut + 0.001:
			return []
		var k: int = a.event_indices.find(int(note.source_event_index))
		if k < 0 or k >= n:
			return []
		var id := int(b.event_indices[k])
		var e: Dictionary = events[id]
		var t := dest + (float(note.time_sec) - origin) * ratio
		var length := float(note.duration_sec) * ratio
		if t < b.start_sec - 0.0005 or t >= cut - 0.0005 or t + length > minf(cut, duration - 0.18):
			return []
		# Never detach a head from a local attack to preserve a template.
		if absf(t - e.time_sec) > 0.050:
			return []
		var copy := note.duplicate()
		copy.merge({
			"time_sec": t, "duration_sec": length, "source_event_index": id,
			"phrase_id": b.phrase_id, "bar_index": e.bar_index, "section": b.section_id,
			"motif_id": e.motif_id, "pitch": e.get("pitch", -1.0), "register": e.get("register", "unknown"), "role": e.role,
			"energy": e.get("energy", 0.0), "sustain_score": e.get("sustain_score", 0.0),
			"quantization_error_sec": t - float(e.time_sec), "mapping_reason": "phrase_" + b.repeat_kind.to_lower(),
		}, true)
		result.append(copy)
	if result.is_empty():
		return []
	for note: Dictionary in target:
		if note.time_sec >= cut:
			result.append(note)
		elif note.pattern in ["roll", "transfer"] or note.time_sec + note.duration_sec > cut + 0.001:
			return []
	return result


# Include both seams and any held key reaching the replacement.
static func _fits(left: Array, middle: Array, right: Array, end: int, options: Dictionary, beat: float) -> bool:
	var margin := maxf(beat * options.chord_cooldown_beats, options.transfer_guard_sec)
	var start := maxi(0, left.size() - 4)
	while start > 0 and (left[start].time_sec > middle[0].time_sec - margin \
			or absf(left[start].time_sec - left[start - 1].time_sec) < 0.0005):
		start -= 1
	var finish := mini(right.size(), end + 4)
	while finish < right.size() and (right[finish].time_sec < middle[-1].time_sec + margin \
			or absf(right[finish].time_sec - right[finish - 1].time_sec) < 0.0005):
		finish += 1
	var region := left.slice(start) + middle + right.slice(end, finish)
	var busy := [-100.0, -100.0]
	for k in range(start - 1, -1, -1):
		if left[k].time_sec < middle[0].time_sec - 30.0:
			break
		if left[k].type == "hold":
			busy[left[k].lane] = maxf(busy[left[k].lane], left[k].time_sec + left[k].duration_sec)
	var previous := -100.0
	var chord := -100.0
	var last := -1
	var count := 0
	var i := 0
	while i < region.size():
		var note: Dictionary = region[i]
		var t := float(note.time_sec)
		if t - previous < options.min_global_gap_ms * 0.001 - 0.002 or note.pattern in ["roll", "transfer"]:
			return false
		if t - previous >= maxf(beat * 2.0, 1.2):
			last = -1
		var pair := i + 1 < region.size() and absf(region[i + 1].time_sec - t) < 0.0005
		if pair:
			if t - chord < beat * options.chord_cooldown_beats - 0.003 or options.max_chord_size < 2:
				return false
			chord = t
			last = -1
		else:
			count = count + 1 if last == note.lane else 1
			last = note.lane
			if count > options.max_consecutive_same_lane and busy[1 - last] < t + 0.001:
				return false
		for k in 2 if pair else 1:
			var n: Dictionary = region[i + k]
			if t - busy[n.lane] < options.min_same_lane_interval_ms * 0.001 - 0.003:
				return false
			busy[n.lane] = t + float(n.duration_sec)
		i += 2 if pair else 1
		previous = t
	return true


static func dual_count(notes: Array) -> int:
	var pairs := 0
	for i in range(1, notes.size()):
		if notes[i].type == "hold" and notes[i - 1].type == "hold" \
				and absf(notes[i].time_sec - notes[i - 1].time_sec) < 0.0005:
			pairs += 1
	return pairs
