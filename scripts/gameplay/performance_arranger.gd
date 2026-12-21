extends RefCounted

const Plan = preload("res://scripts/audio/performance_plan.gd")
const Arrangement = preload("res://scripts/audio/arrangement.gd")
# Local ceilings in distinct attacks per second, never a quota for silence.
const PROFILE := {
	"low":   {"gap": 0.235, "build": 2.05, "peak": 2.95, "final": 3.20},
	"high":  {"gap": 0.111, "build": 2.55, "peak": 4.15, "final": 4.65},
	"extra": {"gap": 0.085, "build": 2.90, "peak": 5.30, "final": 6.25},
}


static func _rank(a: Dictionary, focus: String) -> float:
	var drum: bool = a.role in Plan.DRUMS
	var score := 0.45 * float(a.priority) + 0.24 * float(a.support) + 0.18 * float(a.confidence)
	if a.role in ["KICK", "SNARE", "BASS", "ENSEMBLE_ACCENT"]:
		score += 0.14
	if a.get("shared_drum", false):
		score += 0.22 if focus == "drums" else 0.115
	if a.get("shared_voice", false) and focus == "mixed":
		score += 0.08
	if a.get("bass_pulse", false) and drum:
		score += 0.12
	if a.get("on_pulse", true):
		score += 0.11
	if focus != "auto":
		if drum:
			score += 0.20 if focus == "drums" else 0.10
		if a.role in Plan.VOICES:
			score += 0.09 if focus == "mixed" and a.on_pulse else -0.12
			if not a.on_pulse:
				score -= 0.28
	return score + 0.12 * int(a.tier == 0) - 0.32 * int(a.masked)


static func _louder(a: Dictionary, b: Dictionary) -> bool:
	if a.rank == b.rank:
		return a.time < b.time
	return a.rank > b.rank


static func _safe(g: Dictionary, chosen: Array, gap: float, opts: Dictionary) -> bool:
	for other: Dictionary in chosen:
		var d := absf(g.time - other.time)
		if d < gap - 0.0005:
			return false
		if other.pattern == "transfer" or g.pattern == "transfer":
			var first: Dictionary = other if other.time < g.time else g
			if d < first.duration + opts.transfer_guard_sec and other.pattern != g.pattern:
				return false
		if (other.pattern == "roll") != (g.pattern == "roll") and d < opts.roll_guard_sec:
			return false
	return true


static func _tap(g: Dictionary) -> void:
	g.type = "tap"
	g.pattern = ""
	g.duration = 0.0


static func _prune_sustains(groups: Array, plan: Array, events: Array, beat: float, opts: Dictionary) -> void:
	var sid := 0
	var i := 0
	var release := -INF
	while i < groups.size():
		var g: Dictionary = groups[i]
		i += 1
		while sid + 1 < plan.size() and g.time >= plan[sid].end:
			sid += 1
		var p: Dictionary = plan[sid]
		var exit: bool = p.transition and g.time >= p.end - beat * 3.0
		if g.pattern == "transfer":
			var next: Dictionary = groups[i] if i < groups.size() else {}
			if next.get("pattern") != "transfer":
				_tap(g)
				continue
			i += 1
			if p.active and not exit:
				_tap(g)
				_tap(next)
			continue
		if not p.active or exit:
			continue
		# A two-key roll consumes both hands. Keep its individual attacks
		# in a live groove and reserve the paired gesture for a cadence.
		if g.pattern == "roll" and opts.roll_input_mode == "hold_both":
			_tap(g)
		if g.type != "hold":
			continue
		var idx := int(g.get("source_event_index", -1))
		var e: Dictionary = events[idx] if idx >= 0 and idx < events.size() else {}
		var sound := float(e.get("duration_sec", 0.0))
		var minimum := maxf(0.24, beat * 0.75)
		if sound < minimum or g.time - release < beat * 2.0:
			_tap(g)
			continue
		# Tail follows the detected decay, bounded by the next phrase.
		g.duration = minf(sound, minf(g.duration, minf(beat * 3.0, p.end - g.time)))
		if g.duration < minimum:
			_tap(g)
			continue
		g.pattern = "lock" if g.duration >= beat * 1.5 else "independent"
		release = g.time + g.duration


static func _candidate(a: Dictionary, part: Dictionary, advanced: bool) -> Dictionary:
	if a.masked or a.confidence < 0.38 or a.role == "UNKNOWN":
		return {}
	var rank := _rank(a, part.focus)
	var voice: bool = a.role in Plan.VOICES
	if voice and part.focus == "drums" and not a.get("shared_drum", false) and not (a.on_pulse and a.support >= 0.80):
		return {}
	if voice and part.focus != "auto" and not a.on_pulse and a.support < 0.90:
		return {}
	if rank < (0.39 if advanced else 0.61):
		return {}
	if part.kind not in Plan.HOT and a.support < 0.55 and a.tier > 0:
		return {}
	var g := Arrangement._make_tap(a, a.time_sec)
	g.rank = rank
	g.source_event_index = a.event_id
	g.mapping_reason = "percussion_pulse" if a.role in Plan.DRUMS else "phrase_attack"
	g.timing_mode = "onset_anchored"
	return g


# A spectral attack may be absent from the full-band onset list.
# Keep its own provenance and require independent band votes.
static func _attack(peaks: Array, k: int, p: Dictionary, s: Array, i: int, support := 0.0) -> Dictionary:
	var a: Array = peaks[k]
	var t := float(a[0])
	if s.is_empty() or (support <= 0.0 and (a[1] < 0.68 or a[3] < 3)):
		return {}
	if i < s.size() and absf(s[i].time_sec - t) < 0.070:
		return {}
	if i > 0 and absf(s[i - 1].time_sec - t) < 0.070:
		return {}
	if p.focus == "drums" and a[2] == 2:
		return {}
	var ctx: Dictionary = s[mini(i, s.size() - 1)]
	return {"time": t, "type": "tap", "duration": 0.0, "pattern": "", "accent": a[1] > 0.89,
		"strength": a[1], "energy": p.power, "source_event_index": -1, "spectral_index": k,
		"mapping_reason": "repeated_percussion" if support > 0.0 else "multiband_accent", "skeleton_tier": 2, "focus": p.focus,
		"role": ["KICK", "BASS", "MELODY", "SNARE", "HI_HAT"][clampi(int(a[2]), 0, 4)],
		"bar_index": ctx.bar_index, "phrase_id": ctx.phrase_id, "motif_id": -1,
		"timing_mode": "attack", "anchored": true, "layer": 2, "rank": 0.48 + 0.21 * a[1] + support * 0.20}


static func apply(groups: Array, a: Dictionary, skeleton: Array, opts: Dictionary, beat: float) -> Array:
	var plan: Array = a.get("performance_plan", [])
	if plan.is_empty() or opts.custom_fingers or opts.hold_full_screen_percent == 100 or opts.hold_three_screen_percent == 100 or opts.hold_two_screen_percent == 100:
		return []
	var advanced := bool(opts.get("hand_phrases", false))
	var profile: Dictionary = PROFILE[opts.difficulty]
	var floor_gap := maxf(opts.min_global_gap_ms * 0.001, profile.gap)
	_prune_sustains(groups, plan, a.events, beat, opts)
	var by_id := {}
	for anchor: Dictionary in skeleton:
		by_id[anchor.event_id] = anchor
	var result := []
	var pos := 0
	var idx := 0
	var peaks: Array = a.get("attacks", [])
	var detail: Dictionary = a.get("support", {}).get("details", {})
	var extra: bool = opts.difficulty == "extra"
	var k := 0
	var nearest := 0
	var support_event := 0
	var support_peak := 0
	var grid: bool = not advanced and a.tempo_map.overall_mode == "grid" and not a.get("variable_tempo_supported", false)
	var step := beat / maxf(a.tempo_map.grid_divisions, 1)
	var zero := float(a.beat_zero_sec)
	var origin := 0.0 if groups.is_empty() else float(groups[0].time)
	for sid in plan.size():
		var p: Dictionary = plan[sid]
		var pool := []
		var existing := 0
		var hot: bool = p.kind in Plan.HOT
		var sparse: bool = advanced and not detail.is_empty() and p.kind != "rest" and p.power >= 0.44 and p.rate < 3.65
		var supported := 0
		var keep_drums: bool = p.active and p.focus != "auto"
		var groove: Dictionary = a.get("groove", {})
		var drum_led: bool = keep_drums and groove.get("style") == "drums"
		while pos < groups.size() and groups[pos].time < p.end:
			var g: Dictionary = groups[pos]
			pos += 1
			var source: Dictionary = by_id.get(g.get("source_event_index", -1), {})
			# A quiet tail may carry an existing hold, but its grid alone
			# cannot justify a fresh attack. Leave atomic transfers and rolls intact.
			if source.is_empty() and g.get("mapping_reason") == "pattern_support" and g.pattern == "" \
					and g.type != "chord" and g.strength < 0.15 and not skeleton.is_empty():
				while support_event < skeleton.size() and skeleton[support_event].time_sec < g.time - 0.065:
					support_event += 1
				while support_peak < peaks.size() and peaks[support_peak][0] < g.time - 0.065:
					support_peak += 1
				if (support_event >= skeleton.size() or skeleton[support_event].time_sec > g.time + 0.065) \
						and (support_peak >= peaks.size() or peaks[support_peak][0] > g.time + 0.065):
					continue
			var rank := 0.20 + 0.18 * float(g.get("strength", 0.5))
			if drum_led and g.type == "tap" and g.pattern == "" and g.time > origin:
				if source.is_empty() or (source.role in Plan.VOICES and not source.get("shared_drum", false)
						and not (source.on_pulse and source.support >= 0.80)):
					continue
			if not source.is_empty():
				rank = _rank(source, p.focus) + 0.09
				if keep_drums and source.role in Plan.VOICES and not source.on_pulse and rank < 0.36 and g.type == "tap" and g.pattern == "" and g.time > origin:
					continue
				if not grid and (hot or keep_drums) and g.type == "tap" and g.pattern == "" and absf(source.time_sec - g.time) < 0.072:
					g.time = source.time_sec
					g.timing_mode = "onset_anchored"
					g.quantization_error_sec = 0.0
			if g.type == "chord":
				rank += 0.12
				if p.kind == "rest" or (p.kind == "build" and not g.get("accent", false)):
					_tap(g)
			if g.type == "hold" or g.pattern in ["roll", "transfer"] or g.time <= origin + 0.001:
				rank += 2.0
			g.rank = rank
			pool.append(g)
			existing += 1
		while idx < skeleton.size() and skeleton[idx].time_sec < p.end:
			var anchor: Dictionary = skeleton[idx]
			idx += 1
			if anchor.time_sec < origin or anchor.time_sec > a.duration_sec - 0.18:
				continue
			if not hot and not keep_drums and not sparse and not (advanced and p.active):
				continue
			var entry := _candidate(anchor, p, advanced)
			if entry.is_empty():
				continue
			if grid:
				var quantized := zero + snappedf(entry.time - zero, step)
				if absf(quantized - entry.time) > 0.045 or quantized < origin or quantized >= a.duration_sec - 0.18:
					continue
				entry.quantization_error_sec = quantized - float(entry.time)
				entry.time = quantized
				entry.timing_mode = "grid"
			pool.append(entry)
		while k < peaks.size() and peaks[k][0] < p.end:
			var t := float(peaks[k][0])
			k += 1
			var evidence := float(detail.get(k - 1, 0.0)) if sparse or hot else 0.0
			if evidence < (0.51 if extra else 0.78):
				evidence = 0.0
			if not advanced or not (hot or drum_led or evidence > 0.0) or t < origin or t > a.duration_sec - 0.18:
				continue
			while nearest < skeleton.size() and skeleton[nearest].time_sec < t:
				nearest += 1
			var accent := _attack(peaks, k - 1, p, skeleton, nearest, evidence)
			if not accent.is_empty():
				pool.append(accent)
				supported += int(evidence > 0.0)
		var limit := existing
		var span := float(p.end - p.start)
		if profile.has(p.kind):
			limit = ceili(span * float(profile[p.kind]))
			if p.kind == "build":
				limit = mini(limit, existing + 1)
		elif p.active:
			limit += ceili(span * (0.55 if advanced else 0.20))
		if sparse and not hot and p.kind != "build" and supported > 0:
			var budget := ceili(span * (0.95 if extra else 0.38))
			limit = maxi(limit, existing + mini(supported, budget))
		var gap := floor_gap if hot or p.active or sparse else float(opts.min_global_gap_ms) * 0.001
		var chosen := []
		pool.sort_custom(_louder)
		for g: Dictionary in pool:
			if chosen.size() >= limit and g.rank < 2.0:
				break
			if not result.is_empty() and g.time < result.back().time + gap - 0.0005:
				continue
			if not _safe(g, chosen, gap, opts):
				continue
			chosen.append(g)
		chosen.sort_custom(Arrangement._by_time)
		for g: Dictionary in chosen:
			var ref: Dictionary = by_id.get(g.get("source_event_index", -1), {})
			if ref.get("shared_drum", false):
				g.mapping_reason = "recurring_drums"
			g.section = sid
			g.theme = int(p.theme) + floori((g.time - p.start) / (beat * 4.0))
			g.intensity_stage = p.kind
			g.erase("rank")
			result.append(g)
	groups.assign(result)
	return plan
