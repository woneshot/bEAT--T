extends RefCounted

# A beat here is the local pulse. Its subdivisions describe attacks inside
# the pulse, independent of the scan rate and of the number of playable taps.
const MIN_ANCHORS := 12


static func infer(events: Array[Dictionary], duration: float, bpm: float) -> Dictionary:
	var anchors: Array[Dictionary] = []
	for e in events:
		if float(e.get("kick_ratio", 0)) >= 0.31 and float(e.get("kick_strength", 0)) >= 0.25 \
				and float(e.get("energy", 0)) >= 0.32 and float(e.get("confidence", 0)) >= 0.72:
			anchors.append(e)
	if anchors.size() < MIN_ANCHORS or anchors[0].time_sec > duration * 0.2 \
			or anchors[-1].time_sec < duration * 0.8:
		return {}
	var times := PackedFloat64Array()
	var intervals := PackedFloat64Array()
	for a in anchors:
		if not times.is_empty():
			var step := float(a.time_sec) - times[-1]
			if step < 0.245 or step > 1.02:
				return {}
			intervals.append(step)
		times.append(a.time_sec)
	var steps := intervals.duplicate()
	steps.sort()
	var typical := steps[steps.size() / 2]
	var jumps := 0
	for j in range(1, intervals.size()):
		if absf(intervals[j] / intervals[j - 1] - 1.0) > 0.075:
			jumps += 1
	# Reject alternating subdivisions, gaps and fills. The existing
	# window-based estimator remains the fallback for mixed recordings.
	if jumps > maxi(1, intervals.size() / 24):
		return {}
	var accents := _meter(anchors)
	var changing := steps[int(0.9 * steps.size())] - steps[int(0.1 * steps.size())] > 0.055 * typical
	var period := (times[-1] - times[0]) / (times.size() - 1)
	var alternatives := []
	for scale in [0.5, 1.0, 2.0]:
		var p := typical * float(scale)
		if p < 0.245 or p > 1.5:
			continue
		# Agreement alone favours arbitrarily fast grids. Penalize both
		# skipped pulses and conflicting onsets, retain the beat prior.
		var fit := 0.0
		for dt in intervals:
			fit += maxf(0.0, 1.0 - absf(dt - p) / (0.16 * p))
		alternatives.append({"bpm": 60.0 / p, "support": fit / intervals.size(),
			"relative_to_native": (60.0 / p) / bpm})
	if not changing:
		for j in times.size():
			if absf(times[j] - (times[0] + period * j)) > 0.012:
				return {}
		# A stream of even eighths is not proof of double tempo. Require
		# repeated independent accents before overriding the octave prior.
		if absf(60.0 / period / bpm - 1.0) > 0.08 and accents.confidence < 0.28:
			return {}
	var groove := _subdivisions(events, times)
	var downbeat := int(accents.phase) if accents.meter == 4 else 0
	return {"times": times, "periods": intervals, "period": period,
		"variable": changing, "downbeat": downbeat, "meter": accents,
		"groove": groove, "hypotheses": alternatives, "jumps": jumps}


static func _meter(anchors: Array[Dictionary]) -> Dictionary:
	var best := {"meter": 0, "phase": 0, "confidence": 0.0}
	for meter: int in [3, 4]:
		var sum := [0.0, 0.0, 0.0, 0.0]
		var count := [0, 0, 0, 0]
		for i in anchors.size():
			var e := anchors[i]
			sum[i % meter] += 0.65 * float(e.kick_strength) + 0.35 * float(e.energy)
			count[i % meter] += 1
		for j in meter:
			sum[j] /= count[j]
		var phase := 0
		for j in range(1, meter):
			if sum[j] > sum[phase]:
				phase = j
		var runner_up := 0.0
		for j in meter:
			if j != phase:
				runner_up = maxf(runner_up, sum[j])
		var margin := float(sum[phase] - runner_up) / maxf(0.001, sum[phase])
		if margin >= 0.15 and margin > best.confidence:
			best = {"meter": meter, "phase": phase, "confidence": margin}
	return best


static func _subdivisions(events: Array[Dictionary], times: PackedFloat64Array) -> Dictionary:
	var i := 0
	var late := PackedFloat64Array()
	var early := 0
	var halves := 0
	for e in events:
		var t := float(e.time_sec)
		while i + 1 < times.size() and t >= times[i + 1]:
			i += 1
		if i + 1 == times.size():
			break
		var phase := (t - times[i]) / (times[i + 1] - times[i])
		if absf(phase - 1.0 / 3.0) < 0.052:
			early += 1
		elif absf(phase - 0.5) < 0.05:
			halves += 1
		elif phase >= 0.56 and phase < 0.73:
			late.append(phase)
	if late.size() < times.size() * 0.35 or halves > late.size() / 2:
		return {}
	late.sort()
	var ratio := late[late.size() / 2]
	if late[int(0.85 * late.size())] - late[int(0.15 * late.size())] > 0.055:
		return {}
	var ternary := early >= late.size() * 0.6 or absf(ratio - 2.0 / 3.0) < 0.015
	return {"ratio": 2.0 / 3.0 if ternary else ratio,
		"shape": "triplet" if early >= late.size() * 0.6 else "swing"}


static func apply(timing: Dictionary, model: Dictionary, duration: float) -> void:
	if model.is_empty():
		return
	var times: PackedFloat64Array = model.times
	var periods: PackedFloat64Array = model.periods
	var downbeat: int = model.downbeat
	var accents: Dictionary = model.meter
	timing.meter_hypothesis = {0: "unknown", 3: "three_accent_cycle", 4: "4/4"}[accents.meter]
	timing.downbeat_confidence = accents.confidence
	timing.tempo_hypotheses = model.hypotheses
	if not model.groove.is_empty():
		timing.grid_divisions = 3
		timing.grid_kind = "triplet_or_swing"
		timing.subdivision_hypothesis = model.groove.shape
		timing.swing_ratio = model.groove.ratio
	var period := float(model.period)
	if not model.variable and absf(60.0 / period - timing.bpm) < 0.002:
		period = 60.0 / float(timing.bpm)
	var zero := fposmod(times[downbeat], 4.0 * period)
	if not model.variable and accents.meter != 4:
		# No evidence for a particular bar rotation. Keep the closest
		# rotation to the existing estimate, even if the recording starts mid-bar.
		zero = fposmod(zero + round((float(timing.beat_zero_sec) - zero) / period) * period, 4.0 * period)
	if not model.variable and absf(zero - timing.beat_zero_sec) < 0.001:
		zero = timing.beat_zero_sec
	timing.source = "local_pulse" if model.variable else "accented_pulse"
	timing.bpm = 60.0 / (periods[0] if model.variable else period)
	timing.beat_zero_sec = times[downbeat] if model.variable else zero
	timing.variable_tempo = model.variable
	timing.overall_mode = "grid"
	if not model.variable:
		var seg: Dictionary = timing.segments[0]
		seg.merge({"bpm": timing.bpm, "beat_zero_sec": zero, "phase_sec": fposmod(zero, period),
			"start_sec": 0.0, "end_sec": duration, "grid_divisions": timing.grid_divisions, "mode": "grid"}, true)
		timing.segments.resize(1)
		return
	timing.segments.clear()
	var ordered := periods.duplicate()
	ordered.sort()
	timing.local_bpm_min = 60.0 / ordered[-1]
	timing.local_bpm_max = 60.0 / ordered[0]
	timing.local_bpm_spread = (timing.local_bpm_max - timing.local_bpm_min) / timing.bpm
	# Explicit intervals preserve phase across a tempo boundary. The last
	# measured period is the only extrapolation beyond the last anchor.
	for i in times.size():
		var p := periods[mini(i, periods.size() - 1)]
		var start := times[i]
		var finish := times[i + 1] if i + 1 < times.size() else duration
		timing.segments.append({"start_sec": start if i else 0.0, "end_sec": finish,
			"beat_zero_sec": start, "phase_sec": fposmod(start, p), "bpm": 60.0 / p,
			"segment_index": i, "mode": "grid", "grid_divisions": timing.grid_divisions,
			"confidence": timing.confidence})
	timing.pulse_times = times
	timing.first_downbeat = downbeat


static func bars(timing: Dictionary, duration: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var pulses: PackedFloat64Array = timing.pulse_times
	var divisions := int(timing.grid_divisions)
	for i in range(timing.first_downbeat, pulses.size(), 4):
		var stop := mini(i + 4, pulses.size())
		var start := pulses[i]
		var end := pulses[stop] if stop < pulses.size() else duration
		var positions := PackedFloat32Array()
		for j in range(i, stop):
			var period := 60.0 / float(timing.segments[j].bpm)
			for k in divisions:
				var phase := float(timing.swing_ratio) if divisions == 3 and k == 2 else float(k) / divisions
				var t := pulses[j] + phase * period
				if t < end:
					positions.append(t)
		var mean := (pulses[stop - 1] - start + 60.0 / float(timing.segments[stop - 1].bpm)) / (stop - i)
		result.append({"bar_index": result.size(), "start_sec": start, "end_sec": end,
			"beat_period": mean, "bpm": 60.0 / mean, "grid_divisions": divisions,
			"timing_mode": timing.overall_mode, "segment_index": i, "slots": positions,
			"beat_times": PackedFloat32Array(Array(pulses.slice(i, stop)))})
	return result


static func describe(timing: Dictionary, measures: Array[Dictionary]) -> void:
	var beats: Array[Dictionary] = []
	var variable: bool = timing.has("pulse_times")
	for bar in measures:
		var divisions := int(bar.grid_divisions)
		for j in 4:
			var seg := int(bar.segment_index) + (j if variable else 0)
			if seg >= timing.segments.size():
				break
			var part: Dictionary = timing.segments[seg]
			var period := 60.0 / float(part.bpm)
			var t := float(timing.pulse_times[seg]) if variable else float(bar.start_sec) + j * period
			if t >= float(bar.end_sec) - 0.0001:
				break
			if not variable and divisions == 3 and j * 3 + 2 < bar.slots.size():
				bar.slots[j * 3 + 2] = t + period * float(timing.swing_ratio)
			beats.append({"beat_index": beats.size(), "exact_time": t, "local_period": period,
				"local_bpm": part.bpm, "beat_confidence": part.confidence,
				"phase_confidence": part.get("alignment_score", part.confidence),
				"downbeat_confidence": timing.get("downbeat_confidence", 0.0),
				"bar_index": bar.bar_index, "beat_in_bar": j, "segment_id": seg, "timing_mode": part.mode,
				"meter_hypothesis": timing.get("meter_hypothesis", "unknown"),
				"subdivision_hypothesis": timing.get("subdivision_hypothesis", timing.grid_kind)})
	timing.beats = beats


# Two legal positions per event: measured onset or the already bounded snap.
# A two-state shortest path keeps the result ordered and coherent even when
# the closest grid slot is shared by two independent attacks.
static func quantize(events: Array[Dictionary]) -> int:
	if events.size() < 2:
		return 0
	var cost := [0.0, 0.0]
	var parent := PackedByteArray()
	parent.resize(events.size() * 2)
	var prev := [0.0, 0.0]
	for i in events.size():
		var event := events[i]
		var times := [float(event.time_sec), float(event.grid_position_sec)]
		var next := [INF, INF]
		var duration := float(times[0]) - float(prev[0])
		var soft: bool = event.timing_mode != "grid"
		var offset := absf(float(times[1]) - float(times[0]))
		for choice in 2:
			var penalty := (0.42 if soft else 0.85) if choice == 0 else offset / 0.032
			for prior in 2:
				var delta := float(times[choice]) - float(prev[prior])
				if i and duration > 0.001 and delta < minf(duration, 0.026):
					continue
				var distortion := 0.0
				if i and duration < 0.6:
					distortion = minf(1.0, absf(duration - delta) / 0.035)
					if i >= 2 and absf(duration - (float(prev[0]) - events[i - 2].time_sec)) < 0.00025:
						distortion *= 4.0
				var value := float(cost[prior]) + penalty + 0.38 * distortion
				if value < next[choice]:
					next[choice] = value
					parent[i * 2 + choice] = prior
		cost = next
		prev = times
	var state := 1 if cost[1] <= cost[0] else 0
	var restored := 0
	for i in range(events.size() - 1, -1, -1):
		var e := events[i]
		if state == 0 and e.time_sec != e.grid_position_sec:
			e.grid_position_sec = e.time_sec
			e.quantization_error_sec = 0.0
			restored += 1
		state = parent[i * 2 + state]
	return restored
