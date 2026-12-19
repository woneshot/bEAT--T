class_name AudioAnalyzer
extends RefCounted

const PulseClock = preload("res://scripts/audio/pulse_clock.gd")

const MIN_BPM := 60.0
const MAX_BPM := 190.0
const TARGET_ANALYSIS_RATE := 22050.0
# Keep the original 44.1 kHz feature lattice even on 48 kHz output devices.
const STREAM_ANALYSIS_RATE := 44100.0
const TIMING_VERSION := 1
const ANALYSIS_FRAMES_PER_SECOND := 172.0
const MIN_PEAK_SEPARATION_SEC := 0.060
const TEMPO_PRIOR_CENTER := 120.0
const TEMPO_PRIOR_OCTAVE_SIGMA := 1.0
const HIGH_BAND_TEMPO_WEIGHT := 0.25
const ANALYSIS_VERSION := 2
const PITCH_MIDI_MIN := 36
const PITCH_MIDI_MAX := 83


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
	# Godot resamples according to source_rate * rate_scale * playback_speed
	# / mix_rate. Cancel the device factors only on this offline instance.
	var rate_scale := mix_rate / (STREAM_ANALYSIS_RATE * AudioServer.playback_speed_scale)
	var target_frames := int(ceil(target_duration * STREAM_ANALYSIS_RATE))
	var samples := PackedFloat32Array()
	samples.resize(target_frames)
	var written := 0
	const CHUNK_FRAMES := 8192
	playback.start(0.0)
	while written < target_frames:
		var wanted := mini(CHUNK_FRAMES, target_frames - written)
		var block: PackedVector2Array = playback.mix_audio(rate_scale, wanted)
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
		"analysis_rate": STREAM_ANALYSIS_RATE,
		"duration_sec": float(written) / STREAM_ANALYSIS_RATE,
		"sample_rate": int(STREAM_ANALYSIS_RATE),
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
	var events := _build_events(peaks, features, duration_sec, samples, analysis_rate)
	var pulse_fit := PulseClock.refine(tempo, events, samples, analysis_rate)
	var source_sha256 := ""
	if FileAccess.file_exists(path):
		source_sha256 = FileAccess.get_sha256(path)

	return {
		"ok": true,
		"error": "",
		"analysis_version": ANALYSIS_VERSION,
		"timing_version": TIMING_VERSION,
		"pulse_fit": pulse_fit,
		"source_sha256": source_sha256,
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
		"bass_curve": features["bass_curve"],
		"melody_curve": features["melody_curve"],
		"snare_curve": features["snare_curve"],
		"air_curve": features["air_curve"],
		"mid_curve": features["mid_curve"],
		"high_curve": features["high_curve"],
		"harmonic_curve": features["harmonic_curve"],
		"percussive_curve": features["percussive_curve"],
		"spectral_centroid_curve": features["spectral_centroid_curve"],
		"spectral_bandwidth_curve": features["spectral_bandwidth_curve"],
		"spectral_flatness_curve": features["spectral_flatness_curve"],
		"spectral_contrast_curve": features["spectral_contrast_curve"],
		"hpss_available": true,
		"pitch_available": true,
		"bands": ["kick", "bass", "melody", "snare", "air"],
		"band_cutoffs_hz": [140, 320, 1800, 5500],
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
	var rms_kick := PackedFloat32Array()
	var rms_bass := PackedFloat32Array()
	var rms_melody := PackedFloat32Array()
	var rms_snare := PackedFloat32Array()
	var rms_air := PackedFloat32Array()
	rms_total.resize(frame_count)
	rms_kick.resize(frame_count)
	rms_bass.resize(frame_count)
	rms_melody.resize(frame_count)
	rms_snare.resize(frame_count)
	rms_air.resize(frame_count)

	# Five-band split:
	#   kick   <= 140 Hz      (kick/sub)
	#   bass   140-320 Hz     (bass, low body)
	#   melody 320-1800 Hz    (melody, vocals, plucked instruments)
	#   snare  1800-5500 Hz   (snare crack, presence, attack)
	#   air    > 5500 Hz      (hi-hats, cymbals, air)
	var kick_cutoff := 140.0
	var bass_cutoff := 320.0
	var melody_cutoff := 1800.0
	var snare_cutoff := 5500.0
	var kick_alpha := 1.0 - exp(-TAU * kick_cutoff / analysis_rate)
	var bass_alpha := 1.0 - exp(-TAU * bass_cutoff / analysis_rate)
	var melody_alpha := 1.0 - exp(-TAU * melody_cutoff / analysis_rate)
	var snare_alpha := 1.0 - exp(-TAU * snare_cutoff / analysis_rate)
	var kick_state := 0.0
	var bass_state := 0.0
	var melody_state := 0.0
	var snare_state := 0.0
	var ring_total := PackedFloat32Array()
	var ring_kick := PackedFloat32Array()
	var ring_bass := PackedFloat32Array()
	var ring_melody := PackedFloat32Array()
	var ring_snare := PackedFloat32Array()
	var ring_air := PackedFloat32Array()
	ring_total.resize(window_samples)
	ring_kick.resize(window_samples)
	ring_bass.resize(window_samples)
	ring_melody.resize(window_samples)
	ring_snare.resize(window_samples)
	ring_air.resize(window_samples)
	var full_sq := 0.0
	var kick_sq := 0.0
	var bass_sq := 0.0
	var melody_sq := 0.0
	var snare_sq := 0.0
	var air_sq := 0.0
	var frame_index := 0
	for sample_index in samples.size():
		var x := samples[sample_index]
		kick_state += kick_alpha * (x - kick_state)
		bass_state += bass_alpha * (x - bass_state)
		melody_state += melody_alpha * (x - melody_state)
		snare_state += snare_alpha * (x - snare_state)
		var band_kick := kick_state
		var band_bass := bass_state - kick_state
		var band_melody := melody_state - bass_state
		var band_snare := snare_state - melody_state
		var band_air := x - snare_state
		var total_power := x * x
		var kick_power := band_kick * band_kick
		var bass_power := band_bass * band_bass
		var melody_power := band_melody * band_melody
		var snare_power := band_snare * band_snare
		var air_power := band_air * band_air
		var ring_index := sample_index % window_samples
		full_sq += total_power - ring_total[ring_index]
		kick_sq += kick_power - ring_kick[ring_index]
		bass_sq += bass_power - ring_bass[ring_index]
		melody_sq += melody_power - ring_melody[ring_index]
		snare_sq += snare_power - ring_snare[ring_index]
		air_sq += air_power - ring_air[ring_index]
		ring_total[ring_index] = total_power
		ring_kick[ring_index] = kick_power
		ring_bass[ring_index] = bass_power
		ring_melody[ring_index] = melody_power
		ring_snare[ring_index] = snare_power
		ring_air[ring_index] = air_power
		if sample_index + 1 >= window_samples:
			var elapsed := sample_index + 1 - window_samples
			if elapsed % hop == 0 and frame_index < frame_count:
				var divisor := float(window_samples)
				rms_total[frame_index] = sqrt(maxf(0.0, full_sq) / divisor)
				rms_kick[frame_index] = sqrt(maxf(0.0, kick_sq) / divisor)
				rms_bass[frame_index] = sqrt(maxf(0.0, bass_sq) / divisor)
				rms_melody[frame_index] = sqrt(maxf(0.0, melody_sq) / divisor)
				rms_snare[frame_index] = sqrt(maxf(0.0, snare_sq) / divisor)
				rms_air[frame_index] = sqrt(maxf(0.0, air_sq) / divisor)
				frame_index += 1

	var max_rms := maxf(_percentile(rms_total, 0.99), 1e-6)
	if max_rms < 1e-5:
		return {"ok": false, "error": "Audio is silent."}
	var flux := PackedFloat32Array()
	var flux_kick := PackedFloat32Array()
	var flux_bass := PackedFloat32Array()
	var flux_melody := PackedFloat32Array()
	var flux_snare := PackedFloat32Array()
	var flux_air := PackedFloat32Array()
	var flux_mid := PackedFloat32Array()
	var flux_high := PackedFloat32Array()
	flux.resize(frame_count)
	flux_kick.resize(frame_count)
	flux_bass.resize(frame_count)
	flux_melody.resize(frame_count)
	flux_snare.resize(frame_count)
	flux_air.resize(frame_count)
	flux_mid.resize(frame_count)
	flux_high.resize(frame_count)
	for frame in frame_count:
		var history_start := maxi(0, frame - 4)
		var baseline_total := 0.0
		var baseline_kick := 0.0
		var baseline_bass := 0.0
		var baseline_melody := 0.0
		var baseline_snare := 0.0
		var baseline_air := 0.0
		var history_count := 0
		for history_frame in range(history_start, frame):
			baseline_total += rms_total[history_frame]
			baseline_kick += rms_kick[history_frame]
			baseline_bass += rms_bass[history_frame]
			baseline_melody += rms_melody[history_frame]
			baseline_snare += rms_snare[history_frame]
			baseline_air += rms_air[history_frame]
			history_count += 1
		if history_count > 0:
			baseline_total /= float(history_count)
			baseline_kick /= float(history_count)
			baseline_bass /= float(history_count)
			baseline_melody /= float(history_count)
			baseline_snare /= float(history_count)
			baseline_air /= float(history_count)
		# Compare the new attack against a short preceding RMS window. This rejects
		# oscillation ripple inside sustained tones while preserving real onsets.
		var rise_total := maxf(0.0, rms_total[frame] - baseline_total * 1.12)
		var rise_kick := maxf(0.0, rms_kick[frame] - baseline_kick * 1.12)
		var rise_bass := maxf(0.0, rms_bass[frame] - baseline_bass * 1.12)
		var rise_melody := maxf(0.0, rms_melody[frame] - baseline_melody * 1.12)
		var rise_snare := maxf(0.0, rms_snare[frame] - baseline_snare * 1.12)
		var rise_air := maxf(0.0, rms_air[frame] - baseline_air * 1.12)
		# Combine the five bands with weights equivalent to the previous three-band
		# model so tempo estimation keeps its calibration.
		flux[frame] = (
			rise_total
			+ 0.35 * rise_kick
			+ 0.35 * (rise_bass + rise_melody)
			+ 0.30 * (rise_snare + rise_air)
		)
		flux_kick[frame] = rise_kick
		flux_bass[frame] = rise_bass
		flux_melody[frame] = rise_melody
		flux_snare[frame] = rise_snare
		flux_air[frame] = rise_air
		flux_mid[frame] = rise_bass + rise_melody
		flux_high[frame] = rise_snare + rise_air

	var flux_reference := maxf(_percentile(flux, 0.99), 1e-7)
	var band_gate := flux_reference * 0.02
	var kick_reference := maxf(_percentile(flux_kick, 0.99), 1e-7)
	var bass_reference := maxf(_percentile(flux_bass, 0.99), 1e-7)
	var melody_reference := maxf(_percentile(flux_melody, 0.99), 1e-7)
	var snare_reference := maxf(_percentile(flux_snare, 0.99), 1e-7)
	var air_reference := maxf(_percentile(flux_air, 0.99), 1e-7)
	var mid_reference := maxf(_percentile(flux_mid, 0.99), 1e-7)
	var high_reference := maxf(_percentile(flux_high, 0.99), 1e-7)
	var kick_active := kick_reference >= band_gate
	var bass_active := bass_reference >= band_gate
	var melody_active := melody_reference >= band_gate
	var snare_active := snare_reference >= band_gate
	var air_active := air_reference >= band_gate
	var mid_active := mid_reference >= band_gate
	var high_active := high_reference >= band_gate
	var flux_norm := PackedFloat32Array()
	var kick_curve := PackedFloat32Array()
	var bass_curve := PackedFloat32Array()
	var melody_curve := PackedFloat32Array()
	var snare_curve := PackedFloat32Array()
	var air_curve := PackedFloat32Array()
	var mid_curve := PackedFloat32Array()
	var high_curve := PackedFloat32Array()
	var energy_curve := PackedFloat32Array()
	flux_norm.resize(frame_count)
	kick_curve.resize(frame_count)
	bass_curve.resize(frame_count)
	melody_curve.resize(frame_count)
	snare_curve.resize(frame_count)
	air_curve.resize(frame_count)
	mid_curve.resize(frame_count)
	high_curve.resize(frame_count)
	energy_curve.resize(frame_count)
	for frame in frame_count:
		flux_norm[frame] = clampf(flux[frame] / flux_reference, 0.0, 2.5)
		kick_curve[frame] = clampf(flux_kick[frame] / kick_reference, 0.0, 2.5) if kick_active else 0.0
		bass_curve[frame] = clampf(flux_bass[frame] / bass_reference, 0.0, 2.5) if bass_active else 0.0
		melody_curve[frame] = clampf(flux_melody[frame] / melody_reference, 0.0, 2.5) if melody_active else 0.0
		snare_curve[frame] = clampf(flux_snare[frame] / snare_reference, 0.0, 2.5) if snare_active else 0.0
		air_curve[frame] = clampf(flux_air[frame] / air_reference, 0.0, 2.5) if air_active else 0.0
		mid_curve[frame] = clampf(flux_mid[frame] / mid_reference, 0.0, 2.5) if mid_active else 0.0
		high_curve[frame] = clampf(flux_high[frame] / high_reference, 0.0, 2.5) if high_active else 0.0
		energy_curve[frame] = clampf(rms_total[frame] / max_rms, 0.0, 1.0)
	# V2 descriptors: a lightweight HPSS proxy (sustained RMS vs attack rise) and
	# coarse five-band spectral shape. These are deliberately computed from the
	# existing fast filterbank so Native analysis stays responsive in GDScript.
	var prefix_total := PackedFloat32Array()
	prefix_total.resize(frame_count + 1)
	prefix_total[0] = 0.0
	for frame in frame_count:
		prefix_total[frame + 1] = prefix_total[frame] + rms_total[frame]
	var smooth_radius := maxi(2, int(round(0.07 * frame_rate)))
	var rise_raw := PackedFloat32Array()
	rise_raw.resize(frame_count)
	var harmonic_curve := PackedFloat32Array()
	var percussive_curve := PackedFloat32Array()
	var spectral_centroid_curve := PackedFloat32Array()
	var spectral_bandwidth_curve := PackedFloat32Array()
	var spectral_flatness_curve := PackedFloat32Array()
	var spectral_contrast_curve := PackedFloat32Array()
	harmonic_curve.resize(frame_count)
	percussive_curve.resize(frame_count)
	spectral_centroid_curve.resize(frame_count)
	spectral_bandwidth_curve.resize(frame_count)
	spectral_flatness_curve.resize(frame_count)
	spectral_contrast_curve.resize(frame_count)
	var band_centers := PackedFloat32Array([85.0, 230.0, 900.0, 3300.0, 7500.0])
	for frame in frame_count:
		var smooth_start := maxi(0, frame - smooth_radius)
		var smooth_end := mini(frame_count, frame + smooth_radius + 1)
		var smooth_mean := (
			prefix_total[smooth_end] - prefix_total[smooth_start]
		) / float(maxi(smooth_end - smooth_start, 1))
		harmonic_curve[frame] = clampf(smooth_mean / max_rms, 0.0, 1.0)
		var prev_frame := maxi(0, frame - 2)
		rise_raw[frame] = maxf(0.0, rms_total[frame] - rms_total[prev_frame])
		var band_values := [
			float(rms_kick[frame]) / max_rms,
			float(rms_bass[frame]) / max_rms,
			float(rms_melody[frame]) / max_rms,
			float(rms_snare[frame]) / max_rms,
			float(rms_air[frame]) / max_rms,
		]
		var total_power := 0.0
		for band_index in 5:
			total_power += float(band_values[band_index]) * float(band_values[band_index])
		if total_power <= 1e-9:
			continue
		var centroid := 0.0
		var min_value := INF
		var max_value := 0.0
		var log_sum := 0.0
		var arithmetic_sum := 0.0
		for band_index in 5:
			var value := float(band_values[band_index])
			var power := value * value
			centroid += power * float(band_centers[band_index])
			min_value = minf(min_value, value)
			max_value = maxf(max_value, value)
			log_sum += log(value + 1e-5)
			arithmetic_sum += value + 1e-5
		centroid /= total_power
		var variance := 0.0
		for band_index in 5:
			var value := float(band_values[band_index])
			var diff := float(band_centers[band_index]) - centroid
			variance += value * value * diff * diff
		spectral_centroid_curve[frame] = centroid
		spectral_bandwidth_curve[frame] = sqrt(maxf(0.0, variance / total_power))
		spectral_flatness_curve[frame] = clampf(
			exp(log_sum / 5.0) / maxf(arithmetic_sum / 5.0, 1e-9), 0.0, 1.0
		)
		spectral_contrast_curve[frame] = clampf(
			(max_value - min_value) / maxf(max_value + min_value, 1e-5), 0.0, 1.0
		)
	for frame in frame_count:
		var prev_start := maxi(0, frame - smooth_radius * 2)
		var prior_smooth := (
			prefix_total[frame] - prefix_total[prev_start]
		) / float(maxi(frame - prev_start, 1))
		# Percussiveness is kept on the same physical scale as the smoothed
		# harmonic envelope. A normalized rise curve alone made every percussive
		# onset look equally sharp regardless of how much sustained tone existed.
		percussive_curve[frame] = clampf(
			rise_raw[frame] / (rise_raw[frame] + prior_smooth * 1.15 + 1e-6),
			0.0,
			1.0
		)
	return {
		"ok": true,
		"frame_rate": frame_rate,
		"rms_total": rms_total,
		"rms_kick": rms_kick,
		"rms_bass": rms_bass,
		"rms_melody": rms_melody,
		"rms_snare": rms_snare,
		"rms_air": rms_air,
		"flux_norm": flux_norm,
		"flux_high_norm": high_curve,
		"kick_curve": kick_curve,
		"bass_curve": bass_curve,
		"melody_curve": melody_curve,
		"snare_curve": snare_curve,
		"air_curve": air_curve,
		"mid_curve": mid_curve,
		"high_curve": high_curve,
		"harmonic_curve": harmonic_curve,
		"percussive_curve": percussive_curve,
		"spectral_centroid_curve": spectral_centroid_curve,
		"spectral_bandwidth_curve": spectral_bandwidth_curve,
		"spectral_flatness_curve": spectral_flatness_curve,
		"spectral_contrast_curve": spectral_contrast_curve,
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


static func _build_events(
	peaks: Array[Dictionary],
	features: Dictionary,
	duration_sec: float,
	samples: PackedFloat32Array = PackedFloat32Array(),
	analysis_rate: float = 0.0
) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var band_names: Array[String] = ["kick", "bass", "melody", "snare", "air"]
	var frame_rate: float = features["frame_rate"]
	var flux_norm: PackedFloat32Array = features["flux_norm"]
	var kick_curve: PackedFloat32Array = features["kick_curve"]
	var bass_curve: PackedFloat32Array = features["bass_curve"]
	var melody_curve: PackedFloat32Array = features["melody_curve"]
	var snare_curve: PackedFloat32Array = features["snare_curve"]
	var air_curve: PackedFloat32Array = features["air_curve"]
	var rms_total: PackedFloat32Array = features["rms_total"]
	var rms_kick: PackedFloat32Array = features["rms_kick"]
	var rms_bass: PackedFloat32Array = features["rms_bass"]
	var rms_melody: PackedFloat32Array = features["rms_melody"]
	var rms_snare: PackedFloat32Array = features["rms_snare"]
	var rms_air: PackedFloat32Array = features["rms_air"]
	var reference_rms: float = features["reference_rms"]
	var absolute_factor := clampf(reference_rms / 0.28, 0.0, 1.0)
	var time_offset_sec: float = features["time_offset_sec"]
	var harmonic_curve: PackedFloat32Array = features.get("harmonic_curve", PackedFloat32Array())
	var percussive_curve: PackedFloat32Array = features.get("percussive_curve", PackedFloat32Array())
	var spectral_centroid_curve: PackedFloat32Array = features.get("spectral_centroid_curve", PackedFloat32Array())
	var spectral_bandwidth_curve: PackedFloat32Array = features.get("spectral_bandwidth_curve", PackedFloat32Array())
	var spectral_flatness_curve: PackedFloat32Array = features.get("spectral_flatness_curve", PackedFloat32Array())
	var spectral_contrast_curve: PackedFloat32Array = features.get("spectral_contrast_curve", PackedFloat32Array())
	var band_curves: Array = [kick_curve, bass_curve, melody_curve, snare_curve, air_curve]
	var band_rms: Array = [rms_kick, rms_bass, rms_melody, rms_snare, rms_air]
	var pitch_window_len := 768
	var hann_window := PackedFloat32Array()
	var pitch_freqs := PackedFloat32Array()
	if not samples.is_empty() and analysis_rate > 0.0:
		pitch_window_len = maxi(512, int(round(analysis_rate * 0.045)))
		pitch_window_len = mini(pitch_window_len, samples.size())
		hann_window.resize(pitch_window_len)
		for sample_index in pitch_window_len:
			hann_window[sample_index] = 0.5 - 0.5 * cos(
				TAU * float(sample_index) / float(maxi(pitch_window_len - 1, 1))
			)
		var note_span := PITCH_MIDI_MAX - PITCH_MIDI_MIN + 1
		pitch_freqs.resize(note_span)
		for note_offset in note_span:
			var midi_note := PITCH_MIDI_MIN + note_offset
			pitch_freqs[note_offset] = 440.0 * pow(2.0, float(midi_note - 69) / 12.0)

	for peak_index in peaks.size():
		var peak: Dictionary = peaks[peak_index]
		var frame := int(peak["frame"])
		var time_sec := float(frame) / frame_rate + time_offset_sec
		if time_sec < 0.05 or time_sec > duration_sec - 0.08:
			continue
		var local_total := 0.0
		var local_band_energy := [0.0, 0.0, 0.0, 0.0, 0.0]
		var local_count := 0
		var rms_start := maxi(0, frame - 1)
		var rms_end := mini(rms_total.size(), frame + 4)
		for sample_index in range(rms_start, rms_end):
			local_total = maxf(local_total, rms_total[sample_index])
			for band_index in 5:
				var band_curve: PackedFloat32Array = band_rms[band_index]
				local_band_energy[band_index] += band_curve[sample_index]
			local_count += 1
		if local_count == 0:
			continue
		var denominator := 0.0
		for band_index in 5:
			local_band_energy[band_index] = float(local_band_energy[band_index]) / float(local_count)
			denominator += float(local_band_energy[band_index])
		denominator = maxf(denominator, 1e-6)
		var band_ratios := [0.0, 0.0, 0.0, 0.0, 0.0]
		for band_index in 5:
			band_ratios[band_index] = clampf(float(local_band_energy[band_index]) / denominator, 0.0, 1.0)
		var relative_energy := clampf(local_total / reference_rms, 0.0, 1.0)
		var energy := clampf(relative_energy * (0.56 + 0.44 * absolute_factor), 0.0, 1.0)
		var band_strengths := [0.0, 0.0, 0.0, 0.0, 0.0]
		var curve_start := maxi(0, frame - 1)
		var curve_end := mini(flux_norm.size(), frame + 3)
		for band_index in 5:
			var curve: PackedFloat32Array = band_curves[band_index]
			var best_strength := 0.0
			for curve_index in range(curve_start, curve_end):
				best_strength = maxf(best_strength, curve[curve_index])
			band_strengths[band_index] = best_strength
		var kick_ratio := float(band_ratios[0])
		var bass_ratio := float(band_ratios[1])
		var melody_ratio := float(band_ratios[2])
		var snare_ratio := float(band_ratios[3])
		var air_ratio := float(band_ratios[4])
		var kick_strength := float(band_strengths[0])
		var bass_strength := float(band_strengths[1])
		var melody_strength := float(band_strengths[2])
		var snare_strength := float(band_strengths[3])
		var air_strength := float(band_strengths[4])
		var band_activities := [0.0, 0.0, 0.0, 0.0, 0.0]
		var dominant_index := 0
		var dominant_score := -1.0
		var max_activity := 0.0
		for band_index in 5:
			var strength := float(band_strengths[band_index])
			var band_ratio := float(band_ratios[band_index])
			var activity_gate := clampf(band_ratio / 0.06, 0.0, 1.0)
			var ratio_weight := 0.70 + 1.60 * band_ratio
			var activity := strength * activity_gate * ratio_weight
			band_activities[band_index] = activity
			max_activity = maxf(max_activity, activity)
			if activity > dominant_score:
				dominant_score = activity
				dominant_index = band_index
		var strong_bands: Array[String] = []
		var strong_cutoff := maxf(0.45, max_activity * 0.70)
		for band_index in 5:
			if float(band_activities[band_index]) >= strong_cutoff and float(band_ratios[band_index]) >= 0.06:
				strong_bands.append(band_names[band_index])
		var dominant_band := band_names[dominant_index]
		var sound_type := dominant_band
		if dominant_band == "air":
			sound_type = "hat"
		elif (
			snare_strength >= 0.70
			and snare_strength >= kick_strength * 1.25
			and snare_strength >= bass_strength * 1.15
			and snare_ratio >= 0.055
		):
			if kick_strength < 0.25 and bass_strength < 0.25 and air_strength >= 0.45:
				sound_type = "hat"
			else:
				sound_type = "snare"
		elif dominant_band == "kick" or dominant_band == "bass":
			if kick_strength >= 0.55 and kick_ratio >= 0.16 and kick_strength >= bass_strength * 0.85:
				sound_type = "kick"
			elif bass_strength >= 0.55 and bass_ratio >= 0.18:
				sound_type = "bass"
			else:
				sound_type = "kick"
		elif dominant_band == "snare":
			if kick_strength < 0.25 and bass_strength < 0.25 and air_strength >= 0.45:
				sound_type = "hat"
			else:
				sound_type = "snare"
		var harmonic_strength := 0.0
		var percussive_strength := 0.0
		var centroid_sum := 0.0
		var bandwidth_sum := 0.0
		var flatness_sum := 0.0
		var contrast_sum := 0.0
		var feature_count := 0
		var feature_start := maxi(0, frame - 2)
		var feature_end := mini(flux_norm.size(), frame + 5)
		for feature_frame in range(feature_start, feature_end):
			if feature_frame < harmonic_curve.size():
				harmonic_strength = maxf(harmonic_strength, harmonic_curve[feature_frame])
			if feature_frame < percussive_curve.size():
				percussive_strength = maxf(percussive_strength, percussive_curve[feature_frame])
			if feature_frame < spectral_centroid_curve.size():
				centroid_sum += spectral_centroid_curve[feature_frame]
				bandwidth_sum += spectral_bandwidth_curve[feature_frame]
				flatness_sum += spectral_flatness_curve[feature_frame]
				contrast_sum += spectral_contrast_curve[feature_frame]
				feature_count += 1
		if feature_count > 0:
			centroid_sum /= float(feature_count)
			bandwidth_sum /= float(feature_count)
			flatness_sum /= float(feature_count)
			contrast_sum /= float(feature_count)
		var percussive_ratio := clampf(percussive_strength, 0.0, 1.0)
		var dominant_rms: PackedFloat32Array = band_rms[dominant_index]
		var peak_local_rms := 0.0
		for local_frame in range(maxi(0, frame - 1), mini(dominant_rms.size(), frame + 4)):
			peak_local_rms = maxf(peak_local_rms, dominant_rms[local_frame])
		var duration_frames := 2
		var max_duration_frames := maxi(2, int(round(2.5 * frame_rate)))
		if peak_index + 1 < peaks.size():
			var next_peak_frame := int((peaks[peak_index + 1] as Dictionary)["frame"])
			max_duration_frames = maxi(2, mini(max_duration_frames, next_peak_frame - frame - 1))
		var scan_frame := mini(frame + 2, maxi(dominant_rms.size() - 1, 0))
		while scan_frame < dominant_rms.size() and duration_frames < max_duration_frames:
			if peak_local_rms > 1e-6 and dominant_rms[scan_frame] < peak_local_rms * 0.25:
				break
			scan_frame += 1
			duration_frames += 1
		var event_duration_sec := clampf(float(duration_frames) / frame_rate, 0.04, 2.5)
		var pitch := -1.0
		var pitch_class := -1
		var register := "unknown"
		var pitch_confidence := 0.0
		var chroma := PackedFloat32Array()
		chroma.resize(12)
		var pitched_hint := maxf(melody_strength, bass_strength)
		if (
			not samples.is_empty()
			and analysis_rate > 0.0
			and (pitched_hint >= 0.24 or harmonic_strength >= 0.12)
			and not (percussive_ratio > 0.78 and pitched_hint < 0.32)
		):
			var pitch_result := _estimate_event_pitch(
				samples,
				analysis_rate,
				time_sec,
				pitch_freqs,
				hann_window,
				pitch_window_len,
				bass_ratio,
				melody_ratio,
				bass_strength,
				melody_strength
			)
			pitch = float(pitch_result["pitch"])
			pitch_class = int(pitch_result["pitch_class"])
			register = String(pitch_result["register"])
			pitch_confidence = float(pitch_result["pitch_confidence"])
			chroma = pitch_result["chroma"]
			# A clear pitched attack is strong evidence of a harmonic instrument,
			# not noise percussion. Keep the onset share visible while preventing
			# filterbank normalization from labelling every note percussion.
			if pitch_confidence > 0.0 and (kick_ratio < 0.30 or melody_ratio > 0.40):
				percussive_ratio = clampf(
					percussive_ratio * (1.0 - 0.34 * pitch_confidence),
					0.0,
					1.0
				)
		events.append({
			"id": events.size(),
			"time_sec": time_sec,
			"strength": float(peak["strength"]),
			"onset_strength": float(peak["strength"]),
			"duration_sec": event_duration_sec,
			"energy": energy,
			"kick_ratio": kick_ratio,
			"bass_ratio": bass_ratio,
			"melody_ratio": melody_ratio,
			"snare_ratio": snare_ratio,
			"air_ratio": air_ratio,
			"low_ratio": kick_ratio,
			"mid_ratio": clampf(bass_ratio + melody_ratio, 0.0, 1.0),
			"high_ratio": clampf(snare_ratio + air_ratio, 0.0, 1.0),
			"kick_strength": kick_strength,
			"bass_strength": bass_strength,
			"melody_strength": melody_strength,
			"snare_strength": snare_strength,
			"air_strength": air_strength,
			"mid_strength": maxf(bass_strength, melody_strength),
			"high_strength": maxf(snare_strength, air_strength),
			"dominant_band": dominant_band,
			"sound_type": sound_type,
			"strong_bands": strong_bands,
			"source": String(peak.get("source", "primary")),
			"frame": frame,
			"raw_flux": flux_norm[frame],
			"harmonic_strength": harmonic_strength,
			"percussive_strength": percussive_strength,
			"percussive_ratio": percussive_ratio,
			"spectral_centroid": centroid_sum,
			"spectral_bandwidth": bandwidth_sum,
			"spectral_flatness": flatness_sum,
			"spectral_contrast": contrast_sum,
			"pitch": pitch,
			"pitch_class": pitch_class,
			"register": register,
			"pitch_confidence": pitch_confidence,
			"chroma": chroma,
		})
	return events


# Estimate a dominant pitch around an event onset with a Hann-windowed
# Goertzel bank over MIDI 36..83. The bank is intentionally compact and
# deterministic so Native analysis stays fully local in GDScript. Chroma is a
# normalized snapshot of the spectral energy folded into the 12 pitch classes.
static func _estimate_event_pitch(
	samples: PackedFloat32Array,
	analysis_rate: float,
	time_sec: float,
	pitch_freqs: PackedFloat32Array,
	hann_window: PackedFloat32Array,
	pitch_window_len: int,
	bass_ratio: float,
	melody_ratio: float,
	bass_strength: float,
	melody_strength: float
) -> Dictionary:
	var chroma := PackedFloat32Array()
	chroma.resize(12)
	var empty_result := {
		"pitch": -1.0,
		"pitch_class": -1,
		"register": "unknown",
		"pitch_confidence": 0.0,
		"chroma": chroma,
	}
	if samples.is_empty() or pitch_freqs.is_empty() or pitch_window_len < 32 or analysis_rate <= 0.0:
		return empty_result
	var window_len := mini(pitch_window_len, samples.size())
	if hann_window.size() < window_len:
		return empty_result
	# Start slightly after the transient so noisy attack energy does not dominate
	# the pitch estimate; short events still anchor at the onset.
	var start_sample := clampi(
		int(round((time_sec + 0.018) * analysis_rate)),
		0,
		maxi(samples.size() - window_len, 0)
	)
	var powers := PackedFloat32Array()
	powers.resize(pitch_freqs.size())
	var best_power := 0.0
	var total_power := 0.0
	# Decimate high sample-rate streams for the Goertzel bank; MIDI 36..83 is
	# below 1 kHz, so even 12 kHz effective rate preserves the full pitch band
	# while cutting the inner loop by 2-3x.
	var step := maxi(1, int(floor(analysis_rate / 12000.0)))
	var effective_rate := analysis_rate / float(step)
	var min_note_index := 0
	var max_note_index := pitch_freqs.size() - 1
	if bass_strength + bass_ratio > melody_strength + melody_ratio + 0.14:
		max_note_index = mini(max_note_index, 28)
	elif melody_strength + melody_ratio > bass_strength + bass_ratio + 0.14:
		min_note_index = maxi(min_note_index, 12)
	for note_index in range(min_note_index, max_note_index + 1):
		var freq := pitch_freqs[note_index]
		if freq <= 0.0 or freq >= effective_rate * 0.48:
			continue
		var omega := TAU * freq / effective_rate
		var coeff := 2.0 * cos(omega)
		var s1 := 0.0
		var s2 := 0.0
		for sample_offset in range(0, window_len, step):
			var windowed := samples[start_sample + sample_offset] * hann_window[sample_offset]
			var s0 := windowed + coeff * s1 - s2
			s2 = s1
			s1 = s0
		var power := maxf(0.0, s1 * s1 + s2 * s2 - coeff * s1 * s2)
		powers[note_index] = power
		best_power = maxf(best_power, power)
		total_power += power
	if best_power <= 1e-10:
		return empty_result

	# Fold candidate energies into chroma and choose the strongest fundamental.
	var best_index := min_note_index
	for note_index in range(min_note_index, max_note_index + 1):
		var normalized_power := powers[note_index] / best_power
		var chroma_bin := (PITCH_MIDI_MIN + note_index) % 12
		chroma[chroma_bin] += normalized_power
		if powers[note_index] > powers[best_index]:
			best_index = note_index
	var chroma_max := 0.0
	for bin_index in 12:
		chroma_max = maxf(chroma_max, chroma[bin_index])
	if chroma_max > 1e-9:
		for bin_index in 12:
			chroma[bin_index] = clampf(chroma[bin_index] / chroma_max, 0.0, 1.0)

	# Confidence compares the peak against the strongest non-neighbor candidate.
	# Adjacent semitones are excluded because leakage often spreads one bin.
	var runner_up := 0.0
	for note_index in range(min_note_index, max_note_index + 1):
		if absi(note_index - best_index) <= 1:
			continue
		runner_up = maxf(runner_up, powers[note_index])
	var confidence := clampf(
		(best_power - runner_up) / maxf(best_power, 1e-10) * 0.85
			+ sqrt(best_power / maxf(total_power, 1e-10)) * 0.15,
		0.0,
		1.0
	)
	# Low frequencies are harder to separate with a short window; require a bit
	# more evidence before reporting a definite pitch there.
	var midi_note := PITCH_MIDI_MIN + best_index
	var relative_energy := maxf(bass_strength, melody_strength)
	if midi_note < 48:
		confidence *= 0.82
	if relative_energy < 0.12:
		confidence *= 0.65
	if confidence < 0.08:
		return empty_result
	var pitch := float(midi_note)
	var register := "low"
	if midi_note >= 79:
		register = "high"
	elif midi_note >= 67:
		register = "mid_high"
	elif midi_note >= 52:
		register = "mid"
	# Keep the bass/melody ratio visible in the confidence without changing pitch:
	# a weak confidence for a high-register note in a bass-dominated event still
	# lets downstream consumers abstain when appropriate.
	if bass_ratio > melody_ratio + 0.20 and midi_note > 60:
		confidence *= 0.85
	return {
		"pitch": pitch,
		"pitch_class": pitch_class_from_midi(midi_note),
		"register": register,
		"pitch_confidence": confidence,
		"chroma": chroma,
	}


static func pitch_class_from_midi(midi_note: int) -> int:
	return ((midi_note % 12) + 12) % 12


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
