class_name AudioAnalyzer
extends RefCounted

const MIN_BPM := 60.0
const MAX_BPM := 190.0
const TARGET_ANALYSIS_RATE := 22050.0
const ANALYSIS_FRAMES_PER_SECOND := 172.0
const MIN_PEAK_SEPARATION_SEC := 0.060
const TEMPO_PRIOR_CENTER := 120.0
const TEMPO_PRIOR_OCTAVE_SIGMA := 1.0
const HIGH_BAND_TEMPO_WEIGHT := 0.25


static func analyze_file(path: String, max_duration_sec: float = -1.0) -> Dictionary:
	if not FileAccess.file_exists(path):
		return _failure("Audio file does not exist: %s" % path)
	var bytes := FileAccess.get_file_as_bytes(path)
	var detected_format := detect_format(path, bytes)
	match detected_format:
		"wav":
			var wav := _parse_wav(bytes)
			if not bool(wav["ok"]):
				return _failure(String(wav["error"]))
			var stride := maxi(1, int(ceil(float(wav["sample_rate"]) / TARGET_ANALYSIS_RATE)))
			var decoded := _decode_mono(wav, bytes, stride)
			if not bool(decoded["ok"]):
				return _failure(String(decoded["error"]))
			var samples: PackedFloat32Array = decoded["samples"]
			var analysis_rate := float(wav["sample_rate"]) / float(stride)
			var duration_sec := float(wav["frame_count"]) / float(wav["sample_rate"])
			return _analyze_samples(samples, analysis_rate, duration_sec, path, "wav", int(wav["sample_rate"]), max_duration_sec)
		"mp3", "ogg":
			var stream_result := _decode_godot_stream(path, detected_format, max_duration_sec)
			if not bool(stream_result["ok"]):
				return _failure(String(stream_result["error"]))
			return _analyze_samples(
				stream_result["samples"],
				float(stream_result["analysis_rate"]),
				float(stream_result["duration_sec"]),
				path,
				detected_format,
				int(stream_result["sample_rate"]),
				max_duration_sec
			)
		_:
			return _failure("Unsupported audio format. Supported formats are WAV, MP3 and OGG. Detected: %s." % detected_format)


static func detect_format(path: String, bytes: PackedByteArray = PackedByteArray()) -> String:
	if bytes.is_empty() and FileAccess.file_exists(path):
		bytes = FileAccess.get_file_as_bytes(path)
	if bytes.size() >= 12:
		if bytes.slice(0, 4).get_string_from_ascii() == "RIFF" and bytes.slice(8, 12).get_string_from_ascii() == "WAVE":
			return "wav"
		if bytes.slice(0, 4).get_string_from_ascii() == "OggS":
			return "ogg"
		if bytes.size() >= 3 and bytes.slice(0, 3).get_string_from_ascii() == "ID3":
			return "mp3"
		if bytes[0] == 0xFF and (bytes[1] & 0xE0) == 0xE0:
			return "mp3"
	var extension := path.get_extension().to_lower()
	if extension in ["wav", "mp3", "ogg"]:
		return extension
	return "unknown"


static func _decode_godot_stream(path: String, detected_format: String, max_duration_sec: float) -> Dictionary:
	var stream: AudioStream = null
	match detected_format:
		"mp3":
			stream = AudioStreamMP3.load_from_file(path)
		"ogg":
			stream = AudioStreamOggVorbis.load_from_file(path)
	if stream == null:
		return {"ok": false, "error": "Godot could not open the %s stream." % detected_format.to_upper()}
	var stream_length := stream.get_length()
	if stream_length <= 0.0:
		return {"ok": false, "error": "The %s stream reports an invalid length." % detected_format.to_upper()}
	var target_duration := stream_length
	if max_duration_sec > 0.0:
		target_duration = minf(target_duration, max_duration_sec)
	var mix_rate := AudioServer.get_mix_rate()
	if mix_rate <= 0.0:
		return {"ok": false, "error": "AudioServer returned an invalid mix rate."}
	var playback := stream.instantiate_playback()
	if playback == null:
		return {"ok": false, "error": "Godot could not instantiate offline playback for %s." % detected_format.to_upper()}
	var target_frames := int(ceil(target_duration * mix_rate))
	var samples := PackedFloat32Array()
	samples.resize(target_frames)
	var written := 0
	const CHUNK_FRAMES := 8192
	playback.start(0.0)
	while written < target_frames:
		var wanted := mini(CHUNK_FRAMES, target_frames - written)
		var block: PackedVector2Array = playback.mix_audio(1.0, wanted)
		if block.is_empty():
			break
		for frame: Vector2 in block:
			if written >= target_frames:
				break
			samples[written] = (frame.x + frame.y) * 0.5
			written += 1
		if block.size() < wanted:
			break
	playback.stop()
	if written < 256:
		return {"ok": false, "error": "The %s stream decoded to too few samples." % detected_format.to_upper()}
	samples.resize(written)
	return {
		"ok": true,
		"samples": samples,
		"analysis_rate": mix_rate,
		"duration_sec": float(written) / mix_rate,
		"sample_rate": int(round(mix_rate)),
	}


static func _analyze_samples(
	samples: PackedFloat32Array,
	analysis_rate: float,
	duration_sec: float,
	path: String,
	format: String,
	sample_rate: int,
	max_duration_sec: float
) -> Dictionary:
	if max_duration_sec > 0.0 and duration_sec > max_duration_sec:
		var target_frames := int(floor(max_duration_sec * analysis_rate))
		if target_frames > 0 and target_frames < samples.size():
			samples.resize(target_frames)
			duration_sec = float(target_frames) / analysis_rate
	var features := _extract_features(samples, analysis_rate)
	if not bool(features["ok"]):
		return _failure(String(features["error"]))

	var env: PackedFloat32Array = features["flux_norm"]
	var frame_rate: float = features["frame_rate"]
	var primary_peaks := _detect_peaks(env, frame_rate)
	var tempo := _estimate_tempo(features, duration_sec)
	var high_peaks := _detect_peaks(features["flux_high_norm"], frame_rate)
	var peaks := _merge_secondary_peaks(primary_peaks, high_peaks, frame_rate)
	var events := _build_events(peaks, features, duration_sec)

	return {
		"ok": true,
		"error": "",
		"path": path,
		"format": format,
		"duration_sec": duration_sec,
		"sample_rate": sample_rate,
		"analysis_rate": analysis_rate,
		"bpm": float(tempo["bpm"]),
		"beat_zero_sec": float(tempo["beat_zero_sec"]),
		"tempo_confidence": float(tempo["confidence"]),
		"variable_tempo_supported": false,
		"track_level": float(features["track_level"]),
		"energy_frame_rate": frame_rate,
		"energy_time_offset_sec": float(features["time_offset_sec"]),
		"energy_curve": features["energy_curve"],
		"flux_curve": features["flux_norm"],
		"kick_curve": features["kick_curve"],
		"mid_curve": features["mid_curve"],
		"high_curve": features["high_curve"],
		"events": events,
	}


static func _parse_wav(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() < 44:
		return {"ok": false, "error": "WAV file is too small."}
	if bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WAVE":
		return {"ok": false, "error": "Only RIFF/WAVE files are supported for automatic analysis."}

	var offset := 12
	var fmt_offset := -1
	var fmt_size := 0
	var data_offset := -1
	var data_size := 0
	while offset + 8 <= bytes.size():
		var chunk_id := bytes.slice(offset, offset + 4).get_string_from_ascii()
		var chunk_size := int(bytes.decode_u32(offset + 4))
		var payload_offset := offset + 8
		if payload_offset + chunk_size > bytes.size():
			return {"ok": false, "error": "WAV chunk exceeds file size."}
		if chunk_id == "fmt ":
			fmt_offset = payload_offset
			fmt_size = chunk_size
		elif chunk_id == "data" and data_offset < 0:
			data_offset = payload_offset
			data_size = chunk_size
		offset = payload_offset + chunk_size + (chunk_size & 1)

	if fmt_offset < 0 or fmt_size < 16 or data_offset < 0:
		return {"ok": false, "error": "WAV is missing fmt or data chunk."}
	var audio_format := int(bytes.decode_u16(fmt_offset))
	var channels := int(bytes.decode_u16(fmt_offset + 2))
	var sample_rate := int(bytes.decode_u32(fmt_offset + 4))
	var block_align := int(bytes.decode_u16(fmt_offset + 12))
	var bits := int(bytes.decode_u16(fmt_offset + 14))
	if audio_format == 0xFFFE and fmt_size >= 40:
		audio_format = int(bytes.decode_u16(fmt_offset + 24))
	if channels <= 0 or sample_rate <= 0 or block_align <= 0:
		return {"ok": false, "error": "WAV format header contains invalid dimensions."}
	if data_size <= 0 or data_size % block_align != 0:
		return {"ok": false, "error": "WAV data chunk is empty or misaligned."}
	var supported := (audio_format == 1 and bits in [8, 16, 24, 32]) or (audio_format == 3 and bits == 32)
	if not supported:
		return {"ok": false, "error": "Unsupported WAV encoding; use PCM 8/16/24/32-bit or float32."}
	return {
		"ok": true,
		"audio_format": audio_format,
		"channels": channels,
		"sample_rate": sample_rate,
		"block_align": block_align,
		"bits": bits,
		"data_offset": data_offset,
		"data_size": data_size,
		"frame_count": data_size / block_align,
	}


static func _decode_mono(wav: Dictionary, bytes: PackedByteArray, stride: int) -> Dictionary:
	var frame_count := int(wav["frame_count"])
	var output_count := int(ceil(float(frame_count) / float(stride)))
	var samples := PackedFloat32Array()
	samples.resize(output_count)
	var channels := int(wav["channels"])
	var block_align := int(wav["block_align"])
	var bits := int(wav["bits"])
	var audio_format := int(wav["audio_format"])
	var data_offset := int(wav["data_offset"])
	var bytes_per_sample := bits / 8

	for output_index in output_count:
		var frame := output_index * stride
		var base := data_offset + frame * block_align
		if audio_format == 3 and bits == 32:
			var sum := 0.0
			for channel in channels:
				sum += bytes.decode_float(base + channel * 4)
			samples[output_index] = sum / float(channels)
		elif bits == 8:
			var sum8 := 0.0
			for channel in channels:
				sum8 += (float(bytes.decode_u8(base + channel)) - 128.0) / 128.0
			samples[output_index] = sum8 / float(channels)
		elif bits == 16:
			var sum16 := 0.0
			for channel in channels:
				sum16 += float(bytes.decode_s16(base + channel * 2)) / 32768.0
			samples[output_index] = sum16 / float(channels)
		elif bits == 24:
			var sum24 := 0.0
			for channel in channels:
				var sample_offset := base + channel * 3
				var raw := int(bytes.decode_u8(sample_offset))
				raw |= int(bytes.decode_u8(sample_offset + 1)) << 8
				raw |= int(bytes.decode_u8(sample_offset + 2)) << 16
				if raw & 0x800000:
					raw |= ~0xFFFFFF
				sum24 += float(raw) / 8388608.0
			samples[output_index] = sum24 / float(channels)
		elif bits == 32:
			var sum32 := 0.0
			for channel in channels:
				sum32 += float(bytes.decode_s32(base + channel * 4)) / 2147483648.0
			samples[output_index] = sum32 / float(channels)
		else:
			return {"ok": false, "error": "Unsupported WAV sample width."}
	return {"ok": true, "samples": samples}


static func _extract_features(samples: PackedFloat32Array, analysis_rate: float) -> Dictionary:
	if samples.size() < 256:
		return {"ok": false, "error": "Audio is too short to analyze."}
	var hop := maxi(24, int(round(analysis_rate / ANALYSIS_FRAMES_PER_SECOND)))
	var window_samples := maxi(hop * 2, int(round(analysis_rate * 0.025)))
	if samples.size() < window_samples:
		return {"ok": false, "error": "Audio is too short to analyze."}
	var frame_count := int((samples.size() - window_samples) / hop) + 1
	var frame_rate := analysis_rate / float(hop)
	var rms_total := PackedFloat32Array()
	var rms_low := PackedFloat32Array()
	var rms_mid := PackedFloat32Array()
	var rms_high := PackedFloat32Array()
	rms_total.resize(frame_count)
	rms_low.resize(frame_count)
	rms_mid.resize(frame_count)
	rms_high.resize(frame_count)

	# Three-band split: kick/sub (<=150 Hz), body/melody (150-1800 Hz), air/hats (>1800 Hz).
	var low_cutoff := 150.0
	var high_split := 1800.0
	var low_alpha := 1.0 - exp(-TAU * low_cutoff / analysis_rate)
	var high_split_alpha := 1.0 - exp(-TAU * high_split / analysis_rate)
	var low_state := 0.0
	var midhigh_state := 0.0
	var ring_total := PackedFloat32Array()
	var ring_low := PackedFloat32Array()
	var ring_mid := PackedFloat32Array()
	var ring_high := PackedFloat32Array()
	ring_total.resize(window_samples)
	ring_low.resize(window_samples)
	ring_mid.resize(window_samples)
	ring_high.resize(window_samples)
	var full_sq := 0.0
	var low_sq := 0.0
	var mid_sq := 0.0
	var high_sq := 0.0
	var frame_index := 0
	for sample_index in samples.size():
		var x := samples[sample_index]
		low_state += low_alpha * (x - low_state)
		midhigh_state += high_split_alpha * (x - midhigh_state)
		var mid := midhigh_state - low_state
		var high := x - midhigh_state
		var total_power := x * x
		var low_power := low_state * low_state
		var mid_power := mid * mid
		var high_power := high * high
		var ring_index := sample_index % window_samples
		full_sq += total_power - ring_total[ring_index]
		low_sq += low_power - ring_low[ring_index]
		mid_sq += mid_power - ring_mid[ring_index]
		high_sq += high_power - ring_high[ring_index]
		ring_total[ring_index] = total_power
		ring_low[ring_index] = low_power
		ring_mid[ring_index] = mid_power
		ring_high[ring_index] = high_power
		if sample_index + 1 >= window_samples:
			var elapsed := sample_index + 1 - window_samples
			if elapsed % hop == 0 and frame_index < frame_count:
				var divisor := float(window_samples)
				rms_total[frame_index] = sqrt(maxf(0.0, full_sq) / divisor)
				rms_low[frame_index] = sqrt(maxf(0.0, low_sq) / divisor)
				rms_mid[frame_index] = sqrt(maxf(0.0, mid_sq) / divisor)
				rms_high[frame_index] = sqrt(maxf(0.0, high_sq) / divisor)
				frame_index += 1

	var max_rms := maxf(_percentile(rms_total, 0.99), 1e-6)
	if max_rms < 1e-5:
		return {"ok": false, "error": "Audio is silent."}
	var flux := PackedFloat32Array()
	var flux_low := PackedFloat32Array()
	var flux_mid := PackedFloat32Array()
	var flux_high := PackedFloat32Array()
	flux.resize(frame_count)
	flux_low.resize(frame_count)
	flux_mid.resize(frame_count)
	flux_high.resize(frame_count)
	for frame in frame_count:
		var history_start := maxi(0, frame - 4)
		var baseline_total := 0.0
		var baseline_low := 0.0
		var baseline_mid := 0.0
		var baseline_high := 0.0
		var history_count := 0
		for history_frame in range(history_start, frame):
			baseline_total += rms_total[history_frame]
			baseline_low += rms_low[history_frame]
			baseline_mid += rms_mid[history_frame]
			baseline_high += rms_high[history_frame]
			history_count += 1
		if history_count > 0:
			baseline_total /= float(history_count)
			baseline_low /= float(history_count)
			baseline_mid /= float(history_count)
			baseline_high /= float(history_count)
		# Compare the new attack against a short preceding RMS window. This rejects
		# oscillation ripple inside sustained tones while preserving real onsets.
		var rise_total := maxf(0.0, rms_total[frame] - baseline_total * 1.12)
		var rise_low := maxf(0.0, rms_low[frame] - baseline_low * 1.12)
		var rise_mid := maxf(0.0, rms_mid[frame] - baseline_mid * 1.12)
		var rise_high := maxf(0.0, rms_high[frame] - baseline_high * 1.12)
		flux[frame] = rise_total + 0.35 * rise_low + 0.35 * rise_mid + 0.30 * rise_high
		flux_low[frame] = rise_low
		flux_mid[frame] = rise_mid
		flux_high[frame] = rise_high

	var flux_reference := maxf(_percentile(flux, 0.99), 1e-7)
	var low_reference := maxf(_percentile(flux_low, 0.99), 1e-7)
	var mid_reference := maxf(_percentile(flux_mid, 0.99), 1e-7)
	var high_reference := maxf(_percentile(flux_high, 0.99), 1e-7)
	var band_gate := flux_reference * 0.02
	var low_active := low_reference >= band_gate
	var mid_active := mid_reference >= band_gate
	var high_active := high_reference >= band_gate
	var flux_norm := PackedFloat32Array()
	var kick_curve := PackedFloat32Array()
	var mid_curve := PackedFloat32Array()
	var high_curve := PackedFloat32Array()
	var energy_curve := PackedFloat32Array()
	flux_norm.resize(frame_count)
	kick_curve.resize(frame_count)
	mid_curve.resize(frame_count)
	high_curve.resize(frame_count)
	energy_curve.resize(frame_count)
	for frame in frame_count:
		flux_norm[frame] = clampf(flux[frame] / flux_reference, 0.0, 2.5)
		kick_curve[frame] = clampf(flux_low[frame] / low_reference, 0.0, 2.5) if low_active else 0.0
		mid_curve[frame] = clampf(flux_mid[frame] / mid_reference, 0.0, 2.5) if mid_active else 0.0
		high_curve[frame] = clampf(flux_high[frame] / high_reference, 0.0, 2.5) if high_active else 0.0
		energy_curve[frame] = clampf(rms_total[frame] / max_rms, 0.0, 1.0)
	return {
		"ok": true,
		"frame_rate": frame_rate,
		"rms_total": rms_total,
		"rms_low": rms_low,
		"rms_mid": rms_mid,
		"rms_high": rms_high,
		"flux_norm": flux_norm,
		"flux_high_norm": high_curve,
		"kick_curve": kick_curve,
		"mid_curve": mid_curve,
		"high_curve": high_curve,
		"energy_curve": energy_curve,
		"reference_rms": max_rms,
		"track_level": clampf(max_rms / 0.28, 0.0, 1.0),
		"time_offset_sec": float(window_samples) / analysis_rate,
	}

static func _detect_peaks(flux_norm: PackedFloat32Array, frame_rate: float) -> Array[Dictionary]:
	var frame_count := flux_norm.size()
	var baseline_radius := maxi(6, int(round(0.09 * frame_rate)))
	var min_separation := maxi(1, int(round(MIN_PEAK_SEPARATION_SEC * frame_rate)))
	var peaks: Array[Dictionary] = []
	var last_candidate := -min_separation

	for frame in range(1, frame_count - 1):
		var value := flux_norm[frame]
		if value <= 0.0:
			continue
		if value < flux_norm[frame - 1] or value < flux_norm[frame + 1]:
			continue
		var start := maxi(0, frame - baseline_radius)
		var end := mini(frame_count - 1, frame + baseline_radius)
		var local_sum := 0.0
		var local_square_sum := 0.0
		var local_count := 0
		for sample_index in range(start, end + 1):
			var local_value := flux_norm[sample_index]
			local_sum += local_value
			local_square_sum += local_value * local_value
			local_count += 1
		var local_mean := local_sum / float(local_count)
		var local_variance := maxf(0.0, local_square_sum / float(local_count) - local_mean * local_mean)
		var threshold := maxf(0.18, local_mean * 1.45 + 0.11 * sqrt(local_variance) + 0.08)
		if value < threshold:
			continue
		if frame - last_candidate < min_separation:
			if not peaks.is_empty() and value > float(peaks.back()["strength"]):
				peaks.pop_back()
			else:
				continue
		peaks.append({
			"frame": frame,
			"strength": clampf((value - 0.08) / 0.92, 0.0, 1.0),
			"threshold": threshold,
		})
		last_candidate = frame
	return peaks


static func _merge_secondary_peaks(
	primary: Array[Dictionary],
	secondary: Array[Dictionary],
	frame_rate: float
) -> Array[Dictionary]:
	var merged: Array[Dictionary] = []
	var occupied: Dictionary = {}
	var merge_radius := maxi(2, int(round(0.05 * frame_rate)))
	for raw_peak in primary:
		var peak: Dictionary = raw_peak.duplicate()
		peak["source"] = "primary"
		merged.append(peak)
		var frame := int(peak["frame"])
		for offset in range(-merge_radius, merge_radius + 1):
			occupied[frame + offset] = true
	for raw_peak in secondary:
		var peak: Dictionary = raw_peak.duplicate()
		if float(peak["strength"]) < 0.34:
			continue
		var frame := int(peak["frame"])
		if occupied.has(frame):
			continue
		peak["source"] = "high_band"
		peak["strength"] = clampf(float(peak["strength"]) * 0.92, 0.0, 1.0)
		merged.append(peak)
		for offset in range(-merge_radius, merge_radius + 1):
			occupied[frame + offset] = true
	merged.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["frame"]) < int(b["frame"])
	)
	return merged


static func _estimate_tempo(features: Dictionary, duration_sec: float) -> Dictionary:
	var flux: PackedFloat32Array = features["flux_norm"]
	var frame_rate: float = float(features["frame_rate"])
	var time_offset_sec: float = float(features["time_offset_sec"])
	if flux.size() < 64:
		return {"bpm": 120.0, "beat_zero_sec": 0.0, "confidence": 0.0}
	var high_curve: PackedFloat32Array = features["high_curve"]
	var bpm := _estimate_bpm_from_autocorrelation(flux, high_curve, frame_rate)
	var beat_period := 60.0 / bpm
	var period_frames := beat_period * frame_rate
	var phase_result := _best_phase(flux, period_frames, float(flux.size()))
	var phase_frames := float(phase_result["phase"])
	var beat_phase_sec := fposmod(phase_frames / frame_rate + time_offset_sec, beat_period)
	var kick_curve: PackedFloat32Array = features["kick_curve"]
	var bar_offset := _best_bar_offset(flux, kick_curve, frame_rate, time_offset_sec, beat_phase_sec, beat_period, duration_sec)
	var beat_zero_sec := fposmod(beat_phase_sec + float(bar_offset) * beat_period, 4.0 * beat_period)
	var beats := maxf(duration_sec / beat_period, 1.0)
	var confidence := clampf(float(phase_result["score"]) / beats, 0.0, 1.0)
	return {
		"bpm": bpm,
		"beat_zero_sec": beat_zero_sec,
		"confidence": confidence,
	}


# Tempo from the autocorrelation of the onset envelope: a harmonic comb checks
# the beat and its 2x/3x/4x multiples, which keeps half/double-time octaves from
# stealing the estimate and rejects noisy single-peak spacing guesses.
static func _estimate_bpm_from_autocorrelation(
	flux: PackedFloat32Array,
	high_curve: PackedFloat32Array,
	frame_rate: float
) -> float:
	var flux_data := _downsample_centered(flux)
	var ds: PackedFloat32Array = flux_data["samples"]
	var energy := float(flux_data["energy"])
	var m := ds.size()
	if m < 64 or energy <= 1e-9:
		return 120.0
	var high_data := _downsample_centered(high_curve)
	var high_ds: PackedFloat32Array = high_data["samples"]
	var high_energy := float(high_data["energy"])
	var use_high := high_ds.size() == m and high_energy > 1e-9
	var fr2 := frame_rate * 0.5
	var max_lag := mini(int(ceil(4.0 * 60.0 * fr2 / MIN_BPM)) + 2, m / 3)
	var ac := PackedFloat32Array()
	ac.resize(max_lag + 2)
	var high_ac := PackedFloat32Array()
	high_ac.resize(max_lag + 2)
	for lag in range(1, max_lag + 2):
		var total := 0.0
		var high_total := 0.0
		for i in range(0, m - lag):
			total += ds[i] * ds[i + lag]
			if use_high:
				high_total += high_ds[i] * high_ds[i + lag]
		ac[lag] = total / energy
		if use_high:
			high_ac[lag] = high_total / high_energy
	var best_bpm := 120.0
	var best_score := -INF
	var bpm := MIN_BPM
	while bpm <= MAX_BPM + 0.001:
		var lag := 60.0 * fr2 / bpm
		var raw_score := _comb_score(ac, lag)
		var high_score := _comb_score(high_ac, lag) if use_high else 0.0
		# A broad log-normal prior resolves half-time ambiguity (e.g. 61 vs
		# 122 BPM); high-band periodicity resolves 4:3 subdivision aliases
		# (e.g. 108 vs 144 BPM) without hardcoding track names.
		var score := (raw_score + HIGH_BAND_TEMPO_WEIGHT * high_score) * _tempo_prior(bpm)
		if score > best_score:
			best_score = score
			best_bpm = bpm
		bpm += 0.25
	# Refine the period with fractional-lag autocorrelation on the downsampled
	# envelope; two passes settle within hundredths of a BPM.
	var fine_best := best_bpm
	var fine_score := -INF
	var center := best_bpm
	var step := 0.02
	for pass_index in 2:
		var radius := 0.4 if pass_index == 0 else 0.03
		var from_bpm := maxf(MIN_BPM, center - radius)
		var to_bpm := minf(MAX_BPM, center + radius)
		var trial := from_bpm
		while trial <= to_bpm + 0.0001:
			var lag := 60.0 * fr2 / trial
			var score := _comb_score_direct(ds, lag, energy)
			if score > fine_score:
				fine_score = score
				fine_best = trial
			trial += step
		center = fine_best
		step = 0.002
	return _refine_bpm_by_grid(flux, frame_rate, fine_best)


static func _downsample_centered(curve: PackedFloat32Array) -> Dictionary:
	var m := int(curve.size() / 2)
	if m < 64:
		return {"samples": PackedFloat32Array(), "energy": 0.0}
	var samples := PackedFloat32Array()
	samples.resize(m)
	var mean := 0.0
	for i in m:
		samples[i] = maxf(curve[i * 2], curve[i * 2 + 1])
		mean += samples[i]
	mean /= float(m)
	var energy := 0.0
	for i in m:
		samples[i] -= mean
		energy += samples[i] * samples[i]
	return {"samples": samples, "energy": energy}


static func _tempo_prior(bpm: float) -> float:
	var octaves := log(bpm / TEMPO_PRIOR_CENTER) / log(2.0)
	return exp(-0.5 * (octaves / TEMPO_PRIOR_OCTAVE_SIGMA) * (octaves / TEMPO_PRIOR_OCTAVE_SIGMA))


# Refine the tempo by maximizing how much onset energy sits on the 16th-note
# grid. Autocorrelation locates the beat family; this step locks the exact BPM
# so the grid stays aligned over the whole track instead of slowly drifting.
static func _refine_bpm_by_grid(flux: PackedFloat32Array, frame_rate: float, coarse_bpm: float) -> float:
	var best_bpm := coarse_bpm
	var best_score := -1.0
	var step := 0.02
	var radius := 0.45
	for pass_index in 2:
		var trial := maxf(MIN_BPM, best_bpm - radius)
		var to_bpm := minf(MAX_BPM, best_bpm + radius)
		while trial <= to_bpm + 0.0001:
			var score := _grid_alignment_score(flux, frame_rate, trial)
			if score > best_score:
				best_score = score
				best_bpm = trial
			trial += step
		radius = 0.04
		step = 0.005
	return best_bpm


static func _grid_alignment_score(flux: PackedFloat32Array, frame_rate: float, bpm: float) -> float:
	var n := flux.size()
	if n < 32:
		return 0.0
	var slot_frames := 60.0 * frame_rate / bpm / 4.0
	if slot_frames < 2.0:
		return 0.0
	const BINS := 48
	var hist := PackedFloat32Array()
	hist.resize(BINS)
	var total := 0.0
	for i in n:
		var value := flux[i]
		if value <= 0.05:
			continue
		var phase := fposmod(float(i), slot_frames) / slot_frames
		var bin := clampi(int(phase * float(BINS)), 0, BINS - 1)
		hist[bin] += value
		total += value
	if total <= 1e-6:
		return 0.0
	var best_bin := 0
	var best_mass := -1.0
	for b in BINS:
		var mass := hist[b] + 0.6 * (hist[(b + BINS - 1) % BINS] + hist[(b + 1) % BINS])
		if mass > best_mass:
			best_mass = mass
			best_bin = b
	var phase_frames := (float(best_bin) + 0.5) / float(BINS) * slot_frames
	var sum := 0.0
	var slots := 0
	var pos := phase_frames
	var last := n - 1
	while pos < float(last):
		var center := int(round(pos))
		for offset in range(-2, 3):
			var index := center + offset
			if index >= 0 and index < n:
				sum += flux[index]
		slots += 1
		pos += slot_frames
	return sum / maxf(float(slots * 5), 1.0)


static func _comb_score(ac: PackedFloat32Array, lag: float) -> float:
	return _interp_ac(ac, lag) + 0.5 * _interp_ac(ac, lag * 2.0) + 0.33 * _interp_ac(ac, lag * 3.0) + 0.15 * _interp_ac(ac, lag * 4.0)


static func _interp_ac(ac: PackedFloat32Array, lag: float) -> float:
	var index := int(floor(lag))
	if index < 0 or index + 1 >= ac.size():
		return 0.0
	var fraction := lag - float(index)
	return ac[index] * (1.0 - fraction) + ac[index + 1] * fraction


static func _comb_score_direct(ds: PackedFloat32Array, beat_frames: float, energy: float) -> float:
	return _direct_ac(ds, beat_frames, energy) + 0.5 * _direct_ac(ds, beat_frames * 2.0, energy) + 0.33 * _direct_ac(ds, beat_frames * 3.0, energy) + 0.15 * _direct_ac(ds, beat_frames * 4.0, energy)


static func _direct_ac(ds: PackedFloat32Array, lag: float, energy: float) -> float:
	var index := int(floor(lag))
	if index < 0 or index + 2 >= ds.size():
		return 0.0
	var fraction := lag - float(index)
	var total := 0.0
	var limit := ds.size() - index - 1
	for i in limit:
		var b := ds[i + index] + (ds[i + index + 1] - ds[i + index]) * fraction
		total += ds[i] * b
	return total / energy


static func _best_bar_offset(
	flux: PackedFloat32Array,
	kick_curve: PackedFloat32Array,
	frame_rate: float,
	time_offset_sec: float,
	beat_phase_sec: float,
	beat_period: float,
	duration_sec: float
) -> int:
	var sums := [0.0, 0.0, 0.0, 0.0]
	var counts := [0, 0, 0, 0]
	var beat_count := int(floor((duration_sec - beat_phase_sec) / beat_period))
	for beat_index in maxi(beat_count, 0):
		var t := beat_phase_sec + float(beat_index) * beat_period
		if t < 0.0 or t > duration_sec - 0.05:
			continue
		var frame := clampi(int(round((t - time_offset_sec) * frame_rate)), 0, flux.size() - 1)
		var strength := 0.0
		for k in range(maxi(0, frame - 2), mini(flux.size(), frame + 4)):
			strength = maxf(strength, flux[k] + 0.8 * kick_curve[k])
		sums[beat_index % 4] += strength
		counts[beat_index % 4] += 1
	var best_offset := 0
	var best_average := -INF
	for r in 4:
		var average := float(sums[r]) / maxf(float(counts[r]), 1.0)
		if average > best_average:
			best_average = average
			best_offset = r
	return best_offset

static func _best_phase(flux_norm: PackedFloat32Array, period_frames: float, total_frames: float) -> Dictionary:
	var local_best := 0.0
	var local_score := -1.0
	var phase := 0.0
	while phase < period_frames:
		var score := _phase_score(flux_norm, phase, period_frames, total_frames)
		if score > local_score:
			local_score = score
			local_best = phase
		phase += 0.5
	return {"phase": local_best, "score": maxf(local_score, 0.0)}


static func _phase_score(flux_norm: PackedFloat32Array, phase: float, period: float, total_frames: float) -> float:
	var score := 0.0
	var position := phase
	var beat_index := 0
	while position < total_frames - 1.0:
		# Bar downbeats carry a little extra weight, which stabilizes phrase starts.
		var weight := 1.08 if beat_index % 4 == 0 else 1.0
		score += weight * _sample_peak(flux_norm, position)
		position += period
		beat_index += 1
	return score


static func _sample_peak(values: PackedFloat32Array, position: float) -> float:
	var base := int(round(position))
	var score := 0.0
	for offset in range(-1, 2):
		var index := base + offset
		if index >= 0 and index < values.size():
			score = maxf(score, values[index])
	return score


static func _build_events(peaks: Array[Dictionary], features: Dictionary, duration_sec: float) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var frame_rate: float = features["frame_rate"]
	var flux_norm: PackedFloat32Array = features["flux_norm"]
	var kick_curve: PackedFloat32Array = features["kick_curve"]
	var mid_curve: PackedFloat32Array = features["mid_curve"]
	var high_curve: PackedFloat32Array = features["high_curve"]
	var rms_total: PackedFloat32Array = features["rms_total"]
	var rms_low: PackedFloat32Array = features["rms_low"]
	var rms_mid: PackedFloat32Array = features["rms_mid"]
	var rms_high: PackedFloat32Array = features["rms_high"]
	var reference_rms: float = features["reference_rms"]
	var absolute_factor := clampf(reference_rms / 0.28, 0.0, 1.0)
	var time_offset_sec: float = features["time_offset_sec"]

	for peak in peaks:
		var frame := int(peak["frame"])
		var time_sec := float(frame) / frame_rate + time_offset_sec
		if time_sec < 0.05 or time_sec > duration_sec - 0.08:
			continue
		var local_total := 0.0
		var local_low := 0.0
		var local_mid := 0.0
		var local_high := 0.0
		var local_count := 0
		for sample_index in range(maxi(0, frame - 1), mini(rms_total.size(), frame + 4)):
			local_total = maxf(local_total, rms_total[sample_index])
			local_low += rms_low[sample_index]
			local_mid += rms_mid[sample_index]
			local_high += rms_high[sample_index]
			local_count += 1
		if local_count == 0:
			continue
		local_low /= float(local_count)
		local_mid /= float(local_count)
		local_high /= float(local_count)
		var relative_energy := clampf(local_total / reference_rms, 0.0, 1.0)
		var energy := clampf(relative_energy * (0.56 + 0.44 * absolute_factor), 0.0, 1.0)
		var denominator := maxf(local_low + local_mid + local_high, 1e-6)
		var kick_strength := 0.0
		var mid_strength := 0.0
		var high_strength := 0.0
		for curve_index in range(maxi(0, frame - 1), mini(flux_norm.size(), frame + 3)):
			kick_strength = maxf(kick_strength, kick_curve[curve_index])
			mid_strength = maxf(mid_strength, mid_curve[curve_index])
			high_strength = maxf(high_strength, high_curve[curve_index])
		events.append({
			"time_sec": time_sec,
			"strength": float(peak["strength"]),
			"energy": energy,
			"low_ratio": clampf(local_low / denominator, 0.0, 1.0),
			"mid_ratio": clampf(local_mid / denominator, 0.0, 1.0),
			"high_ratio": clampf(local_high / denominator, 0.0, 1.0),
			"kick_strength": kick_strength,
			"mid_strength": mid_strength,
			"high_strength": high_strength,
			"source": String(peak.get("source", "primary")),
			"frame": frame,
			"raw_flux": flux_norm[frame],
		})
	return events

static func _percentile(values: PackedFloat32Array, ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted: Array = Array(values)
	sorted.sort()
	var index := clampi(int(round(float(sorted.size() - 1) * ratio)), 0, sorted.size() - 1)
	return float(sorted[index])


static func _failure(message: String) -> Dictionary:
	return {
		"ok": false,
		"error": message,
		"events": [],
		"duration_sec": 0.0,
	}
