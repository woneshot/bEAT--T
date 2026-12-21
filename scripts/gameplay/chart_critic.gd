extends RefCounted

# Observations on final inputs, never a difficulty multiplier or a reward.
# Store only counters during play. Detailed evidence is a developer opt-in.
const Integrity = preload("res://scripts/gameplay/chart_integrity.gd")
const VERSION := 1
const EPS := 0.0005
const SUPPORT_SEC := 0.050

var _verbose := false
var _counts := {}
var _warnings := []
var _evidence := []
var _omitted := []


func _warn(reason: String, t: float, first: int, last: int, feature: String, value: float,
		repair: String, confidence: float) -> void:
	_counts[reason] = _counts.get(reason, 0) + 1
	if _verbose:
		_warnings.append({"severity": "warning", "time_sec": t, "reason": reason, "confidence": confidence,
			"affected_notes": range(first, last + 1), "features": {feature: value}, "possible_repair": repair})


static func _nearest(times: PackedFloat64Array, t: float) -> int:
	var k := times.bsearch(t)
	if k > 0 and (k == times.size() or t - times[k - 1] <= times[k] - t):
		return k - 1
	return k if k < times.size() else -1


static func _times(rows: Array, peaks := false) -> PackedFloat64Array:
	var times := PackedFloat64Array()
	times.resize(rows.size())
	for i in rows.size():
		times[i] = rows[i][0] if peaks else rows[i].time_sec
	return times


func _coverage(notes: Array, a: Dictionary, beat: float) -> Dictionary:
	var times := _times(notes)
	var keys := 0
	var matched := 0
	var isolated := 0
	var unplayed := 0
	var hold_end := -INF
	var cursor := 0
	for h: Dictionary in a.get("musical_skeleton", []):
		if h.get("masked", false):
			continue
		var k := _nearest(times, h.time_sec)
		var distance := absf(times[k] - h.time_sec)
		var strong: bool = h.tier == 0 and h.salience >= 0.75 and h.confidence >= 0.55
		keys += int(strong)
		if distance <= SUPPORT_SEC:
			matched += int(strong)
			continue
		unplayed += 1
		while cursor < notes.size() and times[cursor] < h.time_sec:
			hold_end = maxf(hold_end, times[cursor] + notes[cursor].duration_sec)
			cursor += 1
		var held: bool = h.time_sec < hold_end
		var crowded := distance < minf(0.155, 0.36 * beat)
		if strong and not held and not crowded:
			isolated += 1
			_warn("unplayed_accent", h.time_sec, k, k, "nearest_head_sec", distance, "inspect_phrase_gap", h.confidence)
		if _verbose:
			var reason := "held_layer" if held else ("close_neighbour" if crowded else "not_selected")
			_omitted.append({"event": h.event_id, "time_sec": h.time_sec, "role": h.role, "tier": h.tier,
				"nearest_note": k, "distance_sec": distance, "context": reason, "confidence": h.confidence})
	return {"strong": keys, "matched": matched, "isolated_misses": isolated, "unused_events": unplayed}


func _repeats(notes: Array, a: Dictionary) -> Dictionary:
	var signatures := []
	var checked := 0
	var same := 0
	var k := 0
	for p: Dictionary in a.get("musical_structure", {}).get("phrases", []):
		var start := k
		var signature := []
		while k < notes.size() and notes[k].time_sec < p.end_sec - EPS:
			var n: Dictionary = notes[k]
			signature.append([n.lane, n.type, roundi((n.time_sec - notes[start].time_sec) * 50)])
			k += 1
		var ref := int(p.get("repeat_of", -1))
		if p.get("repeat_kind", "") == "EXACT_REPEAT" and ref >= 0 and ref < signatures.size() and not signatures[ref].is_empty():
			checked += 1
			if signatures[ref] == signature:
				same += 1
			else:
				_warn("changed_repeat", p.start_sec, start, k - 1, "reference_phrase", ref, "compare_hands_and_spacing", 0.60)
		signatures.append(signature)
	return {"exact_pairs": checked, "same_rhythm_and_hands": same}


func _trace(n: Dictionary, a: Dictionary, t: float, distance: float, free: Array, load: float,
		next: float, chord: bool, level: String) -> void:
	var id := int(n.get("source_event_index", -1))
	var events: Array = a.get("events", [])
	var anchors: Array = a.get("musical_skeleton", [])
	var event: Dictionary = events[id] if id >= 0 and id < events.size() else {}
	var h: Dictionary = anchors[id] if id >= 0 and id < anchors.size() and anchors[id].event_id == id else {}
	var peak := int(n.get("spectral_index", -1))
	var sources: Array = a.get("attacks", [])
	var raw = sources[peak][0] if peak >= 0 and peak < sources.size() else null
	var other_busy: bool = free[1 - n.lane] > t
	var figure := String(n.get("figure", ""))
	var reason := String(n.get("mapping_reason", ""))
	var lane_reason := "chord" if chord else ("opposite_held" if other_busy else ("figure" if figure else "hand_sequence"))
	_evidence.append({"id": n.id, "event": id, "peak": peak, "source_sec": event.get("time_sec", raw),
		"source_confidence": h.get("confidence", event.get("confidence")), "role": n.get("role", "unknown"),
		"grid_sec": h.get("grid_time_sec"), "final_sec": t, "timing": n.get("timing_mode", "unknown"),
		"correction_ms": 1000.0 * float(n.get("timing_correction_sec", 0.0)),
		"nearest_ms": 1000.0 * distance if is_finite(distance) else null, "phrase": n.get("phrase_id", -1),
		"section": h.get("section_id", n.get("section")), "part": n.get("intensity_stage"), "motif": n.get("motif_id", -1), "bar": n.get("bar_index", -1),
		"beat": h.get("beat_position"), "salience": h.get("salience", n.get("strength")),
		"selection": reason, "lane": n.lane, "lane_context": lane_reason, "difficulty": level,
		"layer": n.get("layer"), "tier": n.get("skeleton_tier"), "pattern": n.pattern, "figure": figure,
		"type": n.type, "duration_sec": n.duration_sec, "load_before": load, "load_after": next,
		"repaired": reason.begins_with("restored_")})


func _performance(chart: Dictionary, a: Dictionary, level: String) -> Dictionary:
	var notes: Array = chart.notes
	var events := _times(a.get("events", []))
	var peaks := _times(a.get("attacks", []), true)
	var energy: PackedFloat32Array = a.get("energy_curve", PackedFloat32Array())
	var rate := float(a.get("energy_frame_rate", 0.0))
	var zero := float(a.get("energy_time_offset_sec", 0.0))
	var roles := {}
	var hands := [0, 0]
	var last := [-INF, -INF]
	var free := [-INF, -INF]
	var distances := PackedFloat64Array()
	var groups := 0
	var supported := 0
	var pairs := 0
	var tails := 0
	var locks := 0
	var silent := 0
	var switches := 0
	var monotony := 0
	var breaks := 0
	var begin := 0
	var density := 0
	var last_index := [-1, -1]
	var last_gap := 0.0
	var held_chain := 0
	var peak_streak := 0.0
	var streak := 0.0
	var peak_density := 0
	var peak_load := 0.0
	var load := 0.0
	var prior := -INF
	var previous_role := ""
	var blocks := PackedInt32Array()
	blocks.resize(1 + floori((chart.duration_sec + 0.002) / 4.0))
	for i in notes.size():
		var n: Dictionary = notes[i]
		var t := float(n.time_sec)
		var lane := int(n.lane)
		var gap := t - prior
		var rest := t - float(free[lane])
		var chord: bool = gap < EPS or (i + 1 < notes.size() and notes[i + 1].time_sec - t < EPS)
		var role := String(n.get("role", "unknown"))
		hands[lane] += 1
		roles[role] = roles.get(role, 0) + 1
		tails += int(n.type == "hold")
		locks += int(n.pattern == "lock")
		pairs += int(gap < EPS)
		blocks[floori(t / 4.0)] += 1
		var e := _nearest(events, t)
		var p := _nearest(peaks, t)
		var distance := minf(absf(t - events[e]) if e >= 0 else INF, absf(t - peaks[p]) if p >= 0 else INF)
		if gap >= EPS:
			groups += 1
			if is_finite(distance):
				distances.append(distance)
				if distance > SUPPORT_SEC:
					_warn("weak_attack_support", t, i, i, "distance_sec", distance, "check_audible_source", 0.65)
				else:
					supported += 1
			if not energy.is_empty() and rate > 0:
				var frame := roundi((t - zero) * rate)
				var radius := ceili(rate * 0.05)
				var audible := false
				for j in range(maxi(0, frame - radius), mini(energy.size(), frame + radius + 1)):
					if energy[j] > 0.00001:
						audible = true
						break
				if not audible:
					silent += 1
					_warn("silent_attack", t, i, i, "frame", frame, "check_pause_boundary", 0.99)
			if role != previous_role and i > 0:
				switches += 1
				if gap < 0.20 and n.get("skeleton_tier", 0) > 1 and n.get("strength", 1.0) < 0.33:
					_warn("weak_role_switch", t, i - 1, i, "gap_sec", gap, "keep_established_layer", 0.4)
			monotony = monotony + 1 if not chord and n.type == "tap" and n.pattern == "" and gap < 0.75 else 0
			if monotony == 48:
				_warn("long_single_taps", t, i - 47, i, "count", monotony, "check_phrase_contrast", 0.35)
			if i >= 3 and gap < 0.46 and not chord:
				var first := float(notes[i - 2].time_sec - notes[i - 3].time_sec)
				var second := float(notes[i - 1].time_sec - notes[i - 2].time_sec)
				if first > 0.070 and absf(first - second) < 0.003 and absf(gap - first) > 0.014 and absf(gap - first) < 0.16 * first:
					breaks += 1
					_warn("stream_deviation", t, i - 3, i, "deviation_sec", gap - first, "compare_onsets", 0.48)
			previous_role = role
		held_chain = held_chain + 1 if n.type == "hold" and gap < 0.8 else 0
		if held_chain == 8:
			_warn("hold_chain", t, i - 7, i, "holds", held_chain, "check_sustain_and_recovery", 0.4)
		if gap >= EPS:
			if gap > 0.60:
				streak = 0.0
			elif is_finite(gap):
				streak += gap
				peak_streak = maxf(peak_streak, streak)
			if is_finite(last_gap) and last_gap > 1.2 and gap < 0.10:
				_warn("abrupt_restart", t, i - 1, i, "first_interval", gap, "inspect_transition", 0.4)
			last_gap = gap
		if rest < 0.090 and free[lane] > last[lane]:
			_warn("short_recovery", t, last_index[lane], i, "rest_sec", rest, "inspect_release", 0.80)
		elif rest < 0.145 - EPS and not chord and n.pattern != "roll" and n.get("run_length", 0) < 3:
			_warn("short_repeat", t, last_index[lane], i, "rest_sec", rest, "check_hand_sequence", 0.55)
		while t - notes[begin].time_sec > 1.0:
			begin += 1
		density = i - begin + 1
		peak_density = maxi(peak_density, density)
		var next := load * exp(-gap / 2.0) + 1.0 + 0.35 * float(n.duration_sec > 0.0) + maxf(0.0, (0.22 - rest) * 4.0)
		if load < 18.0 and next >= 18.0:
			_warn("load_peak", t, begin, i, "heads_in_second", density, "check_preceding_rest", 0.5)
		if _verbose:
			_trace(n, a, t, distance, free, load, next, chord, level)
		load = next
		peak_load = maxf(peak_load, load)
		free[lane] = t + n.duration_sec
		last[lane] = t
		last_index[lane] = i
		prior = t
	distances.sort()
	blocks.sort()
	var p95 = distances[floori(0.95 * distances.size())] * 1000.0 if distances.size() else null
	return {"hands": hands, "roles": roles, "role_changes": switches, "groups": groups, "supported": supported,
		"p95_nearest_ms": p95, "silent": silent, "chords": pairs, "holds": tails, "locks": locks,
		"stream_deviations": breaks, "peak_1s": peak_density, "peak_load": peak_load, "longest_without_600ms": peak_streak,
		"heads_4s_p20": blocks[floori(blocks.size() * 0.2)], "heads_4s_p90": blocks[floori(blocks.size() * 0.90)]}


func _readability(chart: Dictionary) -> Dictionary:
	var layout: Dictionary = chart.get("generation", {}).get("layout", {})
	var positions = layout.get("positions", [])
	var notes: Array = chart.notes
	if positions.size() != notes.size():
		return {"available": false}
	var width := float(layout.geometry.width)
	var last := [-1, -1]
	var jumps := 0
	var split := 0
	for i in notes.size():
		var n: Dictionary = notes[i]
		var j: int = last[n.lane]
		var t := float(n.time_sec)
		if j >= 0 and t - notes[j].time_sec < 0.255 and absf(positions[i] - positions[j]) > width * 0.225:
			jumps += 1
			_warn("wide_jump", t, j, i, "distance_px", absf(positions[i] - positions[j]), "inspect_approach", 0.55)
		if i > 0 and t - notes[i - 1].time_sec < EPS:
			var delta := absf(positions[i - 1] + positions[i] - width)
			if delta > 2.0:
				split += 1
				_warn("split_chord", t, i - 1, i, "asymmetry_px", delta, "check_obstacles", 0.40)
		last[n.lane] = i
		if _verbose:
			_evidence[i].screen_x = positions[i]
	return {"available": true, "wide_jumps": jumps, "split_chords": split}


static func inspect(chart: Dictionary, a: Dictionary, verbose := false) -> Dictionary:
	var error := Integrity.check(chart)
	if not error.is_empty():
		return {"ok": false, "error": error, "version": VERSION}
	var critic = new()
	critic._verbose = verbose
	var beat := 60.0 / maxf(1.0, a.get("bpm", 120.0))
	var level := String(chart.get("generation", {}).get("difficulty", "unknown"))
	var info: Dictionary = critic._performance(chart, a, level)
	info.reading = critic._readability(chart)
	info.accents = critic._coverage(chart.notes, a, beat)
	info.repeats = critic._repeats(chart.notes, a)
	info.tempo_confidence = a.get("tempo_confidence")
	var report := {"ok": true, "version": VERSION, "info": info, "counts": critic._counts}
	if verbose:
		report.warnings = critic._warnings
		report.notes = critic._evidence
		report.omitted = critic._omitted
	return report
