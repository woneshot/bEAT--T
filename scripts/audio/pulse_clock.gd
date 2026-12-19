extends RefCounted

# Refine only the phase and period of an already detected pulse. A local maximum
# of flux is a search hint, not a timestamp to subtract from every recording.
const SEARCH_SEC := 0.040
const MIN_SUPPORT := 16
const MAX_RESIDUAL_SEC := 0.002


static func refine(tempo: Dictionary, events: Array, samples: PackedFloat32Array, rate: float) -> Dictionary:
	var period := 60.0 / float(tempo.bpm)
	var origin := float(tempo.beat_zero_sec)
	var duration := samples.size() / rate
	var beats := PackedInt32Array()
	var times := PackedFloat64Array()
	for event: Dictionary in events:
		# The search window is calibrated to the end of a flux frame. The
		# measured waveform edge may already be several milliseconds earlier.
		var t := float(event.get("frame_time_sec", event.time_sec))
		var index := roundi((t - origin) / period)
		var predicted := origin + index * period
		if absf(t - predicted) > SEARCH_SEC:
			continue
		var edge := _isolated_edge(samples, rate, t)
		if edge < 0.0 or absf(edge - predicted) > SEARCH_SEC:
			continue
		if not beats.is_empty() and index <= beats[-1]:
			continue
		beats.append(index)
		times.append(edge)

	var count := times.size()
	var info := {"applied": false, "anchors": count, "initial_bpm": tempo.bpm, "initial_zero": origin}
	# Demand evidence across the recording, not just a precise drum intro.
	if count < MIN_SUPPORT or count * period < duration * 0.45:
		return info
	if times[0] > duration * 0.2 or times[-1] < duration * 0.8:
		return info
	var thirds := [0, 0, 0]
	var mean_x := 0.0
	var mean_y := 0.0
	for i in count:
		thirds[mini(2, int(times[i] * 3.0 / duration))] += 1
		mean_x += beats[i]
		mean_y += times[i]
	if thirds.min() < 3:
		return info
	mean_x /= count
	mean_y /= count
	var xx := 0.0
	var xy := 0.0
	for i in count:
		var x := beats[i] - mean_x
		xx += x * x
		xy += x * (times[i] - mean_y)
	var fitted := xy / xx
	var phase := mean_y - mean_x * fitted
	var residuals := PackedFloat64Array()
	for i in count:
		residuals.append(absf(times[i] - (phase + fitted * beats[i])))
	residuals.sort()
	var p95 := residuals[ceili(0.95 * count) - 1]
	info["residual_p95_sec"] = p95
	if p95 > MAX_RESIDUAL_SEC or residuals[-1] > 3.0 * MAX_RESIDUAL_SEC:
		return info
	# Reject extrapolation into another subdivision. Keep the original bar
	# hypothesis (including pickups); the first detected edge need not be beat 1.
	var drift := (fitted - period) * duration / period
	if absf(phase - origin) > SEARCH_SEC or absf(phase - origin + drift) > SEARCH_SEC:
		return info
	if absf(phase) <= 0.5 / rate:
		phase = 0.0
	info["applied"] = true
	info["phase_delta_sec"] = phase - origin
	info["period_delta_sec"] = fitted - period
	tempo.bpm = 60.0 / fitted
	tempo.beat_zero_sec = fposmod(phase, 4.0 * fitted)
	return info


static func _isolated_edge(samples: PackedFloat32Array, rate: float, t: float) -> float:
	# Native analysis has a 25 ms window and a ~5.8 ms hop. Only trust a
	# sharply rising waveform preceded by a quiet floor in that neighbourhood.
	var start := roundi((t - 0.018) * rate)
	var finish := roundi((t + 0.006) * rate)
	if start < 0 or finish > samples.size():
		return -1.0
	var peak := 0.0
	var floor_peak := 0.0
	var quiet_end := start + roundi(0.005 * rate)
	for i in range(start, finish):
		var amplitude := absf(samples[i])
		peak = maxf(peak, amplitude)
		if i < quiet_end:
			floor_peak = maxf(floor_peak, amplitude)
	if peak <= 0.0 or floor_peak > peak * 0.1:
		return -1.0
	for i in range(quiet_end, finish):
		if absf(samples[i]) >= peak * 0.25:
			return i / rate
	return -1.0
