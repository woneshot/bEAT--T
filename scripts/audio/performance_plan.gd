extends RefCounted

# Two-bar dynamics and four-bar voice choices share the original audio clock.
# A loud, sustained part can have less spectral flux than the fill before it.
const DRUMS := ["KICK", "BASS", "SNARE", "DRUM", "PERCUSSION_ACCENT", "HI_HAT", "CYMBAL"]
const VOICES := ["MELODY", "VOCAL", "LEAD", "RIFF"]
const HOT := ["peak", "final"]


static func _mean(a: Dictionary, key: String, start: float, end: float) -> float:
	var frames: PackedFloat32Array = a.get(key, PackedFloat32Array())
	var hz := float(a.get("energy_frame_rate", 1.0))
	var offset := float(a.get("energy_time_offset_sec", 0.0))
	var lo := maxi(0, floori((start - offset) * hz))
	var hi := mini(frames.size(), ceili((end - offset) * hz))
	var sum := 0.0
	for i in range(lo, hi):
		sum += frames[i]
	return sum / maxi(1, hi - lo)


static func _reference(sections: Array, key: String) -> float:
	var values := PackedFloat32Array()
	for s: Dictionary in sections:
		values.append(float(s[key]))
	values.sort()
	return maxf(0.0001, values[floori((values.size() - 1) * 0.85)])


static func _pulse(skeleton: Array, beat: float) -> Dictionary:
	# Phase concentration lets halftime and ternary drums speak for themselves.
	# Never use the vocal to estimate the grid it will be evaluated against.
	var times := PackedFloat64Array()
	for a: Dictionary in skeleton:
		if a.role in DRUMS and not a.masked and a.confidence >= 0.42:
			times.append(a.time_sec)
	return fit_pulse(times, beat)


static func fit_pulse(times: PackedFloat64Array, beat: float) -> Dictionary:
	var best := {"step": 0.0, "phase": 0.0, "confidence": 0.0}
	if times.size() < 12:
		return best
	for subdivision in [2, 3, 4, 6, 8]:
		var step := beat / float(subdivision)
		if step < 0.083:
			continue
		var v := Vector2.ZERO
		for t in times:
			v += Vector2.from_angle(TAU * t / step)
		var strength := v.length() / times.size()
		if strength > float(best.confidence) + 0.04:
			best = {"step": step, "phase": v.angle() * step / TAU, "confidence": strength}
	return best


static func _voices(parts: Array, anchors: Array, pulse: Dictionary) -> void:
	var stable := float(pulse.confidence) >= 0.42
	var idx := 0
	for i in range(0, parts.size(), 2):
		var last := mini(i + 1, parts.size() - 1)
		var drums := 0
		var aligned := 0
		var voices := 0
		while idx < anchors.size() and anchors[idx].time_sec < parts[last].end:
			var a: Dictionary = anchors[idx]
			idx += 1
			var residual := 0.0
			if stable:
				var pos := float(a.time_sec) - float(pulse.phase)
				residual = absf(pos - snappedf(pos, pulse.step))
			a.on_pulse = not stable or residual <= minf(0.032, pulse.step * 0.23)
			if not a.masked:
				drums += int(a.role in DRUMS)
				if a.role in VOICES:
					voices += 1
					aligned += int(a.on_pulse)
		var focus := "auto"
		if stable and drums >= 6 and voices >= 3:
			var ratio := float(aligned) / voices
			focus = "mixed" if ratio >= 0.74 or (ratio >= 0.51 and i % 4 == 2) else "drums"
		for j in range(i, last + 1):
			parts[j].focus = focus


static func _assign(parts: Array) -> void:
	var energy := _reference(parts, "energy")
	var bass := _reference(parts, "bass")
	var rate := _reference(parts, "rate")
	var attacks := _reference(parts, "attacks")
	var softer := 0
	for p: Dictionary in parts:
		p.power = snappedf(clampf(p.energy / energy, 0.0, 1.2), 0.001)
		var motion := 0.55 * minf(1.0, p.rate / rate) + 0.45 * minf(1.0, p.attacks / attacks)
		p.level = snappedf(0.53 * minf(1.0, p.power) + 0.36 * motion + 0.11 * minf(1.0, p.bass / bass), 0.001)
		p.active = p.rate >= 2.6 and p.attacks >= 1.05 and p.power >= 0.32
		p.kind = "rest" if p.level < 0.38 or p.rate < 0.85 else "groove"
		if p.power < 0.67 and p.span >= 2.0:
			softer += 1
		p.hot = p.active and p.power >= 0.74 and p.level >= 0.77
		p.transition = false
	# Require a sustained run, bridge one weaker bar pair only with a pulse.
	var has_contrast := softer >= maxf(2.0, parts.size() * 0.18)
	var starts := []
	var inside := false
	for i in parts.size():
		var p: Dictionary = parts[i]
		var before: bool = i > 0 and parts[i - 1].kind in HOT
		var after: bool = i + 1 < parts.size() and parts[i + 1].hot
		var strong: bool = p.hot and (before or after or p.returning)
		var bridge: bool = before and p.active and p.power >= 0.65 and (after or p.level >= 0.72)
		if (strong or bridge) and (has_contrast or p.level >= 0.94 or (p.returning and p.level >= 0.91)):
			p.kind = "peak"
			if not inside:
				starts.append(i)
			inside = true
		else:
			inside = false
	if starts.size() >= 2 and parts[starts.back()].start >= parts.back().end * 0.52:
		for i in range(starts.back(), parts.size()):
			if parts[i].kind == "peak":
				parts[i].kind = "final"
	for i in parts.size():
		var p: Dictionary = parts[i]
		if p.kind == "groove" and p.rate >= 2.5:
			for j in range(i + 1, mini(i + 11, parts.size())):
				if parts[j].kind in HOT and (parts[j].power >= p.power * 1.13 or j - i <= 2):
					p.kind = "build"
					break
		if i + 1 < parts.size():
			var q: Dictionary = parts[i + 1]
			p.transition = q.rate < p.rate * 0.65 and (q.power < p.power * 0.75 or q.kind == "rest")
		p.tier = {"rest": "B", "groove": "B", "build": "A", "peak": "S", "final": "SSS"}[p.kind]
		for key in ["hot", "span", "energy", "bass"]:
			p.erase(key)


static func build(a: Dictionary) -> Array:
	var parts := []
	var bars: Array = a.musical_structure.bars
	var phrases: Array = a.musical_structure.phrases
	var anchors: Array = a.musical_skeleton
	var peaks: Array = a.get("attacks", [])
	if bars.size() < 8 or anchors.is_empty() or peaks.is_empty() or not a.has("energy_curve"):
		return parts
	var e := 0
	var k := 0
	for i in range(0, bars.size(), 2):
		var t := float(bars[i].start_sec) if i > 0 else 0.0
		var u := float(bars[i + 2].start_sec) if i + 2 < bars.size() else float(a.duration_sec)
		if u <= t:
			continue
		var span := maxf(0.5, u - t)
		var hits := 0
		var strong := 0
		while e < anchors.size() and anchors[e].time_sec < u:
			hits += int(not anchors[e].masked)
			e += 1
		while k < peaks.size() and peaks[k][0] < u:
			strong += int(peaks[k][1] >= 0.62 and peaks[k][3] >= 2)
			k += 1
		var id := int(bars[i].get("phrase_id", 0))
		var repeat := int(phrases[id].get("repeat_of", -1)) if id >= 0 and id < phrases.size() else -1
		parts.append({"start": t, "end": u, "span": span, "theme": repeat if repeat >= 0 else id,
			"returning": repeat >= 0, "energy": _mean(a, "energy_curve", t, u),
			"bass": _mean(a, "bass_curve", t, u) + _mean(a, "kick_curve", t, u),
			"rate": snappedf(hits / span, 0.01), "attacks": snappedf(strong / span, 0.01)})
	if not parts.is_empty():
		_assign(parts)
		a.drum_pulse = _pulse(anchors, 60.0 / maxf(1.0, a.bpm))
		_voices(parts, anchors, a.drum_pulse)
	return parts
