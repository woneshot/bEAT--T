class_name BeatmapGenerator
extends RefCounted

const Settings = preload("res://scripts/gameplay/game_settings.gd")
const Loader = preload("res://scripts/gameplay/chart_loader.gd")


static func generate(analysis: Dictionary, audio_path: String, overrides: Dictionary = {}) -> Dictionary:
	if not bool(analysis.get("ok", false)):
		return _failure("Cannot generate a beatmap from failed audio analysis.")
	var raw_events: Array = analysis.get("events", [])
	if raw_events.is_empty():
		return _failure("No musical onsets were detected in this track.")

	var options := Settings.PATTERN_OPTIONS.duplicate(true)
	for key: Variant in overrides.keys():
		if options.has(key):
			options[key] = overrides[key]
	var duration_sec := float(analysis.get("duration_sec", 0.0))
	var bpm := maxf(float(analysis.get("bpm", 120.0)), 1.0)
	var beat_zero_sec := float(analysis.get("beat_zero_sec", 0.0))
	var beat_period := 60.0 / bpm
	var beats_per_pass := float(options["beats_per_pass"])
	var passes: Array[Dictionary] = Loader.build_passes(duration_sec, bpm, beat_zero_sec, beats_per_pass)
	if passes.is_empty():
		return _failure("Could not construct scan passes for this track.")

	var intensity := _track_intensity(analysis, raw_events.size(), duration_sec)
	var seed_value := int(options["seed"])
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value

	var annotated: Array[Dictionary] = []
	for event_index in raw_events.size():
		var raw_event: Dictionary = raw_events[event_index]
		var candidate := _annotate_event(raw_event, event_index, bpm, beat_zero_sec, beat_period, duration_sec)
		if bool(candidate["usable"]):
			annotated.append(candidate)
	if annotated.is_empty():
		return _failure("No usable onsets remained after filtering.")
	annotated.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["time_sec"]) < float(b["time_sec"])
	)

	var selected := _select_events(annotated, options, intensity)
	if selected.is_empty():
		return _failure("Pattern constraints removed every onset.")

	var notes: Array[Dictionary] = []
	var chord_count := 0
	var hold_count := 0
	var max_generated_chord := 1
	var last_lane := -1
	var last_hand := -1
	var last_event_time := -10.0
	var last_chord_time := -100.0
	var last_hold_time := -100.0
	var last_lane_time: Array[float] = [-100.0, -100.0, -100.0, -100.0]
	var lane_busy_until: Array[float] = [-100.0, -100.0, -100.0, -100.0]
	var last_lane_in_hand: Array[int] = [-1, -1]
	var same_lane_streak := 0
	var current_motif := -1
	var current_pass := -1
	var pass_lane_bias: Array[float] = [0.0, 0.0, 0.0, 0.0]

	var min_same_lane_sec := float(options["min_same_lane_interval_ms"]) / 1000.0
	var max_same_run := maxi(1, int(options["max_consecutive_same_lane"]))
	var max_chord_size := clampi(int(options["max_chord_size"]), 1, GameRules.LANE_COUNT)
	var chord_cooldown_sec := float(options["chord_cooldown_beats"]) * beat_period
	var max_chord_ratio := clampf(float(options["max_chord_ratio"]), 0.0, 1.0)
	var hold_duration_sec := float(options["hold_duration_beats"]) * beat_period
	var hold_min_duration_sec := float(options["hold_min_duration_ms"]) / 1000.0
	var hold_cooldown_sec := float(options["hold_cooldown_beats"]) * beat_period
	var max_hold_ratio := clampf(float(options["max_hold_ratio"]), 0.0, 1.0)
	var max_hold_count := maxi(1, int(round(float(selected.size()) * max_hold_ratio)))
	var hold_sustain_threshold := float(options["hold_sustain_threshold"])

	for event_index in selected.size():
		var event: Dictionary = selected[event_index]
		var event_time := float(event["time_sec"])
		var pass_index := _pass_index_for_time(passes, event_time)
		if pass_index != current_pass:
			current_pass = pass_index
			current_motif = rng.randi_range(0, 2)
			match current_motif:
				0:
					pass_lane_bias = [0.0, 0.55, 0.55, 0.0]
				1:
					pass_lane_bias = [0.55, 0.0, 0.0, 0.55]
				_:
					pass_lane_bias = [0.18, 0.28, 0.28, 0.18]

		var next_time := duration_sec
		if event_index + 1 < selected.size():
			next_time = float(selected[event_index + 1]["time_sec"])
		var previous_gap := event_time - last_event_time
		var next_gap := next_time - event_time
		var accent := bool(event["accent"])
		var pass_bounds := Vector2(float(passes[pass_index]["start_sec"]), float(passes[pass_index]["end_sec"]))
		var available_hold_duration := minf(hold_duration_sec, pass_bounds.y - event_time - 0.04)
		var sustain_score := 0.0
		if available_hold_duration >= hold_min_duration_sec:
			sustain_score = _sustain_score(analysis, event_time, available_hold_duration)
		var wants_hold := (
			event_index >= 3
			and hold_count < max_hold_count
			and bool(event["on_beat"])
			and float(event["strength"]) >= 0.55
			and float(event["energy"]) >= 0.40
			and event_time - last_hold_time >= hold_cooldown_sec
			and available_hold_duration >= hold_min_duration_sec
			and sustain_score >= hold_sustain_threshold
		)
		var wants_chord := (
			not wants_hold
			and
			max_chord_size >= 2
			and accent
			and intensity >= 0.55
			and float(event["energy"]) >= 0.72
			and float(event["strength"]) >= 0.88
			and event_time - last_chord_time >= chord_cooldown_sec
			and previous_gap >= 0.24
			and next_gap >= 0.24
		)
		if wants_chord:
			var projected_chords := chord_count + 1
			var planned_events := event_index + 1
			if float(projected_chords) / float(planned_events) > max_chord_ratio:
				wants_chord = false

		var lanes: Array[int] = []
		if wants_chord:
			lanes = _choose_chord_lanes(
				max_chord_size,
				event_time,
				last_lane_time,
				lane_busy_until,
				min_same_lane_sec,
				rng
			)
		if lanes.is_empty():
			var chosen_lane := _choose_single_lane(
				event_time,
				previous_gap,
				last_lane,
				last_hand,
				last_lane_time,
				lane_busy_until,
				last_lane_in_hand,
				same_lane_streak,
				pass_lane_bias,
				min_same_lane_sec,
				max_same_run,
				accent,
				event,
				rng
			)
			if chosen_lane < 0:
				continue
			lanes = [chosen_lane]
		lanes.sort()

		var is_chord := lanes.size() > 1
		var is_hold := wants_hold and not is_chord
		if is_chord:
			chord_count += 1
			max_generated_chord = maxi(max_generated_chord, lanes.size())
			last_chord_time = event_time
		if is_hold:
			hold_count += 1
			last_hold_time = event_time

		for lane in lanes:
			var note := {
				"time_sec": snappedf(event_time, 0.001),
				"lane": lane,
				"type": "hold" if is_hold else "tap",
				"duration_sec": snappedf(available_hold_duration, 0.001) if is_hold else 0.0,
				"accent": accent,
				"strength": float(event["strength"]),
				"energy": float(event["energy"]),
				"low_ratio": float(event["low_ratio"]),
				"high_ratio": float(event["high_ratio"]),
				"raw_flux": float(event["raw_flux"]),
				"source_event_index": int(event["source_event_index"]),
				"source": String(event.get("source", "primary")),
				"sustain_score": sustain_score if is_hold else 0.0,
				"pass_index": pass_index,
			}
			notes.append(note)

		var ending_lane: int = lanes.back()
		if ending_lane == last_lane:
			same_lane_streak += 1
		else:
			same_lane_streak = 1
		for lane in lanes:
			last_lane_time[lane] = event_time
			last_lane_in_hand[_hand_for_lane(lane)] = lane
			if is_hold:
				lane_busy_until[lane] = event_time + available_hold_duration
		last_lane = ending_lane
		last_hand = _hand_for_lane(ending_lane)
		last_event_time = event_time

	notes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var a_time := float(a["time_sec"])
		var b_time := float(b["time_sec"])
		if is_equal_approx(a_time, b_time):
			return int(a["lane"]) < int(b["lane"])
		return a_time < b_time
	)
	for note_index in notes.size():
		notes[note_index]["id"] = "n%04d" % (note_index + 1)

	var density_class := "calm" if intensity < 0.45 else ("standard" if intensity < 0.90 else "dense")
	var generation_metadata := {
		"engine": "music_events_to_4k_v2_holds",
		"seed": seed_value,
		"intensity": intensity,
		"density_class": density_class,
		"source_event_count": raw_events.size(),
		"selected_event_count": selected.size(),
		"chord_count": chord_count,
		"hold_count": hold_count,
		"max_chord_size": max_generated_chord,
		"bpm_estimate": bpm,
		"source_format": String(analysis.get("format", "unknown")),
		"tempo_confidence": float(analysis.get("tempo_confidence", 0.0)),
		"variable_tempo_supported": false,
		"options": options.duplicate(true),
	}
	var raw_chart := {
		"version": Loader.SUPPORTED_VERSION,
		"format": Loader.FORMAT_NAME,
		"title": String(overrides.get("title", "Untitled Track")),
		"artist": String(overrides.get("artist", "Loaded Audio")),
		"audio": audio_path,
		"duration_sec": duration_sec,
		"scan": {
			"bpm": bpm,
			"beat_zero_sec": beat_zero_sec,
			"beats_per_pass": beats_per_pass,
			"offset_ms": 0.0,
			"variable_tempo_supported": false,
			"passes": passes,
		},
		"generation": generation_metadata,
		"notes": notes,
	}
	var validation: Dictionary = Loader.validate(raw_chart)
	if not bool(validation["ok"]):
		return _failure("Generated chart failed validation: %s" % validation["error"])
	var chart: Dictionary = validation["chart"]
	chart["generation"] = generation_metadata
	return {
		"ok": true,
		"error": "",
		"chart": chart,
		"stats": chart["stats"],
	}


static func _track_intensity(analysis: Dictionary, event_count: int, duration_sec: float) -> float:
	var track_level := clampf(float(analysis.get("track_level", 0.0)), 0.0, 1.0)
	var bpm := float(analysis.get("bpm", 120.0))
	var bpm_activity := clampf((bpm - 72.0) / 100.0, 0.0, 1.0)
	var event_rate := float(event_count) / maxf(duration_sec, 0.1)
	var rate_activity := clampf((event_rate - 0.6) / 2.2, 0.0, 1.0)
	return clampf(0.45 * track_level + 0.30 * bpm_activity + 0.25 * rate_activity, 0.0, 1.0)


static func _sustain_score(analysis: Dictionary, start_sec: float, duration_sec: float) -> float:
	var energy_curve: PackedFloat32Array = analysis.get("energy_curve", PackedFloat32Array())
	if energy_curve.is_empty():
		return 0.0
	var frame_rate := maxf(float(analysis.get("energy_frame_rate", 1.0)), 0.001)
	var time_offset := float(analysis.get("energy_time_offset_sec", 0.0))
	var first_frame := clampi(int(floor((start_sec + 0.04 - time_offset) * frame_rate)), 0, energy_curve.size() - 1)
	var last_frame := clampi(int(ceil((start_sec + duration_sec - time_offset) * frame_rate)), first_frame, energy_curve.size() - 1)
	var total := 0.0
	for frame in range(first_frame, last_frame + 1):
		total += energy_curve[frame]
	var average := total / float(maxi(last_frame - first_frame + 1, 1))
	var track_level := clampf(float(analysis.get("track_level", 0.0)), 0.0, 1.0)
	return clampf(average * (0.65 + 0.35 * track_level), 0.0, 1.0)


static func _annotate_event(
	raw_event: Dictionary,
	event_index: int,
	bpm: float,
	beat_zero_sec: float,
	beat_period: float,
	duration_sec: float
) -> Dictionary:
	var time_sec := float(raw_event.get("time_sec", -1.0))
	var strength := clampf(float(raw_event.get("strength", 0.0)), 0.0, 1.0)
	var energy := clampf(float(raw_event.get("energy", 0.0)), 0.0, 1.0)
	var usable := (
		time_sec >= 0.35
		and time_sec <= duration_sec - 0.16
		and strength >= 0.30
		and energy >= 0.14
	)
	var beat_position := (time_sec - beat_zero_sec) / beat_period
	var nearest_beat := int(round(beat_position))
	var beat_error_ms := absf(beat_position - float(nearest_beat)) * beat_period * 1000.0
	var eighth_position := beat_position * 2.0
	var eighth_error_ms := absf(eighth_position - round(eighth_position)) * beat_period * 500.0
	var on_beat := beat_error_ms <= 48.0
	var on_eighth := eighth_error_ms <= 48.0
	var beat_weight := 1.0 if on_beat else (0.72 if on_eighth else 0.42)
	var bar_accent := on_beat and posmod(nearest_beat, 4) == 0
	var low_ratio := clampf(float(raw_event.get("low_ratio", 0.0)), 0.0, 1.0)
	var high_ratio := clampf(float(raw_event.get("high_ratio", 0.0)), 0.0, 1.0)
	var accent := bar_accent or (strength >= 0.98 and energy >= 0.94 and low_ratio >= 0.46)
	var importance := 0.48 * strength + 0.34 * energy + 0.18 * beat_weight + (0.08 if bar_accent else 0.0)
	var source := String(raw_event.get("source", "primary"))
	if source == "high_band" and on_eighth:
		importance += 0.10
	return {
		"time_sec": time_sec,
		"strength": strength,
		"energy": energy,
		"low_ratio": low_ratio,
		"high_ratio": high_ratio,
		"raw_flux": float(raw_event.get("raw_flux", 0.0)),
		"source": source,
		"source_event_index": event_index,
		"usable": usable,
		"on_beat": on_beat,
		"on_eighth": on_eighth,
		"beat_weight": beat_weight,
		"accent": accent,
		"importance": importance,
	}


static func _select_events(annotated: Array[Dictionary], options: Dictionary, intensity: float) -> Array[Dictionary]:
	var threshold := lerpf(0.68, 0.52, intensity)
	var min_gap_sec := float(options["min_global_gap_ms"]) / 1000.0
	var max_burst := maxi(1, int(options["max_burst_notes"]))
	var selected: Array[Dictionary] = []
	var burst_count := 0
	var previous_time := -100.0
	for event in annotated:
		var importance := float(event["importance"])
		if importance < threshold:
			continue
		var time_sec := float(event["time_sec"])
		var gap := time_sec - previous_time
		if not selected.is_empty() and gap < min_gap_sec:
			# Resolve a timing conflict by keeping/replacing with the stronger event;
			# never shift either event away from its audible onset.
			if importance > float(selected.back()["importance"]) + 0.04:
				selected[selected.size() - 1] = event
				previous_time = time_sec
			continue
		if gap < 0.20:
			burst_count += 1
		else:
			burst_count = 0
		if burst_count >= max_burst:
			if importance > float(selected.back()["importance"]) + 0.05:
				selected[selected.size() - 1] = event
				previous_time = time_sec
			continue
		selected.append(event)
		previous_time = time_sec
	return selected


static func _choose_chord_lanes(
	max_chord_size: int,
	event_time: float,
	last_lane_time: Array[float],
	lane_busy_until: Array[float],
	min_same_lane_sec: float,
	rng: RandomNumberGenerator
) -> Array[int]:
	if max_chord_size < 2:
		return []
	# Two-note cross-hand chords are intentional in the base preset.
	var pairs := [[1, 2], [0, 2], [1, 3], [0, 3]]
	var weights := [0.38, 0.24, 0.24, 0.14]
	var roll := rng.randf()
	var start_index := 0
	var cumulative := 0.0
	for index in weights.size():
		cumulative += float(weights[index])
		if roll <= cumulative:
			start_index = index
			break
	for offset in pairs.size():
		var pair: Array = pairs[(start_index + offset) % pairs.size()]
		var first: int = int(pair[0])
		var second: int = int(pair[1])
		if (
			event_time - last_lane_time[first] >= min_same_lane_sec
			and event_time - last_lane_time[second] >= min_same_lane_sec
			and event_time - lane_busy_until[first] >= min_same_lane_sec
			and event_time - lane_busy_until[second] >= min_same_lane_sec
		):
			return [first, second]
	return []


static func _choose_single_lane(
	event_time: float,
	previous_gap: float,
	last_lane: int,
	last_hand: int,
	last_lane_time: Array[float],
	lane_busy_until: Array[float],
	last_lane_in_hand: Array[int],
	same_lane_streak: int,
	pass_lane_bias: Array[float],
	min_same_lane_sec: float,
	max_same_run: int,
	accent: bool,
	event: Dictionary,
	rng: RandomNumberGenerator
) -> int:
	var fast_stream := previous_gap < 0.22
	var medium_gap := previous_gap < 0.62
	var best_lane := -1
	var best_score := -INF
	var low_ratio := float(event.get("low_ratio", 0.0))
	for lane in GameRules.LANES:
		if event_time - last_lane_time[lane] < min_same_lane_sec:
			continue
		if event_time - lane_busy_until[lane] < min_same_lane_sec:
			continue
		var hand := _hand_for_lane(lane)
		var run_length := same_lane_streak + 1 if lane == last_lane else 1
		if lane == last_lane and run_length > max_same_run:
			continue
		var score := float(pass_lane_bias[lane])
		if lane != last_lane:
			score += 0.85
		if hand == last_hand:
			score += (-0.25 if fast_stream else (-0.05 if medium_gap else 0.38))
		else:
			score += (2.55 if fast_stream else (1.25 if medium_gap else 0.72))
		if hand >= 0 and lane == last_lane_in_hand[hand]:
			score -= 0.55 if previous_gap < 0.62 else 0.08
		elif hand >= 0 and last_lane_in_hand[hand] >= 0:
			score += 0.42
		if lane == 1 or lane == 2:
			score += 0.22
		if accent and low_ratio > 0.58 and (lane == 0 or lane == 3):
			score += 0.12
		# Small deterministic variance prevents the same cycle across every phrase.
		score += rng.randf_range(0.0, 0.52)
		if score > best_score:
			best_score = score
			best_lane = lane
	return best_lane


static func _hand_for_lane(lane: int) -> int:
	return 0 if lane <= 1 else 1


static func _pass_index_for_time(passes: Array[Dictionary], time_sec: float) -> int:
	if passes.is_empty():
		return 0
	for index in range(passes.size() - 1):
		if time_sec < float(passes[index]["end_sec"]):
			return index
	return passes.size() - 1


static func _failure(message: String) -> Dictionary:
	return {"ok": false, "error": message, "chart": {}, "stats": {}}
