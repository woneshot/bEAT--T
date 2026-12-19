extends RefCounted

# Local evidence on the same frame lattice as the native tempo estimator.
# The low bits distinguish broadband / high / individual band proposals.
const BROAD := 1
const HIGH := 2
const BRIGHT := HIGH | (4 << 3) | (4 << 4)
const BANDS := ["kick", "bass", "melody", "snare", "air"]
const CLUSTER := 0.026
const RECOVERY := 0.060


static func detect(f: Dictionary, samples: PackedFloat32Array, rate: float, multiband := true) -> Dictionary:
	var proposals: Array[Dictionary] = []
	var fps := float(f.frame_rate)
	_collect(proposals, f.flux_norm, f.rms_total, fps, BROAD)
	if multiband:
		_collect(proposals, f.flux_high_norm, f.rms_snare, fps, HIGH)
		for i in BANDS.size():
			_collect(proposals, f[BANDS[i] + "_curve"], f["rms_" + BANDS[i]], fps, 4 << i)
	proposals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.frame < b.frame if a.frame != b.frame else a.mask < b.mask
	)
	var peaks: Array[Dictionary] = []
	var split := 0
	for p in proposals:
		# Reject fluctuations on a steady noise bed unless an individual
		# band has emerged clearly (e.g. a hat over a sustained bass).
		if p.contrast < 0.70:
			var span := roundi(fps * 0.075)
			var rms: PackedFloat32Array = f.rms_total.slice(maxi(0, p.frame - span), p.frame + span + 1)
			rms.sort()
			if rms[0] > 0.78 * rms[-1]:
				continue
		if not peaks.is_empty():
			var prev := peaks[-1]
			var gap := float(p.frame - prev.frame) / fps
			if gap < CLUSTER or (gap < RECOVERY and not _reattack(f.rms_total, prev.frame, p.frame)):
				var mask := int(prev.mask) | int(p.mask)
				# Rank comparable raw evidence. A normalized, clipped strength
				# would give the last proposal an artificial advantage.
				if p.rank > prev.rank:
					peaks[-1] = p
				peaks[-1].mask = mask
				continue
			if gap < RECOVERY:
				split += 1
		peaks.append(p)
	var previous_edge := -1
	for p in peaks:
		p.source = "primary" if p.mask & BROAD else "high_band" if p.mask & HIGH else "band"
		var end := roundi((float(p.frame) / fps + float(f.time_offset_sec)) * rate)
		_measure_edge(p, samples, rate, end, float(f.time_offset_sec), previous_edge)
		if p.sample_position <= previous_edge:
			p.sample_position = end
			p.onset_time = end / rate
			p.peak_time = maxf(p.peak_time, p.onset_time)
		previous_edge = p.sample_position
		var support := 0
		for i in BANDS.size():
			support += int((int(p.mask) & (4 << i)) != 0)
		p.confidence = clampf(0.30 * p.strength + 0.30 * p.prominence + 0.25 * p.contrast
			+ 0.05 * mini(3, support), 0.0, 1.0)
	return {"peaks": peaks, "stats": {"proposals": proposals.size(), "clusters": peaks.size(), "reattacks": split}}


static func _collect(out: Array[Dictionary], curve: PackedFloat32Array, level: PackedFloat32Array,
		fps: float, mask: int) -> void:
	var radius := maxi(6, roundi(fps * 0.09))
	var lookback := maxi(3, roundi(fps * 0.035))
	for i in range(1, curve.size() - 1):
		var v := curve[i]
		if v < 0.018 or v <= curve[i - 1] or v < curve[i + 1]:
			continue
		var context := curve.slice(maxi(0, i - radius), mini(curve.size(), i + radius + 1))
		context.sort()
		var floor_value := context[context.size() / 2]
		var upper := context[int(0.8 * context.size())]
		var lo := level[maxi(0, i - lookback)]
		for j in range(maxi(0, i - lookback + 1), i - 1):
			lo = minf(lo, level[j])
		var hi := maxf(level[i], level[i + 1])
		if hi < 0.00005:
			continue
		var contrast := clampf((hi - lo) / hi, 0.0, 1.0)
		# Quiet attacks in a dynamic track must clear the *local* noise
		# floor. Isolated band proposals need stronger evidence than a mix.
		var isolated := contrast > 0.80 or (mask == BROAD and contrast > 0.62 and v < 0.18)
		var gate := 0.18 if mask == BROAD else 0.39 if mask == HIGH else 0.72
		if isolated:
			gate *= 0.10 if mask == BROAD else 0.35
		var threshold := maxf(gate, floor_value + 0.70 * (upper - floor_value) + 0.32 * gate)
		if v < threshold or contrast < (0.08 if mask == BROAD else 0.18 if mask == HIGH else 0.48):
			continue
		var prominence := clampf((v - floor_value) / maxf(v, upper + gate), 0.0, 1.0)
		var strength := clampf((v - 0.08) / 0.92, 0.0, 1.0)
		if isolated:
			strength = maxf(strength, 0.48 * prominence)
		var weight := 1.0 if mask == BROAD else 0.92 if mask == HIGH else 0.73
		out.append({"frame": i, "mask": mask, "prominence": prominence, "contrast": contrast,
			"strength": strength * weight, "rank": (v + 0.25 * contrast) * weight})


static func _reattack(level: PackedFloat32Array, a: int, b: int) -> bool:
	var valley := level[a]
	for i in range(a + 1, b):
		valley = minf(valley, level[i])
	return valley < 0.68 * minf(level[a], level[b])


static func _measure_edge(p: Dictionary, samples: PackedFloat32Array, rate: float, end: int, window: float, previous: int) -> void:
	# The frame marks the end of a trailing RMS window. Search the rise
	# against the preceding floor. Do not guess a fixed latency in a mix.
	var start := maxi(0, end - roundi(window * 2.0 * rate))
	var floor_end := mini(end, start + roundi(window * 0.48 * rate))
	if floor_end < end and (p.contrast < 0.8 or (previous >= 0 and end - previous < 3.0 * window * rate)):
		start = maxi(0, end - roundi(window * 0.85 * rate))
		floor_end = mini(end, start + roundi(window * 0.24 * rate))
	var floor_value := 0.0
	for i in range(start, floor_end):
		floor_value = maxf(floor_value, absf(samples[i]))
	var peak := 0.0
	var peak_index := end
	for i in range(floor_end, mini(samples.size(), end + roundi(0.003 * rate))):
		var amp := absf(samples[i])
		if amp > peak:
			peak = amp
			peak_index = i
	var edge := end
	if floor_value < peak * 0.18 and peak > 0.00005:
		var gate := floor_value + 0.25 * (peak - floor_value)
		for i in range(floor_end, peak_index + 1):
			if absf(samples[i]) >= gate:
				edge = i
				break
	elif floor_value < peak * 0.55 and p.contrast > 0.65:
		# A slow rise over nonzero background noise needs a local energy
		# test. Compare 2 ms blocks against the loudest preceding block.
		var step := maxi(2, roundi(rate * 0.002))
		var floor_power := 0.0
		var blocks := PackedFloat32Array()
		for j in range(start, end - step + 1, step):
			var power := 0.0
			for i in range(j, j + step):
				power += samples[i] * samples[i]
			blocks.append(power)
			if j + step <= floor_end:
				floor_power = maxf(floor_power, power)
		for j in range(1, blocks.size() - 1):
			if blocks[j] > floor_power * 3.0 and blocks[j + 1] > floor_power * 3.0:
				edge = start + j * step
				break
	if edge == end and p.mask & BRIGHT and floor_end > 1:
		# A bright attack may be hidden by a much louder sustained bass.
		# Locate a clear rise in second differences, using the same stopping
		# rule and only where high-band evidence corroborates it.
		var noise := 0.0
		var bright := 0.0
		for i in range(maxi(start, 2), end):
			var delta := absf(samples[i] - 2.0 * samples[i - 1] + samples[i - 2])
			if i < floor_end:
				noise = maxf(noise, delta)
			else:
				bright = maxf(bright, delta)
		if bright > maxf(0.0001, noise * 6.0):
			for i in range(floor_end, end):
				if absf(samples[i] - 2.0 * samples[i - 1] + samples[i - 2]) >= 0.25 * bright:
					edge = i
					break
	p.sample_position = edge
	p.onset_time = edge / rate
	p.peak_time = maxi(edge, peak_index) / rate
