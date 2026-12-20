extends RefCounted

# Compare bounded, beat-synchronous event sequences, never raw audio frames.
const HISTORY := 64
const MIN_EVENTS := 4
const MAX_EVENTS := 128
const MELODIC := ["MELODY", "LEAD", "VOCAL", "RIFF", "BASS", "HARMONY", "PAD"]


static func boundaries(features: Array, first: int, end: int, width: int) -> PackedInt32Array:
	var cuts := PackedInt32Array([first])
	var start := first
	for i in range(first + 1, end + 1):
		# Keep complete gaps distinct, so pre-roll and rests don't split the next figure.
		if i < end and (features[i].event_count == 0) == (features[i - 1].event_count == 0):
			continue
		var count := ceili(float(i - start) / width)
		for k in range(1, count + 1):
			cuts.append(start + roundi(float(i - start) * k / count))
		start = i
	return cuts


static func describe(events: Array, structure: Dictionary) -> void:
	var phrases: Array = structure.phrases
	var sections: Array = structure.sections
	var families := {}
	var previous := 0.0
	for s: Dictionary in sections:
		var family := int(s.id) if s.repeat_of < 0 else int(sections[s.repeat_of].section_family_id)
		var intensity := clampf(0.5 * sqrt(maxf(0.0, s.relative_energy * s.relative_density)), 0.0, 1.0)
		var roles: Array = s.role_counts.keys()
		roles.sort_custom(func(a: String, b: String) -> bool: return s.role_counts[a] > s.role_counts[b])
		var hits := 0
		for r in roles:
			hits += int(s.role_counts[r])
		s.merge({
			"section_id": s.id, "section_family_id": family, "repetition_index": families.get(family, 0),
			"rhythmic_density": s.density * s.percussive_share, "musical_density": s.density,
			"intensity": intensity, "tension": maxf(0.0, intensity - previous) if s.id > 0 else 0.0,
			"release": maxf(0.0, previous - intensity), "primary_roles": roles.slice(0, 2),
			"phrase_boundaries": [], "confidence": minf(1.0, hits / 8.0) * (0.5 + 0.5 * s.timing_confidence),
		})
		families[family] = int(s.repetition_index) + 1
		previous = intensity
	for phrase: Dictionary in phrases:
		sections[phrase.section_id].phrase_boundaries.append(phrase.start_sec)
		phrase.event_indices = PackedInt32Array()
		phrase.repeat_of = -1
		phrase.repeat_kind = "NEW_MOTIF"
		phrase.similarity = 0.0
	for s: Dictionary in sections:
		s.phrase_boundaries.append(s.end_sec)
	for i in events.size():
		phrases[events[i].phrase_id].event_indices.append(i)
	var signatures: Array[Array] = []
	for i in phrases.size():
		var phrase: Dictionary = phrases[i]
		var signature := fingerprint(events, phrase)
		signatures.append(signature)
		if signature.is_empty():
			continue
		for j in range(maxi(0, i - HISTORY), i):
			if signatures[j].is_empty():
				continue
			var match_info := compare(signatures[j], signature)
			if match_info.is_empty() or match_info.repeat_kind in ["RHYTHMIC_REPEAT", "PARTIAL_REPEAT"]:
				var aligned := align(signatures[j], signature, phrases[j], phrase)
				if not aligned.is_empty():
					match_info = aligned
			if match_info.is_empty() or match_info.similarity <= phrase.similarity:
				continue
			phrase.erase("links")
			phrase.merge(match_info, true)
			phrase.repeat_of = j
			if phrase.repeat_kind == "EXACT_REPEAT":
				break


static func fingerprint(events: Array, phrase: Dictionary) -> Array:
	var ids: PackedInt32Array = phrase.event_indices
	if ids.size() < MIN_EVENTS or ids.size() > MAX_EVENTS:
		return []
	var start := float(events[ids[0]].time_sec)
	var span := float(events[ids[-1]].time_sec) - start
	if span < 0.35:
		return []
	var result := []
	var previous := start
	for i in ids:
		var e: Dictionary = events[i]
		var t := float(e.time_sec)
		var role := String(e.get("role", "UNKNOWN"))
		var pitched: bool = role in MELODIC and e.get("pitch_confidence", 0.0) > 0.12
		result.append({
			"time": t, "offset": t - start, "ioi": (t - previous) / span, "role": role,
			"accent": e.get("salience", 0.0), "duration": e.get("duration_sec", 0.0),
			"phase": e.get("beat_fraction", 0.0), "band": e.get("dominant_band", ""),
			"pitch": e.get("pitch", -1.0) if pitched else -1.0,
		})
		previous = t
	return result


# A missed hi-hat must not shift all later indices. Compare the time within
# the metrical phrase, skip unmatched attacks and keep only supported pairs.
static func align(a: Array, b: Array, x: Dictionary, y: Dictionary) -> Dictionary:
	if x.bar_count != y.bar_count or mini(a.size(), b.size()) < 6:
		return {}
	var scale := float(y.end_sec - y.start_sec) / maxf(x.end_sec - x.start_sec, 0.001)
	if absf(scale - 1.0) > 0.14:
		return {}
	var tolerance := clampf((y.end_sec - y.start_sec) / (y.bar_count * 40.0), 0.025, 0.065)
	var i := 0
	var j := 0
	var hits := 0
	var links := {}
	while i < a.size() and j < b.size():
		var u: Dictionary = a[i]
		var v: Dictionary = b[j]
		var offset: float = float(v.time - y.start_sec) - (u.time - float(x.start_sec)) * scale
		if absf(offset) <= tolerance:
			hits += 1
			if (u.role == v.role or (u.band != "" and u.band == v.band)) and absf(u.accent - v.accent) < 0.25:
				links[y.event_indices[j]] = x.event_indices[i]
			i += 1
			j += 1
		elif offset < 0:
			j += 1
		else:
			i += 1
	var coverage := 2.0 * hits / (a.size() + b.size())
	var support := float(links.size()) / maxi(hits, 1)
	if coverage < 0.70 or support < 0.65 or links.size() < 5:
		return {}
	return {"repeat_kind": "RHYTHMIC_REPEAT", "similarity": 0.6 * coverage + 0.35 * support,
		"links": links, "tempo_scale": scale}


static func compare(a: Array, b: Array) -> Dictionary:
	var n := mini(a.size(), b.size())
	var coverage := float(n) / maxi(a.size(), b.size())
	if n < MIN_EVENTS or coverage < 0.65:
		return {}
	var scale := float(b[n - 1].offset) / maxf(a[n - 1].offset, 0.001)
	if scale < 0.7 or scale > 1.42:
		return {}
	var roles := 0
	var aligned := 0
	var pitched := 0
	var consistent := true
	var shift := 0
	var changes := 0
	var prefix := 0
	for k in n:
		var x: Dictionary = a[k]
		var y: Dictionary = b[k]
		var delta := absf(y.offset - x.offset * scale)
		var similar := delta <= 0.035 and absf(y.ioi - x.ioi) <= 0.025
		aligned += int(similar)
		var same_role: bool = x.role == y.role and x.band == y.band
		roles += int(same_role)
		var same_pitch := true
		if x.pitch >= 0 and y.pitch >= 0:
			var step := roundi(y.pitch - x.pitch)
			if pitched == 0:
				shift = step
			consistent = consistent and step == shift
			same_pitch = step == 0
			pitched += 1
		elif x.pitch != y.pitch:
			consistent = false
			same_pitch = false
		var phase := absf(x.phase - y.phase)
		var unchanged := same_role and delta <= 0.014 and minf(phase, 1.0 - phase) <= 0.08 \
				and absf(x.accent - y.accent) <= 0.14 and absf(x.duration * scale - y.duration) <= 0.055
		changes += int(not unchanged)
		if k == prefix and unchanged and same_pitch:
			prefix += 1
	var rhythm := float(aligned) / n
	var color := float(roles) / n
	if rhythm < 0.72 or color < 0.45:
		return {}
	var kind := "RHYTHMIC_REPEAT"
	if coverage < 1.0:
		kind = "PARTIAL_REPEAT"
	elif changes == 0 and consistent and (shift == 0 or pitched >= 3):
		if absf(scale - 1.0) > 0.004:
			kind = "TIMESTRETCHED_REPEAT"
		elif shift != 0:
			kind = "TRANSPOSED_REPEAT"
		else:
			kind = "EXACT_REPEAT"
	elif prefix >= maxi(3, n / 2):
		kind = "VARIATION"
	var similarity := coverage * (0.55 * rhythm + 0.25 * color + 0.2 * prefix / n)
	return {"repeat_kind": kind, "similarity": similarity, "prefix_events": prefix,
		"tempo_scale": scale, "pitch_shift": shift if consistent else 0}
