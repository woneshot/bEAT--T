extends RefCounted

# Independent physical evidence. A transient gives a precise attack, the
# continuous low-frequency envelope gives a tail. Neither substitutes for the other.
const Plan = preload("res://scripts/audio/performance_plan.gd")


static func _low_intervals(a: Dictionary) -> Array[Vector2]:
	var body: PackedFloat32Array = a.get("bass_body_curve", PackedFloat32Array())
	var energy: PackedFloat32Array = a.get("energy_curve", PackedFloat32Array())
	var spans: Array[Vector2] = []
	if body.is_empty() or body.size() != energy.size():
		return spans
	var rate := float(a.energy_frame_rate)
	var zero := float(a.get("energy_time_offset_sec", 0.0))
	var slack := maxi(1, roundi(rate * 0.022))
	var levels := body.duplicate()
	levels.sort()
	var typical := float(levels[floori(0.85 * levels.size())])
	var attack := maxf(0.21, typical * 0.65)
	var floor_level := maxf(0.155, typical * 0.43)
	var start := -1
	var last := -1
	for i in range(body.size() + 1):
		var continuing := start >= 0
		if i < body.size() and body[i] >= (floor_level if continuing else attack) and body[i] >= energy[i] * (0.48 if continuing else 0.54):
			if not continuing:
				start = i
			last = i
		elif continuing and (i - last >= slack or i == body.size()):
			if last - start + 1 >= ceili(rate * 0.265):
				spans.append(Vector2(zero + start / rate, zero + (last + 1) / rate))
			start = -1
	return spans


static func bass_end(a: Dictionary, t: float, attack_only := false) -> float:
	var spans: Array = a.get("support", {}).get("bass", [])
	var lo := 0
	var hi := spans.size()
	while lo < hi:
		var i := (lo + hi) >> 1
		if spans[i].x <= t + 0.052:
			lo = i + 1
		else:
			hi = i
	if lo > 0 and spans[lo - 1].y > t:
		if attack_only and t - spans[lo - 1].x > 0.108:
			return t
		return spans[lo - 1].y
	return t


static func _percussive(peak: Array) -> bool:
	return peak[2] != 2 and peak[1] >= 0.45 and peak[3] >= 1


static func build(a: Dictionary) -> Dictionary:
	var result := {"bass": _low_intervals(a), "details": {}, "pulse": {}}
	var peaks: Array = a.get("attacks", [])
	if peaks.size() < 16 or a.get("tempo_map", {}).get("variable_tempo", false):
		return result
	var times := PackedFloat64Array()
	for peak: Array in peaks:
		if _percussive(peak):
			times.append(peak[0])
	var beat := 60.0 / maxf(1.0, a.bpm)
	var pulse := Plan.fit_pulse(times, beat)
	result.pulse = pulse
	if pulse.confidence < 0.40 or pulse.step < 0.083:
		return result
	# Work in the detected percussion phase. Never move an attack onto it.
	var step := float(pulse.step)
	var ticks := {}
	var division := roundi(beat / step)
	for i in peaks.size():
		var peak: Array = peaks[i]
		if not _percussive(peak):
			continue
		var pos := float(peak[0]) - float(pulse.phase)
		var tick := roundi(pos / step)
		if absf(pos - tick * step) > minf(0.028, step * 0.22):
			continue
		if not ticks.has(tick) or peak[1] > peaks[ticks[tick]][1]:
			ticks[tick] = i
	for tick: int in ticks:
		var k := int(ticks[tick])
		var point: Array = peaks[k]
		var family := int(point[2]) <= 1
		var partners := 0
		for offset in [-4, -2, -1, 1, 2, 4]:
			var other := int(ticks.get(tick + offset * division, -1))
			if other >= 0 and (int(peaks[other][2]) <= 1) == family:
				partners += 1
		var neighbors := int(ticks.has(tick - 1)) + int(ticks.has(tick + 1))
		if partners < 1 and neighbors < 2:
			continue
		if point[3] < 2 and (partners < 2 or point[1] < 0.54):
			continue
		result.details[k] = minf(1.0, 0.65 * point[1] + 0.09 * partners + 0.08 * neighbors + 0.045 * point[3])
	return result
