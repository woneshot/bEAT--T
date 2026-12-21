extends RefCounted

# Only a missing attack can be inserted. Never move the boundaries of the
# window, revoice its neighbours, or turn a weak grid prediction into a note.
const VERSION := 1
const LIMIT := 32
const DRUMS := ["KICK", "SNARE", "HI_HAT", "PERCUSSION", "BASS"]


static func _protected(a: Dictionary) -> Dictionary:
	var protected := {}
	for p: Dictionary in a.get("musical_structure", {}).get("phrases", []):
		if p.get("repeat_kind", "") in ["EXACT_REPEAT", "TRANSPOSED_REPEAT", "TIMESTRETCHED_REPEAT"]:
			protected[p.phrase_id] = true
			protected[p.repeat_of] = true
	return protected


static func _strongest(peaks: Array, k: int, t: float) -> int:
	var best := -1
	while k < peaks.size() and peaks[k][0] <= t + 0.035:
		if absf(peaks[k][0] - t) <= 0.035 and peaks[k][3] >= 2 and (best < 0 or peaks[k][1] > peaks[best][1]):
			best = k
		k += 1
	return best


static func _windows(notes: Array, a: Dictionary, beat: float, extra: bool) -> Array:
	var anchors: Array = a.get("musical_skeleton", [])
	var peaks: Array = a.get("attacks", [])
	var plan: Array = a.get("performance_plan", [])
	var protected := _protected(a)
	var gaps := []
	var cursor := 0
	var k := 0
	var section := 0
	var steady: bool = not a.get("tempo_map", {}).get("variable_tempo", false)
	for i in range(1, notes.size()):
		var left := float(notes[i - 1].time_sec)
		var right := float(notes[i].time_sec)
		var width := right - left
		if width < minf(0.72, beat * 1.9) or width > maxf(3.5, beat * 6.0):
			continue
		if notes[i - 1].pattern in ["roll", "transfer"] or notes[i].pattern in ["roll", "transfer"]:
			continue
		while cursor < anchors.size() and anchors[cursor].time_sec < left + 0.125:
			cursor += 1
		var candidates := []
		var count := 0
		while cursor < anchors.size() and anchors[cursor].time_sec < right - 0.125:
			var h: Dictionary = anchors[cursor]
			cursor += 1
			var t := float(h.time_sec)
			while k < peaks.size() and peaks[k][0] < t - 0.035:
				k += 1
			while section < plan.size() and plan[section].end <= t:
				section += 1
			if h.get("masked", false) or section == plan.size():
				continue
			var p: Dictionary = plan[section]
			var j := _strongest(peaks, k, t)
			if j < 0 or peaks[j][1] < 0.58:
				continue
			count += 1
			var continuing = steady and i >= 2 and i + 1 < notes.size() and h.tier <= 1 and h.salience >= 0.65 \
				and absf(left - notes[i - 2].time_sec - beat) < 0.014 and absf(notes[i + 1].time_sec - right - beat) < 0.014 \
				and absf(t - left - beat) < 0.014 and absf(right - t - beat) < 0.014
			if not continuing:
				if protected.has(h.phrase_id) or not p.active or p.transition or p.kind == "rest" or width < (0.72 if extra else 0.86):
					continue
				if p.focus == "drums" and h.role not in DRUMS and not h.get("shared_drum", false):
					continue
				if h.tier > 1 or h.salience < 0.65 or h.confidence < 0.50:
					continue
				if not h.get("on_pulse", false) and not h.get("shared_drum", false):
					continue
			var support := 0.34 * float(h.salience) + 0.26 * float(h.confidence) + 0.40 * float(peaks[j][1])
			if support < (0.64 if continuing else 0.72):
				continue
			candidates.append({"anchor": h, "peak": j, "steady": continuing, "support": support})
		if not candidates.is_empty() and (count >= 2 or candidates[0].steady):
			var score = width * candidates[0].support + float(candidates[0].steady) * 2.0
			gaps.append({"index": i, "candidates": candidates, "rank": score})
	gaps.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		return x.rank > y.rank if x.rank != y.rank else x.index < y.index)
	return gaps


# Check both boundaries, including the tail of an earlier, still active lock.
# Cost is local. The original (gain 0) wins all ties.
static func _option(notes: Array, i: int, c: Dictionary, lane: int, minimum: float) -> Dictionary:
	var t := float(c.anchor.time_sec)
	var before := t - float(notes[i - 1].time_sec)
	var after := float(notes[i].time_sec) - t
	var at := [-INF, INF]
	var neighbours := [0, 0]
	var hands := [0, 0]
	for direction in [-1, 1]:
		var side := int(direction > 0)
		var j := i - 1 + side
		while j >= 0 and j < notes.size():
			var n: Dictionary = notes[j]
			if absf(t - n.time_sec) > 1.5 and is_finite(at[side]):
				break
			if absf(t - n.time_sec) < 0.34 and n.pattern in ["roll", "transfer"]:
				return {}
			if absf(t - n.time_sec) < 1.5:
				hands[n.lane] += 1
			if n.lane == lane and not is_finite(at[side]):
				at[side] = n.time_sec + (n.duration_sec if side == 0 else 0.0)
			if n.lane == lane and absf(t - n.time_sec) < 0.31:
				neighbours[side] += 1
			j += direction
	var rest := minf(t - at[0], at[1] - t)
	if rest < minimum or neighbours[0] + neighbours[1] > 1:
		return {}
	var transition := minf(before, after) / maxf(before, after)
	var load := 0.07 * maxf(0, hands[lane] + 1 - hands[1 - lane]) + maxf(0.0, 0.40 - rest)
	var gain = c.support + 0.38 * transition - load - 0.80
	return {"gain": gain, "rest": rest, "transition": transition, "load": load, "lane": lane, "candidate": c}


static func _head(option: Dictionary) -> Dictionary:
	var c: Dictionary = option.candidate
	var h: Dictionary = c.anchor
	return {"type": "tap", "time_sec": float(h.time_sec), "duration_sec": 0.0, "lane": option.lane,
		"x_offset": 0.5, "pattern": "", "accent": h.get("accent", false), "strength": h.salience,
		"source_event_index": h.event_id, "spectral_index": c.peak, "role": h.role,
		"mapping_reason": "restored_pulse" if c.steady else "restored_accent", "timing_mode": "onset_anchored",
		"motif_id": h.get("motif_id", -1), "bar_index": h.bar_index, "phrase_id": h.phrase_id,
		"skeleton_tier": h.tier, "layer": h.get("layer", 0), "anchored": true}


static func apply(notes: Array, a: Dictionary, options: Dictionary, beat: float, trace := false) -> Dictionary:
	var report := {"version": VERSION, "windows": 0, "tried": 0, "restored": 0, "pulse": 0}
	if trace:
		report.decisions = []
	if options.difficulty == "low" or options.get("custom_fingers", false) or notes.size() < 4:
		return report
	var extra: bool = options.difficulty == "extra"
	var windows := _windows(notes, a, beat, extra)
	report.windows = windows.size()
	var edits := []
	var minimum := maxf(0.205, float(options.min_same_lane_interval_ms) / 1000.0)
	var limit := mini(LIMIT, 1 + floori(a.duration_sec / (8.0 if extra else 13.0)))
	for w: Dictionary in windows.slice(0, LIMIT * 2):
		if edits.size() >= limit:
			break
		var i := int(w.index)
		var best := {"gain": 0.0}
		var alternatives := []
		for c: Dictionary in w.candidates:
			for lane in 2:
				report.tried += 1
				var opt := _option(notes, i, c, lane, minimum)
				if trace:
					alternatives.append({"event": c.anchor.event_id, "lane": lane, "allowed": not opt.is_empty(),
						"gain": opt.get("gain", 0.0), "load": opt.get("load", 0.0), "transition": opt.get("transition", 0.0)})
				if opt.get("gain", 0.0) > best.gain + 0.000001:
					best = opt
		if trace:
			report.decisions.append({"start": notes[i - 1].time_sec, "end": notes[i].time_sec,
				"alternatives": alternatives, "original_gain": 0.0, "best_gain": best.gain})
		if best.gain <= 0.0:
			continue
		var head := _head(best)
		if edits.any(func(e: Dictionary): return absf(e.head.time_sec - head.time_sec) < 1.55):
			continue
		edits.append({"index": i, "head": head})
		report.pulse += int(best.candidate.steady)
	# Disjoint contexts allow descending insertion without re-indexing a chart.
	edits.sort_custom(func(x: Dictionary, y: Dictionary): return x.index > y.index)
	for edit in edits:
		notes.insert(edit.index, edit.head)
	report.restored = edits.size()
	return report
