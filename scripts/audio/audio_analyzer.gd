class_name AudioAnalyzer
extends RefCounted

const MIN_BPM := 60.0
const MAX_BPM := 190.0
const TARGET_ANALYSIS_RATE := 22050.0
const ANALYSIS_FRAMES_PER_SECOND := 172.0
const MIN_PEAK_SEPARATION_SEC := 0.060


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
	var tempo := _estimate_tempo(env, primary_peaks, frame_rate, duration_sec, float(features["time_offset_sec"]))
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
	var rms_high := PackedFloat32Array()
	rms_total.resize(frame_count)
	rms_low.resize(frame_count)
	rms_high.resize(frame_count)

	var low_cutoff := 160.0
	var low_alpha := 1.0 - exp(-TAU * low_cutoff / analysis_rate)
	var low_state := 0.0
	var ring_total := PackedFloat32Array()
	var ring_low := PackedFloat32Array()
	var ring_high := PackedFloat32Array()
	ring_total.resize(window_samples)
	ring_low.resize(window_samples)
	ring_high.resize(window_samples)
	var full_sq := 0.0
	var low_sq := 0.0
	var high_sq := 0.0
	var frame_index := 0
	for sample_index in samples.size():
		var x := samples[sample_index]
		low_state += low_alpha * (x - low_state)
		var high := x - low_state
		var ring_index := sample_index % window_samples
		var total_power := x * x
		var low_power := low_state * low_state
		var high_power := high * high
		full_sq += total_power - ring_total[ring_index]
		low_sq += low_power - ring_low[ring_index]
		high_sq += high_power - ring_high[ring_index]
		ring_total[ring_index] = total_power
		ring_low[ring_index] = low_power
		ring_high[ring_index] = high_power
		if sample_index + 1 >= window_samples:
			var elapsed := sample_index + 1 - window_samples
			if elapsed % hop == 0 and frame_index < frame_count:
				var divisor := float(window_samples)
				rms_total[frame_index] = sqrt(maxf(0.0, full_sq) / divisor)
				rms_low[frame_index] = sqrt(maxf(0.0, low_sq) / divisor)
				rms_high[frame_index] = sqrt(maxf(0.0, high_sq) / divisor)
				frame_index += 1

	var max_rms := maxf(_percentile(rms_total, 0.99), 1e-6)
	if max_rms < 1e-5:
		return {"ok": false, "error": "Audio is silent."}
	var flux := PackedFloat32Array()
	var flux_low := PackedFloat32Array()
	var flux_high := PackedFloat32Array()
	flux.resize(frame_count)
	flux_low.resize(frame_count)
	flux_high.resize(frame_count)
	for frame in frame_count:
		var history_start := maxi(0, frame - 4)
		var baseline_total := 0.0
		var baseline_low := 0.0
		var baseline_high := 0.0
		var history_count := 0
		for history_frame in range(history_start, frame):
			baseline_total += rms_total[history_frame]
			baseline_low += rms_low[history_frame]
			baseline_high += rms_high[history_frame]
			history_count += 1
		if history_count > 0:
			baseline_total /= float(history_count)
			baseline_low /= float(history_count)
			baseline_high /= float(history_count)
		# Compare the new attack against a short preceding RMS window. This rejects
		# oscillation ripple inside sustained tones while preserving real onsets.
		var rise_total := maxf(0.0, rms_total[frame] - baseline_total * 1.12)
		var rise_low := maxf(0.0, rms_low[frame] - baseline_low * 1.12)
		var rise_high := maxf(0.0, rms_high[frame] - baseline_high * 1.12)
		flux[frame] = rise_total + 0.32 * rise_low + 0.38 * rise_high
		flux_low[frame] = rise_low
		flux_high[frame] = rise_high

	var flux_reference := maxf(_percentile(flux, 0.99), 1e-7)
	var high_reference := maxf(_percentile(flux_high, 0.99), 1e-7)
	var flux_norm := PackedFloat32Array()
	var flux_high_norm := PackedFloat32Array()
	flux_norm.resize(frame_count)
	flux_high_norm.resize(frame_count)
	var energy_curve := PackedFloat32Array()
	energy_curve.resize(frame_count)
	for frame in frame_count:
		flux_norm[frame] = clampf(flux[frame] / flux_reference, 0.0, 2.5)
		flux_high_norm[frame] = clampf(flux_high[frame] / high_reference, 0.0, 2.5)
		energy_curve[frame] = clampf(rms_total[frame] / max_rms, 0.0, 1.0)
	return {
		"ok": true,
		"frame_rate": frame_rate,
		"rms_total": rms_total,
		"rms_low": rms_low,
		"rms_high": rms_high,
		"flux_norm": flux_norm,
		"flux_high_norm": flux_high_norm,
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


static func _estimate_tempo(
	flux_norm: PackedFloat32Array,
	peaks: Array[Dictionary],
	frame_rate: float,
	duration_sec: float,
	time_offset_sec: float
) -> Dictionary:
	if peaks.size() < 4:
		return {"bpm": 120.0, "beat_zero_sec": 0.0, "confidence": 0.0}

	var chosen_bpm := _bpm_from_peak_spacing(peaks, frame_rate)
	if chosen_bpm <= 0.0:
		var candidates: Array[Dictionary] = []
		var bpm := MIN_BPM
		while bpm <= MAX_BPM + 0.001:
			candidates.append({"bpm": bpm, "score": _tempo_score(flux_norm, peaks, frame_rate, bpm)})
			bpm += 1.0
		var best_score := 0.0
		for candidate in candidates:
			best_score = maxf(best_score, float(candidate["score"]))
		if best_score <= 1e-8:
			return {"bpm": 120.0, "beat_zero_sec": 0.0, "confidence": 0.0}
		chosen_bpm = MIN_BPM
		for candidate in candidates:
			if float(candidate["score"]) >= best_score * 0.98:
				chosen_bpm = maxf(chosen_bpm, float(candidate["bpm"]))

	var refined_bpm := chosen_bpm
	var refined_score := -1.0
	var best_phase := 0.0
	var trial_bpm := maxf(MIN_BPM, chosen_bpm - 1.5)
	while trial_bpm <= minf(MAX_BPM, chosen_bpm + 1.5) + 0.001:
		var period_frames := 60.0 * frame_rate / trial_bpm
		var phase_result := _best_phase(flux_norm, period_frames, duration_sec * frame_rate)
		if float(phase_result["score"]) > refined_score:
			refined_score = float(phase_result["score"])
			refined_bpm = trial_bpm
			best_phase = float(phase_result["phase"])
		trial_bpm += 0.25

	var confidence := clampf(refined_score / maxf(float(peaks.size()), 1.0), 0.0, 1.0)
	return {
		"bpm": refined_bpm,
		"beat_zero_sec": fposmod(best_phase / frame_rate + time_offset_sec, 60.0 / refined_bpm),
		"confidence": confidence,
	}


static func _bpm_from_peak_spacing(peaks: Array[Dictionary], frame_rate: float) -> float:
	if peaks.size() < 5:
		return 0.0
	var intervals: Array[float] = []
	for index in range(1, peaks.size()):
		var interval := float(int(peaks[index]["frame"]) - int(peaks[index - 1]["frame"])) / frame_rate
		if interval >= 0.075 and interval <= 2.0:
			intervals.append(interval)
	if intervals.size() < 4:
		return 0.0
	intervals.sort()
	var median_interval := intervals[intervals.size() / 2]
	if median_interval <= 0.0:
		return 0.0
	var raw_bpm := 60.0 / median_interval
	while raw_bpm < 70.0:
		raw_bpm *= 2.0
	while raw_bpm > MAX_BPM:
		raw_bpm *= 0.5
	if raw_bpm < MIN_BPM:
		return 0.0
	return raw_bpm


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


static func _tempo_score(
	flux_norm: PackedFloat32Array,
	peaks: Array[Dictionary],
	frame_rate: float,
	bpm: float
) -> float:
	var lag := 60.0 * frame_rate / bpm
	var total := 0.0
	var weight_sum := 0.0
	var frame_count := flux_norm.size()
	for peak in peaks:
		var frame := float(peak["frame"])
		var weight := float(peak["strength"])
		if weight <= 0.0:
			continue
		var forward := frame + lag
		var backward := frame - lag
		if forward < frame_count - 2.0:
			total += weight * _sample_peak(flux_norm, forward)
			weight_sum += weight
		if backward > 1.0:
			total += weight * _sample_peak(flux_norm, backward)
			weight_sum += weight
	if weight_sum <= 1e-6:
		return 0.0
	return total / weight_sum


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
	var rms_total: PackedFloat32Array = features["rms_total"]
	var rms_low: PackedFloat32Array = features["rms_low"]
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
		var local_high := 0.0
		var local_count := 0
		for sample_index in range(maxi(0, frame - 1), mini(rms_total.size(), frame + 4)):
			local_total = maxf(local_total, rms_total[sample_index])
			local_low += rms_low[sample_index]
			local_high += rms_high[sample_index]
			local_count += 1
		if local_count == 0:
			continue
		local_low /= float(local_count)
		local_high /= float(local_count)
		var relative_energy := clampf(local_total / reference_rms, 0.0, 1.0)
		var energy := clampf(relative_energy * (0.56 + 0.44 * absolute_factor), 0.0, 1.0)
		var denominator := maxf(local_low + local_high, 1e-6)
		events.append({
			"time_sec": time_sec,
			"strength": float(peak["strength"]),
			"energy": energy,
			"low_ratio": clampf(local_low / denominator, 0.0, 1.0),
			"high_ratio": clampf(local_high / denominator, 0.0, 1.0),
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
