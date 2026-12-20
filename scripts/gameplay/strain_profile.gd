extends RefCounted

# Tunable game profiles, not human performance limits.
const WINDOWS := [0.5, 1.0, 2.0, 4.0, 8.0, 16.0]
const LOAD := {"low": 2.2, "mid": 3.6, "high": 4.6, "extra": 5.6}


static func measure(notes: Array, sections: Array, level: String, beat: float, duration: float) -> Dictionary:
	var at := PackedFloat64Array()
	var fingers := [0.0, 0.0]
	var last := [-INF, -INF]
	var release := [-INF, -INF]
	var peaks := [0.0, 0.0]
	var load := 0.0
	var stamina := 0.0
	var short_peak := 0.0
	var long_peak := 0.0
	var coordination := 0.0
	var reading := 0.0
	var release_peak := 0.0
	var same := INF
	var previous := -INF
	var previous_gap := 0.0
	var impossible := 0
	var chords := 0
	var offbeat := 0
	var independent := 0
	var sustained := 0.0
	var phrases := {}
	var envelope := []
	for s: Dictionary in sections:
		var target := float(LOAD[level]) * clampf(0.45 + 0.70 * s.get("intensity", 0.5)
				+ 0.15 * s.get("tension", 0.0) + 0.10 * s.get("novelty", 0.0), 0.4, 1.4)
		envelope.append({"start": s.start_sec, "end": s.end_sec, "target": target, "peak": 0.0,
			"peak_time": s.start_sec, "state": "RECOVERY"})
	var part := 0
	for n: Dictionary in notes:
		var t := float(n.time_sec)
		var hand := int(n.lane)
		var gap := t - previous
		var interval := t - float(last[hand])
		var rest := t - float(release[hand])
		var held: bool = release[1 - hand] > t + 0.001
		var chord := gap < 0.001
		var length := float(n.duration_sec)
		impossible += int(rest < -0.001 or interval < 0.001)
		chords += int(chord)
		independent += int(held and not chord)
		sustained += length
		same = minf(same, interval)
		var irregular := absf(gap - previous_gap) / maxf(beat, 0.01) if gap > 0.001 and gap < beat else 0.0
		offbeat += int(gap > 0.001 and gap < beat and irregular > 0.15)
		var release_cost := clampf((0.26 - rest) / 0.26, 0.0, 1.0) if release[hand] > last[hand] else 0.0
		var cross := (0.65 if chord else 0.0) + (0.40 if held else 0.0)
		var effort := 1.0 + pow(clampf(0.20 / maxf(interval, 0.06), 0.0, 2.0), 2.0) * 0.30
		effort += cross + release_cost + 0.18 * minf(length, 2.5)
		for lane in 2:
			fingers[lane] *= exp(-gap / 0.65)
		fingers[hand] += effort
		peaks[hand] = maxf(peaks[hand], fingers[hand])
		coordination = maxf(coordination, cross)
		release_peak = maxf(release_peak, release_cost)
		reading = maxf(reading, minf(irregular, 1.0) + cross)
		load = load * exp(-gap / 2.0) + effort / 2.0
		stamina = stamina * exp(-gap / 16.0) + effort / 16.0
		short_peak = maxf(short_peak, load)
		long_peak = maxf(long_peak, stamina)
		while part + 1 < envelope.size() and t >= envelope[part].end:
			part += 1
		if not envelope.is_empty() and load > envelope[part].peak:
			var point: Dictionary = envelope[part]
			point.peak = load
			point.peak_time = t
			if load > point.target * 1.35:
				point.state = "INTENTIONAL_CHALLENGE" if n.get("accent", false) or n.has("figure") else "UNINTENTIONAL_SPIKE"
			elif stamina > point.target:
				point.state = "SUSTAINED_STRAIN"
			elif load > point.target * 0.60:
				point.state = "GROOVE"
		var id := int(n.get("phrase_id", 0))
		if not phrases.has(id):
			phrases[id] = {"first": t, "count": 0, "peak": 0.0}
		var p: Dictionary = phrases[id]
		p.count += 1
		p.peak = maxf(p.peak, load)
		p.nps = float(p.count) / maxf(1.0, t - p.first + beat)
		last[hand] = t
		release[hand] = t + length
		at.append(t)
		previous = t
		if gap > 0.001 and gap < INF:
			previous_gap = gap
	var windows := []
	for size: float in WINDOWS:
		var start := 0
		var counts := [0, 0]
		var maxima := [0, 0]
		var peak := 0
		for i in at.size():
			while at[i] - at[start] >= size - 0.0001:
				counts[notes[start].lane] -= 1
				start += 1
			var lane := int(notes[i].lane)
			counts[lane] += 1
			maxima[lane] = maxi(maxima[lane], counts[lane])
			peak = maxi(peak, i - start + 1)
		windows.append({"sec": size, "nps": peak / size, "F": maxima[0] / size, "J": maxima[1] / size})
	return {"windows": windows, "phrases": phrases, "envelope": envelope,
		"strain_F": peaks[0], "strain_J": peaks[1], "combined_strain": short_peak,
		"short_term_fatigue": short_peak, "long_term_fatigue": long_peak, "coordination_strain": coordination,
		"reading_strain": reading, "release_strain": release_peak, "chords": chords, "independent": independent,
		"hold_seconds": sustained, "syncopation_candidates": offbeat, "impossible": impossible,
		"min_hand_ms": same * 1000.0 if is_finite(same) else 0.0, "nps": notes.size() / maxf(duration, 0.1)}
